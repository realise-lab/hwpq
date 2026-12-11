// Checks: assertions only, called by the monitor, against the model before the edge's command.

// What the readies should say about the model. A high ready must not claim more (honest); at
// rest it must say exactly this.
function automatic bit chk_read_expected();
  return !mdl_empty() && mdl_placeholders == 0;
endfunction

function automatic bit chk_write_expected();
  return !TRACKS_FULL || !mdl_full();
endfunction

function automatic bit chk_readies_exact();
  return o_read_ready == chk_read_expected() && o_write_ready == chk_write_expected();
endfunction

int chk_longest_off   = -1;  // the longest quiet run seen with the readies off the model
bit chk_internal_done = 0;   // the white-box check has run since the last accepted command

// Every edge out of reset. quiet: edges since the last accepted command or reset.
task automatic chk_edge(input int quiet, input bit idle);
  `CHECK(!o_read_ready || chk_read_expected(),
         ("o_read_ready high with %0d held, %0d placeholder(s)", mdl_size(), mdl_placeholders));
  `CHECK(!o_write_ready || chk_write_expected(),
         ("o_write_ready high with %0d of %0d held", mdl_size(), CAPACITY));
  if (o_read_ready && chk_read_expected())
    `CHECK(o_data == mdl_head(), ("head %0d, expected %0d", o_data, mdl_head()));

  if (!idle && quiet > chk_longest_off) chk_longest_off = quiet;
  `CHECK(idle || quiet < MAX_SETTLE,
         ("readies off after %0d quiet edges (bound %0d): w=%0b r=%0b, %0d held, %0d placeholders",
          quiet, MAX_SETTLE, o_write_ready, o_read_ready, mdl_size(), mdl_placeholders));

  // Once per quiet run, where the contract has the DUT idle.
  if (quiet == MAX_SETTLE && mdl_empty() && mdl_placeholders == 0)
    `CHECK(o_data == '0, ("empty at rest, o_data %0d", o_data));

  // The shim's white-box check, at the first idle edge after each accepted command or reset.
  if (quiet == 0) chk_internal_done = 0;
  if (idle && !chk_internal_done) begin
    chk_internal_done = 1;
    `TB_CHECK_INTERNAL
  end
endtask

task automatic chk_report_settle();
  if (chk_longest_off < 0)
    $display("Settle: bound %0d quiet edges; readies never off", MAX_SETTLE);
  else
    $display("Settle: bound %0d quiet edges; readies off for at most %0d",
             MAX_SETTLE, chk_longest_off);
endtask

// Checks a test calls at a moment it chooses.

// A stalled ready is allowed; a high one that the model contradicts is not.
task automatic check_readies_honest(input string where);
  `CHECK(!(o_read_ready && mdl_size() == 0),
         ("Readies (%s): o_read_ready high on an empty model", where));
  `CHECK(!(`TB_TRACKS_FULL && o_write_ready && mdl_size() == `TB_CAPACITY),
         ("Readies (%s): o_write_ready high on a full model", where));
endtask

// At an idle point: the readies match the model exactly, and an empty queue reads 0.
task automatic check_readies(input string where);
  begin
    if ((mdl_placeholders == 0)) begin
      `CHECK(o_read_ready == (mdl_size() != 0),
             ("Readies (%s): o_read_ready=%0b but the model holds %0d element(s)",
              where, o_read_ready, mdl_size()));
      // Empty and idle, the head reads 0.
      if (mdl_size() == 0)
        `CHECK(o_data == '0,
               ("Readies (%s): empty queue, head %0d", where, o_data));
      if (`TB_TRACKS_FULL) begin
        `CHECK(o_write_ready == (mdl_size() != `TB_CAPACITY),
               ("Readies (%s): o_write_ready=%0b but the model holds %0d of %0d",
                where, o_write_ready, mdl_size(), `TB_CAPACITY));
      end
    end
  end
endtask

// A reset must leave the queue with nothing to hand back, whatever it was doing.
task automatic check_reset_emptied(input string what);
  begin
    poll_settled();
    `CHECK(!o_read_ready,
           ("Reset (%s): queue still advertises data after reset", what));
  end
endtask

// Refill and drain the whole queue in order. A reset that left stale nodes behind
// shows up here and nowhere else: the head alone cannot distinguish a clean heap
// from one still holding pre-reset elements.
task automatic refill_and_drain_check(input string what);
  begin
    refill_after_reset();
    for (int i = 0; i < QUEUE_SIZE; i++) begin
      dequeue();
    end
    `CHECK(!o_read_ready,
           ("Reset (%s): queue did not empty after %0d dequeues", what, QUEUE_SIZE));
  end
endtask

// Drain what the model says is held, so the whole ordered sequence is compared: a valid heap can
// present the right head while holding the wrong elements.
task automatic drain_and_compare(input string what);
  int held;
  begin
    poll_settled();
    held = mdl_size();
    for (int i = 0; i < held; i++) begin
      dequeue();
    end
    `CHECK(mdl_size() == 0 && !o_read_ready,
           ("Sequence (%s): queue did not empty (model %0d, o_read_ready=%0b)", what,
            mdl_size(), o_read_ready));
  end
endtask

// Drain the whole queue, check the sequence, and restore it to capacity.
// A replace-only DUT can hold at most one element once drained (replace pops
// the head as it pushes), so restoring means a reset and a fresh fill, which is
// uniform across both builds anyway.
task automatic drain_compare_refill(input string what);
  begin
    drain_and_compare(what);
    apply_reset();
    refill_after_reset();
  end
endtask

// The readies must be a function of registered state, not of the command lines.
// Drive each command encoding BETWEEN clock edges, so nothing is captured, and
// check neither ready moves. This is a library-wide invariant, worth enforcing
// on every architecture so it does not drift back.
task automatic check_readies_independent(input string where);
  logic wr0, rd0;
  begin
    poll_settled();
    clear_cmd();
    @(negedge i_CLK);
    wr0 = o_write_ready;
    rd0 = o_read_ready;

    i_wrt = 1; i_read = 0; i_data = rand_value(); #1;
    `CHECK(o_write_ready == wr0 && o_read_ready == rd0,
           ("Ready independence (%s): an enqueue moved the readies {w=%0b,r=%0b} -> {w=%0b,r=%0b}",
            where, wr0, rd0, o_write_ready, o_read_ready));

    i_wrt = 0; i_read = 1; #1;
    `CHECK(o_write_ready == wr0 && o_read_ready == rd0,
           ("Ready independence (%s): a dequeue moved the readies {w=%0b,r=%0b} -> {w=%0b,r=%0b}",
            where, wr0, rd0, o_write_ready, o_read_ready));

    i_wrt = 1; i_read = 1; #1;
    `CHECK(o_write_ready == wr0 && o_read_ready == rd0,
           ("Ready independence (%s): a replace moved the readies {w=%0b,r=%0b} -> {w=%0b,r=%0b}",
            where, wr0, rd0, o_write_ready, o_read_ready));

    clear_cmd();
    @(negedge i_CLK);  // cross the posedge with the command lines clear
  end
endtask

// The DUT must be inert across an illegal command: head and both readies
// unmoved. The caller checks afterwards that a legal operation still works.
task automatic check_inert(input logic wrt, input logic read, input string what);
  logic [DATA_WIDTH-1:0] head_before;
  logic                  wr_before, rd_before;
  begin
    poll_settled();
    head_before = o_data;
    wr_before   = o_write_ready;
    rd_before   = o_read_ready;
    poke(wrt, read, rand_value());
    `CHECK(o_data == head_before,
           ("Inert (%s): head moved %d -> %d", what, head_before, o_data));
    `CHECK(o_write_ready == wr_before && o_read_ready == rd_before,
           ("Inert (%s): readies moved {w=%0b,r=%0b} -> {w=%0b,r=%0b}",
            what, wr_before, rd_before, o_write_ready, o_read_ready));
  end
endtask

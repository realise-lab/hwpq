// Stimulus for the shared testbench: payload values, commands, settling, and reset.

// Every random draw comes from this xorshift, seeded by +seed=<n>, so a seed replays the same run
// on any simulator.
int unsigned rng = 32'h2545_f491;

function automatic int unsigned rand32();
  rng ^= rng << 13;
  rng ^= rng >> 17;
  rng ^= rng << 5;
  return rng;
endfunction

// Uniform over lo..hi inclusive.
function automatic int rand_range(input int lo, input int hi);
  return lo + int'(rand32() % (hi - lo + 1));
endfunction

// Payload alphabet.
//
// Values span the full width, mixing three shapes so every comparator bit decides some
// ordering: fully random, small (1..1023), and a fixed high prefix with random low bits.
// Wide random values almost never tie, so one phase narrows the stimulus to 1..3 to force
// duplicates; the proofs run at DATA_WIDTH=2, where every comparison is a tie.
//
// Both reserved values stay off the alphabet either way: '0 is the empty marker
// and the dequeue mechanism, '1 is the max-priority placeholder, and both are
// reserved in every build.
bit narrow_alphabet = 0;

function automatic logic [DATA_WIDTH-1:0] rand_value();
  logic [DATA_WIDTH-1:0] v;
  if (narrow_alphabet) return DATA_WIDTH'(rand_range(1, 3));
  for (int i = 0; i < DATA_WIDTH; i++) v[i] = rand_range(0, 1);
  case (rand_range(0, 2))
    0: ;
    1: v = DATA_WIDTH'(rand_range(1, 1023));
    default: v = ({(DATA_WIDTH + 3) / 4{4'b1010}} & ~DATA_WIDTH'(1023)) | (v & DATA_WIDTH'(1023));
  endcase
  return (v == '0 || v == '1) ? DATA_WIDTH'(1) : v;
endfunction

logic [DATA_WIDTH-1:0] random_value;
int                    random_operation;
// Quiescence polling
localparam int SETTLE_TIMEOUT = 10000;

task automatic poll_settled();
  int guard;
  guard = 0;
  if (fill_complete) begin
    while (!readies_exact()) begin
      check_readies_honest("stalled");
      @(negedge i_CLK);
      guard++;
      if (guard > SETTLE_TIMEOUT) begin
        error_count++;
        $error("poll_settled: readies never matched the model after %0d cycles (o_write_ready=%0b o_read_ready=%0b, model %0d of %0d)",
               SETTLE_TIMEOUT, o_write_ready, o_read_ready, ref_queue_size, `TB_CAPACITY);
        end_run();
      end
    end
  end
  while (!settled) begin
    @(negedge i_CLK);
    guard++;
    if (guard > SETTLE_TIMEOUT) begin
      error_count++;
      $error("poll_settled: DUT never settled after %0d cycles (o_write_ready=%0b o_read_ready=%0b)",
             SETTLE_TIMEOUT, o_write_ready, o_read_ready);
      end_run();
    end
  end
endtask

// Call after a read or replace is captured and released.
task automatic read_recovery();
  if (`TB_READ_RECOVERY) @(negedge i_CLK);
endtask

// Cycles/op measurement (pure reporting)
// Latency of an accepted op = posedges from the command-capture edge until the DUT is quiescent again.
// Replaces the hardcoded PERFORMANCE_FACTORS constants

int meas_count [1:3];
int meas_sum   [1:3];
int meas_min   [1:3];
int meas_max   [1:3];

task automatic record(input operation_t op, input int latency);
  if (meas_count[op] == 0 || latency < meas_min[op]) meas_min[op] = latency;
  if (latency > meas_max[op]) meas_max[op] = latency;
  meas_sum[op]   += latency;
  meas_count[op] += 1;
endtask

task automatic report_measurements();
  string name;
  $display("\n--- measured cycles/op (QUEUE_SIZE=%0d, ENQ_ENA=%0b) ---", QUEUE_SIZE, ENQ_ENA);
  $display("  op        n     min    mean     max");
  for (int op = ENQUEUE; op <= REPLACE; op++) begin
    case (op)
      ENQUEUE: name = "enqueue";
      DEQUEUE: name = "dequeue";
      REPLACE: name = "replace";
    endcase
    if (meas_count[op] > 0) begin
      $display("  %-8s %4d   %5d   %5.2f   %5d", name, meas_count[op],
               meas_min[op], real'(meas_sum[op]) / real'(meas_count[op]), meas_max[op]);
    end
  end
endtask

// Deassert all command lines off the active edge (negedge contract).
// Also clear i_data so no stale operand lingers on the bus between commands
task automatic clear_cmd();
  i_wrt  = 0;
  i_read = 0;
  i_data = 0;
endtask

//  Stimulus tasks, each issued at a quiet point

task automatic enqueue(input logic [DATA_WIDTH-1:0] value);
  int  t0;
  bit  accepted;
  begin
    poll_settled();  // the DUT refuses commands while settling
    check_readies("before enqueue");
    // The MODEL decides whether there is room; o_write_ready is asserted against
    // that decision rather than consulted for it.
    accepted = 0;
    if (ref_queue_size != `TB_CAPACITY) begin
      i_wrt  = 1;
      i_read = 0;
      i_data = value;
      // ENQ_ENA=0 DUTs ignore the enqueue, so the model must not change either.
      if (ENQ_ENA) begin
        ref_queue[ref_queue_size] = value;
        ref_queue_size++;
        rsort();
        accepted = 1;
      end
    end else begin
      $display("Enqueue: model is full, skipping enqueue");
    end
    t0 = cycle;
    @(posedge i_CLK);  // DUT captures the command here
    @(negedge i_CLK);  // release it off the edge
    clear_cmd();
    poll_settled();
    check_readies("after enqueue");
    if (accepted) record(ENQUEUE, cycle - t0);
  end
endtask

task automatic dequeue();
  int  t0;
  bit  accepted;
  begin
    poll_settled();
    check_readies("before dequeue");
    // The MODEL decides whether there is data; o_read_ready is asserted against
    // that decision rather than consulted for it.
    accepted = 0;
    if (ref_queue_size != 0) begin
      i_wrt  = 0;
      i_read = 1;
      i_data = 0;

      for (int i = 0; i < ref_queue_size - 1; i++) begin
        ref_queue[i] = ref_queue[i+1];
      end
      ref_queue[ref_queue_size-1] = '0;
      ref_queue_size--;
      accepted = 1;
    end else begin
      $display("Dequeue: model is empty, skipping dequeue");
    end
    t0 = cycle;
    @(posedge i_CLK);
    @(negedge i_CLK);
    clear_cmd();
    read_recovery();
    poll_settled();
    check_readies("after dequeue");
    if (accepted) record(DEQUEUE, cycle - t0);
  end
endtask

task automatic replace(input logic [DATA_WIDTH-1:0] value);
  int t0;
  begin
    poll_settled();
    check_readies("before replace");
    i_wrt  = 1;
    i_read = 1;
    i_data = value;
    if (ref_queue_size == 0) begin
      // Empty queue: replace degenerates to an insert. Decided by the model, not
      // by o_read_ready.
      ref_queue[ref_queue_size] = value;
      ref_queue_size++;
    end else begin
      ref_queue[0] = value;
    end
    rsort();
    t0 = cycle;
    @(posedge i_CLK);
    @(negedge i_CLK);
    clear_cmd();
    read_recovery();
    poll_settled();
    check_readies("after replace");
    record(REPLACE, cycle - t0);
  end
endtask

// Init-only replace: drives the command but leaves ref bookkeeping to caller
// (used to fill an ENQ_ENA=0 queue that resets full of sentinels).
task automatic replace_init(input logic [DATA_WIDTH-1:0] value);
  begin
    poll_settled();
    i_wrt  = 1;
    i_read = 1;
    i_data = value;
    @(posedge i_CLK);
    @(negedge i_CLK);
    clear_cmd();
    read_recovery();
    poll_settled();
  end
endtask

//  Reset
task automatic apply_reset();
  begin
    i_RSTn = 0;
    @(posedge i_CLK);
    i_RSTn = 1;
    @(posedge i_CLK);
    @(negedge i_CLK);  // enter the negedge contract before any poll
    // An ENQ_ENA=0 DUT comes back physically full of placeholders, so the
    // readies-vs-model check is out of force until the fill completes.
    fill_complete = ENQ_ENA;
  end
endtask

// Fill a freshly reset queue to capacity.
// Only valid immediately after model_reset(): the ENQ_ENA=0 arm assumes every
// slot still holds a placeholder, and it must fill completely before any read,
// because a resident placeholder outranks the payload and gates o_read_ready
// low: the fill-before-read contract.
task automatic refill_after_reset();
  begin
    for (int i = 0; i < QUEUE_SIZE; i++) begin
      random_value = rand_value();
      if (ENQ_ENA) begin
        enqueue(random_value);
      end else begin
        ref_queue.push_back(random_value);
        ref_queue_size++;
        replace_init(random_value);
      end
    end
    rsort();
    fill_complete = 1;
    poll_settled();
  end
endtask

//  Reset during operation
//
// A reset can land while the queue holds data and an operation is in flight; the DUT must come
// back empty, with nothing left over in its storage.

// Assert reset `delay` negedges after a command is captured, so it lands INSIDE
// the settle window rather than between operations. delay=0 is the negedge
// immediately following the capture edge.
task automatic reset_during(input operation_t op, input int delay);
  begin
    poll_settled();
    case (op)
      ENQUEUE: begin i_wrt = 1; i_read = 0; i_data = rand_value(); end
      DEQUEUE: begin i_wrt = 0; i_read = 1; i_data = 0;                       end
      REPLACE: begin i_wrt = 1; i_read = 1; i_data = rand_value(); end
    endcase
    @(posedge i_CLK);  // the DUT captures the command here
    @(negedge i_CLK);
    clear_cmd();
    repeat (delay) @(negedge i_CLK);
    apply_reset();
    model_reset();
  end
endtask

//  Conventional ready/valid master
//
// Every task above samples ready with the command lines deasserted and only
// then drives. None of them holds valid waiting for ready, which is what an
// ordinary master does. A DUT that derives BOTH readies from the command
// inputs makes ready and valid unable to be high together: a master like this
// deadlocks against it, and the polite tasks cannot see that at all. It also
// inflates the reported minimum latency by one cycle.

// Hold valid until the DUT raises ready, then let the transfer happen.
// Ready is sampled at the negedge with valid still asserted, so a DUT that
// lowers ready in response to the request never comes back and the guard fires.
task automatic master_op(input operation_t op, input logic [DATA_WIDTH-1:0] value);
  int   guard;
  logic ready;
  begin
    poll_settled();
    case (op)
      ENQUEUE: begin i_wrt = 1; i_read = 0; end
      DEQUEUE: begin i_wrt = 0; i_read = 1; end
      REPLACE: begin i_wrt = 1; i_read = 1; end
    endcase
    i_data = value;
    // Settle the combinational cone BEFORE sampling. Reading a ready in the same
    // timestep it was driven returns the stale value, which would make this
    // master indistinguishable from the polite tasks: it would never actually
    // wait, and the deadlock it exists to detect would go unseen.
    #1;

    // Valid is now held. Wait for ready WITHOUT dropping it.
    guard = 0;
    ready = 0;
    while (!ready) begin
      // replace needs a known head, or room when empty; a replace-only build takes it on
      // either ready
      ready = (op == ENQUEUE) ? o_write_ready :
              (op == DEQUEUE) ? o_read_ready  :
              ENQ_ENA ? (o_read_ready || (ref_queue_size == 0 && o_write_ready)) : settled;
      if (!ready) begin
        @(negedge i_CLK);
        guard++;
        if (guard > SETTLE_TIMEOUT) begin
          error_count++;
          $error("master_op: DUT never raised ready with valid held (op=%0d, o_write_ready=%0b o_read_ready=%0b): a ready derived from the request deadlocks a conventional master",
                 op, o_write_ready, o_read_ready);
          end_run();
        end
      end
    end

    @(posedge i_CLK);  // ready was high at the preceding negedge: transfer here
    @(negedge i_CLK);
    clear_cmd();
    if (op != ENQUEUE) read_recovery();
    // The caller updates the model after this returns, so a model-based poll here
    // would wait on a stale count; the caller polls instead.
  end
endtask

//  Impolite stimulus
//
// The tb walks up to every handshake violation and turns around: enqueue()
// prints "Queue full, skipping enqueue" and dequeue() consults o_read_ready
// first. A refused command that is not inert lives entirely in the space that
// politeness excludes. These tasks issue the command anyway.
//
// Note the shape of the assertion: it asserts that NOTHING happens. A refused
// command doing nothing is the contract; a refused command doing something is
// the defect.

// Drive a raw command with no ready check and no model update, then settle.
task automatic poke(input logic wrt, input logic read, input logic [DATA_WIDTH-1:0] value);
  begin
    poll_settled();
    i_wrt  = wrt;
    i_read = read;
    i_data = value;
    @(posedge i_CLK);
    @(negedge i_CLK);
    clear_cmd();
    if (read) read_recovery();
    poll_settled();
  end
endtask

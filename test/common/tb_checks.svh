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

// The readies are functions of registers: they change only just after a posedge or in reset.
logic chk_wr_seen, chk_rd_seen;

task automatic chk_readies_registered();
  if (i_CLK === 1'b0 && i_RSTn === 1'b1)
    `CHECK(o_write_ready === chk_wr_seen && o_read_ready === chk_rd_seen,
           ("readies changed with the clock low: {w=%0b,r=%0b} -> {w=%0b,r=%0b}",
            chk_wr_seen, chk_rd_seen, o_write_ready, o_read_ready));
  chk_wr_seen = o_write_ready;
  chk_rd_seen = o_read_ready;
endtask

task automatic chk_report_settle();
  if (chk_longest_off < 0)
    $display("Settle: bound %0d quiet edges; readies never off", MAX_SETTLE);
  else
    $display("Settle: bound %0d quiet edges; readies off for at most %0d",
             MAX_SETTLE, chk_longest_off);
endtask

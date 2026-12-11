// shared testbench body for the HWPQ modules

// One parameterized body `included by a thin per-module shim. This file declares the signals and
// runs the tests; tb_model, tb_monitor, tb_checks, tb_driver and tb_tests hold the parts.

/*
  WHAT THE SHIM MUST PROVIDE (before the include):
    localparam int QUEUE_SIZE;   // queue depth
    localparam int DATA_WIDTH;   // element width
    localparam bit ENQ_ENA;      // 1 => enqueue-capable run, 0 => replace-only run
    `define TB_MAX_SETTLE <expr>
      Edges after a reset or an accepted command by which both readies must say exactly what
      the queue holds, as a formula over the shim's parameters. The run reports the longest
      quiet run it saw with the readies still off, so a loose bound shows.

  WHAT THE SHIM MUST PROVIDE (after the include):
    - the DUT instantiation, wired to the signals declared below
    - assign settled = o_write_ready || o_read_ready;
      The settle wire lives in the shim so a module without a real handshake
      can later synthesize it from a counter without touching this body.

  OPTIONAL SHIM OVERRIDES (before the include):
    `define TB_CAPACITY <expr>
      Defaults to QUEUE_SIZE. The number of elements the DUT actually holds, which
      is what the readies are checked against. systolic_array reserves two slots
      as shift-chain margin, so its shim sets QUEUE_SIZE-2.

    `define TB_READ_RECOVERY 1
      Defaults to 0. Set 1 for a DUT that drops only o_read_ready for the cycle after
      an accepted read or replace. Reads wait it out; test_read_recovery writes in it.

    `define TB_CHECK_INTERNAL <task_call>;
      Defaults to nothing. A statement run at the first idle edge after each command, for a shim
      that can reach inside its DUT: the tree shims check the heap invariant by
      hierarchical reference. The task itself is defined in the shim, after the
      include; a forward reference to it from this body is fine, but any VARIABLE
      it touches must be declared before the include, because iverilog binds
      module-scope names in file order.

    `define TB_TRACKS_FULL 0
      Defaults to 1. Set 0 for a DUT whose o_write_ready does not drop when full: a replace-only
      DUT with no enqueue path (bram_tree_pipelined) reports o_write_ready = !busy. No check then
      compares o_write_ready against fullness.

  HOW A RUN IS JUDGED PASS/FAIL:
    By the exit status. A failed check counts into error_count, and end_run(), the only way a
    run ends, turns a nonzero count into $fatal. $error alone exits 0. end_run() also prints
    RESULT: PASS or RESULT: FAIL as the last line, for a simulator that exits 0 after $fatal.

  KEY INVARIANTS:
    - Drive stimulus and poll `settled` on the NEGEDGE. Sampling in the same timestep
      as the posedge reads stale state before the DUT's non-blocking updates propagate       
    - The readies stall independently: either may drop alone while the DUT is busy. A high
      ready is honest (read => data, write => room) and a refused command inert. Each
      operation waits until the readies match the model; an ENQ_ENA=0 queue still filling
      waits for settled instead. Replace waits on o_read_ready, or on o_write_ready when
      the model is empty; an ENQ_ENA=0 build takes it on either ready
    - Empty and idle, o_data reads '0. While the DUT is busy it may be stale, so the head is
      checked only while o_read_ready is high.
*/

`ifndef TB_TRACKS_FULL
  `define TB_TRACKS_FULL 1
`endif
localparam bit TRACKS_FULL = `TB_TRACKS_FULL;

`ifndef TB_MAX_SETTLE
  `define TB_MAX_SETTLE TB_MAX_SETTLE_must_be_defined_by_the_shim
`endif
localparam int MAX_SETTLE = `TB_MAX_SETTLE;

// Elements the DUT will actually hold. QUEUE_SIZE everywhere except
// systolic_array, whose `full` is (size >= QUEUE_SIZE - 2): the two reserved
// slots are the shift chain's margin.
`ifndef TB_CAPACITY
  `define TB_CAPACITY QUEUE_SIZE
`endif
localparam int CAPACITY = `TB_CAPACITY;

`ifndef TB_READ_RECOVERY
  `define TB_READ_RECOVERY 0
`endif

// Optional white-box check, invoked at every settled point. Expands to nothing
// unless the shim defines it (see TB_CHECK_INTERNAL in the header comment).
`ifndef TB_CHECK_INTERNAL
  `define TB_CHECK_INTERNAL
`endif

logic i_CLK;
logic i_RSTn;

logic                  i_wrt;
logic                  i_read;
logic [DATA_WIDTH-1:0] i_data;

logic                  o_write_ready;
logic                  o_read_ready;
logic [DATA_WIDTH-1:0] o_data;

logic settled;

int                    error_count = 0;

// The one failure path. msg is a parenthesized $error argument list. X or Z fails.
`define CHECK(cond, msg) begin if ((cond) !== 1'b1) begin error_count++; $error msg; end end

typedef enum {OP_NONE, OP_ENQ, OP_DEQ, OP_REP} op_t;

function automatic string op_name(input op_t op);
  case (op)
    OP_ENQ:  return "enqueue";
    OP_DEQ:  return "dequeue";
    OP_REP:  return "replace";
    default: return "none";
  endcase
endfunction

// The command on the pins.
function automatic op_t pins_op();
  return i_wrt ? (i_read ? OP_REP : OP_ENQ) : (i_read ? OP_DEQ : OP_NONE);
endfunction

// Whether the readies allow the DUT to take op at the next edge. Every acceptance needs this.
function automatic bit pins_could_take(input op_t op);
  case (op)
    OP_ENQ:  return o_write_ready;
    OP_DEQ:  return o_read_ready;
    OP_REP:  return o_write_ready || o_read_ready;
    default: return 0;
  endcase
endfunction

always #5 i_CLK <= ~i_CLK;

// The one way a run ends: the verdict line, then $finish on a pass or $fatal on a failure.
task automatic end_run();
  if (error_count == 0) begin
    $display("\nTest completed!");
    $display("RESULT: PASS");
    $finish;
  end else begin
    $display("\n%0d error(s) detected during simulation.", error_count);
    $display("RESULT: FAIL");
    $fatal(1, "Test FAILED with %0d error(s).", error_count);
  end
endtask

`include "tb_model.svh"
`include "tb_checks.svh"
`include "tb_monitor.svh"
`include "tb_driver.svh"
`include "tb_tests.svh"

initial begin
  int unsigned seed;
  seed = 0;
  void'($value$plusargs("seed=%d", seed));
  rng = (rng ^ seed) == 0 ? rng : rng ^ seed;  // xorshift never leaves 0
  $display("seed=%0d", seed);
  i_CLK  = 0;
  i_wrt  = 0;
  i_read = 0;
  i_data = 0;

  apply_reset();

  if (ENQ_ENA) test_enq_enabled();
  else         test_enq_disabled();

  test_reset_midstream();

  if (ENQ_ENA) test_reset_shallow();

  test_impolite();

  test_narrow_alphabet();

  test_ready_valid_master();

  test_drain();

  if (`TB_READ_RECOVERY && ENQ_ENA) test_read_recovery();

  chk_report_settle();
  end_run();
end

// Shared testbench body for the HWPQ modules, `included by a per-module shim.

/*
  The shim provides, before the include:
    localparam int QUEUE_SIZE, DATA_WIDTH;  localparam bit ENQ_ENA;
    `define TB_MAX_SETTLE <expr>
      Required. Edges after a reset or an accepted command by which both readies must say exactly
      what the queue holds, as a formula over the shim's parameters.
  and, where needed:
    `define TB_CAPACITY <expr>       elements the DUT holds; default QUEUE_SIZE
    `define TB_TRACKS_FULL 0         o_write_ready does not mean "not full" (replace-only only)
    `define TB_UNREACHABLE <mask>    coverage bins the DUT cannot reach, from the COV_* names and
                                     cov_b2b(OP_.., OP_..); a declared bin that is hit fails
    `define TB_CHECK_INTERNAL <stmt> white-box check, run at the first idle edge after each
                                     command; any variable it reads must be declared before
                                     the include
  After the include: the DUT, wired to the pins below.

  A run passes only if it exits 0; end_run() also prints RESULT: PASS or RESULT: FAIL.

  Layers, by name prefix: drv_ drives the pins, op_ composes driver calls, test_ composes
  operations; the monitor (mon_) alone decides what was accepted and writes the model (mdl_);
  chk_ asserts and cov_ counts, both called only by the monitor.
*/

`ifndef TB_MAX_SETTLE
  `define TB_MAX_SETTLE TB_MAX_SETTLE_must_be_defined_by_the_shim
`endif
`ifndef TB_CAPACITY
  `define TB_CAPACITY QUEUE_SIZE
`endif
`ifndef TB_TRACKS_FULL
  `define TB_TRACKS_FULL 1
`endif
`ifndef TB_UNREACHABLE
  `define TB_UNREACHABLE 32'b0
`endif
`ifndef TB_CHECK_INTERNAL
  `define TB_CHECK_INTERNAL
`endif

localparam int MAX_SETTLE  = `TB_MAX_SETTLE;
localparam int CAPACITY    = `TB_CAPACITY;
localparam bit TRACKS_FULL = `TB_TRACKS_FULL;

// Edges a held command is presented before it is withdrawn: one past the first edge at which the
// settle check fires.
localparam int PATIENCE = MAX_SETTLE + 2;

logic i_CLK = 0;
logic i_RSTn;

logic                  i_wrt;
logic                  i_read;
logic [DATA_WIDTH-1:0] i_data;

logic                  o_write_ready;
logic                  o_read_ready;
logic [DATA_WIDTH-1:0] o_data;

always #5 i_CLK <= ~i_CLK;

int error_count = 0;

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

task automatic end_run();
  if (error_count == 0) begin
    $display("\nRESULT: PASS");
    $finish;
  end else begin
    $display("\n%0d error(s)\nRESULT: FAIL", error_count);
    $fatal(1, "Test FAILED with %0d error(s).", error_count);
  end
endtask

`include "tb_model.svh"
`include "tb_checks.svh"
`include "tb_coverage.svh"
`include "tb_monitor.svh"
`include "tb_driver.svh"
`include "tb_ops.svh"
`include "tb_tests.svh"

initial begin
  int unsigned seed;
  if (ENQ_ENA && !TRACKS_FULL) $fatal(1, "TB_TRACKS_FULL 0 needs ENQ_ENA 0");
  seed = 0;
  void'($value$plusargs("seed=%d", seed));
  rng = (rng ^ seed) == 0 ? rng : rng ^ seed;  // xorshift never leaves 0
  $display("seed=%0d", seed);
  void'($value$plusargs("ops=%d", stream_ops));

  begin_test("basic");                test_basic();
  begin_test("refused commands");     test_refused();
  begin_test("traffic");              test_traffic();
  begin_test("reset in flight");      test_reset_in_flight();
  if (ENQ_ENA) begin
    begin_test("shallow resets");     test_reset_shallow();
  end
  begin_test("reset at random");      test_reset_random();

  chk_report_settle();
  cov_report();
  end_run();
end

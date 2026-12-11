`default_nettype none
// systolic_array shim for the shared testbench body
module systolic_array_tb;
  // Default size; a run may set TB_QUEUE_SIZE and TB_DATA_WIDTH.
`ifndef TB_QUEUE_SIZE
  `define TB_QUEUE_SIZE 16
`endif
`ifndef TB_DATA_WIDTH
  `define TB_DATA_WIDTH 16
`endif
  localparam int QUEUE_SIZE = `TB_QUEUE_SIZE;
  localparam int DATA_WIDTH = `TB_DATA_WIDTH;
  localparam bit ENQ_ENA    = 1;

  // `full` is (size >= QUEUE_SIZE - 2): two slots are shift-chain margin.
  `define TB_CAPACITY (QUEUE_SIZE - 2)
  // One cycle to settle after a command.
  `define TB_MAX_SETTLE 1
  // o_read_ready drops for the cycle after a read.
  `define TB_UNREACHABLE cov_b2b(OP_DEQ, OP_DEQ)
  `include "hwpq_tb_common.svh"

  systolic_array #(
      .QUEUE_SIZE(QUEUE_SIZE),
      .DATA_WIDTH(DATA_WIDTH)
  ) u_dut (
      .i_CLK(i_CLK),
      .i_RSTn(i_RSTn),
      .i_wrt(i_wrt),
      .i_read(i_read),
      .i_data(i_data),
      .o_data(o_data),
      .o_write_ready(o_write_ready),
      .o_read_ready(o_read_ready)
  );

endmodule

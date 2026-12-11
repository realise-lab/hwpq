`default_nettype none
// systolic_array shim for the shared testbench body
module systolic_array_tb;
  localparam int QUEUE_SIZE = 16;
  localparam int DATA_WIDTH = 16;
  localparam bit ENQ_ENA    = 1;

  // `full` is (size >= QUEUE_SIZE - 2): two slots are shift-chain margin.
  `define TB_CAPACITY (QUEUE_SIZE - 2)
  // o_read_ready alone drops for the cycle after a read.
  `define TB_READ_RECOVERY 1

  // One cycle to settle after a command.
  `define TB_MAX_SETTLE 1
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

  assign settled = o_write_ready || o_read_ready;
endmodule

`default_nettype none
// register_array_pipelined shim (ENQ_ENA=0 / replace-only) for the shared testbench body.

module register_array_pipelined_enq0_tb;
  // Default size; a run may set TB_QUEUE_SIZE and TB_DATA_WIDTH.
`ifndef TB_QUEUE_SIZE
  `define TB_QUEUE_SIZE 64
`endif
`ifndef TB_DATA_WIDTH
  `define TB_DATA_WIDTH 16
`endif
  localparam int QUEUE_SIZE = `TB_QUEUE_SIZE;
  localparam int DATA_WIDTH = `TB_DATA_WIDTH;
  localparam bit ENQ_ENA    = 0;

  // One cycle to settle after a command.
  `define TB_MAX_SETTLE 1
  // Its one busy cycle drops both readies.
  `define TB_UNREACHABLE (32'b1 << COV_ACC_SETTLING)
  `include "hwpq_tb_common.svh"

  register_array_pipelined #(
      .ENQ_ENA(ENQ_ENA),
      .QUEUE_SIZE(QUEUE_SIZE),
      .DATA_WIDTH(DATA_WIDTH)
  ) u_dut (
      .i_CLK(i_CLK),
      .i_RSTn(i_RSTn),
      .i_wrt(i_wrt),
      .i_read(i_read),
      .i_data(i_data),
      .o_write_ready(o_write_ready),
      .o_read_ready(o_read_ready),
      .o_data(o_data)
  );

endmodule

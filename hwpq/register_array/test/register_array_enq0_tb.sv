`default_nettype none
// register_array shim (ENQ_ENA=0 / replace-only) for the shared testbench body.

module register_array_enq0_tb;
  localparam int QUEUE_SIZE = 128;
  localparam int DATA_WIDTH = 16;
  localparam bit ENQ_ENA    = 0;

  // No busy state: the readies match the model every cycle.
  `define TB_MAX_SETTLE 0
  // No busy state: a replace is always taken and the readies are always exact.
  `define TB_UNREACHABLE ((32'b1 << COV_REF_REP) | (32'b1 << COV_ACC_SETTLING) | \
                          (32'b1 << COV_REF_SETTLING) | (32'b1 << COV_RST_SETTLING))
  `include "hwpq_tb_common.svh"

  register_array #(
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

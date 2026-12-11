`default_nettype none
// hybrid_systolic_heap shim for the shared testbench body.
// Sized by bram_tree_pkg; compile a smaller model, e.g.
//   -DHYBRID_TREE_COUNT=11 -DHYBRID_BRAM_TREE_QUEUE_SIZE=31
// The default build is too large to simulate.

module hybrid_systolic_heap_tb;
  // Every tree full plus each systolic buffer at its full threshold (two slots of shift margin).
  localparam int QUEUE_SIZE = bram_tree_pkg::TREE_COUNT * bram_tree_pkg::BRAM_TREE_QUEUE_SIZE
                            + 2 * (bram_tree_pkg::SYSTOLIC_QUEUE_SIZE - 2);
  localparam int DATA_WIDTH = bram_tree_pkg::DATA_WIDTH;
  localparam bit ENQ_ENA    = 1;

  // o_read_ready drops for the cycle after a read.
  `define TB_READ_RECOVERY 1

  // A loose upper bound: the tree memory rewrite after a reset, two tree walks and the buffers.
  `define TB_MAX_SETTLE (2 * bram_tree_pkg::NODES_NEEDED + 4 * bram_tree_pkg::TREE_DEPTH \
                        + 2 * bram_tree_pkg::SYSTOLIC_QUEUE_SIZE)
  `include "hwpq_tb_common.svh"

  hybrid_systolic_heap u_dut (
      .i_CLK(i_CLK),
      .i_RSTn(i_RSTn),
      .i_wrt(i_wrt),
      .i_read(i_read),
      .i_data(i_data),
      .o_write_ready(o_write_ready),
      .o_read_ready(o_read_ready),
      .o_data(o_data)
  );

  assign settled = o_write_ready || o_read_ready;
endmodule

`default_nettype none
// register_tree_pipelined shim (ENQ_ENA=0 / replace-only) for the shared testbench body.

module register_tree_pipelined_enq0_tb;
  // Default size; a run may set TB_QUEUE_SIZE and TB_DATA_WIDTH.
`ifndef TB_QUEUE_SIZE
  `define TB_QUEUE_SIZE 15
`endif
`ifndef TB_DATA_WIDTH
  `define TB_DATA_WIDTH 16
`endif
  localparam int QUEUE_SIZE = `TB_QUEUE_SIZE;
  localparam int DATA_WIDTH = `TB_DATA_WIDTH;
  localparam bit ENQ_ENA    = 0;

  `define TB_CHECK_INTERNAL if (u_dut.head_valid) check_heap();

  // One level a cycle on alternating parity, across the depth.
  `define TB_MAX_SETTLE ($clog2(QUEUE_SIZE) - ($clog2(QUEUE_SIZE) % 2 == 0))
  // A command at most every other cycle; two levels settle in one cycle with both readies low.
  `define TB_UNREACHABLE (COV_ALL_B2B | (QUEUE_SIZE == 3 ? 32'b1 << COV_ACC_SETTLING : 32'b0))
  `include "hwpq_tb_common.svh"

  register_tree_pipelined #(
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

  // The heap invariant, checked by hierarchical reference. `queue` is an
  // implicit binary heap (children of i are 2i+1, 2i+2), and NODES_NEEDED ==
  // QUEUE_SIZE for the 2^k-1 sizes this module requires. Checked only once
  // head_valid: the read side reopens while lower levels still sink, and
  // a_timer_is_sound in formal/spec/hwpq_tree_aux.sv proves head_valid implies
  // the invariant. The port alone cannot see a violation: a differently shaped
  // heap still returns a plausible o_data.
  task automatic check_heap();
    for (int c = 1; c < QUEUE_SIZE; c++)
      `CHECK(u_dut.queue[(c-1)/2] >= u_dut.queue[c], ("Heap: node %0d (%0d) < child %0d (%0d)",
             (c-1)/2, u_dut.queue[(c-1)/2], c, u_dut.queue[c]));
  endtask

endmodule

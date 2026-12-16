// Attaches hwpq_spec and hwpq_bram_tree_pipelined_aux to bram_tree_pipelined.
//
// HAS_FULL=0: no command it accepts depends on fullness, so !o_write_ready means busy, not
// full; the addendum states what it does mean. CAPACITY is QUEUE_SIZE, reached by evicting
// every placeholder.
// MAX_SETTLE is the longer of the reset fill (NODES_NEEDED+2 cycles) and a walk
// (4*TREE_DEPTH+1 cycles), from the DUT's own localparams. Both are tight at QUEUE_SIZE 7.
bind bram_tree_pipelined hwpq_spec #(
    .QUEUE_SIZE (QUEUE_SIZE),
    .DATA_WIDTH (DATA_WIDTH),
    .ENQ_ENA    (1'b0),
    .MAX_SETTLE ((NODES_NEEDED + 2 > 4 * TREE_DEPTH + 1) ? NODES_NEEDED + 2 : 4 * TREE_DEPTH + 1),
    .HAS_FULL   (1'b0),
    .CAPACITY   (QUEUE_SIZE)
) u_spec (
    .i_CLK        (i_CLK),
    .i_RSTn       (i_RSTn),
    .i_wrt        (i_wrt),
    .i_read       (i_read),
    .i_data       (i_data),
    .o_write_ready(o_write_ready),
    .o_read_ready (o_read_ready),
    .o_data       (o_data)
);


// The addendum binds to the harness: it needs i_init_RSTn to tell the first reset from a later
// one. Fixed at QUEUE_SIZE 7: TREE_DEPTH, NODES_NEEDED and the single BRAM level ram_l2 are
// literals, because the addendum's array ports cannot be generated over TREE_DEPTH.
bind hwpq_rst_bram_tree_pipelined hwpq_bram_tree_pipelined_aux #(
    .QUEUE_SIZE   (QUEUE_SIZE),
    .DATA_WIDTH   (DATA_WIDTH),
    .TREE_DEPTH   (3),
    .NODES_NEEDED (7)
) u_bram_aux (
    .i_CLK        (i_CLK),
    .i_init_RSTn  (i_init_RSTn),
    .i_RSTn       (i_RSTn),
    .state        (u_dut.state),
    .parent_lvl   (u_dut.parent_lvl),
    .parent_idx   (u_dut.parent_idx),
    .queue_size   (u_dut.queue_size),
    .sift_done    (u_dut.sift_done),
    .root_done    (u_dut.root_done),
    .filling      (u_dut.filling),
    .cmd_replace  (u_dut.cmd_replace),
    .cmd_dequeue  (u_dut.cmd_dequeue),
    .o_write_ready(o_write_ready),
    .o_read_ready (o_read_ready),
    .o_data       (o_data),
    .level_0      (u_dut.level_0),
    .level_1      (u_dut.level_1),
    .ram_l2       (u_dut.gen_bram[2].bram_inst.ram)
);


// Reset harness: the proof's top; i_init_RSTn is the init reset, so i_RSTn stays free.
module hwpq_rst_bram_tree_pipelined #(
    parameter int QUEUE_SIZE = 15,
    parameter int DATA_WIDTH = 3
) (
    input  logic                  i_CLK,
    input  logic                  i_init_RSTn,
    input  logic                  i_RSTn,
    input  logic                  i_wrt,
    input  logic                  i_read,
    input  logic [DATA_WIDTH-1:0] i_data,
    output logic                  o_write_ready,
    output logic                  o_read_ready,
    output logic [DATA_WIDTH-1:0] o_data
);
  bram_tree_pipelined #(
      .QUEUE_SIZE(QUEUE_SIZE), .DATA_WIDTH(DATA_WIDTH)
  ) u_dut (
      .i_CLK(i_CLK), .i_RSTn(i_init_RSTn & i_RSTn),
      .i_wrt(i_wrt), .i_read(i_read), .i_data(i_data),
      .o_write_ready(o_write_ready), .o_read_ready(o_read_ready), .o_data(o_data)
  );
endmodule

// Attaches hwpq_spec to the pre-verification bram_tree_pipelined.
//
// HAS_FULL=0: no command it accepts depends on fullness, so !o_write_ready means busy, not
// full. CAPACITY is QUEUE_SIZE, reached by evicting every placeholder.
// MAX_SETTLE=14 is hand-derived, as no localparam holds it: four cycles a level plus accept and
// return, 4*TREE_DEPTH+2 at QUEUE_SIZE 7. Re-derive it when QUEUE_SIZE changes.
bind bram_tree_pipelined hwpq_spec #(
    .QUEUE_SIZE (QUEUE_SIZE),
    .DATA_WIDTH (DATA_WIDTH),
    .ENQ_ENA    (1'b0),
    .MAX_SETTLE (14),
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

// No addendum: it reads signals this RTL does not declare, so it would not elaborate.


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

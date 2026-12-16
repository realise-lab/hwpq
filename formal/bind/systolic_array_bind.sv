// Attaches hwpq_spec to systolic_array.
//
// Both readies drop while IB[0] cannot vacate, and o_read_ready alone
// drops for the cycle after an accepted read; a write is still accepted there.
// MAX_SETTLE bounds how long a quiet DUT takes to make both readies exact; c_settle_tight and
// the liveness asserts pin it from both sides.
// CAPACITY: two slots are shift-chain margin, so the array holds QUEUE_SIZE-2.
// ENQ_ENA is a literal 1: the enqueue datapath is always present.
bind systolic_array hwpq_spec #(
    .QUEUE_SIZE         (QUEUE_SIZE),
    .DATA_WIDTH         (DATA_WIDTH),
    .ENQ_ENA            (1'b1),
    .MAX_SETTLE         (1),
    .CAPACITY           (QUEUE_SIZE - 2),
    .HAS_FULL           (1'b1)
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


// Reset harness: the proof's top; i_init_RSTn is the init reset, so i_RSTn stays free.
module hwpq_rst_systolic_array #(
    parameter int QUEUE_SIZE = 8,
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
  systolic_array #(
      .QUEUE_SIZE(QUEUE_SIZE), .DATA_WIDTH(DATA_WIDTH)
  ) u_dut (
      .i_CLK(i_CLK), .i_RSTn(i_init_RSTn & i_RSTn),
      .i_wrt(i_wrt), .i_read(i_read), .i_data(i_data),
      .o_write_ready(o_write_ready), .o_read_ready(o_read_ready), .o_data(o_data)
  );
endmodule

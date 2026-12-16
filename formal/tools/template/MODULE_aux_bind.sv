// Attaches hwpq_@MODULE@_aux to @MODULE@.
//
// Bind to the DUT type, and pass the DUT's own localparams where the addendum
// needs to range over an internal array: a tree allocates (1 << TREE_DEPTH)-1
// nodes, which is not QUEUE_SIZE.
bind @MODULE@ hwpq_@MODULE@_aux #(
    .DATA_WIDTH(DATA_WIDTH),
    .QUEUE_SIZE(QUEUE_SIZE)
) u_aux (
    .i_CLK (i_CLK),
    .i_RSTn(i_RSTn)
);

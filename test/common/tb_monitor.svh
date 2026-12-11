// Monitor for the shared testbench, the only writer of the model. At every clock edge it decides
// from the pins whether a command was accepted, by the rule the formal spec uses, and applies it.
// The readies depend on state only, so the values driven at the negedge are the ones this edge sees.

// The outputs held since the last edge, against the model before this edge's command. A high
// ready must be honest and a high o_read_ready must present the head; either may stall.
task automatic mon_check();
  if (mdl_placeholders > 0) begin
    `CHECK(!o_read_ready,
           ("Monitor: o_read_ready high with %0d placeholder(s) resident", mdl_placeholders));
  end else begin
    `CHECK(!(o_read_ready && mdl_size() == 0),
           ("Monitor: o_read_ready high on an empty model"));
    `CHECK(!(`TB_TRACKS_FULL && o_write_ready && mdl_size() == `TB_CAPACITY),
           ("Monitor: o_write_ready high on a full model"));
    if (o_read_ready && mdl_size() > 0)
      `CHECK(o_data == mdl_head(),
             ("Monitor: head %0d, expected %0d", o_data, mdl_head()));
  end
endtask

always @(posedge i_CLK or negedge i_RSTn) begin
  if (!i_RSTn) begin
    mdl_reset();
  end else begin
    mon_check();
    if (i_wrt && !i_read && ENQ_ENA && o_write_ready)
      mdl_apply(OP_ENQ, i_data);
    else if (!i_wrt && i_read && o_read_ready)
      mdl_apply(OP_DEQ, '0);
    else if (i_wrt && i_read &&
             (ENQ_ENA ? (o_read_ready || (mdl_size() == 0 && o_write_ready)) : settled))
      mdl_apply(OP_REP, i_data);
  end
end

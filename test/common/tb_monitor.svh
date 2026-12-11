// Monitor: at every edge decides from the pins whether a command was accepted, by the spec's rule,
// and is the only writer of the model. It runs in the active region of the posedge, before the
// DUT's nonblocking updates land, so it sees the pins as the DUT sampled them.

int mon_quiet    = 0;  // edges since the last accepted command or reset
bit mon_in_reset = 0;  // so a reset held across several edges counts once

// The spec's acceptance rule: an enqueue on o_write_ready where there is an enqueue path, a
// dequeue on o_read_ready, a replace on o_read_ready, or on o_write_ready when empty; a
// replace-only build takes a replace on either ready.
function automatic op_t mon_accepted();
  op_t op;
  op = pins_op();
  if (!pins_could_take(op))                                  return OP_NONE;
  if (op == OP_ENQ && !ENQ_ENA)                              return OP_NONE;
  if (op == OP_REP && ENQ_ENA && !o_read_ready && !mdl_empty()) return OP_NONE;
  return op;
endfunction

always @(posedge i_CLK or negedge i_RSTn) begin
  op_t acc;
  bit  idle;
  idle = chk_readies_exact();
  if (i_RSTn !== 1'b1) begin
    if (!mon_in_reset) cov_reset(idle);
    mon_in_reset = 1;
    mdl_reset();
    mon_quiet = 0;
  end else begin
    mon_in_reset = 0;
    chk_edge(mon_quiet, idle);
    acc = mon_accepted();
    cov_sample(acc, idle);
    mdl_apply(acc, i_data);
    mon_quiet = acc == OP_NONE ? mon_quiet + 1 : 0;
  end
end

always @(o_write_ready or o_read_ready) chk_readies_registered();

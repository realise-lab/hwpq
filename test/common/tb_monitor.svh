// Monitor for the shared testbench, the only writer of the model. At every clock edge it decides
// from the pins whether a command was accepted, by the rule the formal spec uses, and applies it.
// The readies depend on state only, so the values driven at the negedge are the ones this edge sees.

// The outputs held since the last edge, against the model before this edge's command. A high
// ready must be honest and a high o_read_ready must present the head; either may stall.
task automatic mon_check();
  if (placeholders > 0) begin
    assert (!o_read_ready)
    else begin error_count++; $error("Monitor: o_read_ready high with %0d placeholder(s) resident", placeholders); end
  end else begin
    assert (!(o_read_ready && ref_queue_size == 0))
    else begin error_count++; $error("Monitor: o_read_ready high on an empty model"); end
    assert (!(`TB_TRACKS_FULL && o_write_ready && ref_queue_size == `TB_CAPACITY))
    else begin error_count++; $error("Monitor: o_write_ready high on a full model"); end
    if (o_read_ready && ref_queue_size > 0)
      assert (o_data == ref_queue[0])
      else begin error_count++; $error("Monitor: head %0d, expected %0d", o_data, ref_queue[0]); end
  end
endtask

always @(posedge i_CLK or negedge i_RSTn) begin
  if (!i_RSTn) begin
    model_reset();
  end else begin
    mon_check();
    if (i_wrt && !i_read && ENQ_ENA && o_write_ready)
      model_push(i_data);
    else if (!i_wrt && i_read && o_read_ready)
      model_pop();
    else if (i_wrt && i_read &&
             (ENQ_ENA ? (o_read_ready || (ref_queue_size == 0 && o_write_ready)) : settled))
      model_replace(i_data);
  end
end

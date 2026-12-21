// Driver: the only code that touches the input pins. Command pins change only at negedges; every
// task starts and ends at one, except a reset, which starts anywhere.

task automatic drv_drive(input op_t op, input logic [DATA_WIDTH-1:0] v);
  i_wrt  = op == OP_ENQ || op == OP_REP;
  i_read = op == OP_DEQ || op == OP_REP;
  i_data = v;
endtask

task automatic drv_clear();
  drv_drive(OP_NONE, '0);
endtask

// Present a command for up to `patience` edges (1 is a poke), releasing it after the first edge
// at which the readies allowed it. released_on_ready: released that way rather than timed out.
// A command still held when it could have been taken was refused, so withdrawing it is legal.
task automatic drv_send(input op_t op, input logic [DATA_WIDTH-1:0] v, input int patience,
                        output bit released_on_ready);
  bit could;
  drv_drive(op, v);
  released_on_ready = 0;
  for (int k = 0; k < patience && !released_on_ready; k++) begin
    could = pins_could_take(op);  // what the DUT samples at the coming posedge
    @(negedge i_CLK);
    released_on_ready = could;
  end
  drv_clear();
endtask

task automatic drv_idle(input int edges);
  drv_clear();
  repeat (edges) @(negedge i_CLK);
endtask

// Assert reset `offset` time units from now, hold it across `edges` posedges, release it on a
// negedge: at a posedge, whether the DUT saw one more reset edge would be up to event order.
// Returns after the first edge out of reset, so back-to-back resets stay distinct.
task automatic drv_reset(input int edges, input int offset);
  drv_clear();
  #(offset);
  i_RSTn = 0;
  repeat (edges) @(posedge i_CLK);
  @(negedge i_CLK);
  i_RSTn = 1;
  @(negedge i_CLK);
endtask

`default_nettype none
// White-box addendum for @MODULE@.
//
// Optional. Write one when the module keeps internal state the interface does not determine,
// in particular redundant accounting, where corruption can leave every interface property
// green. Kept apart from hwpq_spec.sv, which reads only the six ports and binds to every
// module unchanged.
//
// State the internal claim this file checks before writing a property; if the interface can
// check it, this file is not needed.
//
// Do not assert a mechanism against itself: if the design derives a signal from a
// hand-computed bound, asserting the bound against that signal proves nothing. Prove the
// design's claim conservative instead.
//
// Do not write a property that only catches a revert of a fix. Say what passing looks like
// before running it.

module hwpq_@MODULE@_aux #(
    parameter int DATA_WIDTH = 3,
    parameter int QUEUE_SIZE = 7
) (
    input var logic i_CLK,
    input var logic i_RSTn
    // Add the internal signals this addendum reads. Use `input var logic` so
    // the ports stay single-driver under `default_nettype none`.
);

  // Every property carries its own clock and disable, as in hwpq_spec.sv.
  //
  // a_example : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
  //     <the internal invariant> );
  //
  // Pair each assert with a cover showing its precondition is reachable: an assert over a
  // state the design never enters passes and says nothing.
  //
  // c_example : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
  //     <the state the assert is about> );

endmodule

`default_nettype wire

// White-box addendum for bram_tree_pipelined: what the six ports cannot show.
//
//   1. The reset fill. The tool ignores the RAMs' `initial` block, so the memory powers up
//      arbitrary; the fill sequencer must establish it before any ready, on every reset.
//   2. The index range: whether the out-of-range index expressions the tool warns about are
//      reached.
//   3. The readies: what o_write_ready means under HAS_FULL=0, and when o_read_ready may rise.
//   4. Conservation: the design's own counter against the nodes the tree holds.
//
// Binds to the reset harness, as telling the first reset from a later one needs i_init_RSTn.
// Fixed at TREE_DEPTH=3 (QUEUE_SIZE=7), one BRAM level: an unpacked-array port cannot be
// generated over a parameter, so each further level would need its own port.

module hwpq_bram_tree_pipelined_aux #(
    parameter int QUEUE_SIZE   = 7,
    parameter int DATA_WIDTH   = 3,
    parameter int TREE_DEPTH   = 3,
    parameter int NODES_NEEDED = 7
) (
    input var logic i_CLK,
    input var logic i_init_RSTn,  // the harness reset: low only during initialisation
    input var logic i_RSTn,       // the DUT's reset: free, so it may be re-asserted

    // FSM observables
    input var logic [2:0]            state,
    input var logic [31:0]           parent_lvl,
    input var logic [2:0]            parent_idx,
    input var logic [31:0]           queue_size,
    input var logic                  sift_done,
    input var logic                  root_done,
    input var logic                  filling,    // the post-reset placeholder sweep
    input var logic                  cmd_replace,
    input var logic                  cmd_dequeue,

    // interface
    input var logic                  o_write_ready,
    input var logic                  o_read_ready,
    input var logic [DATA_WIDTH-1:0] o_data,

    // the top two levels are registers, not memory
    input var logic [DATA_WIDTH-1:0] level_0,
    input var logic [DATA_WIDTH-1:0] level_1 [2],

    // the BRAM level, reached hierarchically by the bind. gen_bram runs
    // i = 2 .. TREE_DEPTH-1, so at QUEUE_SIZE=7 there is exactly one.
    input var logic [DATA_WIDTH-1:0] ram_l2 [NODES_NEEDED-1:0]
);

  // The DUT's state encoding, mirrored: the typedef is local to the DUT and a bind cannot
  // reach a type.
  localparam logic [2:0] ST_READ_MEM     = 3'd1;
  localparam logic [2:0] ST_COMPARE_SWAP = 3'd2;
  localparam logic [2:0] ST_WRITE_MEM    = 3'd3;

  // Does the whole memory hold the all-ones placeholder fill?
  logic fill_intact;
  always_comb begin
    fill_intact = 1'b1;
    for (int k = 0; k < NODES_NEEDED; k++) begin
      if (ram_l2[k] !== '1) fill_intact = 1'b0;
    end
  end

  // ---- the reset fill ---------------------------------------------------------------------------
  //
  // The memory is left free at power-up. Do not assume the fill: that would hide whether the
  // sequencer works. The fill takes many cycles, so the contract is that it completes before
  // the module takes a command.
  a_reset_restores_fill : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      $fell(filling) |-> fill_intact);

  // No ready while the fill runs.
  a_no_ready_while_filling : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      filling |-> !o_write_ready && !o_read_ready);

  // ---- the index range --------------------------------------------------------------------------
  //
  // addr_a/b, din_a/b, dout_a/b and we_a/b are declared [2:TREE_DEPTH-1] and indexed at
  // [parent_lvl+1]. The deepest level is reached on every walk that sifts to the bottom, so
  // this is a cover, not an assert: in these cycles [parent_lvl+1] is out of range unless
  // guarded.
  c_deepest_level_walked : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
      (state == ST_COMPARE_SWAP) && (parent_lvl == TREE_DEPTH - 1));

  // level_1 has two entries and parent_idx is three bits; nothing structural keeps it below 2.
  a_level1_index_in_range : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      (parent_lvl == 1) |-> parent_idx < 2);

  // ---- the write ready --------------------------------------------------------------------------
  //
  // No command this module accepts depends on fullness, so o_write_ready means quiescent and
  // initialised, not "not full". The decode accepts on exactly this expression.
  a_wready_is_quiescence : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      o_write_ready == (sift_done && !filling));

  // root_done leads sift_done, so a read ready on root_done would be refused.
  c_root_before_sift : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
      root_done && !sift_done);

  // ---- the design's own counter and heap --------------------------------------------------------
  //
  // The spec's occupancy and ordering claims, restated against the design's own signals, so a
  // spec failure can be placed in the design or in the spec's model.

  // The design's counter stays within capacity.
  a_queue_size_bounded : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      sift_done |-> queue_size <= QUEUE_SIZE);

  // The root outranks its children.
  a_root_outranks_children : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      sift_done |-> (level_0 >= level_1[0]) && (level_0 >= level_1[1]));

  // A placeholder at the root of a non-empty queue: the ordinary fill, as all-ones floats to
  // the root and each replace evicts one.
  c_root_placeholder_nonempty : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
      sift_done && (queue_size > 0) && (level_0 == '1));

  // A full queue has evicted every placeholder, so its root holds an element.
  a_no_placeholder_at_capacity : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      sift_done && (queue_size == QUEUE_SIZE) |-> level_0 != '1);

  // ---- conservation -----------------------------------------------------------------------------
  //
  // queue_size against the nodes holding an element. Both sentinels mark a free node: '1 is the
  // reset placeholder and '0 is what a dequeue writes into the root; neither is a legal payload.
  // At TREE_DEPTH=3 the tree is level_0, level_1[0..1] and four level-2 nodes.
  localparam int L2_NODES = 2 ** (TREE_DEPTH - 1);

  logic [3:0] occupied;
  always_comb begin
    occupied = '0;
    if (level_0    != '1 && level_0    != '0) occupied = occupied + 1;
    if (level_1[0] != '1 && level_1[0] != '0) occupied = occupied + 1;
    if (level_1[1] != '1 && level_1[1] != '0) occupied = occupied + 1;
    for (int k = 0; k < L2_NODES; k++)
      if (ram_l2[k] != '1 && ram_l2[k] != '0) occupied = occupied + 1;
  end

  // Sample point: three cycles of sift_done. A level-2 write reaches the memory two cycles after
  // WRITE_MEM and the registers one, with sift_done rising between, so sampling on sift_done
  // alone sees the skew as a conservation failure. Delayed by hand, as $past needs a clocking
  // context that a continuous assign lacks.
  logic sift_done_d1, sift_done_d2;
  always_ff @(posedge i_CLK or negedge i_RSTn) begin
    if (!i_RSTn) begin
      sift_done_d1 <= 1'b0;
      sift_done_d2 <= 1'b0;
    end else begin
      sift_done_d1 <= sift_done;
      sift_done_d2 <= sift_done_d1;
    end
  end
  // `!filling` is required: sift_done resets high, so without it the window opens mid-fill,
  // over a half-written memory.
  wire quiesced = sift_done && sift_done_d1 && sift_done_d2 && !filling;

  // The window is reachable with more than one element.
  c_quiesced_nonempty : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
      quiesced && (queue_size > 1));

  // A replace that evicts the '0 a dequeue left at the root counts an insert. Neither arm of
  // queue_size_comb names '0; the `queue_size == 0` arm is the one that fires.
  c_replace_over_zero : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
      cmd_replace && (level_0 == '0));

  a_replace_over_zero_counts : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      (cmd_replace && (level_0 == '0) && (queue_size < QUEUE_SIZE))
      |=> queue_size == $past(queue_size) + 1);

  // The counter never claims more elements than the tree holds.
  a_size_not_overstated : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      quiesced |-> queue_size <= occupied);

  // The occupied count holds still while quiescent and given no command.
  a_occupied_stable_when_idle : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      (quiesced && !cmd_replace && !cmd_dequeue) |=> (occupied == $past(occupied)));

  // The tree never holds more elements than the counter claims.
  a_size_not_understated : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      quiesced |-> queue_size >= occupied);

  // ---- the read ready ---------------------------------------------------------------------------
  //
  // The decode takes a read only once sift_done, so o_read_ready must not rise earlier.
  a_read_ready_is_acceptable : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      o_read_ready |-> sift_done);

endmodule

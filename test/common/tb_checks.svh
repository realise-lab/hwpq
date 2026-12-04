// Checks for the shared testbench: the readies and the head against the model, inertness,
// and whole-sequence drains.

// The readies say exactly what the model holds. This, not settled, is the quiescent point:
// each ready may stall alone, so neither one being high says the other is accurate.
function automatic bit readies_exact();
  return (o_read_ready == (ref_queue_size != 0)) &&
         (!`TB_TRACKS_FULL || o_write_ready == (ref_queue_size != `TB_CAPACITY));
endfunction

// A stalled ready is allowed; a high one that the model contradicts is not.
task automatic check_readies_honest(input string where);
  assert (!(o_read_ready && ref_queue_size == 0))
  else begin error_count++; $error("Readies (%s): o_read_ready high on an empty model", where); end
  assert (!(`TB_TRACKS_FULL && o_write_ready && ref_queue_size == `TB_CAPACITY))
  else begin error_count++; $error("Readies (%s): o_write_ready high on a full model", where); end
endtask

//  The readies, checked against the model.
//
// Gating the model's updates on the DUT's own ready signals would make it
// unable to disagree with the DUT: "refuses work it should accept" would be
// structurally uncatchable.
//
// This inverts the dependency. The model owns its occupancy and the readies are
// an assertion about it, not an input to it.
task automatic check_readies(input string where);
  begin
    // Unconditional: the heap invariant holds through the fill phase too, and
    // formal proves exactly this for the tree family: a_timer_is_sound in
    // formal/spec/hwpq_tree_aux.sv establishes head_valid |-> heap_holds.
    `TB_CHECK_INTERNAL
    if (fill_complete()) begin
      assert (o_read_ready == (ref_queue_size != 0))
      else begin error_count++; $error("Readies (%s): o_read_ready=%0b but the model holds %0d element(s)",
                                       where, o_read_ready, ref_queue_size); end
      if (`TB_TRACKS_FULL) begin
        assert (o_write_ready == (ref_queue_size != `TB_CAPACITY))
        else begin error_count++; $error("Readies (%s): o_write_ready=%0b but the model holds %0d of %0d",
                                         where, o_write_ready, ref_queue_size, `TB_CAPACITY); end
      end
    end
  end
endtask

// A reset must leave the queue with nothing to hand back, whatever it was doing.
task automatic check_reset_emptied(input string what);
  begin
    poll_settled();
    assert (!o_read_ready)
    else begin error_count++; $error("Reset (%s): queue still advertises data after reset", what); end
  end
endtask

// Refill and drain the whole queue in order. A reset that left stale nodes behind
// shows up here and nowhere else: the head alone cannot distinguish a clean heap
// from one still holding pre-reset elements.
task automatic refill_and_drain_check(input string what);
  begin
    refill_after_reset();
    for (int i = 0; i < QUEUE_SIZE; i++) begin
      dequeue();
      if (o_read_ready)
        assert (o_data == ref_queue[0])
        else begin error_count++; $error("Reset (%s): drain step %0d -> expected %d, got %d", what, i, ref_queue[0], o_data); end
      else
        assert (o_data == '0)
        else begin error_count++; $error("Reset (%s): drain step %0d, now empty -> expected 0, got %d", what, i, o_data); end
    end
    assert (!o_read_ready)
    else begin error_count++; $error("Reset (%s): queue did not empty after %0d dequeues", what, QUEUE_SIZE); end
  end
endtask

// Drain what the model says is held, so the whole ordered sequence is compared: a valid heap can
// present the right head while holding the wrong elements.
task automatic drain_and_compare(input string what);
  int held;
  begin
    poll_settled();
    held = ref_queue_size;
    for (int i = 0; i < held; i++) begin
      dequeue();
      if (o_read_ready)
        assert (o_data == ref_queue[0])
        else begin error_count++; $error("Sequence (%s): step %0d of %0d -> expected %d, got %d", what, i, held, ref_queue[0], o_data); end
      else
        assert (o_data == '0)
        else begin error_count++; $error("Sequence (%s): step %0d of %0d, now empty -> expected 0, got %d", what, i, held, o_data); end
    end
    assert (ref_queue_size == 0 && !o_read_ready)
    else begin error_count++; $error("Sequence (%s): queue did not empty (model %0d, o_read_ready=%0b)", what, ref_queue_size, o_read_ready); end
  end
endtask

// Drain the whole queue, check the sequence, and restore it to capacity.
// A replace-only DUT can hold at most one element once drained (replace pops
// the head as it pushes), so restoring means a reset and a fresh fill, which is
// uniform across both builds anyway.
task automatic drain_compare_refill(input string what);
  begin
    drain_and_compare(what);
    apply_reset();
    model_reset();
    refill_after_reset();
  end
endtask

// The readies must be a function of registered state, not of the command lines.
// Drive each command encoding BETWEEN clock edges, so nothing is captured, and
// check neither ready moves. This is a library-wide invariant, worth enforcing
// on every architecture so it does not drift back.
task automatic check_readies_independent(input string where);
  logic wr0, rd0;
  begin
    poll_settled();
    clear_cmd();
    @(negedge i_CLK);
    wr0 = o_write_ready;
    rd0 = o_read_ready;

    i_wrt = 1; i_read = 0; i_data = rand_value(); #1;
    assert (o_write_ready == wr0 && o_read_ready == rd0)
    else begin error_count++; $error("Ready independence (%s): an enqueue request moved the readies {w=%0b,r=%0b} -> {w=%0b,r=%0b}",
                                     where, wr0, rd0, o_write_ready, o_read_ready); end

    i_wrt = 0; i_read = 1; #1;
    assert (o_write_ready == wr0 && o_read_ready == rd0)
    else begin error_count++; $error("Ready independence (%s): a dequeue request moved the readies {w=%0b,r=%0b} -> {w=%0b,r=%0b}",
                                     where, wr0, rd0, o_write_ready, o_read_ready); end

    i_wrt = 1; i_read = 1; #1;
    assert (o_write_ready == wr0 && o_read_ready == rd0)
    else begin error_count++; $error("Ready independence (%s): a replace request moved the readies {w=%0b,r=%0b} -> {w=%0b,r=%0b}",
                                     where, wr0, rd0, o_write_ready, o_read_ready); end

    clear_cmd();
    @(negedge i_CLK);  // cross the posedge with the command lines clear
  end
endtask

// The DUT must be inert across an illegal command: head and both readies
// unmoved. The caller checks afterwards that a legal operation still works.
task automatic check_inert(input logic wrt, input logic read, input string what);
  logic [DATA_WIDTH-1:0] head_before;
  logic                  wr_before, rd_before;
  begin
    poll_settled();
    head_before = o_data;
    wr_before   = o_write_ready;
    rd_before   = o_read_ready;
    poke(wrt, read, rand_value());
    assert (o_data == head_before)
    else begin error_count++; $error("Inert (%s): head moved %d -> %d", what, head_before, o_data); end
    assert (o_write_ready == wr_before && o_read_ready == rd_before)
    else begin error_count++; $error("Inert (%s): readies moved {w=%0b,r=%0b} -> {w=%0b,r=%0b}",
                                     what, wr_before, rd_before, o_write_ready, o_read_ready); end
  end
endtask

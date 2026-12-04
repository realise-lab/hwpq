// Test programs for the shared testbench, run in order by hwpq_tb_common.svh.

int stress_test_iters = 100 >  2 * QUEUE_SIZE ? 100 : 2 * QUEUE_SIZE;

// One sub-case: start clean, fill, reset at the point under test, verify.
task automatic reset_case(input operation_t op, input int delay, input int predrain, input string what);
  begin
    apply_reset();
    model_reset();
    refill_after_reset();
    for (int i = 0; i < predrain; i++) dequeue();
    reset_during(op, delay);
    check_reset_emptied(what);
    refill_and_drain_check(what);
  end
endtask

//  Test programs
task automatic test_enq_enabled();
  begin
    $display("\n=== Testing with ENQ_ENA enabled ===");

    $display("\nInitializing by enqueue");
    for (int i = 0; i < QUEUE_SIZE; i++) begin
      random_value = rand_value();
      enqueue(random_value);
    end
    assert (!o_write_ready)
    else begin error_count++; $error("The queue should be filled by the initialization!"); end

    $display("\nTest Case 1: Dequeue Test (ENQ_ENA enabled)");
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      dequeue();
      if (o_read_ready)
        assert (o_data == ref_queue[0])
        else begin error_count++; $error("Dequeue: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
      else
        assert (o_data == '0)
        else begin error_count++; $error("Dequeue: mismatch -> expected %d, got %d", '0, o_data); end
    end

    $display("\nTest Case 2: Enqueue Test (ENQ_ENA enabled)");
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      random_value = rand_value();
      enqueue(random_value);
      assert (o_data == ref_queue[0])
      else begin error_count++; $error("Enqueue: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
    end
    assert (!o_write_ready)
    else begin error_count++; $error("The queue should be filled after enqueue!"); end

    $display("\nTest Case 3: Replace Test (ENQ_ENA enabled)");
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      random_value = rand_value();
      replace(random_value);
      assert (o_data == ref_queue[0])
      else begin error_count++; $error("Replace: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
    end

    $display("\nTest Case 4: Stress Test (ENQ_ENA enabled)");
    for (int i = 0; i < stress_test_iters; i++) begin
      // Periodic full-sequence check, so the stress loop is not judged on the
      // head alone for its whole length.
      if (i == stress_test_iters / 2) drain_compare_refill("mid-stress, ENQ_ENA=1");
      random_operation = $urandom_range(1, 3);
      case (random_operation)
        ENQUEUE: begin
          random_value = rand_value();
          enqueue(random_value);
          assert (o_data == ref_queue[0])
          else begin error_count++; $error("Random Enqueue: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
        end
        DEQUEUE: begin
          dequeue();
          if (o_read_ready)
            assert (o_data == ref_queue[0])
            else begin error_count++; $error("Random Dequeue: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
          else
            assert (o_data == '0)
            else begin error_count++; $error("Random Dequeue: mismatch -> expected %d, got %d", '0, o_data); end
        end
        REPLACE: begin
          random_value = rand_value();
          replace(random_value);
          assert (o_data == ref_queue[0])
          else begin error_count++; $error("Random Replace: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
        end
      endcase
    end
  end
endtask

task automatic test_enq_disabled();
  begin
    $display("\n=== Testing with ENQ_ENA disabled ===");

    $display("\nInitializing by replace");
    for (int i = 0; i < QUEUE_SIZE; i++) begin
      random_value = rand_value();
      ref_queue.push_back(random_value);
      ref_queue_size++;
      replace_init(random_value);
    end
    rsort();
    fill_complete = 1;
    poll_settled();

    $display("\nTest Case 5: Dequeue Test (ENQ_ENA disabled)");
    // Only DUTs that advertise fullness drop o_write_ready when full (see TB_TRACKS_FULL).
    if (`TB_TRACKS_FULL) begin
      assert (!o_write_ready)
      else begin error_count++; $error("The queue should be filled by the initialization!"); end
    end
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      dequeue();
      if (o_read_ready)
        assert (o_data == ref_queue[0])
        else begin error_count++; $error("Dequeue: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
      else
        assert (o_data == 'd0)
        else begin error_count++; $error("Dequeue: mismatch -> expected %d, got %d", 'd0, o_data); end
    end

    $display("\nTest Case 6: Enqueue Test (ENQ_ENA disabled — should be a no-op)");
    o_data_prev         = o_data;
    ref_queue_prev      = ref_queue;
    ref_queue_prev_size = ref_queue_size;
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      random_value = rand_value();
      enqueue(random_value);
      assert (o_data == ref_queue[0])
      else begin error_count++; $error("Enqueue: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
    end
    assert (o_data == o_data_prev)
    else begin error_count++; $error("The queue should not have changed!"); end
    begin
      bit error_flag;
      error_flag = 0;
      if (ref_queue_size != ref_queue_prev_size) begin
        error_flag = 1;
      end else begin
        for (int i = 0; i < ref_queue_size; i++)
          if (ref_queue[i] != ref_queue_prev[i]) error_flag = 1;
      end
      assert (!error_flag)
      else begin error_count++; $error("The queue should not have changed!"); end
    end
    assert (o_write_ready && o_read_ready)
    else begin error_count++; $error("The queue should not do anything!"); end

    $display("\nTest Case 7: Replace Test (ENQ_ENA disabled)");
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      random_value = rand_value();
      replace(random_value);
      assert (o_data == ref_queue[0])
      else begin error_count++; $error("Replace: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
    end

    $display("\nTest Case 8: Stress Test (ENQ_ENA disabled)");
    for (int i = 0; i < stress_test_iters; i++) begin
      if (i == stress_test_iters / 2) drain_compare_refill("mid-stress, ENQ_ENA=0");
      random_operation = $urandom_range(2, 3);
      case (random_operation)
        DEQUEUE: begin
          dequeue();
          if (o_read_ready)
            assert (o_data == ref_queue[0])
            else begin error_count++; $error("Random Dequeue: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
          else
            assert (o_data == '0)
            else begin error_count++; $error("Random Dequeue: mismatch -> expected %d, got %d", '0, o_data); end
        end
        REPLACE: begin
          random_value = rand_value();
          replace(random_value);
          assert (o_data == ref_queue[0])
          else begin error_count++; $error("Random Replace: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
        end
      endcase
    end
  end
endtask

task automatic test_reset_midstream();
  begin
    $display("\nTest Case 9: Reset during operation");

    // Quiescent reset with the queue full.
    apply_reset();
    model_reset();
    refill_after_reset();
    apply_reset();
    model_reset();
    check_reset_emptied("full, quiescent");
    refill_and_drain_check("full, quiescent");

    // Reset landing inside a live operation, at three depths into the settle.
    for (int d = 0; d < 3; d++) begin
      int delay;
      delay = (d == 2) ? 3 : d;
      reset_case(DEQUEUE, delay, 0, $sformatf("mid-dequeue, delay %0d", delay));
      reset_case(REPLACE, delay, 0, $sformatf("mid-replace, delay %0d", delay));
      // An enqueue on a full queue is refused, so make room first. ENQ_ENA=0
      // DUTs have no enqueue datapath and a half-filled one sits behind the
      // fill-before-read contract, so this arm is enqueue-capable builds only.
      if (ENQ_ENA)
        reset_case(ENQUEUE, delay, QUEUE_SIZE / 2, $sformatf("mid-enqueue, delay %0d", delay));
    end
  end
endtask

// Every other phase refills to capacity after a reset, which rewrites all of a DUT's storage.
// Here two deep fills sit 16 resets apart with only shallow fills between, so storage written
// by the first must stay retired across many resets, including any reset counter's wrap.
task automatic test_reset_shallow();
  begin
    $display("\nTest Case 9b: Repeated resets at shallow occupancy");
    apply_reset();
    model_reset();
    for (int i = 0; i < QUEUE_SIZE * 3 / 4; i++) enqueue(rand_value());
    for (int r = 0; r < 16; r++) begin
      apply_reset();
      model_reset();
      for (int i = 0; i < (QUEUE_SIZE + 3) / 4; i++) enqueue(rand_value());
      drain_and_compare($sformatf("shallow fill %0d", r));
    end
    for (int i = 0; i < QUEUE_SIZE * 3 / 4; i++) enqueue(rand_value());
    drain_and_compare("deep fill 16 resets after the first");
  end
endtask

task automatic test_impolite();
  begin
    $display("\nTest Case 10: Commands the DUT says it will not accept");

    // A dequeue on an empty queue. ENQ_ENA=1 boots all-zero; ENQ_ENA=0 boots
    // physically full of '1 placeholders but logically empty and gates
    // o_read_ready on the head not being one. Both must refuse the read.
    apply_reset();
    model_reset();
    assert (!o_read_ready)
    else begin error_count++; $error("Impolite: a freshly reset queue advertises data"); end
    for (int i = 0; i < 3; i++) check_inert(1'b0, 1'b1, "dequeue on empty");
    refill_and_drain_check("after dequeue-on-empty");

    // An enqueue on a full queue. Only meaningful where !o_write_ready really
    // means full; see TB_TRACKS_FULL. An ENQ_ENA=0 DUT has no enqueue
    // datapath, so the check is trivially true there and kept for uniformity.
    if (`TB_TRACKS_FULL) begin
      apply_reset();
      model_reset();
      refill_after_reset();
      assert (!o_write_ready)
      else begin error_count++; $error("Impolite: the queue did not fill, so enqueue-on-full is untested"); end
      for (int i = 0; i < 3; i++) check_inert(1'b1, 1'b0, "enqueue on full");
      // A clobbering enqueue leaves a valid-looking heap of the wrong contents,
      // so drain the whole thing in order rather than reading the head.
      for (int i = 0; i < QUEUE_SIZE; i++) begin
        dequeue();
        if (o_read_ready)
          assert (o_data == ref_queue[0])
          else begin error_count++; $error("Impolite: post enqueue-on-full drain step %0d -> expected %d, got %d", i, ref_queue[0], o_data); end
        else
          assert (o_data == '0)
          else begin error_count++; $error("Impolite: post enqueue-on-full drain step %0d, now empty -> expected 0, got %d", i, o_data); end
      end
      assert (!o_read_ready)
      else begin error_count++; $error("Impolite: queue did not empty after enqueue-on-full"); end
    end
  end
endtask

task automatic test_narrow_alphabet();
  begin
    $display("\nTest Case 11: Narrow payload alphabet (1..3)");
    narrow_alphabet = 1;

    apply_reset();
    model_reset();
    refill_after_reset();

    for (int i = 0; i < stress_test_iters; i++) begin
      random_operation = ENQ_ENA ? $urandom_range(1, 3) : $urandom_range(2, 3);
      case (random_operation)
        ENQUEUE: begin
          enqueue(rand_value());
          assert (o_data == ref_queue[0])
          else begin error_count++; $error("Narrow enqueue: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
        end
        DEQUEUE: begin
          dequeue();
          if (o_read_ready)
            assert (o_data == ref_queue[0])
            else begin error_count++; $error("Narrow dequeue: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
          else
            assert (o_data == '0)
            else begin error_count++; $error("Narrow dequeue: mismatch -> expected %d, got %d", '0, o_data); end
        end
        REPLACE: begin
          replace(rand_value());
          assert (o_data == ref_queue[0])
          else begin error_count++; $error("Narrow replace: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
        end
      endcase
    end

    // With three legal values the queue is mostly duplicates, so the ordered
    // sequence is where a tie-breaking bug shows up rather than the head.
    drain_and_compare("narrow alphabet");

    narrow_alphabet = 0;
    apply_reset();
    model_reset();
    refill_after_reset();
  end
endtask

task automatic test_ready_valid_master();
  begin
    $display("\nTest Case 12: Conventional ready/valid master");

    apply_reset();
    model_reset();
    refill_after_reset();
    check_readies_independent("full");

    for (int i = 0; i < stress_test_iters; i++) begin
      // The model decides which command is legal, as everywhere else.
      random_operation = ENQ_ENA ? $urandom_range(1, 3) : $urandom_range(2, 3);
      if (random_operation == ENQUEUE && ref_queue_size == `TB_CAPACITY) random_operation = REPLACE;
      if (random_operation == DEQUEUE && ref_queue_size == 0)            random_operation = REPLACE;

      random_value = rand_value();
      case (random_operation)
        ENQUEUE: begin
          master_op(ENQUEUE, random_value);
          if (ENQ_ENA) begin
            ref_queue[ref_queue_size] = random_value;
            ref_queue_size++;
            rsort();
          end
        end
        DEQUEUE: begin
          master_op(DEQUEUE, random_value);
          for (int k = 0; k < ref_queue_size - 1; k++) ref_queue[k] = ref_queue[k+1];
          ref_queue[ref_queue_size-1] = '0;
          ref_queue_size--;
        end
        REPLACE: begin
          master_op(REPLACE, random_value);
          if (ref_queue_size == 0) begin
            ref_queue[ref_queue_size] = random_value;
            ref_queue_size++;
          end else begin
            ref_queue[0] = random_value;
          end
          rsort();
        end
      endcase

      poll_settled();
      check_readies("after master op");
      if (o_read_ready)
        assert (o_data == ref_queue[0])
        else begin error_count++; $error("Master op %0d: mismatch -> expected %d, got %d", random_operation, ref_queue[0], o_data); end

      if (i % 20 == 0) check_readies_independent("mid-master");
    end

    drain_and_compare("after master traffic");
    apply_reset();
    model_reset();
    refill_after_reset();
  end
endtask

// Terminal drain phase, runs for both ENQ_ENA modes.// Terminal drain phase, runs for both ENQ_ENA modes. Empties the queue completely to
// exercise the empty-state o_data branch and the replace-into-empty insert path, which
// the fixed-length stress loop cannot reliably reach on the larger queues
task automatic test_drain();
  begin
    $display("\nDrain Phase: dequeue to empty");
    // Bounded to QUEUE_SIZE+1 iterations (iverilog -g2012 has no break)
    for (int i = 0; o_read_ready && i <= QUEUE_SIZE; i++) begin
      dequeue();
      if (o_read_ready)
        assert (o_data == ref_queue[0])
        else begin error_count++; $error("Drain dequeue: mismatch -> expected %d, got %d", ref_queue[0], o_data); end
      else
        assert (o_data == '0)
        else begin error_count++; $error("Drain dequeue (now empty): expected 0, got %d", o_data); end
    end

    assert (!o_read_ready)
    else begin error_count++; $error("Drain: queue did not empty / o_read_ready should be low"); end
    assert (o_data == '0)
    else begin error_count++; $error("Drain: empty o_data should be 0, got %d", o_data); end

    random_value = rand_value();
    replace(random_value);
    assert (o_read_ready)
    else begin error_count++; $error("Drain: replace on empty should insert (o_read_ready stayed low)"); end
    assert (o_data == random_value)
    else begin error_count++; $error("Drain: replace on empty -> expected %d, got %d", random_value, o_data); end

    dequeue();
    assert (!o_read_ready)
    else begin error_count++; $error("Drain: queue should be empty after removing the inserted element"); end
    assert (o_data == '0)
    else begin error_count++; $error("Drain: empty o_data should be 0 after final dequeue, got %d", o_data); end
  end
endtask

// A read (or replace) then an enqueue in the very next cycle. Needs a non-empty
// model with room for the write.
task automatic read_then_write(input logic rep, input logic [DATA_WIDTH-1:0] rv,
                               input logic [DATA_WIDTH-1:0] wv);
  begin
    poll_settled();
    check_readies("before read-then-write");
    i_wrt  = rep;
    i_read = 1;
    i_data = rv;
    if (rep) begin
      ref_queue[0] = rv;
    end else begin
      for (int i = 0; i < ref_queue_size - 1; i++) ref_queue[i] = ref_queue[i+1];
      ref_queue[ref_queue_size-1] = '0;
      ref_queue_size--;
    end
    @(posedge i_CLK);
    @(negedge i_CLK);
    i_wrt  = 1;
    i_read = 0;
    i_data = wv;
    #1;
    assert (o_write_ready)
    else begin error_count++; $error("Read recovery: write refused in the cycle after a read"); end
    ref_queue[ref_queue_size] = wv;
    ref_queue_size++;
    rsort();
    @(posedge i_CLK);
    @(negedge i_CLK);
    clear_cmd();
    poll_settled();
    check_readies("after read-then-write");
    assert (o_data == ref_queue[0])
    else begin error_count++; $error("Read recovery: head -> expected %d, got %d", ref_queue[0], o_data); end
  end
endtask

task automatic test_read_recovery();
  begin
    $display("\nRead-recovery Phase: write in the cycle after a read");
    apply_reset();
    model_reset();
    for (int i = 0; i < `TB_CAPACITY / 2; i++) enqueue(rand_value());
    for (int i = 0; i < 20 * stress_test_iters; i++) begin
      if (ref_queue_size == 0)
        enqueue(rand_value());
      else if ($urandom_range(0, 3) == 0)
        dequeue();
      else
        read_then_write(ref_queue_size != `TB_CAPACITY && $urandom_range(0, 1),
                        rand_value(), rand_value());
    end
    drain_and_compare("read recovery");
  end
endtask

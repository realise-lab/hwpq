// Test programs for the shared testbench, run in order by hwpq_tb_common.svh.

logic [DATA_WIDTH-1:0] ref_queue_prev [$];
int                    ref_queue_prev_size = 0;
logic [DATA_WIDTH-1:0] o_data_prev;

int stress_test_iters = 100 >  2 * QUEUE_SIZE ? 100 : 2 * QUEUE_SIZE;

// One sub-case: start clean, fill, reset at the point under test, verify.
task automatic reset_case(input op_t op, input int delay, input int predrain, input string what);
  begin
    apply_reset();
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
    `CHECK(!o_write_ready,
           ("The queue should be filled by the initialization!"));

    $display("\nTest Case 1: Dequeue Test (ENQ_ENA enabled)");
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      dequeue();
    end

    $display("\nTest Case 2: Enqueue Test (ENQ_ENA enabled)");
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      random_value = rand_value();
      enqueue(random_value);
    end
    `CHECK(!o_write_ready,
           ("The queue should be filled after enqueue!"));

    $display("\nTest Case 3: Replace Test (ENQ_ENA enabled)");
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      random_value = rand_value();
      replace(random_value);
    end

    $display("\nTest Case 4: Stress Test (ENQ_ENA enabled)");
    for (int i = 0; i < stress_test_iters; i++) begin
      // Periodic full-sequence check, so the stress loop is not judged on the
      // head alone for its whole length.
      if (i == stress_test_iters / 2) drain_compare_refill("mid-stress, ENQ_ENA=1");
      random_operation = rand_range(1, 3);
      case (random_operation)
        OP_ENQ: begin
          random_value = rand_value();
          enqueue(random_value);
        end
        OP_DEQ: begin
          dequeue();
        end
        OP_REP: begin
          random_value = rand_value();
          replace(random_value);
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
      replace_init(random_value);
    end
    poll_settled();

    $display("\nTest Case 5: Dequeue Test (ENQ_ENA disabled)");
    // Only DUTs that advertise fullness drop o_write_ready when full (see TB_TRACKS_FULL).
    if (`TB_TRACKS_FULL) begin
      `CHECK(!o_write_ready,
             ("The queue should be filled by the initialization!"));
    end
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      dequeue();
    end

    $display("\nTest Case 6: Enqueue Test (ENQ_ENA disabled — should be a no-op)");
    o_data_prev         = o_data;
    ref_queue_prev      = mdl_q;
    ref_queue_prev_size = mdl_size();
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      random_value = rand_value();
      enqueue(random_value);
    end
    `CHECK(o_data == o_data_prev,
           ("The queue should not have changed!"));
    begin
      bit error_flag;
      error_flag = 0;
      if (mdl_size() != ref_queue_prev_size) begin
        error_flag = 1;
      end else begin
        for (int i = 0; i < mdl_size(); i++)
          if (mdl_q[i] != ref_queue_prev[i]) error_flag = 1;
      end
      `CHECK(!error_flag,
             ("The queue should not have changed!"));
    end
    `CHECK(o_write_ready && o_read_ready,
           ("The queue should not do anything!"));

    $display("\nTest Case 7: Replace Test (ENQ_ENA disabled)");
    for (int i = 0; i < QUEUE_SIZE / 2; i++) begin
      random_value = rand_value();
      replace(random_value);
    end

    $display("\nTest Case 8: Stress Test (ENQ_ENA disabled)");
    for (int i = 0; i < stress_test_iters; i++) begin
      if (i == stress_test_iters / 2) drain_compare_refill("mid-stress, ENQ_ENA=0");
      random_operation = rand_range(2, 3);
      case (random_operation)
        OP_DEQ: begin
          dequeue();
        end
        OP_REP: begin
          random_value = rand_value();
          replace(random_value);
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
    refill_after_reset();
    apply_reset();
    check_reset_emptied("full, quiescent");
    refill_and_drain_check("full, quiescent");

    // Reset landing inside a live operation, at three depths into the settle.
    for (int d = 0; d < 3; d++) begin
      int delay;
      delay = (d == 2) ? 3 : d;
      reset_case(OP_DEQ, delay, 0, $sformatf("mid-dequeue, delay %0d", delay));
      reset_case(OP_REP, delay, 0, $sformatf("mid-replace, delay %0d", delay));
      // An enqueue on a full queue is refused, so make room first. ENQ_ENA=0
      // DUTs have no enqueue datapath and a half-filled one sits behind the
      // fill-before-read contract, so this arm is enqueue-capable builds only.
      if (ENQ_ENA)
        reset_case(OP_ENQ, delay, QUEUE_SIZE / 2, $sformatf("mid-enqueue, delay %0d", delay));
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
    for (int i = 0; i < QUEUE_SIZE * 3 / 4; i++) enqueue(rand_value());
    for (int r = 0; r < 16; r++) begin
      apply_reset();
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
    // physically full of '1 mdl_placeholders but logically empty and gates
    // o_read_ready on the head not being one. Both must refuse the read.
    apply_reset();
    `CHECK(!o_read_ready,
           ("Impolite: a freshly reset queue advertises data"));
    for (int i = 0; i < 3; i++) check_inert(1'b0, 1'b1, "dequeue on empty");
    refill_and_drain_check("after dequeue-on-empty");

    // An enqueue on a full queue. Only meaningful where !o_write_ready really
    // means full; see TB_TRACKS_FULL. An ENQ_ENA=0 DUT has no enqueue
    // datapath, so the check is trivially true there and kept for uniformity.
    if (`TB_TRACKS_FULL) begin
      apply_reset();
      refill_after_reset();
      `CHECK(!o_write_ready,
             ("Impolite: the queue did not fill, so enqueue-on-full is untested"));
      for (int i = 0; i < 3; i++) check_inert(1'b1, 1'b0, "enqueue on full");
      // A clobbering enqueue leaves a valid-looking heap of the wrong contents,
      // so drain the whole thing in order rather than reading the head.
      for (int i = 0; i < QUEUE_SIZE; i++) begin
        dequeue();
      end
      `CHECK(!o_read_ready,
             ("Impolite: queue did not empty after enqueue-on-full"));
    end
  end
endtask

task automatic test_narrow_alphabet();
  begin
    $display("\nTest Case 11: Narrow payload alphabet (1..3)");
    narrow_alphabet = 1;

    apply_reset();
    refill_after_reset();

    for (int i = 0; i < stress_test_iters; i++) begin
      random_operation = ENQ_ENA ? rand_range(1, 3) : rand_range(2, 3);
      case (random_operation)
        OP_ENQ: begin
          enqueue(rand_value());
        end
        OP_DEQ: begin
          dequeue();
        end
        OP_REP: begin
          replace(rand_value());
        end
      endcase
    end

    // With three legal values the queue is mostly duplicates, so the ordered
    // sequence is where a tie-breaking bug shows up rather than the head.
    drain_and_compare("narrow alphabet");

    narrow_alphabet = 0;
    apply_reset();
    refill_after_reset();
  end
endtask

task automatic test_ready_valid_master();
  begin
    $display("\nTest Case 12: Conventional ready/valid master");

    apply_reset();
    refill_after_reset();
    check_readies_independent("full");

    for (int i = 0; i < stress_test_iters; i++) begin
      // The model decides which command is legal, as everywhere else.
      random_operation = ENQ_ENA ? rand_range(1, 3) : rand_range(2, 3);
      if (random_operation == OP_ENQ && mdl_size() == `TB_CAPACITY) random_operation = OP_REP;
      if (random_operation == OP_DEQ && mdl_size() == 0)            random_operation = OP_REP;

      random_value = rand_value();
      case (random_operation)
        OP_ENQ: begin
          master_op(OP_ENQ, random_value);
        end
        OP_DEQ: begin
          master_op(OP_DEQ, random_value);
        end
        OP_REP: begin
          master_op(OP_REP, random_value);
        end
      endcase

      poll_settled();
      check_readies("after master op");

      if (i % 20 == 0) check_readies_independent("mid-master");
    end

    drain_and_compare("after master traffic");
    apply_reset();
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
    end

    `CHECK(!o_read_ready,
           ("Drain: queue did not empty / o_read_ready should be low"));
    `CHECK(o_data == '0,
           ("Drain: empty o_data should be 0, got %d", o_data));

    random_value = rand_value();
    replace(random_value);
    `CHECK(o_read_ready,
           ("Drain: replace on empty should insert (o_read_ready stayed low)"));
    `CHECK(o_data == random_value,
           ("Drain: replace on empty -> expected %d, got %d", random_value, o_data));

    dequeue();
    `CHECK(!o_read_ready,
           ("Drain: queue should be empty after removing the inserted element"));
    `CHECK(o_data == '0,
           ("Drain: empty o_data should be 0 after final dequeue, got %d", o_data));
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
    @(posedge i_CLK);
    @(negedge i_CLK);
    i_wrt  = 1;
    i_read = 0;
    i_data = wv;
    #1;
    `CHECK(o_write_ready,
           ("Read recovery: write refused in the cycle after a read"));
    @(posedge i_CLK);
    @(negedge i_CLK);
    clear_cmd();
    poll_settled();
    check_readies("after read-then-write");
  end
endtask

task automatic test_read_recovery();
  begin
    $display("\nRead-recovery Phase: write in the cycle after a read");
    apply_reset();
    for (int i = 0; i < `TB_CAPACITY / 2; i++) enqueue(rand_value());
    for (int i = 0; i < 20 * stress_test_iters; i++) begin
      if (mdl_size() == 0)
        enqueue(rand_value());
      else if (rand_range(0, 3) == 0)
        dequeue();
      else
        read_then_write(mdl_size() != `TB_CAPACITY && rand_range(0, 1),
                        rand_value(), rand_value());
    end
    drain_and_compare("read recovery");
  end
endtask

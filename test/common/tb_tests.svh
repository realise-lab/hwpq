// Tests: scenarios composed from operations. No checks and no model: the monitor judges.

// Commands per traffic stream, enough for the near-full stream to fill from empty; +ops=<n>
// overrides.
int stream_ops = 2 * (100 > QUEUE_SIZE ? 100 : QUEUE_SIZE);

// Longest random gap between streamed commands.
localparam int STREAM_GAP = 32;

task automatic begin_test(input string name);
  $display("\n=== %s", name);
  drv_reset(1, 0);
endtask

// From reset: balanced, near full, replace only and near empty streams, then a drain.
task automatic traffic_round(input int gap, input bit polite);
  drv_reset(1, 0);
  op_stream(stream_ops, 1, 1, 1, gap, polite);
  op_stream(stream_ops, 6, 1, 1, gap, polite);
  op_stream(stream_ops, 0, 0, 1, gap, polite);
  op_stream(stream_ops, 1, 6, 1, gap, polite);
  op_drain();
endtask

// Reset `delay` edges after op is taken at rest on a full queue, then refill and drain, so
// anything left from before the reset surfaces.
task automatic reset_case(input op_t op, input int delay);
  bit taken;
  drv_reset(1, 0);
  op_fill_after_reset();
  if (op == OP_ENQ) op_send(OP_DEQ, PATIENCE, taken);
  op_wait_idle();
  op_send(op, 1, taken);
  drv_idle(delay);
  drv_reset(1, 0);
  op_fill_after_reset();
  op_drain();
endtask

// Fill, dequeue half, enqueue half (refused without an enqueue path), replace half, drain.
task automatic test_basic();
  bit taken;
  op_fill_after_reset();
  repeat (CAPACITY / 2) op_send(OP_DEQ, PATIENCE, taken);
  repeat (CAPACITY / 2) op_send(OP_ENQ, ENQ_ENA ? PATIENCE : 1, taken);
  repeat (CAPACITY / 2) op_send(OP_REP, PATIENCE, taken);
  op_drain();
endtask

// Commands the readies refuse: at rest, then in traffic presented for one edge each.
task automatic test_refused();
  bit taken;
  op_wait_idle();
  repeat (3) op_send(OP_DEQ, 1, taken);  // empty
  if (!ENQ_ENA) begin                    // mid-fill: the read side waits for the placeholders
    repeat (QUEUE_SIZE / 2) op_send(OP_REP, PATIENCE, taken);
    op_wait_idle();
    repeat (3) op_send(OP_DEQ, 1, taken);
    op_drain();
  end
  if (TRACKS_FULL) begin                 // full
    drv_reset(1, 0);
    op_fill_after_reset();
    op_wait_idle();
    repeat (3) op_send(OP_ENQ, 1, taken);
    op_drain();
  end
  traffic_round(0, 0);
  traffic_round(STREAM_GAP, 0);
endtask

task automatic test_traffic();
  traffic_round(0, 1);
  traffic_round(STREAM_GAP, 1);
  narrow_alphabet = 1;
  traffic_round(0, 1);
  traffic_round(STREAM_GAP, 1);
  narrow_alphabet = 0;
endtask

task automatic test_reset_in_flight();
  op_fill_after_reset();  // at rest, full
  op_wait_idle();
  drv_reset(1, 0);
  op_fill_after_reset();
  op_drain();
  for (int d = 0; d <= 3; d = 2 * d + 1) begin  // delays 0, 1, 3
    reset_case(OP_DEQ, d);
    reset_case(OP_REP, d);
    if (ENQ_ENA) reset_case(OP_ENQ, d);
  end
endtask

// Two deep fills 16 resets apart with only shallow fills between: storage written by the first
// must stay retired across many resets, including any reset counter's wrap.
task automatic test_reset_shallow();
  bit taken;
  repeat (QUEUE_SIZE * 3 / 4) op_send(OP_ENQ, PATIENCE, taken);
  for (int r = 0; r < 16; r++) begin
    drv_reset(1, 0);
    repeat ((QUEUE_SIZE + 3) / 4) op_send(OP_ENQ, PATIENCE, taken);
    op_drain();
  end
  repeat (QUEUE_SIZE * 3 / 4) op_send(OP_ENQ, PATIENCE, taken);
  op_drain();
endtask

// Resets at random points in random traffic, at a random point in the half-cycle, held one to
// three edges, sometimes twice running; each followed by traffic and a drain. Every other one
// forces ties.
task automatic test_reset_random();
  int n, we, wd, wr, gap, polite, edges, offset;
  for (int r = 0; r < 24; r++) begin
    narrow_alphabet = r % 2;
    // One draw per statement, so a seed replays on any simulator.
    n      = rand_range(0, stream_ops / 2);
    we     = rand_range(0, 3);
    wd     = rand_range(0, 3);
    wr     = rand_range(1, 3);
    gap    = rand_range(0, 1) * STREAM_GAP;
    polite = rand_range(0, 1);
    op_stream(n, we, wd, wr, gap, polite);
    drv_idle(rand_range(0, STREAM_GAP));
    edges  = rand_range(1, 3);
    offset = rand_range(0, 4);
    drv_reset(edges, offset);
    if (rand_range(0, 3) == 0) drv_reset(1, rand_range(0, 4));
    op_stream(stream_ops / 4, 1, 1, 1, 0, 1);
    op_drain();
  end
  narrow_alphabet = 0;
endtask

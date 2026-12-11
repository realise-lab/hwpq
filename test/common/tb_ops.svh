// Operations: compositions of driver calls, using only the pins and the datasheet parameters.

// xorshift, seeded by +seed=<n>, so a seed replays the same run on any simulator.
int unsigned rng = 32'h2545_f491;

function automatic int unsigned rand32();
  rng ^= rng << 13;
  rng ^= rng >> 17;
  rng ^= rng << 5;
  return rng;
endfunction

// Uniform over lo..hi inclusive.
function automatic int rand_range(input int lo, input int hi);
  return lo + int'(rand32() % (hi - lo + 1));
endfunction

// Three shapes, so every comparator bit decides some ordering: full width (the top bits differ),
// small (the top bits are all zero) and a fixed high prefix with random low bits (the top bits are
// equal and non-zero, which a comparator split into halves must get right). narrow_alphabet forces
// ties. Never '0 (empty) or '1 (placeholder).
bit narrow_alphabet = 0;

function automatic logic [DATA_WIDTH-1:0] rand_value();
  logic [DATA_WIDTH-1:0] v;
  case (narrow_alphabet ? 3 : rand_range(0, 2))
    0:       for (int i = 0; i < DATA_WIDTH; i++) v[i] = rand_range(0, 1);
    1:       v = DATA_WIDTH'(rand_range(1, 1023));
    2:       v = ({(DATA_WIDTH + 3) / 4{4'b1010}} & ~DATA_WIDTH'(1023))
               | DATA_WIDTH'(rand_range(0, 1023));
    default: v = DATA_WIDTH'(rand_range(1, 3));
  endcase
  return (v == '0 || v == '1) ? DATA_WIDTH'(1) : v;
endfunction

// Weighted choice; OP_NONE if every weight is zero. With arbiter, as an integrator's arbiter
// would, only among the commands the readies allow now, or any if they allow none. The arbiter
// offers a replace on an enqueue-capable build only on o_read_ready: o_write_ready takes one only
// when the queue is empty, which the pins do not show.
function automatic op_t op_pick(input int w_enq, input int w_deq, input int w_rep,
                                input bit arbiter);
  int e, d, r, ae, ad, ar, x;
  e  = ENQ_ENA || !arbiter ? w_enq : 0;
  d  = w_deq;
  r  = w_rep;
  ae = pins_could_take(OP_ENQ) ? e : 0;
  ad = pins_could_take(OP_DEQ) ? d : 0;
  ar = (ENQ_ENA ? o_read_ready : pins_could_take(OP_REP)) ? r : 0;
  if (arbiter && ae + ad + ar > 0) begin
    e = ae;
    d = ad;
    r = ar;
  end
  if (e + d + r == 0) return OP_NONE;
  x = rand_range(1, e + d + r);
  return x <= e ? OP_ENQ : x <= e + d ? OP_DEQ : OP_REP;
endfunction

task automatic op_send(input op_t op, input int patience, output bit released_on_ready);
  drv_send(op, op == OP_DEQ ? '0 : rand_value(), patience, released_on_ready);
endtask

// n commands, half back to back and half after 0..max_gap idle edges. Polite: held for
// 1..PATIENCE edges, chosen by the arbiter half the time. Impolite: any command, for one edge.
task automatic op_stream(input int n, input int w_enq, input int w_deq, input int w_rep,
                         input int max_gap, input bit polite);
  bit  taken, arbiter;
  op_t op;
  int  patience;
  for (int i = 0; i < n; i++) begin
    drv_idle(rand_range(0, 1) ? rand_range(0, max_gap) : 0);
    // One draw per statement: argument evaluation order is not defined, and a seed must replay.
    arbiter  = polite ? rand_range(0, 1) : 0;
    op       = op_pick(w_enq, w_deq, w_rep, arbiter);
    patience = polite ? rand_range(1, PATIENCE) : 1;
    op_send(op, patience, taken);
  end
endtask

// Long enough for the DUT to come to rest.
task automatic op_wait_idle();
  drv_idle(PATIENCE);
endtask

// Fill to capacity. A replace-only build fills by evicting the placeholders, which only a reset
// puts back.
task automatic op_fill_after_reset();
  bit taken;
  taken = 1;
  if (!ENQ_ENA) repeat (QUEUE_SIZE) op_send(OP_REP, PATIENCE, taken);
  else for (int i = 0; taken && i <= CAPACITY; i++) op_send(OP_ENQ, PATIENCE, taken);
endtask

// Dequeue until the queue refuses. A replace-only build first evicts any placeholders left, as
// its read side stays closed until then.
task automatic op_drain();
  bit taken;
  taken = 1;
  if (!ENQ_ENA) repeat (QUEUE_SIZE) op_send(OP_REP, PATIENCE, taken);
  for (int i = 0; taken && i <= CAPACITY; i++) op_send(OP_DEQ, PATIENCE, taken);
endtask

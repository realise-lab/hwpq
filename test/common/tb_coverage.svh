// Coverage, counted by the monitor. A run fails if a bin stays at zero, unless the shim declares it
// unreachable in TB_UNREACHABLE, or if a bin declared unreachable is hit.

localparam int COV_ACC_ENQ      = 0;   // accepted enqueue, dequeue, replace
localparam int COV_ACC_DEQ      = 1;
localparam int COV_ACC_REP      = 2;
localparam int COV_REF_ENQ      = 3;   // refused: on the pins at an edge, not accepted
localparam int COV_REF_DEQ      = 4;
localparam int COV_REF_REP      = 5;
localparam int COV_B2B          = 6;   // 6..14: accepted on consecutive edges, see cov_b2b
localparam int COV_ACC_SETTLING = 15;  // accepted while the other ready is still off the model
localparam int COV_REF_SETTLING = 16;  // refused while the readies are off the model
localparam int COV_REF_REST     = 17;  // refused with the readies on the model
localparam int COV_EMPTY        = 18;
localparam int COV_ONE          = 19;
localparam int COV_ALMOST_FULL  = 20;
localparam int COV_FULL         = 21;
localparam int COV_REP_FULL     = 22;  // accepted replace at full
localparam int COV_REP_EMPTY    = 23;  // accepted replace on an empty queue: an insert
localparam int COV_ENQ_TIE      = 24;  // accepted enqueue equal to the head
localparam int COV_DEQ_TIE      = 25;  // accepted dequeue with the head tied
localparam int COV_RST_SETTLING = 26;  // reset with the readies off the model
localparam int COV_RST_FULL     = 27;
localparam int COV_RST_EMPTY    = 28;
localparam int COV_N            = 29;

localparam logic [31:0] COV_ALL_B2B = 32'h1ff << COV_B2B;

// 0..2 for an enqueue, dequeue, replace.
function automatic int cov_idx(input op_t op);
  return int'(op) - int'(OP_ENQ);
endfunction

function automatic op_t cov_op(input int idx);
  case (idx)
    0:       return OP_ENQ;
    1:       return OP_DEQ;
    default: return OP_REP;
  endcase
endfunction

function automatic logic [31:0] cov_b2b(input op_t first, input op_t second);
  return 32'b1 << (COV_B2B + 3 * cov_idx(first) + cov_idx(second));
endfunction

int  cov [COV_N];
op_t cov_prev = OP_NONE;  // accepted at the previous edge

function automatic string cov_name(input int b);
  case (b)
    COV_ACC_ENQ, COV_ACC_DEQ, COV_ACC_REP:
                      return {"accepted ", op_name(cov_op(b - COV_ACC_ENQ))};
    COV_REF_ENQ, COV_REF_DEQ, COV_REF_REP:
                      return {"refused ", op_name(cov_op(b - COV_REF_ENQ))};
    COV_ACC_SETTLING: return "accepted while settling";
    COV_REF_SETTLING: return "refused while settling";
    COV_REF_REST:     return "refused at rest";
    COV_EMPTY:        return "empty";
    COV_ONE:          return "one element";
    COV_ALMOST_FULL:  return "one short of full";
    COV_FULL:         return "full";
    COV_REP_FULL:     return "replace at full";
    COV_REP_EMPTY:    return "replace on empty";
    COV_ENQ_TIE:      return "enqueue tied with the head";
    COV_DEQ_TIE:      return "dequeue with the head tied";
    COV_RST_SETTLING: return "reset while settling";
    COV_RST_FULL:     return "reset at full";
    COV_RST_EMPTY:    return "reset at empty";
    default:          return {op_name(cov_op((b - COV_B2B) / 3)), " then ",
                              op_name(cov_op((b - COV_B2B) % 3))};
  endcase
endfunction

// Every edge out of reset, before the model takes the edge's accepted command (OP_NONE if none).
task automatic cov_sample(input op_t acc, input bit idle);
  op_t cmd;
  cmd = pins_op();
  if (mdl_size() == 0)            cov[COV_EMPTY]++;
  if (mdl_size() == 1)            cov[COV_ONE]++;
  if (mdl_size() == CAPACITY - 1) cov[COV_ALMOST_FULL]++;
  if (mdl_size() == CAPACITY)     cov[COV_FULL]++;
  if (acc != OP_NONE) begin
    cov[COV_ACC_ENQ + cov_idx(acc)]++;
    if (cov_prev != OP_NONE) cov[COV_B2B + 3 * cov_idx(cov_prev) + cov_idx(acc)]++;
    if (!idle) cov[COV_ACC_SETTLING]++;
    if (acc == OP_REP && mdl_placeholders == 0 && mdl_full())  cov[COV_REP_FULL]++;
    if (acc == OP_REP && mdl_placeholders == 0 && mdl_empty()) cov[COV_REP_EMPTY]++;
    if (acc == OP_ENQ && !mdl_empty() && i_data == mdl_head()) cov[COV_ENQ_TIE]++;
    if (acc == OP_DEQ && mdl_size() > 1 && mdl_q[0] == mdl_q[1]) cov[COV_DEQ_TIE]++;
  end else if (cmd != OP_NONE) begin
    cov[COV_REF_ENQ + cov_idx(cmd)]++;
    cov[idle ? COV_REF_REST : COV_REF_SETTLING]++;
  end
  cov_prev = acc;
endtask

// Once per reset, as it asserts. The power-up reset, with the readies unknown, is not counted.
task automatic cov_reset(input bit idle);
  if (!$isunknown(o_write_ready) && !$isunknown(o_read_ready)) begin
    if (!idle)        cov[COV_RST_SETTLING]++;
    if (mdl_full())   cov[COV_RST_FULL]++;
    if (mdl_empty())  cov[COV_RST_EMPTY]++;
  end
  cov_prev = OP_NONE;
endtask

task automatic cov_report();
  logic [31:0] unreachable;
  bit          declared;
  unreachable = `TB_UNREACHABLE;
  // No enqueue path: nothing involving an accepted enqueue happens.
  if (!ENQ_ENA)
    for (int i = 0; i < 3; i++)
      unreachable |= cov_b2b(OP_ENQ, cov_op(i)) | cov_b2b(cov_op(i), OP_ENQ);
  if (!ENQ_ENA) unreachable |= (32'b1 << COV_ACC_ENQ) | (32'b1 << COV_ENQ_TIE);
  $display("Coverage:");
  for (int b = 0; b < COV_N; b++) begin
    declared = unreachable[b];
    $display("  %-28s %8d%s", cov_name(b), cov[b], declared ? "  (unreachable)" : "");
    `CHECK(declared || cov[b] != 0, ("Coverage: %s never happened", cov_name(b)));
    `CHECK(!declared || cov[b] == 0,
           ("Coverage: %s is declared unreachable but happened %0d times", cov_name(b), cov[b]));
  end
endtask

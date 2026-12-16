`default_nettype none
// Portable specification for the HWPQ library.
//
// Bound to a DUT from formal/bind/. Reads only the six shared interface ports, so the same file
// attaches to every architecture in the library.
//
// Every property carries its own `@(posedge i_CLK)` and `disable iff (!i_RSTn)` rather than
// `default clocking` or `default disable iff`, which not every tool supports. `var` on the
// inputs keeps the ports single-driver under `default_nettype none`.
//
// Every assumption narrows what is proven; the cover set at the end is the only check that one
// has not over-constrained the design.
//
// Sections:
//   the interface contract (assumptions)
//   accepted commands
//   occupancy, against the spec's own count of resident elements
//   the replace-only fill
//   ordering, via a symbolic tracked value
//   the anti-vacuity cover set

module hwpq_spec #(
    // These must match the elaborated DUT. The bind passes every one; the defaults are
    // placeholders.
    parameter int QUEUE_SIZE = 4,
    parameter int DATA_WIDTH = 3,
    parameter bit ENQ_ENA    = 1,

    // Quiet cycles after reset or an accepted command until both readies match the model; 0
    // when they already match the next cycle. Must be tight: c_settle_tight checks it.
    parameter int MAX_SETTLE = 1,

    // Whether !o_write_ready means full. A DUT with no enqueue path may gate nothing on
    // fullness, so its !o_write_ready means only busy. Not the same question as ENQ_ENA:
    // register_array with ENQ_ENA=0 still tracks full.
    parameter bit HAS_FULL = 1,

    // How many elements the DUT holds, when that is not QUEUE_SIZE.
    parameter int CAPACITY = QUEUE_SIZE
) (
    input var logic                  i_CLK,
    input var logic                  i_RSTn,
    input var logic                  i_wrt,
    input var logic                  i_read,
    input var logic [DATA_WIDTH-1:0] i_data,
    input var logic                  o_write_ready,
    input var logic                  o_read_ready,
    input var logic [DATA_WIDTH-1:0] o_data
);

  // High when the DUT is idle, as an idle queue is never both full and empty; a sequential
  // design drops both readies mid-operation.
  wire settled = o_write_ready || o_read_ready;

  // Command decode, straight off {i_wrt, i_read}.
  wire cmd_enqueue = i_wrt && !i_read;
  wire cmd_dequeue = !i_wrt && i_read;
  wire cmd_replace = i_wrt && i_read;


  // The interface contract (assumptions)

  // '0 and all-ones are reserved sentinels, not payloads.
  am_payload_legal : assume property (@(posedge i_CLK) disable iff (!i_RSTn)
      i_data != '0 && i_data != '1);

  generate
    // A replace-only build has no enqueue datapath, so a bare write is not a
    // command it has. Keeps the reachable command set honest.
    if (!ENQ_ENA) begin : g_replace_only
      am_no_enqueue_cmd : assume property (@(posedge i_CLK) disable iff (!i_RSTn)
          !cmd_enqueue);
    end

  endgenerate


`ifdef HWPQ_SELFTEST
  // Unprovable, in every build: run.sh --selftest relies on it to show the harness reports a
  // failure.
  a_selftest_must_fail : assert property (@(posedge i_CLK) disable iff (!i_RSTn) 1'b0);
`endif


  // Accepted commands

  // The DUTs gate acceptance on the matching ready, so the same decode reconstructs it from
  // outside. Either ready may drop alone while the DUT is busy, and
  // a refused command must have no effect. Replace needs o_read_ready, or o_write_ready on an
  // empty queue; a replace-only build takes it on either ready. Everything below counts on
  // these and nothing else.

  // One bit of headroom past CAPACITY so over-acceptance is observable
  // instead of wrapping around into a legal-looking value.
  localparam int OCC_W = $clog2(CAPACITY + 1) + 1;

  logic [OCC_W-1:0] occ, occ_next;

  wire rep_ready = ENQ_ENA ? (o_read_ready || (occ == 0 && o_write_ready)) : settled;

  wire acc_enq = settled && ENQ_ENA && cmd_enqueue && o_write_ready;
  wire acc_deq = settled && cmd_dequeue && o_read_ready;
  wire acc_rep = cmd_replace && rep_ready;

  // Consecutive cycles with no accepted command, saturating. A queue that has been quiet for
  // MAX_SETTLE cycles must have finished its work; a stream of commands may delay that.
  localparam int QW = $clog2(MAX_SETTLE + 1) + 1;
  logic [QW-1:0] quiet_cnt;
  always_ff @(posedge i_CLK or negedge i_RSTn) begin
    if (!i_RSTn) quiet_cnt <= '0;
    else if (acc_enq || acc_deq || acc_rep) quiet_cnt <= '0;
    else if (quiet_cnt != QW'(MAX_SETTLE)) quiet_cnt <= quiet_cnt + QW'(1);
  end
  wire quiet = quiet_cnt == QW'(MAX_SETTLE);

  // Does the head hold a real element, as opposed to a padding '0 or one of the
  // all-ones placeholders an ENQ_ENA=0 build resets into. Both sentinels are
  // excluded from the payload alphabet, so this one predicate covers every
  // build: a replace that evicts a non-element is an insert, not a swap.
  wire head_is_element = (o_data != '0) && (o_data != '1);


  // Occupancy

  // How many elements the spec believes are resident, from accepted commands alone, checked
  // against what the DUT advertises: catches over-acceptance as it happens, and a DUT that
  // refuses work while it has room.

  always_comb begin
    occ_next = occ;
    // A dequeue removes an element only if the head is one; a replace-only build's head can
    // be a placeholder.
    if (acc_enq) occ_next = occ + OCC_W'(1);
    else if (acc_deq && head_is_element && occ > 0) occ_next = occ - OCC_W'(1);
    else if (acc_rep && !head_is_element) occ_next = occ + OCC_W'(1);
  end

  always_ff @(posedge i_CLK or negedge i_RSTn) begin
    if (!i_RSTn) occ <= '0;
    else occ <= occ_next;
  end

  // The replace-only fill

  // A replace-only queue boots with every slot a placeholder, which outranks any payload, so
  // reads stay closed until replaces have evicted them all. Defined on occ, not on the readies,
  // because !o_write_ready can mean busy rather than full.
  logic filled;
  always_ff @(posedge i_CLK or negedge i_RSTn) begin
    if (!i_RSTn) filled <= 1'b0;
    else if (occ_next >= OCC_W'(CAPACITY)) filled <= 1'b1;
  end

  generate
    if (!ENQ_ENA) begin : g_fill
      a_fill_reads_closed : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
          !filled |-> !o_read_ready);
    end
  endgenerate

  // Read liveness starts once the fill is done; constant 1 in enqueue-capable builds.
  wire fill_done = ENQ_ENA || filled;

  // Where !o_write_ready means full, a_write_ready_honest and a_head_is_element bound occ.
  generate
    if (!HAS_FULL) begin : g_occ_bounded
      a_occ_bounded : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
          settled |-> occ <= OCC_W'(CAPACITY));
    end
  endgenerate

  // The readies are honest when high, and exact once the caller has been quiet for MAX_SETTLE
  // cycles.
  a_read_ready_honest : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      o_read_ready |-> occ != 0);

  a_read_ready_live : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      quiet && fill_done && occ != 0 |-> o_read_ready);

  generate
    if (HAS_FULL) begin : g_occ_full
      a_write_ready_honest : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
          o_write_ready |-> occ != OCC_W'(CAPACITY));
    end
  endgenerate

  // With the read side, bounds every busy stretch: an idle queue is never both full and empty.
  a_write_ready_live : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      quiet && (!HAS_FULL || occ != OCC_W'(CAPACITY)) |-> o_write_ready);


  // Ordering

  // Instead of a reference sorted array, count how many copies of one value the queue should
  // hold. `tv` is an unconstrained constant, so proving the properties for it proves them for
  // every value.

  // Complete together. Let h be o_data, offered while o_read_ready:
  //   a_head_is_element says h is not a sentinel.
  //   a_head_is_max says h >= every resident value.
  //   a_head_present, contrapositive, says h is itself resident (take tv = h).
  // Both tracked asserts are guarded on o_read_ready; a_read_ready_live stops a DUT that
  // loses an element from passing them by reporting empty.

  // Undriven on purpose, so the tool picks any value. An undriven net plus a stability assume,
  // not $anyconst, which not every parser accepts.
  // verilator lint_off UNDRIVEN
  logic [DATA_WIDTH-1:0] tv;
  // verilator lint_on UNDRIVEN

  am_tv_stable : assume property (@(posedge i_CLK) disable iff (!i_RSTn)
      ##1 $stable(tv));

  // tv must be a value the queue can hold, or the count stays zero and the asserts are vacuous.
  am_tv_legal : assume property (@(posedge i_CLK) disable iff (!i_RSTn)
      tv != '0 && tv != '1);

  localparam int CNT_W = $clog2(CAPACITY + 1) + 1;

  logic [CNT_W-1:0] cnt, cnt_next;

  // A replace that evicts a sentinel needs no special case: am_tv_legal excludes both, so the
  // decrement cannot fire.
  always_comb begin
    cnt_next = cnt;
    if (acc_enq && i_data == tv) cnt_next = cnt + CNT_W'(1);
    else if (acc_deq && o_data == tv && cnt > 0) cnt_next = cnt - CNT_W'(1);
    else if (acc_rep) begin
      case ({i_data == tv, o_data == tv})
        2'b10:   cnt_next = cnt + CNT_W'(1);
        2'b01:   cnt_next = (cnt > 0) ? cnt - CNT_W'(1) : cnt;
        default: cnt_next = cnt;
      endcase
    end
  end

  always_ff @(posedge i_CLK or negedge i_RSTn) begin
    if (!i_RSTn) cnt <= '0;
    else cnt <= cnt_next;
  end

  // The tracked asserts cannot see a sentinel head: neither can be tv, and all-ones passes
  // a_head_is_max.
  a_head_is_element : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      o_read_ready |-> head_is_element);

  // The head outranks everything resident.
  a_head_is_max : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      settled && o_read_ready && cnt > 0 |-> o_data >= tv);

  // The head is itself resident.
  a_head_present : assert property (@(posedge i_CLK) disable iff (!i_RSTn)
      settled && o_read_ready && cnt == 0 |-> o_data != tv);


  // Anti-vacuity cover set

  // An unreachable cover means an assumption over-constrains the design, and the proofs above
  // it say nothing; verdict.tcl fails the run.

  // A second reset is reachable. No `disable iff`: it would disable the cover during the very
  // reset it covers.
  c_reset_reasserted : cover property (@(posedge i_CLK)
      i_RSTn ##1 !i_RSTn ##1 i_RSTn);

  // Accepted commands, and the bounds of occupancy, counted on the model so they hold for a DUT
  // whose !o_write_ready never means full.
  generate
    if (ENQ_ENA) begin : g_enq_covers
      c_enqueue_fires : cover property (@(posedge i_CLK) disable iff (!i_RSTn) acc_enq);
    end
  endgenerate

  c_dequeue_fires : cover property (@(posedge i_CLK) disable iff (!i_RSTn) acc_deq);

  c_replace_fires : cover property (@(posedge i_CLK) disable iff (!i_RSTn) acc_rep);

  c_deq_from_full : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
      acc_deq && occ == OCC_W'(CAPACITY));

  c_replace_at_full : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
      acc_rep && occ == OCC_W'(CAPACITY));

  // Commands at the bounds the DUT must refuse or treat specially: without these the
  // refusal paths could be unreachable, and the occupancy asserts never meet a refused command.
  generate
    if (ENQ_ENA) begin : g_enq_at_full
      c_enq_at_full : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
          occ == OCC_W'(CAPACITY) && cmd_enqueue);
    end
  endgenerate

  c_deq_at_empty : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
      occ == 0 && cmd_dequeue);

  c_replace_at_empty : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
      occ == 0 && cmd_replace);

  // Two copies of the tracked value: a head tied with another element.
  c_tracked_two : cover property (@(posedge i_CLK) disable iff (!i_RSTn) cnt > 1);

  // The liveness asserts' antecedent: quiet, past the fill, with data resident.
  c_quiet_nonempty : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
      quiet && fill_done && occ != 0);

  // MAX_SETTLE is tight: one quiet cycle short of it, the readies can still disagree with the
  // model. A loose bound leaves this unreachable and fails the run.
  wire readies_exact = (o_read_ready == (occ != 0)) &&
                       (!HAS_FULL || o_write_ready == (occ != OCC_W'(CAPACITY)));
  generate
    if (MAX_SETTLE > 0) begin : g_settle_tight
      c_settle_tight : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
          fill_done && quiet_cnt == QW'(MAX_SETTLE - 1) && !readies_exact);

      // A command refused while the readies still lag the model: a refusal mid-settle.
      c_refused_busy : cover property (@(posedge i_CLK) disable iff (!i_RSTn)
          fill_done && !readies_exact && (i_wrt || i_read) && !(acc_enq || acc_deq || acc_rep));
    end
  endgenerate

endmodule

`default_nettype wire

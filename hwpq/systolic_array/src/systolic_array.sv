`default_nettype none

/*******************************************************************************
  Module Name: systolic_array
  Description: A priority queue implementation using a systolic array of an
               input buffer (IB) and output buffer (OB). New nodes shift
               through the IB, swapping bubble-sort style with adjacent OB
               nodes so higher-priority values migrate into the
               OB; dequeuing the OB head propagates a "bubble" back through
               the array to refill it.
  Parameters: QUEUE_SIZE - Maximum number of elements in the priority queue
              DATA_WIDTH - Bit width of the node's evaluation value (f)
  Inputs: i_CLK - System clock
          i_RSTn - Active-low reset signal
          i_wrt - Enqueue signal
          i_read - Dequeue signal
          i_data - Node data input
  Outputs: o_write_ready - High when the queue has room to accept a write
           o_read_ready - High when the queue holds data available to read
           o_data - Node data output (highest priority element)
  Constraints: MIN_VALUE ('0) is the reserved empty marker, never legal on
               i_data. Two of QUEUE_SIZE elements are held back as
               shift-chain margin, so the array holds QUEUE_SIZE-2.
               Both readies drop, for at most two cycles, while IB[0] cannot
               vacate. o_read_ready alone drops for the cycle after an accepted
               read or replace that leaves the queue non-empty; a write is
               still accepted there.
*******************************************************************************/

module systolic_array #(
    parameter int QUEUE_SIZE = 512,  // Size of the buffers (number of positions)
    parameter int DATA_WIDTH = 16  // Width of the node data (evaluation function value 'f')
) (
    input var logic                   i_CLK,
    input var logic                   i_RSTn,

    // Input
    input var logic                   i_wrt,   // Enqueue signal
    input var logic                   i_read,  // Dequeue signal
    input var logic [DATA_WIDTH-1:0]  i_data,  // Node data input

    // Output
    output var logic [DATA_WIDTH-1:0] o_data,    // Node data output
    output var logic                  o_write_ready, // High if the array can accept a write
    output var logic                  o_read_ready

);

  localparam int MIN_VALUE = 0;  // Represents the minimum value for a max-queue
  localparam int HALF_SIZE = QUEUE_SIZE / 2;

  // Input Buffer (IB) and Output Buffer (OB)
  logic   [DATA_WIDTH-1:0] IB                  [HALF_SIZE];
  logic   [DATA_WIDTH-1:0] OB                  [HALF_SIZE];

  // Registers to store comparison results
  logic                    IB_greater_than_OB     [HALF_SIZE];
  logic                    IB_greater_than_IB_next[HALF_SIZE-1];
  logic                    IB_greater_than_OB_next[HALF_SIZE-1];
  logic                    OB_next_greater_than_OB[HALF_SIZE-1];

  logic                    IB_shift               [HALF_SIZE-1];
  logic                    IB_shift_valid         [HALF_SIZE-1];

  logic                    OB_shift               [HALF_SIZE-1];
  logic                    OB_shift_valid         [HALF_SIZE-1];

  logic                    IB_shift_to_OB         [HALF_SIZE-1];
  logic                    IB_room                [HALF_SIZE-1];
   logic                   IB_zero_to_OB_one;

  logic                      dequeue_pending;
  logic     [DATA_WIDTH-1:0] next_ob_forecast;

  // OB[2], or empty when the output buffer ends at OB[1].
  logic     [DATA_WIDTH-1:0] ob_2;
  if (HALF_SIZE > 2) begin : g_ob_2
    assign ob_2 = OB[2];
  end else begin : g_no_ob_2
    assign ob_2 = MIN_VALUE;
  end

  // Control signals
  logic [$clog2(QUEUE_SIZE)-1:0] size;
  logic [$clog2(QUEUE_SIZE)-1:0] size_next;
  logic                    full;
  logic                    empty;
  

  assign full  = (size >= QUEUE_SIZE - 2);
  assign empty = (size <= 0);
  wire enq_ok  = i_wrt && !i_read && !full && o_write_ready;
  // Not gated on the readies: that would put the IB_room chain in series with the sort
  // network. A refused forward only holds the OB shift for a cycle; the writes stay gated.
  wire enq_fwd = i_wrt && !i_read && !full && (i_data > OB[1]);
  // A write is accepted this cycle. The sorting network must not act on a refused
  // write (inject i_data into IB[0], suppress its clear); gates mirror the datapath.
  wire writing_ib0 = enq_ok || (i_wrt && i_read && (o_read_ready || empty));
  // IB[0] can take a write this cycle. Both readies drop without it: replace writes IB[0] too.
  wire ib0_free = (IB[0] == MIN_VALUE) || IB_room[0];
  // Derived from `full` so the two thresholds cannot drift apart. Gating on a head
  // bubble is wrong here: the head need not refill on its own, and both readies wedge.
  assign o_write_ready = !full && ib0_free;
  assign o_read_ready = !empty && (o_data != MIN_VALUE) && !dequeue_pending && ib0_free;

  // Sequential logic
  always_ff @(posedge i_CLK or negedge i_RSTn) begin
    if (!i_RSTn) begin  // Reset
      size <= 0;
      dequeue_pending <= 1'b0;
      next_ob_forecast    <= MIN_VALUE;
      for (int i = 0; i < HALF_SIZE; i++) begin
        IB[i] <= MIN_VALUE;  // initialize IB to MIN_VALUE, since this is a max-queue
        OB[i] <= MIN_VALUE;  // initialize OB to MIN_VALUE, since this is a max-queue
      end
    end else begin

      // Dequeue operation
      if (i_read && !i_wrt && !empty && o_read_ready) begin
        OB[0] <= MIN_VALUE;  // pop the head of OB
      end

      // Enqueue operation
      if (enq_ok) begin
        // shifting OB, so we check i_data with OB[1] instead
        if (OB_shift[0] && OB_shift_valid[0]) begin
          if (i_data > OB[1]) begin
            OB[0] <= i_data;
          end else begin
            IB[0] <= i_data;
          end
        end else begin
          if (i_data > OB[0]) begin
            OB[0] <= i_data;
            IB[0] <= OB[0];
          end else begin
            IB[0] <= i_data;  // insert the new node at the head of IB
          end
        end
      end

      // Replace operation
      if (i_wrt && i_read && (o_read_ready || empty)) begin
        if (empty) begin
          OB[0] <= i_data;  // insert the new node at the head of OB
        end else begin
          if ((i_data > OB[1]) && (i_data > IB[1]) && (i_data > IB[0])) begin
            // we can forward i_data into OB[0]
            OB[0] <= i_data;
          end else begin
            IB[0] <= i_data;  // replace the head of IB
            OB[0] <= MIN_VALUE;  // pop the head of OB
          end
        end
      end

      // update size
      size <= size_next;

      // forecasting next value
      dequeue_pending <= i_read && o_read_ready;
      next_ob_forecast <= (IB[0] < OB[1]) ? OB[1] : IB[0];

      if (IB_zero_to_OB_one && (OB_shift_valid[0] && OB_shift[0]) && !enq_fwd) begin
        OB[1] <= IB[0];
        if (!writing_ib0 || (writing_ib0 && i_read && (i_data > OB[1]) && !IB_greater_than_OB_next[0]) || (writing_ib0 && !full && o_write_ready && OB_shift[0] && OB_shift_valid[0] && (i_data > OB[1]))) begin
          IB[0] <= 0;
        end
      end

      // Sorting logic
      for (int i = 0; i < HALF_SIZE; i++) begin  // Iterate through each element
        priority case (1'b1)
        // if we are inserting into the front of OB, we do not do the shift anymore
          (i < HALF_SIZE-1) && OB_shift[i] && OB_shift_valid[i]
          && !(i > 0 && IB_zero_to_OB_one && (OB_shift_valid[0] && OB_shift[0]) && !enq_fwd)
          && !enq_fwd: begin
            OB[i] <= OB[i+1]; 
            if (!(i == 0 && IB_zero_to_OB_one && (OB_shift_valid[0] && OB_shift[0])) && (i == (HALF_SIZE - 2) || !OB_shift_valid[i+1] || !IB_shift_to_OB[i+1] || !OB_shift[i+1] || (OB[i+2] == 0))) OB[i+1] <= MIN_VALUE;
          end
          default: begin
          end
        endcase

        priority case (1'b1)
          (i < HALF_SIZE-1) && IB_shift[i] && IB_shift_valid[i] &&
          !(IB_zero_to_OB_one && (OB_shift_valid[0] && OB_shift[0])) &&
          !(!dequeue_pending && OB_shift[i] && OB_shift_valid[i] && (i < HALF_SIZE - 2) && enq_ok && IB_greater_than_OB_next[i+1])
          : begin
            // We slide this value down
            IB[i+1] <= IB[i];
            if (((i == 0 && !writing_ib0) 
            || (i > 0 && (!IB_shift_valid[i-1] || (IB_shift_to_OB[i-1] && !enq_fwd))) 
            || (i == 0 && writing_ib0 && i_read && (i_data > OB[1]) && !IB_greater_than_OB_next[0])
            || (i > 0 && !IB_shift[i-1] && !IB_greater_than_OB_next[i-1])
            || (i == 0 && writing_ib0 && !full && o_write_ready && OB_shift[0] && OB_shift_valid[0] && (i_data > OB[1])))
            && !(i>0 && IB_zero_to_OB_one && (OB_shift_valid[0] && OB_shift[0]) && IB_greater_than_OB_next[i-1]))
            IB[i] <= MIN_VALUE;
          end
          default: begin
          end
        endcase

        priority case (1'b1)
          (i < HALF_SIZE-1) && OB_next_greater_than_OB[i] && !OB_shift_valid[i] && !IB_greater_than_OB[i]
          && (i > 0 && !IB_greater_than_OB_next[i-1]): begin
            // If we cannot shift, we can swap
            OB[i+1] <= OB[i];
            OB[i] <= OB[i+1];
          end

          // if we are inserting to the front of OB we want to prevent any IB->OB shifts
          (i < HALF_SIZE-1) && IB_shift_to_OB[i] 
          && !(IB_zero_to_OB_one && (OB_shift_valid[0] && OB_shift[0]))
          && !enq_fwd: begin
            // if OB is shifting while we want to swap in, we can just swap down instead
            OB[i] <= IB[i];
            if (i > 0 && !(IB_shift[i-1] && IB_shift_valid[i-1])) IB[i] <= MIN_VALUE;
          end

          IB_greater_than_OB[i] && !(i < (HALF_SIZE-1) && OB_shift[i] && OB_shift_valid[i]): begin
            if (!(enq_ok && (i_data < OB[0]) && (i == 0))) IB[i] <=  OB[i];
            OB[i] <=  IB[i];
          end

          (i < HALF_SIZE-1) &&  IB_greater_than_OB_next[i] && (!IB_greater_than_OB[i+1])
          && ((IB[i+1] == 0) || (i+1 < HALF_SIZE-1 && IB_greater_than_OB_next[i+1]) 
          || (i+1 < HALF_SIZE-1 &&IB_shift[i+1]))
          && (IB_shift_valid[i] || (i+1 < HALF_SIZE-1 && IB_shift_valid[i+1]))
          && !(IB_zero_to_OB_one && (OB_shift_valid[0] && OB_shift[0])): begin
            // Move IB[i] to OB[i+1], and move OB[i+1] to IB[i+1]
            OB[i+1] <= IB[i];
            IB[i+1] <= OB[i+1];
            // if we are also writing this cycle, we need to replace the value with i_data or OB[0] is i_data > OB[0]
            // unless the value we are replacing with is being forwarded to OB[0]...
            if (i == 0 && writing_ib0) begin
              if (i_data > OB[0] && !i_read) begin
                IB[i] <= OB[0];
              end else begin
                IB[i] <= i_data;
              end
            end
            if ((i > 0 && (IB_shift_to_OB[i-1] && !enq_fwd 
            || (IB_greater_than_OB[i-1] && (i-1 != 0)))) || (i == 0 && !writing_ib0)) begin
              IB[i] <= MIN_VALUE;
            end
            if (i == 0 && i_wrt && i_read && o_read_ready && (i_data > OB[1]) && (i_data > IB[1]) && (i_data > IB[0])) begin
              IB[i] <= MIN_VALUE;
            end
            if ((i > 0) && (IB_shift[i-1] && IB_shift_valid[i-1] && (i > 0) && (IB[i-1] == MIN_VALUE) && !(IB_greater_than_OB[i-1]) && !(IB_greater_than_OB_next[i-1]))) begin
              IB[i] <= MIN_VALUE;
            end
          end

          (i < HALF_SIZE-1) && IB_greater_than_OB_next[i] && !IB_shift_valid[i] && !IB_greater_than_OB[i+1]: begin
            // If we cannot shift, we can swap
            IB[i] <= OB[i+1];
            OB[i+1] <= IB[i];
          end

          (i < HALF_SIZE-1) && IB_greater_than_IB_next[i] && !IB_shift_valid[i]
          && ((i == (HALF_SIZE - 2)) || (!IB_greater_than_IB_next[i+1] && !IB_greater_than_OB_next[i+1]))
          && (!IB_greater_than_OB[i+1]): begin
            // If we cannot shift, we can swap
            IB[i] <= IB[i+1];
            IB[i+1] <= IB[i];
          end

          default: begin
          end
        endcase
      end
    end
  end

  // In its own block: OB_shift_valid derives from it and feeds the comparisons below, and one
  // block writing the first and reading the second is a loop to a simulator.
  always_comb begin : compute_ob_shift
    for (int i=0; i<HALF_SIZE-1;i++) begin
      OB_shift[i] = (OB[i+1] >= IB[i]) && (OB[i+1] >= IB[i+1]) && (OB[i+1] != MIN_VALUE);
    end
  end

  // Combinational logic
  always_comb begin
    o_data = dequeue_pending ? next_ob_forecast : OB[0];

    IB_zero_to_OB_one = IB[0] > ob_2 && IB[0] < OB[1] && IB[0] > IB[1];

    // comparsion results
    for (int i = 0; i < HALF_SIZE; i++) begin
      // IB_greater_than_OB should not happen at the front of the array
      IB_greater_than_OB[i] = (IB[i] > OB[i]);
    end
    for (int i = 0; i < HALF_SIZE - 1; i++) begin
      IB_greater_than_OB_next[i] = IB[i] > OB[i+1];
      IB_greater_than_IB_next[i] = IB[i] > IB[i+1];
      OB_next_greater_than_OB[i] = OB[i+1] > OB[i];
      // Mirror the head-forward suppression of the IB->OB move: IB_shift_valid relies on it.
      IB_shift_to_OB[i] = IB_greater_than_OB_next[i] && (i > 0 && OB_shift[i-1] && OB_shift_valid[i-1])
                          && !enq_fwd;
    end

    for (int i=HALF_SIZE-2; i >= 0; i--) begin
      IB_shift[i] = (i < (HALF_SIZE-2) && (IB_greater_than_OB_next[i+1] || IB_greater_than_IB_next[i+1])) 
      || ((IB[i] <= OB[i]) && (IB[i] <= OB[i+1]) && (IB[i] != MIN_VALUE)) 
      || ((OB[i] == 0) && (i == 0) && (IB[i] <= OB[i+1]))
      ;
    end
  end

  always_comb begin : compute_size_next
    if (enq_ok) begin
      size_next = size + 1;
    end else if (!i_wrt && i_read && o_read_ready) begin
      size_next = size - 1;
    end else if (i_wrt && i_read && !full && !empty) begin
      size_next = size;
    end else if (i_wrt && i_read && full && !empty) begin
      size_next = size;
    end else if (i_wrt && i_read && !full && empty) begin
      size_next = size + 1;
    end else begin
      size_next = size;
    end
  end

  // Shift lookahead: whether a slot can move this cycle depends on every slot between it and the
  // nearest hole. Each chain is x[k] = g[k] | (p[k] & x[k-1]), computed on an adder's carries.
  localparam int LINKS = HALF_SIZE - 1;

  // The carry into bit k+1 of (g|p) + g is x[k]. p[0] must be 0.
  function automatic logic [LINKS-1:0] carry_scan(input logic [LINKS-1:0] g,
                                                  input logic [LINKS-1:0] p);
    logic [LINKS:0] a, b, c;
    a = {1'b0, g | p};
    b = {1'b0, g};
    c = (a + b) ^ a ^ b;
    return c[LINKS:1];
  endfunction

  logic [LINKS-1:0] ob_g, ob_p, ob_x;        // link k is slot k
  logic [LINKS-1:0] ib_g, room_g, ib_p;      // link k is slot LINKS-1-k: these run from the tail
  logic [LINKS-1:0] ib_x, room_x;

  // An OB slot moves toward the head when a hole is ahead of it.
  assign ob_g[0] = OB[0] == MIN_VALUE;
  assign ob_p[0] = 1'b0;
  assign ib_g[0]   = IB[HALF_SIZE-1] == MIN_VALUE;
  assign room_g[0] = IB[HALF_SIZE-1] == MIN_VALUE;
  assign ib_p[0]   = 1'b0;
  for (genvar i = 1; i < LINKS; i++) begin : g_ob_links
    assign ob_g[i] = (OB[i-1] == MIN_VALUE) && OB_shift[i-1];
    assign ob_p[i] = OB_shift[i-1];
  end

  // An IB slot moves toward the tail when there is room behind it. IB_room leaves out the
  // input-dependent head-forward term, so the readies depend on state only: an IB->OB move
  // counts only while OB[0] shifts, where a forwarded write lands in OB[0].
  for (genvar i = 0; i < LINKS - 1; i++) begin : g_ib_links
    wire ob_moves = OB_shift[i] && OB_shift_valid[i];
    wire hole     = IB[i+1] == MIN_VALUE;
    wire free     = !((IB_greater_than_OB[i+1] || IB_greater_than_OB[i]) && !ob_moves);
    assign ib_p[LINKS-1-i]   = free;
    assign ib_g[LINKS-1-i]   = free && (hole || IB_shift_to_OB[i+1]);
    assign room_g[LINKS-1-i] = free && (hole || (IB_greater_than_OB_next[i+1] && ob_moves
                                                 && OB_shift[0] && OB_shift_valid[0]));
  end

  assign ob_x   = carry_scan(ob_g, ob_p);
  assign ib_x   = carry_scan(ib_g, ib_p);
  assign room_x = carry_scan(room_g, ib_p);
  for (genvar i = 0; i < LINKS; i++) begin : g_lookahead
    assign OB_shift_valid[i] = ob_x[i];
    assign IB_shift_valid[i] = ib_x[LINKS-1-i];
    assign IB_room[i]        = room_x[LINKS-1-i];
  end

endmodule
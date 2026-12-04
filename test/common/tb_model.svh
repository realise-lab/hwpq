// Reference model for the shared testbench: the expected queue, held sorted, head first.

logic [DATA_WIDTH-1:0] ref_queue [$:QUEUE_SIZE-1];
int                    ref_queue_size = 0;

// Is the readies-vs-model check in force? An ENQ_ENA=0 DUT boots physically full
// of '1 placeholders while size resets to 0, and o_read_ready is gated on the
// head not being one, so !o_read_ready and a non-empty model coexist legitimately
// until the fill completes. Formal scopes the same window with ASSUME_FILL_FIRST.
// Enqueue-capable builds never seat a placeholder, so it is always set.
bit fill_complete = 0;

logic [DATA_WIDTH-1:0] ref_queue_prev [$:QUEUE_SIZE-1];
int                    ref_queue_prev_size = 0;

logic [DATA_WIDTH-1:0] o_data_prev;

//  Reference-model helpers

// Insertion sort: linear when one element is out of place, as after every single command.
task automatic rsort();  // descending: ref_queue[0] is the max (head)
  logic [DATA_WIDTH-1:0] v;
  int j;
  for (int i = 1; i < ref_queue_size; i++) begin
    v = ref_queue[i];
    for (j = i - 1; j >= 0 && ref_queue[j] < v; j--) ref_queue[j+1] = ref_queue[j];
    ref_queue[j+1] = v;
  end
endtask

// After a reset the model holds nothing in BOTH builds: an ENQ_ENA=0 DUT boots
// physically full of '1 placeholders but logically empty.
task automatic model_reset();
  begin
    ref_queue      = {};
    ref_queue_size = 0;
  end
endtask

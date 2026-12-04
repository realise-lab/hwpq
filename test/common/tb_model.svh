// Reference model for the shared testbench: the expected queue, held sorted, head first.

logic [DATA_WIDTH-1:0] ref_queue [$:QUEUE_SIZE-1];
int                    ref_queue_size = 0;

// '1 placeholders still resident. An ENQ_ENA=0 DUT boots physically full of them while logically
// empty; each replace evicts one, and o_read_ready stays low while any remain, gated on the head.
int placeholders = ENQ_ENA ? 0 : QUEUE_SIZE;

// The readies are checked against the model only once no placeholder is resident.
function automatic bit fill_complete();
  return placeholders == 0;
endfunction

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
    placeholders   = ENQ_ENA ? 0 : QUEUE_SIZE;
  end
endtask

task automatic model_push(input logic [DATA_WIDTH-1:0] value);
  ref_queue[ref_queue_size] = value;
  ref_queue_size++;
  rsort();
endtask

task automatic model_pop();
  for (int i = 0; i < ref_queue_size - 1; i++) ref_queue[i] = ref_queue[i+1];
  ref_queue[ref_queue_size-1] = '0;
  ref_queue_size--;
endtask

// Pop the head and push the value. The head is a placeholder while any remain, and on an empty
// queue there is nothing to pop, so both of those cases are a plain insert.
task automatic model_replace(input logic [DATA_WIDTH-1:0] value);
  if (placeholders > 0) placeholders--;
  else if (ref_queue_size > 0) model_pop();
  model_push(value);
endtask

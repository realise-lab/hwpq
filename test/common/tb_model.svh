// Reference model: an untimed priority queue, changed once per accepted command.

// Held head first. Unbounded, so an over-acceptance shows rather than being dropped.
logic [DATA_WIDTH-1:0] mdl_q [$];

// '1 placeholders still resident: a replace-only build boots holding QUEUE_SIZE of them.
int mdl_placeholders;

task automatic mdl_reset();
  mdl_q = {};
  mdl_placeholders = ENQ_ENA ? 0 : QUEUE_SIZE;
endtask

function automatic int mdl_size();
  return mdl_q.size();
endfunction

function automatic bit mdl_empty();
  return mdl_q.size() == 0;
endfunction

function automatic bit mdl_full();
  return mdl_q.size() >= CAPACITY;
endfunction

function automatic logic [DATA_WIDTH-1:0] mdl_head();
  return mdl_empty() ? '0 : mdl_q[0];
endfunction

task automatic mdl_push(input logic [DATA_WIDTH-1:0] v);
  int i;
  i = 0;
  while (i < mdl_q.size() && mdl_q[i] >= v) i++;
  mdl_q.insert(i, v);
endtask

task automatic mdl_pop();
  if (!mdl_empty()) mdl_q.delete(0);
endtask

// A replace evicts a placeholder while any remain, else the head if there is one, then inserts.
task automatic mdl_apply(input op_t op, input logic [DATA_WIDTH-1:0] v);
  case (op)
    OP_ENQ: mdl_push(v);
    OP_DEQ: mdl_pop();
    OP_REP: begin
      if (mdl_placeholders > 0) mdl_placeholders--;
      else                      mdl_pop();
      mdl_push(v);
    end
    default: ;
  endcase
endtask

# Simulation testbench

One testbench body, shared by every architecture through a thin per-module shim in
`hwpq/<arch>/test/`. The shim contract is documented in the header of
`common/hwpq_tb_common.svh`.

## Running

```bash
test/run_all_sims.sh                 # every testbench at its default size
test/run_all_sims.sh --grid          # also each one at its smallest legal size, a large size and other widths
test/run_all_sims.sh --list-only     # write each testbench's file list and print the paths
test/run_all_sims.sh --jobs 4        # four testbenches at a time, each one's output printed whole
test/run_sim.sh <module_dir> <tb_file> <top_module> ["-DNAME=VALUE ..."] [+seed=<n>] [+ops=<n>]
```

`run_sim.sh` writes `build/<top>/files.f` (in a subfolder named for the defines, if any), a
standard file list any SystemVerilog simulator reads with `-f`, and compiles it with Icarus
Verilog. A run passes only if it exits 0; its log also ends in `RESULT: PASS` or `RESULT: FAIL`.
Every random draw comes from the testbench's own generator, so `+seed=<n>` replays the same run
on any simulator. `+ops=<n>` sets the commands per traffic stream. A shim's size comes from
`TB_QUEUE_SIZE` and `TB_DATA_WIDTH`.

## Structure

The testbench treats the DUT as a black box with a contract. Stimulus sees only the pins and
the shim's parameters; one observer decides what happened.

```
tests -> op_* -> drv_* -> pins -> DUT -> pins -> monitor -> mdl_* (its only writer)
                                                    |-> chk_*  (assert)
                                                    `-> cov_*  (count)
```

| File | Role |
|---|---|
| `common/hwpq_tb_common.svh` | Shim contract, pins, clock, `` `CHECK``, the op names, the test order |
| `common/tb_model.svh` | The expected queue, untimed: sorted, head first, with the replace-only placeholders |
| `common/tb_checks.svh` | Assertions against the model, called by the monitor |
| `common/tb_coverage.svh` | Coverage bins, counted by the monitor |
| `common/tb_monitor.svh` | Every edge: decides from the pins what was accepted, checks, counts, updates the model |
| `common/tb_driver.svh` | The pins: drive, send with patience, idle, reset |
| `common/tb_ops.svh` | Operations from driver calls: random values, weighted picks, streams, fill, drain |
| `common/tb_tests.svh` | The scenarios, from operations |

A command is held until an edge at which the readies allowed it, or until its patience runs
out, then withdrawn: a refused command must have no effect, so withdrawing it is legal. The
monitor applies the spec's acceptance rule at every edge and checks:

- a high ready is honest, and the head is correct while `o_read_ready` is high;
- `TB_MAX_SETTLE` quiet edges after a reset or an accepted command, the readies say exactly
  what the model holds (a stall past the bound fails; a command timing out does not);
- once per rest, an empty queue reads `'0`; at the first idle edge after each command, the
  shim's `TB_CHECK_INTERNAL` holds;
- the readies change only just after a posedge or in reset.

Every element is checked when it reaches the head, so a drain checks the whole sequence. The run
fails if a coverage bin stays at zero, unless the shim declares it unreachable in
`TB_UNREACHABLE`, or if a declared bin is hit. The settle report shows how tight
`TB_MAX_SETTLE` runs.

## Extending

- **An architecture.** Copy a similar shim: parameters, the DUT, `TB_MAX_SETTLE` as a formula
  over the parameters, and the overrides it needs. Add it to `run_all_sims.sh`, with grid
  entries. The coverage and settle reports show what to declare.
- **A scenario.** A `test_` task in `tb_tests.svh` from `op_` and `drv_` calls, called from the
  `initial` block in `hwpq_tb_common.svh`. Tests never check: the monitor does.
- **A check.** True at every edge or every rest: `tb_checks.svh`, called from the monitor. About
  one design's internals: its shim, through `TB_CHECK_INTERNAL`. Fail through `` `CHECK``.
- **A coverage bin.** In `tb_coverage.svh`: an index, a name in `cov_name`, a condition in
  `cov_sample`, and `COV_N`. Run every testbench and declare where it is unreachable.

The driver changes command pins only at negedges; the monitor samples at the posedge. Names
carry their layer as a prefix (`drv_`, `op_`, `test_`, `mon_`, `mdl_`, `chk_`, `cov_`), and only
the monitor, checks and coverage read the model. Variables and parameters must be declared above
their first use, in include order; tasks and functions need not be. The body stays within what
Icarus Verilog 12 accepts: no classes, covergroups or interfaces.

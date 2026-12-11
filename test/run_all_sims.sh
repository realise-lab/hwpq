#!/usr/bin/env bash
#
# Run every testbench in the suite
# Usage: test/run_all_sims.sh [--grid] [--list-only] [--jobs N]
#   --grid       also run each testbench at its smallest legal size, a large size and other widths
#   --list-only  write each testbench's file list and print the paths; run nothing
#   --jobs N     run N testbenches at a time; each one's output is printed whole, in order
#
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

LIST_ONLY=()
GRID=0
JOBS=1
while [ $# -gt 0 ]; do
  case "$1" in
    --list-only) LIST_ONLY=(--list-only) ;;
    --grid)      GRID=1 ;;
    --jobs)      JOBS="${2:-}"; shift ;;
    --jobs=*)    JOBS="${1#--jobs=}" ;;
    *)           echo "unknown option: $1"; exit 1 ;;
  esac
  shift
done
case "${JOBS}" in
  ''|*[!0-9]*|0) echo "--jobs needs a positive integer"; exit 1 ;;
esac

# module_dir | testbench_file | top_module [| defines]
#
# Each entry is a thin shim that `includes test/common/hwpq_tb_common.svh. hybrid_tree is
# omitted: its RTL does not compile under iverilog.
TESTS=(
  # Enqueue-enabled runs
  "register_array|hwpq/register_array/test/register_array_tb.sv|register_array_tb"
  "register_array_pipelined|hwpq/register_array_pipelined/test/register_array_pipelined_tb.sv|register_array_pipelined_tb"
  "register_tree|hwpq/register_tree/test/register_tree_tb.sv|register_tree_tb"
  "register_tree_pipelined|hwpq/register_tree_pipelined/test/register_tree_pipelined_tb.sv|register_tree_pipelined_tb"
  "systolic_array|hwpq/systolic_array/test/systolic_array_tb.sv|systolic_array_tb"
  "bram_tree|hwpq/bram_tree/test/bram_tree_tb.sv|bram_tree_tb"
  # Replace-only (ENQ_ENA=0) runs: second sim of the same DUT
  "register_array|hwpq/register_array/test/register_array_enq0_tb.sv|register_array_enq0_tb"
  "register_array_pipelined|hwpq/register_array_pipelined/test/register_array_pipelined_enq0_tb.sv|register_array_pipelined_enq0_tb"
  "register_tree|hwpq/register_tree/test/register_tree_enq0_tb.sv|register_tree_enq0_tb"
  "register_tree_pipelined|hwpq/register_tree_pipelined/test/register_tree_pipelined_enq0_tb.sv|register_tree_pipelined_enq0_tb"
  # bram_tree_pipelined has no enqueue path -> replace-only only
  "bram_tree_pipelined|hwpq/bram_tree_pipelined/test/bram_tree_pipelined_tb.sv|bram_tree_pipelined_tb"
  # Sized by defines: the default build is too large to simulate. A tree count that is not a
  # power of two exercises the rotation's modular wrap and the max tree's padded leaves.
  "hybrid_systolic_bram_heap|hwpq/hybrid_systolic_bram_heap/test/hybrid_systolic_heap_tb.sv|hybrid_systolic_heap_tb|-DHYBRID_TREE_COUNT=5 -DHYBRID_BRAM_TREE_QUEUE_SIZE=15 -DHYBRID_DATA_WIDTH=16"
)

# The size grid: each entry reruns a testbench above with other sizes. QUEUE_SIZE is even for the
# arrays and 2^k - 1 for the trees.
GRID_TESTS=(
  "register_array|hwpq/register_array/test/register_array_tb.sv|register_array_tb|-DTB_QUEUE_SIZE=2"
  "register_array|hwpq/register_array/test/register_array_tb.sv|register_array_tb|-DTB_QUEUE_SIZE=512 -DTB_DATA_WIDTH=128"
  "register_array|hwpq/register_array/test/register_array_enq0_tb.sv|register_array_enq0_tb|-DTB_QUEUE_SIZE=2"
  "register_array_pipelined|hwpq/register_array_pipelined/test/register_array_pipelined_tb.sv|register_array_pipelined_tb|-DTB_QUEUE_SIZE=2"
  "register_array_pipelined|hwpq/register_array_pipelined/test/register_array_pipelined_tb.sv|register_array_pipelined_tb|-DTB_QUEUE_SIZE=256"
  "register_array_pipelined|hwpq/register_array_pipelined/test/register_array_pipelined_enq0_tb.sv|register_array_pipelined_enq0_tb|-DTB_QUEUE_SIZE=2"
  "register_tree|hwpq/register_tree/test/register_tree_tb.sv|register_tree_tb|-DTB_QUEUE_SIZE=3"
  "register_tree|hwpq/register_tree/test/register_tree_tb.sv|register_tree_tb|-DTB_QUEUE_SIZE=127 -DTB_DATA_WIDTH=4"
  "register_tree|hwpq/register_tree/test/register_tree_enq0_tb.sv|register_tree_enq0_tb|-DTB_QUEUE_SIZE=3"
  "register_tree|hwpq/register_tree/test/register_tree_enq0_tb.sv|register_tree_enq0_tb|-DTB_QUEUE_SIZE=127"
  "register_tree_pipelined|hwpq/register_tree_pipelined/test/register_tree_pipelined_tb.sv|register_tree_pipelined_tb|-DTB_QUEUE_SIZE=3"
  "register_tree_pipelined|hwpq/register_tree_pipelined/test/register_tree_pipelined_tb.sv|register_tree_pipelined_tb|-DTB_QUEUE_SIZE=127"
  "register_tree_pipelined|hwpq/register_tree_pipelined/test/register_tree_pipelined_enq0_tb.sv|register_tree_pipelined_enq0_tb|-DTB_QUEUE_SIZE=3"
  "systolic_array|hwpq/systolic_array/test/systolic_array_tb.sv|systolic_array_tb|-DTB_QUEUE_SIZE=4"
  "systolic_array|hwpq/systolic_array/test/systolic_array_tb.sv|systolic_array_tb|-DTB_QUEUE_SIZE=64 -DTB_DATA_WIDTH=128"
  "bram_tree|hwpq/bram_tree/test/bram_tree_tb.sv|bram_tree_tb|-DTB_QUEUE_SIZE=3"
  "bram_tree|hwpq/bram_tree/test/bram_tree_tb.sv|bram_tree_tb|-DTB_QUEUE_SIZE=255"
  "bram_tree|hwpq/bram_tree/test/bram_tree_tb.sv|bram_tree_tb|-DTB_QUEUE_SIZE=63 -DTB_DATA_WIDTH=4"
  "bram_tree_pipelined|hwpq/bram_tree_pipelined/test/bram_tree_pipelined_tb.sv|bram_tree_pipelined_tb|-DTB_QUEUE_SIZE=7"
  "bram_tree_pipelined|hwpq/bram_tree_pipelined/test/bram_tree_pipelined_tb.sv|bram_tree_pipelined_tb|-DTB_QUEUE_SIZE=63"
  "hybrid_systolic_bram_heap|hwpq/hybrid_systolic_bram_heap/test/hybrid_systolic_heap_tb.sv|hybrid_systolic_heap_tb|-DHYBRID_TREE_COUNT=3 -DHYBRID_BRAM_TREE_QUEUE_SIZE=7 -DHYBRID_SYSTOLIC_QUEUE_SIZE=8 -DHYBRID_DATA_WIDTH=8"
  "hybrid_systolic_bram_heap|hwpq/hybrid_systolic_bram_heap/test/hybrid_systolic_heap_tb.sv|hybrid_systolic_heap_tb|-DHYBRID_TREE_COUNT=11 -DHYBRID_BRAM_TREE_QUEUE_SIZE=31 -DHYBRID_DATA_WIDTH=16"
  "hybrid_systolic_bram_heap|hwpq/hybrid_systolic_bram_heap/test/hybrid_systolic_heap_tb.sv|hybrid_systolic_heap_tb|-DHYBRID_TREE_COUNT=11 -DHYBRID_BRAM_TREE_QUEUE_SIZE=31 -DHYBRID_DATA_WIDTH=16 -DHYBRID_GEN_W=1"
  "hybrid_systolic_bram_heap|hwpq/hybrid_systolic_bram_heap/test/hybrid_systolic_heap_tb.sv|hybrid_systolic_heap_tb|-DHYBRID_TREE_COUNT=3 -DHYBRID_BRAM_TREE_QUEUE_SIZE=7 -DHYBRID_SYSTOLIC_QUEUE_SIZE=6 -DHYBRID_DATA_WIDTH=8 -DHYBRID_GEN_W=1"
)
[ "${GRID}" -eq 1 ] && TESTS+=("${GRID_TESTS[@]}")

declare -a RESULTS=()
overall_status=0

if [ ${#LIST_ONLY[@]} -gt 0 ]; then
  for entry in "${TESTS[@]}"; do
    IFS='|' read -r module tb top flags <<< "$entry"
    "${SCRIPT_DIR}/run_sim.sh" --list-only "${module}" "${tb}" "${top}" "${flags}" || overall_status=1
  done
  exit "${overall_status}"
fi

run_entry() {
  local module tb top flags
  IFS='|' read -r module tb top flags <<< "$1"
  echo "#############################################################"
  echo "# ${module}  (${tb})"
  echo "#############################################################"
  "${SCRIPT_DIR}/run_sim.sh" "${module}" "${tb}" "${top}" "${flags}"
}

# One exit status per entry; with --jobs above 1, one log per entry, printed once all are done.
LOGS="$(dirname "${SCRIPT_DIR}")/build/run_all_sims"
mkdir -p "${LOGS}"
rm -f "${LOGS}"/*.log "${LOGS}"/*.rc
for i in "${!TESTS[@]}"; do
  if [ "${JOBS}" -eq 1 ]; then
    run_entry "${TESTS[$i]}"
    echo $? > "${LOGS}/${i}.rc"
    echo
  else
    while [ "$(jobs -rp | wc -l)" -ge "${JOBS}" ]; do wait -n; done
    ( run_entry "${TESTS[$i]}" > "${LOGS}/${i}.log" 2>&1; echo $? > "${LOGS}/${i}.rc" ) &
  fi
done
wait

for i in "${!TESTS[@]}"; do
  IFS='|' read -r module tb top flags <<< "${TESTS[$i]}"
  if [ "${JOBS}" -gt 1 ]; then
    cat "${LOGS}/${i}.log"
    echo
  fi
  if [ "$(cat "${LOGS}/${i}.rc" 2>/dev/null)" = 0 ]; then
    RESULTS+=("PASS  ${module}  ${tb}${flags:+  ${flags}}")
  else
    RESULTS+=("FAIL  ${module}  ${tb}${flags:+  ${flags}}")
    overall_status=1
  fi
done

echo "============================================================"
echo "Summary"
echo "============================================================"
printf '%s\n' "${RESULTS[@]}"

exit "${overall_status}"

#!/usr/bin/env bash
#
# Compile and run one testbench with Icarus Verilog, from a file list any SystemVerilog
# simulator accepts with -f: build/<top_module>/files.f, absolute paths, packages first.
#
# Usage: test/run_sim.sh [--list-only] <module_dir> <testbench_file> <top_module> [<defines>]
#                        [+plusarg ...]
#   --list-only       write the file list, print its path, and stop
#   <module_dir>      name under hwpq/ (e.g. register_tree)
#   <testbench_file>  path to the testbench .sv, relative to the repo root
#                     (e.g. hwpq/register_tree/test/register_tree_tb.sv)
#   <top_module>      top-level module name declared in the testbench (e.g. register_tree_tb)
#   <defines>         optional, word-split, each -DNAME or -DNAME=VALUE (e.g. -DHYBRID_TREE_COUNT=2)
#   +plusarg          passed to the simulation
#
# Runs from any working directory: paths are resolved against the repo root, not $PWD.
#
set -eu

LIST_ONLY=0
if [ "${1:-}" = "--list-only" ]; then
  LIST_ONLY=1
  shift
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "${SCRIPT_DIR}")"
cd "${ROOT}"

MODULE="$1"
TB="$2"
TOP="$3"
read -r -a DEFINES <<< "${4:-}"
PLUSARGS=("${@:5}")

SRC_DIR="hwpq/${MODULE}/src"
# Keyed by top module, and by the defines when there are any, so no two runs share a directory.
# Letters, digits, '.', '-' and '_' only: a file-list path holding '=' or ',' is misread.
BUILD="build/${TOP}"
if [ "${#DEFINES[@]}" -gt 0 ]; then
  BUILD="${BUILD}/$(printf '%s' "${DEFINES[*]}" | sed 's/-D//g; s/=/-/g; s/ /./g; s/[^A-Za-z0-9._-]/_/g')"
fi
LIST="${BUILD}/files.f"
LOG="${BUILD}/sim.log"
mkdir -p "${BUILD}"

shopt -s nullglob
ALL_FILES=("${SRC_DIR}"/*.sv)

if [ "${#ALL_FILES[@]}" -eq 0 ]; then
  echo "::error::${MODULE}: no .sv sources found in ${SRC_DIR}"
  exit 1
fi

for d in ${DEFINES[@]+"${DEFINES[@]}"}; do
  case "$d" in
    -D?*) ;;
    *) echo "::error::${MODULE}: '$d' is not a -DNAME[=VALUE] define"; exit 1 ;;
  esac
done

# A file that imports a package must come after it.
is_pkg() { grep -qE '^[[:space:]]*package[[:space:]]' "$1"; }
{
  echo "+incdir+${SCRIPT_DIR}/common"
  for d in ${DEFINES[@]+"${DEFINES[@]}"}; do echo "+define+${d#-D}"; done
  for f in "${ALL_FILES[@]}"; do is_pkg "$f" && echo "${ROOT}/$f"; done
  for f in "${ALL_FILES[@]}"; do is_pkg "$f" || echo "${ROOT}/$f"; done
  echo "${ROOT}/${TB}"
} > "${LIST}"

if [ "${LIST_ONLY}" -eq 1 ]; then
  echo "${ROOT}/${LIST}"
  exit 0
fi

echo "==> Compiling ${MODULE} (top: ${TOP})"
iverilog -g2012 -Wall -s "${TOP}" -o "${BUILD}/sim.vvp" -c "${LIST}"

echo "==> Running ${MODULE}"
set +e
vvp "${BUILD}/sim.vvp" ${PLUSARGS[@]+"${PLUSARGS[@]}"} | tee "${LOG}"
status="${PIPESTATUS[0]}"
set -e

echo "==> Checking results for ${MODULE}"

if [ "${status}" -ne 0 ]; then
  echo "::error::${MODULE}: testbench exited with status ${status}"
  status=1
fi

if [ "${status}" -eq 0 ]; then
  echo "PASS: ${MODULE}"
else
  echo "FAIL: ${MODULE}"
fi
exit "${status}"

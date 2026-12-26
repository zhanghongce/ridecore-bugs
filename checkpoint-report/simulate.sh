#!/usr/bin/env bash
# Usage: ./simulate.sh [path-to-upstream-ridecore]
# Exit 0 only when the control passes and the known failure is reproduced.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
revision=200c6a663e01cb2231004bb2543e7ce8b1c92cca
build="$here/../tmp/checkpoint-repro"
if (( $# > 1 )); then
  echo "Usage: $0 [path-to-upstream-ridecore]" >&2
  exit 2
fi
mkdir -p "$build"
export TMPDIR="$build"

root=${1:-"$here/../tmp/upstream-$revision"}
if (( $# == 0 )) && [[ ! -f "$root/src/fpga/topsim.v" ]]; then
  # Recreate the snapshot from history without changing the working tree.
  echo "Extracting upstream $revision from the local Ridecore repository"
  git -C "$here/../../ridecore" archive "$revision" src/fpga | tar -x -C "$build"
  root="$build"
fi
if [[ ! -f "$root/src/fpga/topsim.v" ]]; then
  echo "Missing $root/src/fpga/topsim.v. Supply the upstream repository root." >&2
  exit 2
fi
src=$(cd -- "$root/src/fpga" && pwd)
echo "RTL directory: $src"
cd "$build"
echo "Build and logs: $PWD"

# Use upstream topsim.v, which provides the simulation version of top.
files=()
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v) continue;; esac
  files+=("$f")
done
echo "Compiling repro.v with Icarus Verilog"
iverilog -g2012 -I"$src" -s repro -o repro.vvp "$here/repro.v" "${files[@]}"

echo
echo "Control — skipped instruction writes x3"
vvp repro.vvp +control 2>&1 | tee control.log
grep -qx 'x1=52 x2=53' control.log || { echo "Unexpected control result" >&2; exit 1; }

echo
echo "Reproducer — skipped instruction writes x1"
echo "The assertion below is expected to fail on the affected RTL."
status=0
vvp repro.vvp 2>&1 | tee repro.log || status=$?
if [[ $status == 1 ]] && grep -qx 'x1=52 x2=1' repro.log &&
   grep -q 'FATAL: .*Expected x1=52 and x2=53' repro.log; then
  echo "Bug reproduced. Control x2=53, same-destination x2=1."
elif [[ $status == 0 ]]; then
  echo "Bug did not reproduce. The simulation finished without an assertion failure."
  exit 1
else
  echo "Unexpected simulation result. See $PWD/repro.log" >&2
  exit 1
fi

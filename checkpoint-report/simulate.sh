#!/usr/bin/env bash
# Reproduce the checkpoint bug on upstream Ridecore.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/checkpoint/reproduce"
mkdir -p "$build"
cd "$build"

files=()
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o reproduce.vvp \
  "$here/repro.v" "${files[@]}"
set +e
vvp reproduce.vvp 2>&1 | tee reproduce.log
status=${PIPESTATUS[0]}
set -e
if [[ $status != 1 ]] || ! grep -qx 'x1=52 x2=1' reproduce.log ||
   ! grep -q 'FATAL: .*Expected x1=52 and x2=53' reproduce.log; then
  echo "The expected checkpoint failure was not reproduced." >&2
  exit 1
fi
echo "Checkpoint bug reproduced: the jump target reads x2=1 instead of 53."

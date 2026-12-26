#!/usr/bin/env bash
# Reproduce the held-store branch-resolution bug directly with upstream RTL.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/stalled-store/reproduce"
mkdir -p "$build"
cd "$build"

files=()
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o reproduce.vvp "$here/repro.v" "${files[@]}"
vvp reproduce.vvp +original | tee reproduce.log
grep -q 'PASS stalled-store held flag (repaired=0)' reproduce.log
echo "Stalled-store bug reproduced: the held store keeps its speculation flag."

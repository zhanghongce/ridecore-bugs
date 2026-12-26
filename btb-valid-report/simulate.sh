#!/usr/bin/env bash
# Reproduce the BTB bug directly with upstream RTL.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/btb-valid/reproduce"
mkdir -p "$build"
cd "$build"

files=()
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o reproduce.vvp \
  "$here/repro.v" "${files[@]}"
vvp reproduce.vvp +original | tee reproduce.log
grep -qx 'After eight retirements x1=3' reproduce.log
echo "BTB bug reproduced: the wrong path retires and x1=3."

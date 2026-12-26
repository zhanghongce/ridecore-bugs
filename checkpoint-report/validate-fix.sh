#!/usr/bin/env bash
# Apply only the checkpoint fix to upstream RTL and validate it.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/checkpoint/validate-fix"
mkdir -p "$build"
cd "$build"

patch --batch -o fixed-arf.v "$src/arf.v" <"$here/repair.patch"

files=("$PWD/fixed-arf.v")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/arf.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o validate.vvp "$here/repro.v" "${files[@]}"
vvp validate.vvp +control | tee control.log
grep -qx 'x1=52 x2=53' control.log
vvp validate.vvp | tee validate.log
grep -qx 'x1=52 x2=53' validate.log
echo "Checkpoint fix validated."

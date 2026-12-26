#!/usr/bin/env bash
# Apply only the forwarding fix to upstream RTL and validate it.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/forwarding/validate-fix"
mkdir -p "$build"
cd "$build"

sed 's/end else if (~stall_ID) begin/end else if (~stall_ID \& ~stall_DP) begin/' \
  "$src/pipeline.v" >fixed-pipeline.v

files=("$PWD/fixed-pipeline.v")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/pipeline.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o validate.vvp "$here/repro.v" "${files[@]}"
vvp validate.vvp +control | tee control.log
grep -qx 'PASS: x1=23 x2=24' control.log
vvp validate.vvp | tee validate.log
grep -qx 'PASS: x1=23 x2=24' validate.log
echo "Forwarding fix validated."

#!/usr/bin/env bash
# Apply only the stalled-store fix to upstream RTL and validate it.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/stalled-store/validate-fix"
mkdir -p "$build"
cd "$build"

patch --batch -o fixed-pipeline.v "$src/pipeline.v" <"$here/repair.patch"

files=("$PWD/fixed-pipeline.v")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/pipeline.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o validate.vvp "$here/repro.v" "${files[@]}"
vvp validate.vvp | tee validate.log
grep -q 'PASS stalled-store held flag (repaired=1)' validate.log
echo "Stalled-store fix validated."

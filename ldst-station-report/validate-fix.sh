#!/usr/bin/env bash
# Apply only the LDST-station fix to upstream RTL and validate it.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/ldst-station/validate-fix"
mkdir -p "$build"
cd "$build"

patch --batch -o fixed-rs-ldst.v "$src/rs_ldst.v" <"$here/repair.patch"

files=("$PWD/fixed-rs-ldst.v")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/rs_ldst.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o validate.vvp "$here/repro.v" "${files[@]}"
vvp validate.vvp | tee validate.log
grep -q 'PASS station label reuse (repaired=1, mixed=0)' validate.log
vvp validate.vvp +mixed | tee mixed.log
grep -q 'PASS station label reuse (repaired=1, mixed=1)' mixed.log
echo "LDST-station fix validated."

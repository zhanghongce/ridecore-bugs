#!/usr/bin/env bash
# Apply only the full-store-buffer fix to upstream RTL and validate it.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/full-store-buffer/validate-fix"
mkdir -p "$build"
cd "$build"

patch --batch -o fixed-exunit-ldst.v "$src/exunit_ldst.v" <"$here/repair.patch"

files=("$PWD/fixed-exunit-ldst.v")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/exunit_ldst.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o validate.vvp "$here/repro.v" "${files[@]}"
vvp validate.vvp | tee validate.log
grep -q 'commits=33 writes=33 x2=0 RAM\[256\]=0 RAM\[257\]=0' validate.log
echo "Full-store-buffer fix validated."

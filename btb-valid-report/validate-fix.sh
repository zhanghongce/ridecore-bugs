#!/usr/bin/env bash
# Apply only the BTB fix to upstream RTL and validate it.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/btb-valid/validate-fix"
mkdir -p "$build"
cd "$build"

patch --batch -o fixed-btb.v "$src/btb.v" <"$here/repair.patch"

iverilog -g2012 -I"$src" -s lookup -o lookup.vvp \
  "$here/lookup.v" fixed-btb.v "$src/ram_sync.v"
vvp lookup.vvp | tee lookup.log
grep -qx 'BTB lookup checks passed' lookup.log

files=("$PWD/fixed-btb.v")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/btb.v) continue;; esac
  files+=("$f")
done
iverilog -g2012 -I"$src" -s repro -o validate.vvp \
  "$here/repro.v" "${files[@]}"
vvp validate.vvp | tee validate.log
grep -qx 'After eight retirements x1=2' validate.log
echo "BTB fix validated."

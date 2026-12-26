#!/usr/bin/env bash
# Apply only the full-redirect fix to upstream RTL and validate it.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/full-redirect/validate-fix"
mkdir -p "$build"
cd "$build"

sed 's/(comptr > rrftagfix)/(comptr >= rrftagfix)/' \
  "$src/rrf_freelistmanager.v" >fixed-manager.v

iverilog -g2012 -I"$src" -s check_count -o count.vvp \
  "$here/check-count.v" fixed-manager.v
vvp count.vvp | tee count.log
grep -qx 'PASS: reset and all 4096 redirect counts' count.log

files=("$PWD/fixed-manager.v")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/rrf_freelistmanager.v) continue;; esac
  files+=("$f")
done
iverilog -g2012 -I"$src" -s repro -o validate.vvp \
  "$here/repro.v" "${files[@]}"
vvp validate.vvp | tee validate.log
grep -qx 'PASS: 64 retained, 0 free' validate.log
echo "Full-window redirect fix validated."

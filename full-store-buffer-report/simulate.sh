#!/usr/bin/env bash
# Reproduce the full-store-buffer overwrite bug directly with upstream RTL.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/full-store-buffer/reproduce"
mkdir -p "$build"
cd "$build"

files=()
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o reproduce.vvp "$here/repro.v" "${files[@]}"
vvp reproduce.vvp +original | tee reproduce.log
grep -q 'commits=33 writes=32 x2=85 RAM\[256\]=85 RAM\[257\]=85' reproduce.log
echo "Full-store-buffer bug reproduced: two stores overwrite live entries and are lost."

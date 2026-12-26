#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
src="$here/../../ridecore/src/fpga"
build="$here/../tmp/ldst-station"
mkdir -p "$build"
cd "$build"
export TMPDIR=$PWD

files=()
for f in "$src"/*.v; do
  case "$f" in
    */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/rs_ldst.v) continue;;
  esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o repro.vvp "$here/repro.v" "$src/rs_ldst.v" "${files[@]}"
vvp repro.vvp
vvp repro.vvp +mixed

patch -R --batch -o original.v "$src/rs_ldst.v" < "$here/repair.patch"
iverilog -g2012 -I"$src" -s repro -o original.vvp "$here/repro.v" original.v "${files[@]}"
vvp original.vvp +original
vvp original.vvp +original +mixed

#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
src="$here/../../ridecore/src/fpga"
build="$here/../tmp/store-buffer"
mkdir -p "$build"
cd "$build"
export TMPDIR=$PWD

files=()
for f in "$src"/*.v; do
  case "$f" in
    */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/storebuf.v) continue;;
  esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o repro.vvp "$here/repro.v" "$src/storebuf.v" "${files[@]}"
vvp repro.vvp

# Reconstruct the previous design only under tmp.
patch --batch -R -o original.v "$src/storebuf.v" < "$here/repair.patch"
iverilog -g2012 -I"$src" -s repro -o original.vvp "$here/repro.v" original.v "${files[@]}"
vvp original.vvp +original

# Check the local design from an arbitrary prior state.
sed '/^endmodule .*storebuf/i `include "Flags.vh"' "$src/storebuf.v" >check.v
yosys -q -l flags.log -p "
  read_verilog -formal -I$src -I$here check.v $src/search_be.v
  prep -top storebuf -flatten
  chformal -lower
  select -assert-count 32 t:\$assert
  memory_map
  opt_clean
  sat -seq 2 -prove-skip 1 -prove-asserts -verify"
echo "Store-buffer flag update proved for all 32 store-buffer entries."

#!/usr/bin/env bash
# Apply only the store-buffer fix to upstream RTL and validate it.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/store-buffer/validate-fix"
mkdir -p "$build"
cd "$build"

patch --batch -o fixed-storebuf.v "$src/storebuf.v" <"$here/repair.patch"

files=("$PWD/fixed-storebuf.v")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/storebuf.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o validate.vvp "$here/repro.v" "${files[@]}"
vvp validate.vvp | tee validate.log
grep -q 'Repair passed with x2=0 RAM\[256\]=0' validate.log

sed '/^endmodule .*storebuf/i `include "Flags.vh"' \
  fixed-storebuf.v >check.v
yosys -q -l flags.log -p "
  read_verilog -formal -I$src -I$here check.v $src/search_be.v
  prep -top storebuf -flatten
  chformal -lower
  select -assert-count 32 t:\$assert
  memory_map
  opt_clean
  sat -seq 2 -prove-skip 1 -prove-asserts -verify"
echo "Store-buffer fix validated."

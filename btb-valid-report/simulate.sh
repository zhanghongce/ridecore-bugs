#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
src=$(cd "$here/../../ridecore/src/fpga" && pwd)
build="$here/../tmp/btb-valid"
btb="$src/btb.v"
args=()
expected=2
case "${1:-}" in
  --original)
    build="$build/original"
    args=(+original)
    expected=3
    ;;
  "") build="$build/local" ;;
  *) echo "Usage: $0 [--original]" >&2; exit 2;;
esac
mkdir -p "$build"
export TMPDIR="$build"
if [[ ${1:-} == --original ]]; then
  patch -R --batch --fuzz=0 -o "$build/btb.v" "$btb" <"$here/repair.patch"
  btb="$build/btb.v"
else
  iverilog -g2012 -I"$src" -s lookup -o "$build/lookup.vvp" \
    "$here/lookup.v" "$btb" "$src/ram_sync.v"
  vvp "$build/lookup.vvp"
fi
files=("$btb")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/btb.v) continue;; esac
  files+=("$f")
done
iverilog -g2012 -I"$src" -s repro -o "$build/repro.vvp" "$here/repro.v" "${files[@]}"
echo "Control with a nonmatching stale tag"
vvp "$build/repro.vvp" "${args[@]}" +control | tee "$build/control.log"
grep -qx 'After eight retirements x1=2' "$build/control.log"
echo "Reproducer with zero-initialized BTB RAM"
vvp "$build/repro.vvp" "${args[@]}" | tee "$build/repro.log"
grep -qx "After eight retirements x1=$expected" "$build/repro.log"

#!/usr/bin/env bash
# Reproduce the stale-forwarding bug directly with upstream RTL.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
workspace=$(cd -- "$here/.." && pwd)
src="$workspace/ridecore/src/fpga"
build="$workspace/tmp/forwarding/reproduce"
mkdir -p "$build"
cd "$build"

files=()
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v) continue;; esac
  files+=("$f")
done

iverilog -g2012 -I"$src" -s repro -o reproduce.vvp "$here/repro.v" "${files[@]}"
set +e
vvp reproduce.vvp 2>&1 | tee reproduce.log
status=${PIPESTATUS[0]}
set -e
if [[ $status != 1 ]] || ! grep -q \
  'FATAL: .*Stale tag 22: x2=1, expected 24$' reproduce.log; then
  echo "The expected forwarding failure was not reproduced." >&2
  exit 1
fi
echo "Forwarding bug reproduced: the reused tag delivers x2=1."

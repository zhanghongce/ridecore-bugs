#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd "$here/../../ridecore" && pwd -P)
build="$here/../tmp/forwarding-repro"
revision=200c6a663e01cb2231004bb2543e7ce8b1c92cca
candidate=0
if [[ ${1:-} == --candidate ]]; then
  candidate=1
  shift
fi
if (( $# > 1 )); then
  echo "Usage: $0 [--candidate] [--upstream | path-to-ridecore]" >&2
  exit 2
fi
expect_bug=0
if [[ ${1:-} == --upstream ]]; then
  if (( !candidate )); then expect_bug=1; fi
  root="$build/$revision"
  mkdir -p "$root"
  git -c safe.directory="$repo" -C "$repo" archive "$revision" src/fpga | tar -x -C "$root"
  build="$build/upstream-run"
else
  root=${1:-"$repo"}
  build="$build/local-run"
fi
src=$(cd "$root/src/fpga" && pwd)
if (( candidate )); then build="$build/candidate"; fi
mkdir -p "$build"
cd "$build"
export TMPDIR=$PWD
pipeline="$src/pipeline.v"
if (( candidate )); then
  # Change only the speculation-bit register enable in a scratch copy.
  if [[ $(grep -Fc 'end else if (~stall_ID) begin' "$pipeline") != 1 ]]; then
    echo 'The candidate needs the original speculation-bit block. Use --candidate --upstream.' >&2
    exit 2
  fi
  sed 's/end else if (~stall_ID) begin/end else if (~stall_ID \& ~stall_DP) begin/' "$pipeline" >candidate.v
  pipeline=candidate.v
fi
files=("$pipeline")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/pipeline.v) continue;; esac
  files+=("$f")
done
iverilog -g2012 -I"$src" -s repro -o repro.vvp "$here/repro.v" "${files[@]}"
echo "Control with the branch at PC 292"
vvp repro.vvp +control 2>&1 | tee control.log
grep -qx 'PASS: x1=23 x2=24' control.log
echo "Redirect coincident with completion at PC 88"
if (( !expect_bug )); then
  vvp repro.vvp 2>&1 | tee repro.log
  grep -qx 'PASS: x1=23 x2=24' repro.log
else
  status=0
  vvp repro.vvp 2>&1 | tee repro.log || status=$?
  if [[ $status != 1 ]] || ! grep -q 'FATAL: .*Stale tag 22: x2=1, expected 24$' repro.log; then
    echo "Expected the specific forwarding failure. See $PWD/repro.log" >&2
    exit 1
  fi
  echo "Reproduced the stale operand."
fi

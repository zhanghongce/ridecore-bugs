#!/usr/bin/env bash
# Require correct recovery locally. Only the unmodified upstream replay expects failure.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
build="$here/../tmp/full-redirect-repro"
mkdir -p "$build"
export TMPDIR="$build"
repo="$here/../../ridecore"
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
  echo "Extracting Ridecore $revision from local history"
  repo=$(cd "$repo" && pwd -P)
  root="$build/$revision"
  mkdir -p "$root"
  git -c safe.directory="$repo" -C "$repo" archive "$revision" src/fpga | tar -x -C "$root"
else
  root=${1:-"$repo"}
fi
src=$(cd "$root/src/fpga" && pwd)
echo "Simulating $src"
if (( candidate )); then
  build="$build/candidate"
  mkdir -p "$build"
fi
cd "$build"

manager="$src/rrf_freelistmanager.v"
if (( candidate )); then
  echo "Testing >= in a temporary copy of the free-list manager"
  sed 's/(comptr > rrftagfix)/(comptr >= rrftagfix)/' "$manager" >candidate.v
  manager="$PWD/candidate.v"
fi
iverilog -g2012 -I"$src" -s check_count -o count.vvp "$here/check-count.v" "$manager"
if (( !expect_bug )); then
  vvp count.vvp | tee count.log
else
  status=0
  vvp count.vvp 2>&1 | tee count.log || status=$?
  [[ $status == 1 ]] && grep -q 'FATAL: .*64 full-window failures in 4096 cases$' count.log ||
    { echo "Unexpected redirect count results" >&2; exit 1; }
fi

# topsim.v provides the simulation version of top.
files=("$manager")
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v|*/rrf_freelistmanager.v) continue;; esac
  files+=("$f")
done
iverilog -g2012 -I"$src" -s repro -o repro.vvp "$here/repro.v" "${files[@]}"

echo "Control with two NOPs"
vvp repro.vvp +control 2>&1 | tee control.log
grep -qx 'PASS: 62 retained, 2 free' control.log

if (( !expect_bug )); then
  echo "Full window with MUL and LW"
  vvp repro.vvp | tee repro.log
  grep -qx 'PASS: 64 retained, 0 free' repro.log
  exit 0
fi

echo "Full window with MUL and LW (expected assertion failure)"
status=0
vvp repro.vvp 2>&1 | tee repro.log || status=$?
if [[ $status == 1 ]] && grep -q 'FATAL: .*Expected 0 free entries, got 64$' repro.log; then
  echo "Bug reproduced. The redirect marked all 64 live entries free."
else
  echo "Expected failure was absent or changed. See $PWD/repro.log" >&2
  exit 1
fi

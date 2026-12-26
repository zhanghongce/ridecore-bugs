# Ridecore Bug Reproducers

This repository contains eight standalone Verilog reproductions for bugs in
the Ridecore RISC-V processor. The tested RTL is the nested Ridecore checkout
at upstream commit `200c6a6`.

Each report explains:

- The affected RTL and triggering instruction sequence.
- The expected and observed architectural results.
- The root cause and the fix that can be applied.
- How to reproduce the bug and validate the fix.

## Reports

| Directory | Reported bug |
|---|---|
| [btb-valid-report](btb-valid-report/bug-report.md) | A simultaneous BTB lookup and first write can redirect a packet containing no branch. |
| [checkpoint-report](checkpoint-report/bug-report.md) | A JAL can lose its link-register checkpoint mapping when both dispatch lanes write the same register. |
| [forwarding-report](forwarding-report/bug-report.md) | A dispatch stall can assign a wrong speculation bit and suppress forwarding from an older ADDI. |
| [full-redirect-report](full-redirect-report/bug-report.md) | A redirect with all 64 ROB entries live can report the entire ROB as free. |
| [ldst-station-report](ldst-station-report/bug-report.md) | A reused branch label can remove a non-speculative store from the LDST reservation station. |
| [store-buffer-report](store-buffer-report/bug-report.md) | A store inserted while its branch succeeds can retain a speculative flag and later be discarded. |
| [full-store-buffer-report](full-store-buffer-report/bug-report.md) | A store waiting for space in a full store buffer can overwrite the buffer head. |
| [stalled-store-report](stalled-store-report/bug-report.md) | A held store can miss a matching successful branch resolution and retain its speculation flag. |

## Requirements

The scripts require:

- Bash
- Icarus Verilog with `iverilog` and `vvp`
- GNU `patch`
- Standard `sed` and `grep`
- Yosys for the store-buffer fix validator

The current reproduction set was checked with Icarus Verilog 11.0 and
Yosys 0.51.

## Running a report

Run commands from the repository root.

To reproduce a bug against upstream RTL:

```sh
bash btb-valid-report/simulate.sh
```

To apply that report's fix to a temporary RTL copy and validate it:

```sh
bash btb-valid-report/validate-fix.sh
```

`simulate.sh` compiles directly against `ridecore/src/fpga` and does not patch
the source. It exits successfully only when the expected incorrect result is
observed.

`validate-fix.sh` copies only the affected source file into `tmp`, applies
only that report's fix, and reruns the corresponding checks. It exits
successfully only when the corrected result is observed.

All generated files and simulation logs are written under `tmp/`. The nested
Ridecore checkout is not modified.

## Running every case

From the repository root:

```sh
set -euo pipefail

reports=(
  btb-valid-report
  checkpoint-report
  forwarding-report
  full-redirect-report
  ldst-station-report
  store-buffer-report
  full-store-buffer-report
  stalled-store-report
)

for report in "${reports[@]}"; do
  bash "$report/simulate.sh"
  bash "$report/validate-fix.sh"
done
```

Each directory contains one reproducer and one fix validator.

## Files in a report directory

- `bug-report.md` explains the trigger, expected result, observed result,
  cause, and fix.
- `repro.v` is the standalone Verilog testbench.
- Additional Verilog files provide focused checks used by a particular
  report.
- `repair.patch` contains the concrete fix where the change is large enough
  to be represented as a patch file.
- `simulate.sh` compiles upstream RTL and reproduces the defect.
- `validate-fix.sh` applies the report's fix to a temporary source copy and
  validates the corrected result.

The forwarding and full-redirect fixes are single-line changes, so their
validators create the changed source file directly instead of using a
separate patch file.

## Testbench design

The testbenches start from reset and initialize the instruction memory,
register file, predictor tables, and relevant data RAM words explicitly.
They then run the real simulation modules and check either architectural
results or focused pipeline signals at the point where the defect occurs.

The full-redirect validator also exhaustively checks all 4,096 combinations
of ROB head position and retained length. The store-buffer validator also
runs a Yosys SAT check on the per-entry speculation-flag update.

## Directory layout

```text
.
├── README.md
├── btb-valid-report/
├── checkpoint-report/
├── forwarding-report/
├── full-redirect-report/
├── ldst-station-report/
├── store-buffer-report/
├── full-store-buffer-report/
├── stalled-store-report/
├── ridecore/
│   └── src/fpga/
└── tmp/                    # Generated build products and logs
```

`tmp/` is generated output and is excluded from version control.

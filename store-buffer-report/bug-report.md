# A reused branch label discards an older store

The fix that can be applied is supplied in [repair.patch](repair.patch).
It prevents a successfully resolved branch
from leaving its label on a store inserted on the same edge. Related fixes
for the [full buffer](../full-store-buffer-report/bug-report.md) and
[stalled store](../stalled-store-report/bug-report.md) are reported
separately and are not applied here.

## Reproduction

From the workspace root, run

```sh
bash store-buffer-report/simulate.sh
bash store-buffer-report/validate-fix.sh
```

The [testbench](repro.v) is run by both scripts. `simulate.sh` compiles
directly against upstream Ridecore and expects stale memory.
`validate-fix.sh` applies only this report's `storebuf.v` fix to one
temporary copy and expects the store to forward zero. The validation script
also runs Yosys SAT over the per-slot update for arbitrary prior states.
Both scripts leave the Ridecore checkout unchanged.

## Program

The test starts from reset with zero integer registers and word 256 of data
RAM set to 85. The instruction stream uses only supported ALU instructions,
branches, and aligned SW and LW. The effective byte address is 1024.
The Verilog test initializes the real predictor to miss on these addresses.

| Byte PC | Instruction | Purpose |
|---|---|---|
| 0–68 | 18 × `addi x1,x1,1` | Delay retirement while independent instructions execute |
| 72 | `bne x0,x0,+8` | Resolve label 00010 successfully |
| 76 | `sw x0,1024(x0)` | Enter the store buffer on that same edge |
| 80–92 | 4 × `bne x0,x0,+8` | Rotate through four more labels |
| 96 | `beq x0,x0,+8` | Reuse label 00010 and redirect to PC 104 |
| 100 | `addi x0,x0,0` | Squashed |
| 104 | `lw x2,1024(x0)` | Observe the older store |

NOPs fill the rest of the test image. Cycle numbers start at zero after
reset and use the normalized standalone testbench, one cycle earlier than
the original integrated trace.

| Normalized cycle | Before repair | With the fix that can be applied |
|---|---|---|
| 13 | Store enters slot 0 while the matching branch resolves | Same |
| 14 | Slot 0 is still speculative | Slot 0 is valid and its flag is clear |
| 21 | Mask 00010 removes slot 0 on this edge | Slot 0 survives |
| 26 | Load misses the buffer and reads 85 | Load forwards zero |
| 41 | ROB commits the store with no valid entry | ROB commits the buffered store |
| 42 | No write to RAM | RAM receives zero |
| After 48 clocks | 27 retirements, x2 = 85, RAM[256] = 85 | 27 retirements, x2 = 0, RAM[256] = 0 |

Sail has x2 = 0 and memory word 256 = 0 after 27 steps. The register
mismatch alone establishes architectural disagreement on this trace.

## Cause and the fix that can be applied

In [storebuf.v](../ridecore/src/fpga/storebuf.v#L156), the old success path
cleared entries according to their **previous** labels and ORed in a shifted
vector of replicated copies of the incoming flag. The new store missed
the resolution of its own dependency. With the tail at zero and a set
incoming bit, the expression also set every flag in the buffer.

The fix that can be applied keeps the existing clear rule for old entries. It overwrites
only the insertion slot with the incoming flag qualified by
`stspectag != prtag`. A simultaneous success for a different branch
must leave a genuine younger dependency intact. [Flags.vh](Flags.vh)
checks this rule for all 32 entries from arbitrary previous states.

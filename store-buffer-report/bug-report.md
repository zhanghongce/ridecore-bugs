# A reused branch label discards an older store

The local [repair](repair.patch) prevents a successfully resolved branch
from leaving its label on a store inserted on the same edge. The local RTL also includes the
[full-buffer repair](../full-store-buffer-report/bug-report.md) and the
[stalled-store repair](../stalled-store-report/bug-report.md).

## Reproduction

From `example/ridecore-verify`, run `make word-memory`. The [testbench](repro.v)
checks the repaired RTL and a temporary copy with the patch reversed.
Yosys SAT checks the per-slot update for arbitrary prior states.
The [Lean regression](Replay.lean) checks the same program against Sail.
A separate passing control exercises a negative address offset, two
stores to the same address, loads and dependent arithmetic. It requires
x5 = 1 and checks the complete architectural comparison after 26 clocks.

Run `make word-counterexample` to generate the earlier model under
`tmp/store-original/` and check the [Lean refutation](Counterexample.lean).
Both targets leave the Verilog sources unchanged.

## Program

The test starts from reset with zero integer registers and word 256 of data
RAM set to 85. The instruction stream uses only supported ALU instructions,
branches, and aligned SW and LW. The effective byte address is 1024.
The Verilog test initializes the real predictor to miss on these addresses.
The Lean model uses the fallthrough predictor boundary and the same
one-cycle data RAM timing.

| Byte PC | Instruction | Purpose |
|---|---|---|
| 0–68 | 18 × `addi x1,x1,1` | Delay retirement while independent instructions execute |
| 72 | `bne x0,x0,+8` | Resolve label 00010 successfully |
| 76 | `sw x0,1024(x0)` | Enter the store buffer on that same edge |
| 80–92 | 4 × `bne x0,x0,+8` | Rotate through four more labels |
| 96 | `beq x0,x0,+8` | Reuse label 00010 and redirect to PC 104 |
| 100 | `addi x0,x0,0` | Squashed |
| 104 | `lw x2,1024(x0)` | Observe the older store |

NOPs fill the rest of the test image. Cycle numbers start
at zero after reset.

| Cycle | Before repair | Local RTL |
|---|---|---|
| 14 | Store enters slot 0 while the matching branch resolves | Same |
| 15 | Slot 0 is still speculative | Slot 0 is valid and its flag is clear |
| 22 | Mask 00010 removes slot 0 on this edge | Slot 0 survives |
| 27 | Load misses the buffer and reads 85 | Load forwards zero |
| 42 | ROB commits the store with no valid entry | ROB commits the buffered store |
| 43 | No write to RAM | RAM receives zero |
| After 49 clocks | 27 retirements, x2 = 85, RAM[256] = 85 | 27 retirements, x2 = 0, RAM[256] = 0 |

Sail has x2 = 0 and memory word 256 = 0 after 27 steps. The register
mismatch alone establishes architectural disagreement on this trace.

## Cause and repair

In [storebuf.v](../../ridecore/src/fpga/storebuf.v#L156), the old success path
cleared entries according to their **previous** labels and ORed in a shifted
vector of replicated copies of the incoming flag. The new store missed
the resolution of its own dependency. With the tail at zero and a set
incoming bit, the expression also set every flag in the buffer.

The patch keeps the existing clear rule for old entries. It overwrites
only the insertion slot with the incoming flag qualified by
`stspectag != prtag`. A simultaneous success for a different branch
must leave a genuine younger dependency intact. [Flags.vh](Flags.vh)
checks this rule for all 32 entries from arbitrary previous states.

## Proof scope

[StoreTrace.lean](StoreTrace.lean) constructs the inputs from the generated
RTL outputs, the initial Sail bytes and the synchronous memory protocol.
It checks normal Sail fetches, decodes and memory primitives through
98 reference instructions, independently of the 27 retirements.
On the earlier model,
`StoreTrace.refute` proves that a successful certificate rules out
`WordMemory.Agreement` for these inputs. `StoreTrace.not_obligation` uses
the checked prefix to refute the local lane obligation. The closed certificate uses
`native_decide`, so the concrete counterexample also trusts Lean's native
evaluator. The logical implication uses only the standard Lean axioms.

The current regression compares the PC, GPRs, counter and all 2048 observable
words after 43 and 49 clocks. It covers the period when the committed
store is still buffered as well as the state after the physical write.

[StoreBuffer.lean](../Refinement/StoreBuffer.lean) proves the per-slot
rule directly against the generated local RTL. When there is space, a
store inserted on a matching success is valid and non-speculative.
Subsequent redirects preserve its address and data provided it has
neither drained nor been overwritten.

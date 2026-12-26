# A store waiting for space misses branch resolution

The [full-buffer gate](../full-store-buffer-report/bug-report.md) allows
a store to wait in the load/store execution stage for several cycles.
A correctly predicted branch can resolve during that wait. Before the
[repair](repair.patch), the waiting store kept its speculative flag.
Reusing the label for a later misprediction discarded the older store
even though it had already been accepted by the buffer.

The local [pipeline](../../ridecore/src/fpga/pipeline.v#L1759) now clears
the held flag on a successful prediction with a matching label. Issuing
a new request takes priority. The reservation station already accounts
for same-cycle success on that path. A different label leaves the held
flag intact.

## Reproduction

From `example/ridecore-verify`, run `make word-memory` to check the local
repairs in Verilog and Lean. Run `bash stalled-store-report/simulate.sh`
for the [testbench](repro.v) alone. It tests the local RTL and a temporary
copy with the held-flag change reversed. Run
`make stalled-store-counterexample` to generate the earlier pipeline
in `tmp/stalled-store-original/` and check the
[Lean counterexample](Counterexample.lean).

## Execution from reset

[HeldTrace.lean](HeldTrace.lean) and the Verilog testbench initialize
registers to zero and data RAM words 256 through 288 to 85. All addresses
in the instruction table are byte addresses. The predictor selects
fallthrough.

| Byte PC | Instruction | Purpose |
|---|---|---|
| 0–88 | 23 × `addi x1,x1,1` | Delay both branches |
| 92, 96 | `beq x1,x0,+8` | Resolve two labels in consecutive cycles |
| 100–228 | 33 × `sw x0,offset(x0)` | Write zero to addresses 1024 through 1152 in steps of four |
| 232–244 | 4 × `bne x0,x0,+8` | Advance the speculation labels |
| 248 | `beq x0,x0,+8` | Reuse label 00100 and redirect to PC 256 |
| 252 | NOP | Squashed |
| 256 | `lw x2,1152(x0)` | Read the last store |

Cycle numbering starts at zero after reset. At cycle 52 the buffer is
full and the second branch resolves correctly with label 00100. Store
33 is already in the execution stage. It cannot enqueue until cycle 56.
The repaired RTL enqueues it in slot 0 with its flag clear. At cycle 60
the younger redirect reuses label 00100. The entry survives and forwards
zero to the load at cycle 65.

| After 100 clocks | Earlier RTL | Repaired RTL |
|---|---:|---:|
| Store commits | 33 | 33 |
| RAM writes | 32 | 33 |
| x2 | 85 | 0 |
| RAM word 288 | 85 | 0 |

The earlier generated pipeline disagrees with Sail after 77 retirements.
The [regression](Replay.lean) checks the repaired pipeline against Sail
after 61 and 100 clocks, including PC, registers, retirement count and
all 2048 observable words. It also checks the environment, synchronous
data bus and a supported prefix of 200 Sail steps.

[FlightMemory.lean](../Refinement/FlightMemory.lean) proves the flag
update on both held and newly issued requests for arbitrary pipeline
states. These proofs use only standard Lean axioms. The closed trace
certificates use `native_decide` and trust Lean's native evaluator.

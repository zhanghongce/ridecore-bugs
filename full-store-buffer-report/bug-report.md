# A waiting store overwrites the head of a full buffer

Before the [repair](repair.patch), all 33 stores retired but the pipeline
lost the first two writes. The subsequent load returned 85 while Sail
returned zero. The local design now blocks the enqueue until there is
space. A separate [stalled-store repair](../stalled-store-report/bug-report.md)
keeps the branch dependency up to date during this wait.

## Reproduce

From `example/ridecore-verify`, use `make word-memory` to run the
[Verilog testbench](repro.v) and the [Lean regression](Replay.lean).
The testbench checks both the local RTL and a temporary copy with
the patch reversed. Run `make full-store-counterexample` to regenerate
the earlier model under `tmp/full-store-original/` and check the
[hazard lemma](Hazard.lean) and [counterexample](Counterexample.lean).

## Execution

The [testbench](repro.v) and [Lean trace](FullTrace.lean) start from reset
with zeroed registers. Data RAM words 256 through 288 start at 85.
The Verilog predictor starts with empty branch tables. The generated
pipeline uses the fallthrough prediction boundary. The only branch falls
through in both runs.

| Byte PC | Instruction | Purpose |
|---|---|---|
| 0–92 | 24 × `addi x1,x1,1` | Delay the branch with a dependency chain |
| 96 | `beq x1,x0,+8` | Hold up retirement while independent stores execute |
| 100–228 | `sw x0,offset(x0)` | Write zero at byte offsets 1024, 1028, …, 1152 |
| 232 | `lw x2,1024(x0)` | Read the oldest store |
| 236 onward | NOPs | Allow the stores to drain |

The first store enters slot 0 at cycle 22. The next 31 fill the remaining
slots. Cycle numbers start at zero after reset. The address columns below
use byte addresses.

| Cycle | Before repair | Local RTL |
|---|---|---|
| 54 | Full, no drain. Store 33 overwrites slot 0 with address 1152. | Store 33 waits. Slot 0 retains address 1024. |
| 55 | Store 33 retries in slot 1 and overwrites address 1028. The ROB commits the first store. | Store 33 waits while the first store commits. |
| 56 | A load occupies the RAM port. | The oldest store drains to address 1024. |
| 57 | The first RAM write goes to 1152. | Store 33 enters the freed slot and the second store drains to 1028. |
| After 100 clocks | 33 store commits, 32 writes, x2 = 85, RAM[256] = RAM[257] = 85 | 33 store commits, 33 writes in order, x2 = 0, RAM[256] = RAM[257] = 0 |

## Cause and repair

The [load/store unit](../../ridecore/src/fpga/exunit_ldst.v#L62)
suppresses completion for a store when `fullsb` is high. It also holds
the instruction for retry. Previously, `stfin` still asserted, so the
[store buffer](../../ridecore/src/fpga/storebuf.v#L107) wrote the
incoming payload and advanced `finptr`. When full, `finptr` equals
`retptr` and points at the oldest live store. Advancing just `finptr`
makes the buffer appear to have space on the next cycle.

The repair changes the enqueue condition to
`~killspec1 & busy & ~dstval & ~fullsb`. A waiting store retries once
the buffer reports space. Even when a drain occurs on the full cycle,
the unit waits until the next cycle before reusing that slot.

## Proof boundary

* On the earlier RTL, `FullTrace.overwrite_while_waiting` proves that
  a busy store overwrites the head while completion is suppressed when
  the buffer is full and there is no reset or redirect.
  After 100 clocks and 82 retirements the load disagrees with Sail.
* On the repaired RTL, [WordMemory.stall](../Refinement/StoreQueue.lean)
  proves that a full buffer rejects new stores and preserves all three
  payload arrays. Both pipeline lemmas use only standard Lean axioms.
* The [regression](Replay.lean) checks the initial relation, instruction
  environment, synchronous data bus and a supported prefix of 200 Sail steps.
  It compares PC, registers, retirement count and all 2048 observable
  words after 56 and 100 clocks. The first comparison includes a
  committed store still waiting for RAM. The closed execution certificates
  use `native_decide` and trust Lean's native evaluator.

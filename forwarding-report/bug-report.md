# A dispatch stall can suppress forwarding from an older ADDI

**Fixed in the local RTL.** The original 67-cycle trace retired 29
instructions and wrote **1 to x2**. Sail wrote **24**. With the repair,
the waiting consumer wakes up 14 cycles earlier. The same 67-cycle run
retires 53 instructions and finishes with **x1 = 23 and x2 = 24**.
The program uses only ADDI, BNE and BEQ.

The [Lean replay](Replay.lean) compares the regenerated pipeline with
Sail. The [Verilog testbench](repro.v) uses the simulation top with its
predictor and memories. It still reproduces the stale operand on
upstream Ridecore commit `200c6a6`.

## Reproduce

From `example/ridecore-verify/forwarding-report`, run

```sh
./simulate.sh
./simulate.sh --upstream
./simulate.sh --candidate --upstream
```

The script requires Bash and Icarus Verilog. The upstream runs extract
`200c6a663e01cb2231004bb2543e7ce8b1c92cca` from local Git history.
The candidate run edits only a temporary copy of `pipeline.v`.
Build products and logs stay under `../tmp/forwarding-repro/`.

Each command first runs a control that places the taken branch at PC 292.
It must produce x2 = 24. The main run places it at PC 284. The local
and candidate runs require x2 = 24 and a successful wakeup. Only the
unmodified upstream run expects the stale-tag assertion after checking
the stall, producer, missed wakeup, tag reuse and captured value.
The testbench initializes the predictor tables, register file and program
memory. It never forces internal signals.

From `example/ridecore-verify`, `make forwarding` runs the local Verilog
cases and the repaired Lean replay. `make test` includes this target.
For the Lean replay alone, run

```sh
lake build Refinement CheckpointTrace
lake env lean -s32768 forwarding-report/Replay.lean
```

## Program

| Byte PC | Instruction | Effect |
| --- | --- | --- |
| 0–88 | 23 × `addi x1,x1,1` | Build a dependency chain from initial x1 = 0 |
| 92–104 | 4 × `bne x0,x0,+8` | Four successful fallthrough predictions |
| 108 | `addi x2,x1,1` | Wait for tag 22, then add one |
| 284 | `beq x0,x0,+8` | Redirect to PC 292 |
| All other words | `addi x0,x0,0` | NOP |

The control replaces PC 284 with a NOP and puts the BEQ at PC 292.
That moves the redirect one cycle later. The consumer gets the correct
word before the redirect in the control.

## Failure sequence before repair

Cycles are sampled on falling edges. The upstream simulation reaches
each of the listed RTL events one cycle earlier than the original local simulation.

| Local cycle | Observation |
| --- | --- |
| 16 | The first lane holds PC 88 and the second holds the younger BNE at PC 92. `stall_DP=1`, `stall_ID=0`, `spec1_id=0`, `sptag1_id=00001`. |
| 17 | PC and label are unchanged. The producer dispatches with `spec1_id=1`, although there is no older unresolved branch. |
| 19, 20, 21, 24 | The four BNEs resolve successfully. Their labels differ from the producer's label. |
| 49 | The fifth branch reuses label `00001` and redirects. ALU2 completes PC 88 with tag 22 and result 23. The kill signal suppresses forwarding. ALU2 station entry 0, holding tag 27, still has `src1=22` and `valid1=0`. |
| 51 | x1 has committed as 23. The consumer still waits for tag 22. |
| 63 | A NOP at PC 348 completes on ALU1 with reused tag 22 and result 0. The waiting consumer accepts that broadcast. |
| 64 | The station now holds `src1=0` and `valid1=1`. |
| 67 | The consumer has retired. x1 = 23 and x2 = 1. |

There are two different forms of reuse. The five-bit speculation label
wraps first, suppressing the original producer's result. The six-bit
physical register tag wraps later, waking the consumer with a different
instruction's result.

## Root cause and local fix

In [pipeline.v](../../ridecore/src/fpga/pipeline.v#L740), the instruction
and `sptag1_id` / `sptag2_id` hold during a dispatch stall. The separate
[speculation-bit block](../../ridecore/src/fpga/pipeline.v#L807) previously allowed
`spec1_id` and `spec2_id` to reload whenever `stall_ID` is low. By then,
the branch depth already counts the younger BNE in the held pair.
The [tag generator](../../ridecore/src/fpga/tag_generator.v) therefore
reports a speculative first lane for the next pair. The held ADDI
inherits that bit while retaining its old label.

[exunit_alu.v](../../ridecore/src/fpga/exunit_alu.v#L32) asserts
`kill_speculative` when the speculation bit is set and the label
intersects the redirect mask. ROB completion and physical writeback
still happen. The reservation station's forwarding port sees the kill
and misses the only broadcast for the original tag.

The repair changes the normal reload condition in the speculation-bit block.

```diff
-      end else if (~stall_ID) begin
+      end else if (~stall_ID & ~stall_DP) begin
          spec1_id <= spec1;
          spec2_id <= spec2;
```

Reset and `kill_ID` retain highest priority. The `prsuccess` branch
still clears resolved dependencies during a stall. The normal reload
condition now matches the tag generator's enable.
The held producer dispatches with `spec1_id=0`.
Its result wakes tag 27 on cycle 49 and the station captures 23 on cycle 50.

## Proof impact

[OperandCorrect.lean](../Refinement/OperandCorrect.lean) derives
`RidecoreCorrect` from `∀ mem, RS.Redirect mem`. This property
requires a completing register writer retained across a redirect to
have an unblocked forwarding port. A squashed producer has no obligation.

[`Flight.flag_stall`](../Refinement/FlightDecode.lean) proves the new
behavior for either lane on every dispatch stall without reset or
misprediction. The new flag equals the old flag AND the negation of a
successful resolution with a matching label. This rules out the false
transition from zero to one at cycle 16.
[`Flight.exclusion`](../Refinement/FlightExclusion.lean) follows flags
through dispatch, station waits, issue and completion. It proves that
a flagged writer depending on the resolving branch is absent from the
recovered ROB. The extra load latch can carry an old flag, but the
corresponding mask row has already cleared on success.
[`RS.redirect`](../Refinement/Redirect.lean) proves the forwarding
property for all reachable histories. This closes `Refinement.ridecoreCorrect`
under the existing reset, environment and supported-program assumptions.

[Replay.lean](Replay.lean) checks the initial relation, bus responses
and support for a prefix of 134 Sail steps. It checks PC,
registers, counter, ROB and rename bindings at every clock boundary
and probes the stall, redirect and wakeup. `ForwardingTrace.repaired`
derives architectural agreement after 53 retirements from the checked
trace using only standard Lean axioms. The closed trace computation
uses `native_decide` and therefore trusts Lean's native evaluation.

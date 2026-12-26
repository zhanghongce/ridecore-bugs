# A dispatch stall can suppress forwarding from an older ADDI

The original 67-cycle trace retired 29
instructions and wrote **1 to x2**. Sail wrote **24**. With the fix that can be applied,
the waiting consumer wakes up 14 cycles earlier. The same 67-cycle run
retires 53 instructions and finishes with **x1 = 23 and x2 = 24**.
The program uses only ADDI, BNE and BEQ.

The [Verilog testbench](repro.v) uses the simulation top with its
predictor and memories. It still reproduces the stale operand on
upstream Ridecore commit `200c6a6`.

## Reproduce

From the workspace root, run

```sh
bash forwarding-report/simulate.sh
bash forwarding-report/validate-fix.sh
```

The scripts require Bash and Icarus Verilog. `simulate.sh` compiles directly
against upstream Ridecore and expects the stale-tag failure.
`validate-fix.sh` applies only the forwarding fix to a temporary
`pipeline.v` and runs both the control and bug-trigger programs to
completion. The Ridecore checkout remains unchanged.

The validation run first runs a control that places the taken branch at PC 292.
It must produce x2 = 24. The main run places it at PC 284. The validation
runs require x2 = 24 and a successful wakeup. The simulation script
expects the stale-tag assertion after checking the stall, producer, missed
wakeup, tag reuse and captured value.
The testbench initializes the predictor tables, register file and program
memory. It never forces internal signals.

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

Cycles in the normalized standalone test are sampled on falling edges.
They appear one cycle earlier than in the original integrated local trace:

| Normalized cycle | Observation |
| --- | --- |
| 15 | The first lane holds PC 88 and the second holds the younger BNE at PC 92. `stall_DP=1`, `stall_ID=0`, `spec1_id=0`, `sptag1_id=00001`. |
| 16 | PC and label are unchanged. The producer dispatches with `spec1_id=1`, although there is no older unresolved branch. |
| 18, 19, 20, 23 | The four BNEs resolve successfully. Their labels differ from the producer's label. |
| 48 | The fifth branch reuses label `00001` and redirects. ALU2 completes PC 88 with tag 22 and result 23. The kill signal suppresses forwarding. ALU2 station entry 0, holding tag 27, still has `src1=22` and `valid1=0`. |
| 50 | x1 has committed as 23. The consumer still waits for tag 22. |
| 62 | A NOP at PC 348 completes on ALU1 with reused tag 22 and result 0. The waiting consumer accepts that broadcast. |
| 63 | The station now holds `src1=0` and `valid1=1`. |
| 66 | The consumer has retired. x1 = 23 and x2 = 1. |

There are two different forms of reuse. The five-bit speculation label
wraps first, suppressing the original producer's result. The six-bit
physical register tag wraps later, waking the consumer with a different
instruction's result.

## Root cause and the fix that can be applied

In [pipeline.v](../ridecore/src/fpga/pipeline.v#L740), the instruction
and `sptag1_id` / `sptag2_id` hold during a dispatch stall. The separate
[speculation-bit block](../ridecore/src/fpga/pipeline.v#L807) previously allowed
`spec1_id` and `spec2_id` to reload whenever `stall_ID` is low. By then,
the branch depth already counts the younger BNE in the held pair.
The [tag generator](../ridecore/src/fpga/tag_generator.v) therefore
reports a speculative first lane for the next pair. The held ADDI
inherits that bit while retaining its old label.

[exunit_alu.v](../ridecore/src/fpga/exunit_alu.v#L32) asserts
`kill_speculative` when the speculation bit is set and the label
intersects the redirect mask. ROB completion and physical writeback
still happen. The reservation station's forwarding port sees the kill
and misses the only broadcast for the original tag.

The fix that can be applied changes the normal reload condition in the speculation-bit block.

```diff
-      end else if (~stall_ID) begin
+      end else if (~stall_ID & ~stall_DP) begin
          spec1_id <= spec1;
          spec2_id <= spec2;
```

Reset and `kill_ID` retain highest priority. The `prsuccess` branch
still clears resolved dependencies during a stall. The normal reload
condition in the fix matches the tag generator's enable.
The held producer dispatches with `spec1_id=0`.
Its result wakes tag 27 on cycle 49 and the station captures 23 on cycle 50.

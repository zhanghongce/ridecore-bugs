# A redirect can mark all 64 live entries free

A misprediction can occur with the resolving
branch in the last slot of a full reorder buffer (ROB). All 64 entries
must survive. The original free list reported 64 free entries while the
restored rename table still pointed to a live writer. With the fix that
can be applied, the pipeline reports zero free entries and resumes
retirement on the next cycle.
This issue is independent of the [earlier rename checkpoint bug](../checkpoint-report/bug-report.md).

## Reproduce

Run these commands from the workspace root.
The standalone tests require Bash and Icarus Verilog (`iverilog` and `vvp`).

```sh
bash full-redirect-report/simulate.sh
bash full-redirect-report/validate-fix.sh
```

[simulate.sh](simulate.sh) compiles directly against upstream Ridecore and
requires the full-window assertion to fail.
[validate-fix.sh](validate-fix.sh) applies only the comparison change to
one temporary manager, runs all 4,096 redirect-count cases, and reruns the
end-to-end testbench. The supplied checkout stays unchanged.

* [check-count.v](check-count.v) checks reset and every combination of
  64 head positions and 64 nonempty retained lengths.
* [repro.v](repro.v) runs the simulation top (`topsim.v`) with its own
  predictor and memories. The test initializes predictor tables, GPRs and
  the data word at address zero. It waits for the redirect, checks the
  pre-edge state and checks both pointers, the x1 mapping and the free
  count one clock later. The control (`+control`) replaces MUL and LW with NOPs.

| RTL | Full-window miss cycle | Control miss cycle | Free after miss | Free in control |
| --- | ---: | ---: | ---: | ---: |
| Upstream `200c6a6` | 53 | 54 | **64** | 2 |
| With the fix that can be applied | 53 | 54 | 0 | 2 |

Cycle 0 is the first state after synchronous reset. The traces below use
the normalized standalone cycle numbers. Both builds report the redirect
at cycle 53 and the post-edge state at cycle 54.

### Program

| Word index | Byte PC | Encoding | Instruction |
| --- | --- | --- | --- |
| 0 | 0 | `00400093` | `addi x1,x0,4` |
| 1–7 | 4–28 | `00408093` | `addi x1,x1,4` |
| 8–11 | 32–44 | `004080e7` | `jalr x1,4(x1)` to the next instruction |
| 12–24 | 48–96 | `00408093` | `addi x1,x1,4` |
| 25 | 100 | `00000013` | NOP |
| 26 | 104 | `02000133` | `mul x2,x0,x0` |
| 27 | 108 | `00002183` | `lw x3,0(x0)` |
| 28–86 | 112–344 | `00000013` | NOP |
| 87 | 348 | `008000ef` | `jal x1,+8` to PC 356 |
| 88 onward | 352 onward | `00000013` | NOP |

## Observed boundary with the fix that can be applied

| Cycle | Head | Tail | Free | Observation |
| --- | ---: | ---: | ---: | --- |
| 50 | 23 | 20 | 3 | Three slots remain |
| 51 | 23 | 22 | 1 | One retirement and two allocations fill the ROB |
| 52 | 24 | 24 | 0 | Full, no retirement |
| 53 | 24 | 24 | 0 | Miss on tag 23, dispatch and retirement suppressed |
| 54 | 24 | 24 | 0 | All 64 entries survive, x1 maps to tag 23 |
| 55 | 26 | 24 | 2 | Two instructions retire |

At cycle 53, 24 instructions have retired and the committed PC is 96.
The live tags in order are 24 through 63 followed by 0 through 23.
Keeping the prefix through tag 23 keeps all 64 entries. In the control,
the miss occurs one cycle later with head 26 and the same resolver.
The redirect then discards tags 24 and 25 and correctly frees two slots.

## Cause and scope

[The pipeline](../ridecore/src/fpga/pipeline.v#L947) sets `rrftagfix` to the
resolving tag plus one modulo 64. The
[upstream free-list manager](https://github.com/ridecore/ridecore/blob/200c6a663e01cb2231004bb2543e7ce8b1c92cca/src/fpga/rrf_freelistmanager.v#L23)
sets the high bit of the extended tail only when `comptr > rrftagfix`.
On a miss it subtracts the head from that extended tail and subtracts
the result from 64. Here both pointers are 24. The original calculation
treated the window as empty and marked all entries free. This contradicted
the restored x1 binding to tag 23.

The MUL and LW are speculative at this boundary. Both lie outside the
integer fragment used by the small check-count unit test, but the
redirect must still preserve all 64 live entries and restore x1 to tag 23.

## The fix that can be applied

The fix that can be applied changes
[rrf_freelistmanager.v](../ridecore/src/fpga/rrf_freelistmanager.v#L24)
to set the high bit when the pointers are equal on the miss path.

```diff
- wire hi = (comptr > rrftagfix) ? 1'b1 : 1'b0;
+ wire hi = (comptr >= rrftagfix) ? 1'b1 : 1'b0;
```

A valid redirect retains the resolving branch. Its retained length is
therefore in 1 through 64. When the pointers are equal, setting the high
bit makes the subtraction compute `(64 + 24) - 24 = 64` retained entries
in this trace. The resulting free count is zero. Unequal pointers give
the same result as before. Only the miss path uses `hi`, so reset still
reports 64 free entries and the ordinary allocation logic is unchanged.

The original free list failed all 64 equality cases and passed the
other 4,032 cases. RTL with the fix that can be applied passed reset and
all 4,096 cases.

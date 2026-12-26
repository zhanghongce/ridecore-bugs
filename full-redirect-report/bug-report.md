# A redirect can mark all 64 live entries free

**Fixed in the local RTL.** A misprediction can occur with the resolving
branch in the last slot of a full reorder buffer (ROB). All 64 entries
must survive. The original free list reported 64 free entries while the
restored rename table still pointed to a live writer. The local pipeline
now reports zero free entries and resumes retirement on the next cycle.
This issue is independent of the [earlier rename checkpoint bug](../README.md#checkpoint-counterexample).

## Reproduce

Run these commands from `example/ridecore-verify/full-redirect-report`.
The standalone tests require Bash and Icarus Verilog (`iverilog` and `vvp`).
The upstream commands extract commit `200c6a6` from local Git history with
`git archive` and `tar`. All build artifacts stay under `../tmp/full-redirect-repro/`.

```sh
./simulate.sh                        # Check the repaired local RTL
./simulate.sh --upstream             # Reproduce the original bug
./simulate.sh --candidate --upstream # Test the same fix on an upstream copy
```

[simulate.sh](simulate.sh) also accepts a Ridecore checkout path in place of
`--upstream`. By default the script requires all assertions to pass.
Only the unmodified `--upstream` run expects the two specific assertion
failures below. With `--candidate`, the script applies the comparison
change to a temporary copy of the free-list module. Both checkouts stay
unchanged.

* [check-count.v](check-count.v) checks reset and every combination of
  64 head positions and 64 nonempty retained lengths.
* [repro.v](repro.v) runs the simulation top (`topsim.v`) with its own
  predictor and memories. The test initializes predictor tables, GPRs and
  the data word at address zero. It waits for the redirect, checks the
  pre-edge state and checks both pointers, the x1 mapping and the free
  count one clock later. The control (`+control`) replaces MUL and LW with NOPs.

| RTL | Full-window miss cycle | Control miss cycle | Free after miss | Free in control |
| --- | ---: | ---: | ---: | ---: |
| Local before repair | 54 | 55 | **64** | 2 |
| Upstream `200c6a6` | 53 | 54 | **64** | 2 |
| Local after repair | 54 | 55 | 0 | 2 |
| Upstream with temporary repair | 53 | 54 | 0 | 2 |

Cycle 0 is the first state after synchronous reset. The traces below use
local cycle numbers.

### Lean and isolated predictor replay

With the [build prerequisites](../README.md#build-and-run), run
`make full-redirect` from `example/ridecore-verify`. This target is part of
`make test` and includes the local standalone reproducer. It also runs
[the isolated pipeline test](../tests/FullRedirect.v) and
[Lean](../tests/FullRedirect.lean) on the regenerated local model.
The isolated predictor selects fallthrough, with hit, history and target
zero. Instruction memory accepts requests immediately, offers the requested
16-byte line the next cycle and holds it until accepted. There is one
outstanding request at most, no response error and zero data memory input.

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

## Observed boundary on the repaired local pipeline

| Cycle | Head | Tail | Free | Observation |
| --- | ---: | ---: | ---: | --- |
| 51 | 23 | 20 | 3 | Three slots remain |
| 52 | 23 | 22 | 1 | One retirement and two allocations fill the ROB |
| 53 | 24 | 24 | 0 | Full, no retirement |
| 54 | 24 | 24 | 0 | Miss on tag 23, dispatch and retirement suppressed |
| 55 | 24 | 24 | 0 | All 64 entries survive, x1 maps to tag 23 |
| 56 | 26 | 24 | 2 | Two instructions retire |

At cycle 54, 24 instructions have retired and the committed PC is 96.
The live tags in order are 24 through 63 followed by 0 through 23.
Keeping the prefix through tag 23 keeps all 64 entries. In the control,
the miss occurs one cycle later with head 26 and the same resolver.
The redirect then discards tags 24 and 25 and correctly frees two slots.

## Cause and scope

[The pipeline](../../ridecore/src/fpga/pipeline.v#L947) sets `rrftagfix` to the
resolving tag plus one modulo 64. The
[upstream free-list manager](https://github.com/ridecore/ridecore/blob/200c6a663e01cb2231004bb2543e7ce8b1c92cca/src/fpga/rrf_freelistmanager.v#L23)
sets the high bit of the extended tail only when `comptr > rrftagfix`.
On a miss it subtracts the head from that extended tail and subtracts
the result from 64. Here both pointers are 24. The original calculation
treated the window as empty and marked all entries free. This contradicted
the restored x1 binding to tag 23. The local free-list module was identical
to the upstream version before this repair.

[The shared replay](../tests/CheckpointTrace.lean) constructs `Reachable`
from reset. It checks the Sail prefix consumed by the RTL, the pre-edge
`SimulationInvariant`, the environment and the next two supported reference
steps at word indices 24 and 25. On the regenerated local model,
`FullRedirect.witness` now proves that **the simulation invariant holds
after the redirect with exactly the same 64 live slots**. The replay
checks the resolver and all saved register mappings. The proof uses
`Invariant.redirect` to establish the post-edge hardware invariant and
shows that no instruction retires on this edge. Only the closed replay
uses `native_decide`. The implication from the certificate to preservation
uses the standard Lean axioms.

The MUL and LW are speculative at this boundary. Both lie outside the
integer fragment in `SupportedProgram`. The replay checks a finite prefix
through the redirect. Applying [RidecoreCorrect](../Refinement/Correctness.lean)
would require support at every reachable Sail state.

## Local repair

[rrf_freelistmanager.v](../../ridecore/src/fpga/rrf_freelistmanager.v#L24)
now sets the high bit when the pointers are equal on the miss path.

```diff
- wire hi = (comptr > rrftagfix) ? 1'b1 : 1'b0;
+ wire hi = (comptr >= rrftagfix) ? 1'b1 : 1'b0;
```

A valid redirect retains the resolving branch. Its retained length is
therefore in 1 through 64. [Owners.wrap](../Refinement/BranchSafety.lean)
proves that, given checkpoint ownership, the repaired tail equals the
head exactly when 64 entries survive. Setting the high bit on equality
makes the subtraction compute `(64 + 24) - 24 = 64` retained entries in
this trace. The resulting free count is zero. Unequal pointers give the
same result as before. Only the miss path uses `hi`, so reset still
reports 64 free entries and the ordinary allocation logic is unchanged.

The original free list failed all 64 equality cases and passed the
other 4,032 cases. The repaired local RTL and the temporary upstream
repair both passed reset and all 4,096 cases.

[Recovery.repair](../Refinement/Recovery.lean) proves the generated
free-count equation for arbitrary redirect inputs. `full_redirect` proves
the zero-free result for equal pointers. The recovery proof derives the
upper bound from the pre-edge window and handles all nonempty retained
prefixes through 64 slots. [CompletionSafety.control](../Refinement/BranchSafety.lean)
reduces general branch control to showing that completion ports never
write the ROB tags of branches that remain queued.

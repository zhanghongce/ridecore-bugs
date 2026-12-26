# A first BTB write can redirect a packet with no branch

**Status** — Fixed in the local [btb.v](../../ridecore/src/fpga/btb.v).
The [repair patch](repair.patch) also lets the test reconstruct the original
failure on a temporary copy.

On a simultaneous lookup and first write to the same branch target buffer
(BTB) slot, the original hit logic saw **the new valid bit and the old tag and target**.
If the old tag matches an ordinary instruction, the predictor can redirect
fetch even though neither instruction in the packet is a branch. There is
then no branch in that packet to detect the wrong path and flush it.

## Reproduce

From `example/ridecore-verify`, run `make btb` for the repaired RTL and
the Lean checks. Run `make btb-counterexample` to also verify that the
earlier RTL reproduces the failure. For just the RTL, run

```sh
bash btb-valid-report/simulate.sh
bash btb-valid-report/simulate.sh --original
```

The [script](simulate.sh) uses Icarus Verilog and writes the two builds
under `tmp/btb-valid/local` and `tmp/btb-valid/original`. The second
command uses `patch -R -o` to write a separate copy of `btb.v`.
The [BTB unit test](lookup.v) checks both lanes, second-lane masking,
reset with a stale tag, the first write after reset and replacement of
an already valid entry.

The [testbench](repro.v) runs the simulation top including the BTB, Gshare
and instruction memory interface. It initializes the integer registers and
BTB RAMs to zero and both prediction tables to weakly taken (2). It applies
reset and runs without forcing any pipeline or predictor signals. These are
specific initial RAM contents. Reset clears the valid vector and leaves the
tag and target memories alone. The control run changes only the initial tag
of invalid slot 0 to `0xffffffff`.

| Byte PC | Instruction | Next PC |
| ---: | --- | ---: |
| 0 | `addi x1,x1,1` | 4 |
| 4 | `nop` | 8 |
| 8 | `jal x0,+4088` | 4096 |
| 4096 | `jal x0,-4096` | 0 |

The rest of instruction memory contains NOPs. Each trip around the loop
increments x1 once.

| Run | Retired byte PCs | x1 after eight retirements |
| --- | --- | ---: |
| Sail program order | 0, 4, 8, 4096, 0, 4, 8, 4096 | 2 |
| Before repair | 0, 4, 8, 4096, 0, 4, **0, 4** | **3** |
| Before repair with control tag | 0, 4, 8, 4096, 0, 4, 8, 4096 | 2 |
| Repaired RTL with either initial tag | 0, 4, 8, 4096, 0, 4, 8, 4096 | 2 |

## Why the error survived retirement in the original RTL

1. The BTB indexes 512 entries with PC bits 11 through 3. PCs 0 and
   4096 share slot 0. Their full tags distinguish them.
2. On the falling edge of test cycle 12, the branch at 4096 trains slot
   0 while fetch looks up PC 0. Before the edge the slot is invalid.
   Both RAMs in [btb.v](../../ridecore/src/fpga/btb.v) use the inverted
   clock. [ram_sync_1r1w](../../ridecore/src/fpga/ram_sync.v) reads
   the old word on a same-address write. The RAM outputs therefore show
   tag 0 and target 0 while the stored tag becomes 4096.
3. The valid vector also updates on that falling edge. The combinational
   hit comparison now sees valid = 1 with tag 0. [Gshare](../../ridecore/src/fpga/gshare.v)
   allows a taken prediction on that hit. [Fetch](../../ridecore/src/fpga/pipeline_if.v)
   chooses target 0 in place of sequential PC 8.
4. The packet contains ADDI and NOP. Neither issues to the branch unit,
   so the next copy of that packet can retire. The BTB tag read on the
   following lookup is correct, but the extra fetch has already occurred.

The control tag prevents the accidental match. Choosing special initial
tags would leave the underlying timing error in place.

## Applied repair

The BTB registers one bit, `lookup_valid`, at the falling edge. Reset clears
it. Otherwise it samples the old valid bit indexed by the same PC as the RAM
reads. Both lane comparisons use that bit. The valid vector write is unchanged.
This aligns all three fields without adding a fetch stage. On the first
write, the lookup misses. On replacement, the old valid entry is still
usable for that lookup under the RTL's read-before-write semantics and a
fixed instruction image. If the implementation cannot guarantee that RAM
behavior, suppress hits on same-index writes using a collision bit sampled
on the lookup edge.

## Lean boundary and remaining work

[Replay.lean](Replay.lean) checks all eight Sail PCs, the final PC and x1.
It separately supplies the observed prediction decisions to the generated
pipeline, checks both retirement sequences and reports a violation of
[`PredictorWellFormed`](../Refinement/Correctness.lean) only on cycle 12
of the failing run. The Verilog test shows that the original connected
predictor produces that decision and the repaired predictor misses instead.

The two general refinement theorems assume this contract. Proving it for
the repaired connected predictor requires modeling the falling-edge lookup
before the rising-edge pipeline step. The BTB and Gshare table reads use
the falling edge. Gshare history and table writes use the rising edge.
The key invariant is that each valid lookup tag identifies a control-flow
instruction in the fixed image, established from reset and branch training.
The fetch proof must also check which lanes are valid. This regression
tests the repair on one program and leaves that general proof open.

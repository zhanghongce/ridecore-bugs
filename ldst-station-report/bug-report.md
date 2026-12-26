# A reused branch label removes a resolved store

A redirect can discard a live memory operation that precedes the branch.
The four-entry memory reservation station retains an entry's label after
the corresponding branch succeeds. Success clears its speculation bit.
The old redirect logic compares the retained label with the recovery
mask even when this bit is clear.

## Reproducer

[StationTrace.lean](StationTrace.lean) and [repro.v](repro.v) start from
reset. Two stores advance the station allocation pointer to slot 2. Then
22 dependent increments of x1 delay the oldest of three more stores.

| ROB tag | Station slot | Instruction |
| --- | --- | --- |
| 24 | 2 | SW x1,1024(x0) |
| 26 | 3 | SW x0,1028(x0) |
| 28 | 0 | SW x0,1032(x0) |

Five correctly predicted BNEs at word indices 25, 27, 29, 30 and 31
let a taken BEQ at 32 reuse label 2. Each of the three data words
initially holds 85. Cycles below use the testbench's pre-edge samples.

| Cycle | Original observation |
| --- | --- |
| 28 | Redirect mask 00010 matches slot 3. Busy is 1101 and all speculation bits are clear. |
| 29 | Busy becomes 0101. The in-order selector assumes a contiguous circular queue and chooses slot 0 ahead of slot 2. |
| 30 | Tag 28 enters the store buffer. |
| 50 | Tag 24 enters the store buffer with data 22. |
| 52 | Tag 24 retires. The buffer commits its oldest entry, belonging to tag 28. |
| 53 | Data memory receives 0 at byte address 1032. |
| 60 | The ROB is stuck at tag 26. The three words hold 85, 85, 0. |

After 26 retirements Sail expects 22, 85, 85. This violates finite-prefix
architectural correctness even without a progress requirement. The missing
entry also breaks the older-store requirement in `Ledger.IssueOrder`.

## Repair and verification

[The patch](repair.patch) retains each non-speculative entry regardless of
its saved label. A speculative entry still uses the original mask test.
The repaired trace accepts tags 24, 26, 28 in order and drains 22 to
address 1024 at cycle 53.

A second Verilog run uses `+mixed` to add a wrong-path store at word
index 33. At the redirect, slots 1 and 3 both hold label 2. Only slot 1
is speculative. The station is full before the redirect. The test checks
that the repaired hardware removes slot 1, keeps slot 3, and issues the
three surviving stores in order.

Run these commands from `example/ridecore-verify`.

* `bash ldst-station-report/simulate.sh` checks both RTL versions in Icarus.
* `make station-counterexample` reverses only this patch under `tmp`,
  regenerates the model and checks [Counterexample.lean](Counterexample.lean).
  The witness includes reset, environment, data bus and a supported Sail prefix.
* `make word-memory` checks [Replay.lean](Replay.lean) against the repaired
  model at prefixes of 54 and 60 inputs, using each prefix's retirement count.

The concrete Lean certificates use `native_decide`. These regression checks
cover this program and do not establish general issue ordering.

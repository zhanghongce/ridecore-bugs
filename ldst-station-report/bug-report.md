# A reused branch label removes a resolved store

A redirect can discard a live memory operation that precedes the branch.
The four-entry memory reservation station retains an entry's label after
the corresponding branch succeeds. Success clears its speculation bit.
The old redirect logic compares the retained label with the recovery
mask even when this bit is clear.

## Reproducer

The standalone [repro.v](repro.v) testbench starts from reset. Two stores
advance the station allocation pointer to slot 2. Then
22 dependent increments of x1 delay the oldest of three more stores.

| ROB tag | Station slot | Instruction |
| --- | --- | --- |
| 24 | 2 | SW x1,1024(x0) |
| 26 | 3 | SW x0,1028(x0) |
| 28 | 0 | SW x0,1032(x0) |

Five correctly predicted BNEs at word indices 25, 27, 29, 30 and 31
let a taken BEQ at 32 reuse label 2. Each of the three data words
initially holds 85. Cycles below use the normalized standalone testbench's
pre-edge samples, one cycle earlier than the original integrated trace.

| Normalized cycle | Original observation |
| --- | --- |
| 27 | Redirect mask 00010 matches slot 3. Busy is 1101 and all speculation bits are clear. |
| 28 | Busy becomes 0101. The in-order selector assumes a contiguous circular queue and chooses slot 0 ahead of slot 2. |
| 29 | Tag 28 enters the store buffer. |
| 49 | Tag 24 enters the store buffer with data 22. |
| 51 | Tag 24 retires. The buffer commits its oldest entry, belonging to tag 28. |
| 52 | Data memory receives 0 at byte address 1032. |
| 59 | The ROB is stuck at tag 26. The three words hold 85, 85, 0. |

After 26 retirements Sail expects 22, 85, 85. This violates finite-prefix
architectural correctness even without a progress requirement. The missing
entry also breaks the older-store requirement in `Ledger.IssueOrder`.

## The fix that can be applied and verification

The fix that can be applied is provided in [repair.patch](repair.patch).
It retains each non-speculative entry regardless of its saved label. A
speculative entry still uses the original mask test. With the fix that
can be applied, the trace accepts tags 24, 26, 28 in order and drains 22
to address 1024 at cycle 52.

A second Verilog run uses `+mixed` to add a wrong-path store at word
index 33. At the redirect, slots 1 and 3 both hold label 2. Only slot 1
is speculative. The station is full before the redirect. The test checks
that hardware with the fix that can be applied removes slot 1, keeps slot 3, and issues the
three surviving stores in order.

From the workspace root, run

```sh
bash ldst-station-report/simulate.sh
bash ldst-station-report/validate-fix.sh
```

`simulate.sh` compiles directly against upstream Ridecore and exposes the
lost-store failure. `validate-fix.sh` applies only this report's fix to one
temporary `rs_ldst.v` and runs the normal and mixed-store programs.

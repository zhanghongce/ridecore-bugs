# A held store misses branch resolution

The load/store stage retains a store and its speculation metadata while the
operation cannot complete. A correctly predicted branch can resolve while
that store is held. Upstream Ridecore does not clear the held store's
speculation bit when the resolving branch has the same label. A later
redirect can reuse that label and discard a store whose branch already
succeeded.

The fix that can be applied is supplied in [repair.patch](repair.patch).
It clears the held flag on a successful prediction with a matching label.
Issuing a new load/store request takes priority, and a different label
leaves the held flag unchanged.

## Reproduction

From the workspace root, run

```sh
bash stalled-store-report/simulate.sh
bash stalled-store-report/validate-fix.sh
```

`simulate.sh` compiles the testbench directly against upstream Ridecore and
exposes the stale flag. `validate-fix.sh` creates one temporary copy of
`pipeline.v`, applies only this report's fix, and expects the flag to clear.
The Ridecore checkout is not modified.

## Testbench

The [testbench](repro.v) initializes registers to zero. It fills the store
buffer and issues a later store with speculation label `00100`, then
resolves a correctly predicted branch with the same label.

| Byte PC | Instruction | Purpose |
|---|---|---|
| 0–88 | 23 × `addi x1,x1,1` | Delay both branches |
| 92, 96 | `beq x1,x0,+8` | Resolve two labels in consecutive cycles |
| 100–228 | 33 × `sw x0,offset(x0)` | Fill the store buffer and issue store 33 |

At cycle 51, the store buffer is full, the load/store issue signal is low,
the matching branch reports success, both held and branch labels are
`00100`, and the held speculation flag is set. At cycle 52 the observed
result distinguishes upstream from the fix:

| Cycle | Upstream RTL | With the fix that can be applied |
|---|---:|---:|
| 51 | Matching success, held flag = 1 | Matching success, held flag = 1 |
| 52 | Held flag remains **1** | Held flag becomes **0** |

The test stops after this check. It intentionally does not depend on later
store-buffer behavior, so it isolates this pipeline fix.

## Cause and fix

The load/store metadata registers are updated when a new request issues,
but upstream has no update for a request that remains held across a
successful branch resolution. The fix adds:

```verilog
end else if (prsuccess &&
             (buf_spectag_ldst == buf_spectag_branch)) begin
   buf_specbit_ldst <= 0;
end
```

This branch runs only when a new request is not being issued and the
resolved branch label matches the held label.

# JAL loses its link-register mapping on recovery when both dispatch lanes write the same register

On [upstream commit `200c6a6`](https://github.com/ridecore/ridecore/commit/200c6a663e01cb2231004bb2543e7ce8b1c92cca), I can reproduce an incorrect architectural result after a mispredicted JAL. Changing only the destination register of the **squashed** instruction changes the value retired by the jump target.

I used Icarus Verilog 11.0 with the unmodified upstream `src/fpga/topsim.v`, instruction memory and predictor. The test initializes x1 and x5 with instructions.

## Reproducer

From the workspace root, run

```sh
bash checkpoint-report/simulate.sh
bash checkpoint-report/validate-fix.sh
```

`simulate.sh` compiles directly against the nested upstream checkout and
expects the reported assertion failure. `validate-fix.sh` applies only
[repair.patch](repair.patch) to one temporary copy of `arf.v`, then runs
the bug-trigger and control programs. Both must retire `x1=52, x2=53`.

The following sequence starts at PC 0. Addresses are decimal byte offsets. The dependent increments delay retirement of the jump until after its target reads x1.

```asm
    addi x1, x0, 0
    addi x5, x0, 0
    .rept 10
    addi x5, x5, 1
    .endr
    jal  x1, target  # PC 48, link = 52
    addi x1, x0, 99  # PC 52, squashed. Change x1 to x3 for the control.
target:
    addi x2, x1, 1   # PC 56
```

**Expected** — Both runs should retire x1 = 52 and x2 = 53. JAL writes PC + 4 to x1 and jumps to PC 56.

| Destination at PC 52 | Actual x1 | Actual x2 |
| --- | ---: | ---: |
| x1 | 52 | **1** |
| x3 | 52 | 53 |

<details>
<summary>Standalone testbench and commands</summary>

Save this as `repro.v` in the root of a checkout of `200c6a663e01cb2231004bb2543e7ce8b1c92cca`.

```verilog
`include "constants.vh"
module repro;
  reg clk = 0, reset_x = 0;
  always #5 clk = ~clk;
  top rv(.clk(clk), .reset_x(reset_x));
  integer i, c, control;
  initial begin
    control = $test$plusargs("control");
    // Match the predictor initialization in the upstream simulation.
    for (i=0; i<`BTB_IDX_NUM; i=i+1) begin
      rv.pipe.pipe_if.brtbl.bia.mem[i] = 0;
      rv.pipe.pipe_if.brtbl.bta.mem[i] = 0;
    end
    for (i=0; i<`GSH_PHT_NUM; i=i+1) begin
      rv.pipe.pipe_if.gsh.prhisttbl.pht0.mem[i] = 2;
      rv.pipe.pipe_if.gsh.prhisttbl.pht1.mem[i] = 2;
    end
    for (i=0; i<512; i=i+1) rv.instmemory.mem[i] = {4{32'h00000013}};
    for (i=0; i<3; i=i+1) rv.instmemory.mem[i] = {4{32'h00128293}};
    rv.instmemory.mem[0][31:0] = 32'h00000093;  // addi x1,x0,0
    rv.instmemory.mem[0][63:32] = 32'h00000293; // addi x5,x0,0
    rv.instmemory.mem[3] = {32'h00000013, 32'h00108113,
                           control ? 32'h06300193 : 32'h06300093, 32'h008000ef};
    repeat (3) @(negedge clk);
    #1 reset_x = 1;
    @(negedge clk);
    for (c=0; c<45; c=c+1) begin
      if (rv.pipe.prmiss)
        $display("cycle %0d redirect, JAL tag=%0d, checkpoint=%b, saved busy=%b",
          c, rv.pipe.buf_rrftag_branch, rv.pipe.buf_spectag_branch,
          rv.pipe.aregfile.rt.busy_1[1]);
      if (rv.pipe.inst1_id == 32'h00108113 && !rv.pipe.inv1_id && !rv.pipe.stall_DP)
        $display("cycle %0d target, busy=%b, operand=%0d, ready=%b",
          c, rv.pipe.abusy1_1, rv.pipe.opr1_1, rv.pipe.rdy1_1);
      @(negedge clk);
    end
    $display("x1=%0d x2=%0d", rv.pipe.aregfile.regfile.mem[1],
                             rv.pipe.aregfile.regfile.mem[2]);
    if (rv.pipe.aregfile.regfile.mem[1] !== 52 ||
        rv.pipe.aregfile.regfile.mem[2] !== 53)
      $fatal(1, "Expected x1=52 and x2=53");
    $finish;
  end
endmodule
```

Run in Bash from the repository root. Use the simulation top included in the file list.

```bash
src=src/fpga
files=()
for f in "$src"/*.v; do
  case "$f" in */top.v|*/system.v|*/uart.v|*/imem_outa.v|*/define.v) continue;; esac
  files+=("$f")
done
iverilog -g2012 -I"$src" -s repro -o repro.vvp repro.v "${files[@]}"
vvp repro.vvp +control   # passes, x1=52 x2=53
vvp repro.vvp            # assertion fails, x1=52 x2=1
```

</details>

## Trace

| Cycle | Failing run | Control |
| ---: | --- | --- |
| 8 | JAL and ADDI both write x1 | JAL writes x1, ADDI writes x3 |
| 10 | Redirect, checkpoint `00010`, saved x1 busy = 0 | Same redirect, saved x1 busy = 1, result tag 12 |
| 13 | Redispatched target takes operand 0, ready = 1 | Redispatched target takes operand 52, ready = 1 |
| 25 | JAL retires x1 = 52 | Same |
| 26 | Target retires x2 = 1 | Target retires x2 = 53 |

The target also appears at cycle 9 on the predicted sequential path. That copy is flushed at cycle 10. The copy dispatched at cycle 13 is the one that retires.

## Suspected cause

The JAL in lane 1 gets result tag 12 and the younger ADDI in lane 2 gets tag 13. The speculative master table should give lane 2 priority for x1. The jump’s checkpoint must preserve lane 1’s mapping because lane 2 is younger than the jump.

1. [The pipeline masks](https://github.com/ridecore/ridecore/blob/200c6a663e01cb2231004bb2543e7ce8b1c92cca/src/fpga/pipeline.v#L874-L878) give `wesetvec1 = 11111` and `wesetvec2 = 11101`. Only lane 1 is visible to checkpoint bank 1.
2. [Global same-destination priority](https://github.com/ridecore/ridecore/blob/200c6a663e01cb2231004bb2543e7ce8b1c92cca/src/fpga/arf.v#L247-L251) sets `settagbusy1_prior2 = 0`. [The busy logic for bank 1](https://github.com/ridecore/ridecore/blob/200c6a663e01cb2231004bb2543e7ce8b1c92cca/src/fpga/arf.v#L302-L304) uses that value, so neither lane sets `busy_1[1]`.
3. The [lane 1 tag condition](https://github.com/ridecore/ridecore/blob/200c6a663e01cb2231004bb2543e7ce8b1c92cca/src/fpga/arf.v#L842-L845) also fails because the two speculation tags are both `00010`. In addition, [the masked lane 2 write](https://github.com/ridecore/ridecore/blob/200c6a663e01cb2231004bb2543e7ce8b1c92cca/src/fpga/arf.v#L982-L983) assigns the old tag bit back to the same destination. That later nonblocking assignment would override a corrected lane 1 write. The pattern repeats across tag bits.
4. [Recovery restores bank 1](https://github.com/ridecore/ridecore/blob/200c6a663e01cb2231004bb2543e7ce8b1c92cca/src/fpga/arf.v#L457-L464). With busy clear, [the operand selector](https://github.com/ridecore/ridecore/blob/200c6a663e01cb2231004bb2543e7ce8b1c92cca/src/fpga/srcopr_manager.v#L17-L22) accepts the old committed value of x1 as ready.

## The fix that can be applied and regression

The checkpoint busy enables previously reused the master-table
same-destination priority, so lane 1 could fail to set a checkpoint busy
bit even when lane 2 was excluded by that checkpoint's visibility mask.
The fix computes each checkpoint busy enable from its own lane mask:

```verilog
setbusy1_b = settagbusy1 && wesetvec1[b]
setbusy2_b = settagbusy2 && wesetvec2[b]
```

The existing lane-2 checkpoint updates use a self-assignment when their
bank mask is clear. That self-assignment occurs after the lane-1 update
and can restore the old tag. The patch therefore reapplies lane 1's six
tag bits after both lane blocks whenever lane 1 is visible and lane 2 is
masked from that bank. If both lanes are visible, the existing lane-2
write still runs last and retains priority. The master table keeps its
original same-destination priority.

Both programs above completed with x1 = 52 and x2 = 53 after applying
only this patch. A useful additional regression would check every bank
on ordinary dispatch edges, including simultaneous retirement, to ensure
the checkpoint busy bit and tag agree with the visible writer.

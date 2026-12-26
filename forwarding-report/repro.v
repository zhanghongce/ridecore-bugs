`include "constants.vh"

// No forces. Use the simulation top with the RTL predictor and memories.
// +control moves only the taken branch, delaying its redirect by one cycle.
module repro;
  reg clk = 0, reset_x = 0;
  always #5 clk = ~clk;
  top rv(.clk(clk), .reset_x(reset_x));

  integer i, cycle, branch_word, successes, redirects;
  reg control, stalled, dispatched, completed, missed, reused, captured;
  wire consumer = rv.pipe.reserv_alu2.busyvec[0] &&
                  rv.pipe.reserv_alu2.ent0.rrftag == 27;
  wire ready = rv.pipe.reserv_alu2.ent0.valid1;
  wire [31:0] src = rv.pipe.reserv_alu2.ent0.src1;

  initial begin
    control = $test$plusargs("control");
    branch_word = control ? 73 : 71;
    successes = 0;
    redirects = 0;
    stalled = 0;
    dispatched = 0;
    completed = 0;
    missed = 0;
    reused = 0;
    captured = 0;

    for (i=0; i<`BTB_IDX_NUM; i=i+1) begin
      rv.pipe.pipe_if.brtbl.bia.mem[i] = 0;
      rv.pipe.pipe_if.brtbl.bta.mem[i] = 0;
    end
    for (i=0; i<`GSH_PHT_NUM; i=i+1) begin
      rv.pipe.pipe_if.gsh.prhisttbl.pht0.mem[i] = 2;
      rv.pipe.pipe_if.gsh.prhisttbl.pht1.mem[i] = 2;
    end
    for (i=0; i<32; i=i+1) rv.pipe.aregfile.regfile.mem[i] = 0;
    for (i=0; i<512; i=i+1) rv.instmemory.mem[i] = {4{32'h00000013}};
    for (i=0; i<=22; i=i+1)
      rv.instmemory.mem[i/4][(i%4)*32+:32] = 32'h00108093; // addi x1,x1,1
    for (i=23; i<=26; i=i+1)
      rv.instmemory.mem[i/4][(i%4)*32+:32] = 32'h00001463; // bne x0,x0,+8
    rv.instmemory.mem[6][127:96] = 32'h00108113;          // addi x2,x1,1
    rv.instmemory.mem[branch_word/4][(branch_word%4)*32+:32] = 32'h00000463;

    repeat (3) @(negedge clk);
    #1 reset_x = 1;
    @(negedge clk);
    for (cycle=0; cycle<=67; cycle=cycle+1) begin
      if (rv.pipe.pc_id == 88 && rv.pipe.rrfptr == 22) begin
        $display("cycle %0d PC=88 stall_DP=%b stall_ID=%b spec1_id=%b sptag1_id=%b",
                 cycle, rv.pipe.stall_DP, rv.pipe.stall_ID, rv.pipe.spec1_id, rv.pipe.sptag1_id);
        if (rv.pipe.stall_DP && !rv.pipe.stall_ID && !rv.pipe.spec1_id)
          stalled = 1;
        if (stalled && !rv.pipe.stall_DP && rv.pipe.sptag1_id == 1)
          dispatched = 1;
      end
      if (rv.pipe.prsuccess) successes = successes + 1;
      if (rv.pipe.prmiss) begin
        redirects = redirects + 1;
        if (rv.pipe.buf_pc_branch !== 4*branch_word || rv.pipe.spectagfix !== 1)
          $fatal(1, "Unexpected redirect PC or mask");
        $display("cycle %0d redirect PC=%0d mask=%b", cycle, rv.pipe.buf_pc_branch, rv.pipe.spectagfix);
      end

      if (!completed && rv.pipe.robwe_alu2 && rv.pipe.buf_rrftag_alu2 == 22) begin
        if (rv.pipe.buf_pc_alu2 !== 88 || rv.pipe.result_alu2 !== 23 ||
            rv.pipe.buf_dstval_alu2 !== 1 || rv.pipe.prmiss !== !control ||
            consumer !== 1 || ready !== 0 || src !== 22)
          $fatal(1, "Expected producer 22 and waiting consumer 27");
        completed = 1;
        missed = rv.pipe.kill_speculative_alu2;
        $display("cycle %0d producer tag=22 result=%0d spec=%b killed=%b consumer.nextvalid1=%b",
                 cycle, rv.pipe.result_alu2, rv.pipe.buf_specbit_alu2, missed,
                 rv.pipe.reserv_alu2.ent0.nextvalid1);
        if (rv.pipe.reserv_alu2.ent0.nextvalid1 !== !missed)
          $fatal(1, "Unexpected wakeup");
      end
      if (missed && !reused && rv.pipe.robwe_alu1 && rv.pipe.buf_rrftag_alu1 == 22) begin
        if (consumer !== 1 || ready !== 0 || src !== 22 ||
            rv.pipe.reserv_alu2.ent0.nextvalid1 !== 1 || rv.pipe.result_alu1 !== 0)
          $fatal(1, "Unexpected replacement writer or consumer");
        $display("cycle %0d reused tag=22 PC=%0d result=0 wakes consumer 27", cycle, rv.pipe.buf_pc_alu1);
        reused = 1;
      end
      if (completed && consumer && ready && !captured) begin
        if (src !== (missed ? 0 : 23)) $fatal(1, "Unexpected consumer data");
        $display("cycle %0d consumer 27 captured %0d", cycle, src);
        captured = 1;
      end
      @(negedge clk);
    end
    if (!stalled || !dispatched || !completed || !captured || successes != 4 ||
        redirects != 1 || rv.pipe.aregfile.regfile.mem[1] !== 23)
      $fatal(1, "Incomplete stimulus");
    if (missed && reused && rv.pipe.aregfile.regfile.mem[2] === 1)
      $fatal(1, "Stale tag 22: x2=1, expected 24");
    if (missed !== 0 || rv.pipe.aregfile.regfile.mem[2] !== 24)
      $fatal(1, "Unexpected forwarding result");
    $display("PASS: x1=23 x2=24");
    $finish;
  end
endmodule

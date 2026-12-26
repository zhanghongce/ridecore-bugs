`include "constants.vh"

// Run with +control to replace the MUL and LW with NOPs.
// Use the simulation top, including its predictor and instruction memory.
module repro;
  reg clk = 0, reset_x = 0;
  always #5 clk = ~clk;
  top rv(.clk(clk), .reset_x(reset_x));

  wire [5:0] link = {rv.pipe.aregfile.rt.tag5_master[1], rv.pipe.aregfile.rt.tag4_master[1],
                     rv.pipe.aregfile.rt.tag3_master[1], rv.pipe.aregfile.rt.tag2_master[1],
                     rv.pipe.aregfile.rt.tag1_master[1], rv.pipe.aregfile.rt.tag0_master[1]};
  integer i, cycle, head, expected_free;
  reg control;
  initial begin
    control = $test$plusargs("control");
    head = control ? 26 : 24;
    expected_free = control ? 2 : 0;

    // Initialize the predictor tables as in the upstream simulation.
    for (i=0; i<`BTB_IDX_NUM; i=i+1) begin
      rv.pipe.pipe_if.brtbl.bia.mem[i] = 0;
      rv.pipe.pipe_if.brtbl.bta.mem[i] = 0;
    end
    for (i=0; i<`GSH_PHT_NUM; i=i+1) begin
      rv.pipe.pipe_if.gsh.prhisttbl.pht0.mem[i] = 2;
      rv.pipe.pipe_if.gsh.prhisttbl.pht1.mem[i] = 2;
    end
    for (i=0; i<32; i=i+1) rv.pipe.aregfile.regfile.mem[i] = 0;
    rv.datamemory.mem[0] = 0;

    // Each instruction memory line contains four words, lowest PC first.
    for (i=0; i<512; i=i+1) rv.instmemory.mem[i] = {4{32'h00000013}};
    for (i=1; i<25; i=i+1)
      rv.instmemory.mem[i/4][(i%4)*32+:32] = 32'h00408093; // addi x1,x1,4
    rv.instmemory.mem[0][31:0] = 32'h00400093;            // addi x1,x0,4
    rv.instmemory.mem[2] = {4{32'h004080e7}};             // jalr x1,4(x1)
    if (!control) begin
      rv.instmemory.mem[6][95:64] = 32'h02000133;         // mul x2,x0,x0
      rv.instmemory.mem[6][127:96] = 32'h00002183;        // lw x3,0(x0)
    end
    rv.instmemory.mem[21][127:96] = 32'h008000ef;         // jal x1,+8

    repeat (3) @(negedge clk);
    #1 reset_x = 1;
    @(negedge clk);
    // Fetch latency differs between the local and upstream pipelines.
    for (cycle=0; cycle<80; cycle=cycle+1) begin
      if (rv.pipe.prmiss === 1'b1) begin
        $display("cycle %0d redirect PC=%0d target=%0d tag=%0d head=%0d tail=%0d free=%0d",
                 cycle, rv.pipe.buf_pc_branch, rv.pipe.jmpaddr, rv.pipe.buf_rrftag_branch,
                 rv.pipe.comptr, rv.pipe.rrfptr, rv.pipe.freenum);
        if (rv.pipe.buf_pc_branch !== 348 || rv.pipe.jmpaddr !== 356 ||
            rv.pipe.buf_rrftag_branch !== 23 || rv.pipe.rrftagfix !== 24 ||
            rv.pipe.comptr !== head || rv.pipe.rrfptr !== head || rv.pipe.freenum !== 0)
          $fatal(1, "Unexpected pre-redirect state");

        @(negedge clk);
        $display("cycle %0d after redirect head=%0d tail=%0d free=%0d x1_tag=%0d",
                 cycle+1, rv.pipe.comptr, rv.pipe.rrfptr, rv.pipe.freenum, link);
        if (rv.pipe.comptr !== head || rv.pipe.rrfptr !== 24 ||
            rv.pipe.aregfile.rt.busy_master[1] !== 1'b1 || link !== 23)
          $fatal(1, "Unexpected pointers or x1 mapping after redirect");
        if (rv.pipe.freenum !== expected_free)
          $fatal(1, "Expected %0d free entries, got %0d", expected_free, rv.pipe.freenum);
        $display("PASS: %0d retained, %0d free", 64-expected_free, expected_free);
        $finish;
      end
      @(negedge clk);
    end
    $fatal(1, "Timed out waiting for the redirect");
  end
endmodule

`include "constants.vh"

// Focused pipeline test: a held store must observe a matching branch success.
module repro;
  reg clk = 0, reset_x = 0;
  always #5 clk = ~clk;
  top rv(.clk(clk), .reset_x(reset_x));

  integer i, cycle;
  reg repaired;

  task put(input integer k, input [31:0] word);
    rv.instmemory.mem[k/4][(k%4)*32+:32] = word;
  endtask

  initial begin
    repaired = !$test$plusargs("original");

    for (i=0; i<`BTB_IDX_NUM; i=i+1) begin
      rv.pipe.pipe_if.brtbl.bia.mem[i] = 0;
      rv.pipe.pipe_if.brtbl.bta.mem[i] = 0;
    end
    for (i=0; i<`GSH_PHT_NUM; i=i+1) begin
      rv.pipe.pipe_if.gsh.prhisttbl.pht0.mem[i] = 2;
      rv.pipe.pipe_if.gsh.prhisttbl.pht1.mem[i] = 2;
    end
    for (i=0; i<32; i=i+1)
      rv.pipe.aregfile.regfile.mem[i] = 0;
    for (i=0; i<512; i=i+1)
      rv.instmemory.mem[i] = {4{32'h00000013}};

    // Fill the store buffer and issue a store with speculation label 00100.
    for (i=0; i<23; i=i+1)
      put(i, 32'h00108093);                    // addi x1,x1,1
    put(23, 32'h00008463);                     // beq x1,x0,+8
    put(24, 32'h00008463);                     // beq x1,x0,+8
    for (i=0; i<33; i=i+1)
      put(25+i, 32'h40002023+((i%8)<<9)+((i/8)<<25));

    repeat (3) @(negedge clk);
    #1 reset_x = 1;
    @(negedge clk);

    for (cycle=0; cycle<60; cycle=cycle+1) begin
      if (cycle == 51) begin
        if (rv.pipe.sb_full !== 1 || rv.pipe.issue_ldst !== 0 ||
            rv.pipe.prsuccess !== 1 || rv.pipe.buf_spectag_branch !== 4 ||
            rv.pipe.buf_spectag_ldst !== 4 ||
            rv.pipe.buf_specbit_ldst !== 1)
          $fatal(1, "Expected a held store on matching branch success");
      end

      if (cycle == 52) begin
        $display("cycle 52 matching-success flag=%b (repaired=%b)",
          rv.pipe.buf_specbit_ldst, repaired);
        if (rv.pipe.buf_specbit_ldst !== !repaired)
          $fatal(1, "Unexpected speculation flag after matching branch success");
        $display("PASS stalled-store held flag (repaired=%b)", repaired);
        $finish;
      end

      @(negedge clk);
    end

    $fatal(1, "Timed out waiting for the matching branch success");
  end
endmodule

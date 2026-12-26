`include "constants.vh"
module repro;
  reg clk=0, reset_x=0;
  always #5 clk=~clk;
  top rv(.clk(clk),.reset_x(reset_x));
  integer i,cycle,writes=0,commits=0;
  reg repaired,loaded=0;
  wire [31:0] x2 = rv.pipe.aregfile.regfile.mem[2];
  task put(input integer k, input [31:0] word);
    rv.instmemory.mem[k/4][(k%4)*32+:32] = word;
  endtask
  initial begin
    repaired = !$test$plusargs("original");
    for (i=0;i<`BTB_IDX_NUM;i=i+1) begin
      rv.pipe.pipe_if.brtbl.bia.mem[i] = 0;
      rv.pipe.pipe_if.brtbl.bta.mem[i] = 0;
    end
    for (i=0;i<`GSH_PHT_NUM;i=i+1) begin
      rv.pipe.pipe_if.gsh.prhisttbl.pht0.mem[i]=2;
      rv.pipe.pipe_if.gsh.prhisttbl.pht1.mem[i]=2;
    end
    for (i=0;i<32;i=i+1) rv.pipe.aregfile.regfile.mem[i]=0;
    for (i=0;i<512;i=i+1) rv.instmemory.mem[i]={4{32'h00000013}};
    for(i=0;i<23;i=i+1) put(i,32'h00108093); // addi x1,x1,1
    put(23,32'h00008463); // beq x1,x0,+8
    put(24,32'h00008463); // beq x1,x0,+8
    for(i=0;i<33;i=i+1) begin
      // sw x0,1024+4*i(x0), with the S-type immediate split across two fields
      put(25+i,32'h40002023+((i%8)<<9)+((i/8)<<25));
      rv.datamemory.mem[256+i]=85;
    end
    for(i=58;i<62;i=i+1) put(i,32'h00001463); // bne zero,zero,+8
    put(62,32'h00000463); // beq zero,zero,+8
    put(64,32'h48002103); // lw x2,1152(x0)
    repeat(3) @(negedge clk);
    #1 reset_x=1;
    @(negedge clk);
    for(cycle=0;cycle<100;cycle=cycle+1) begin
      if(cycle==52) begin
        if(rv.pipe.sb_full !== 1 || rv.pipe.stfin !== 0 || rv.pipe.storeaddr !== 1152 ||
           rv.pipe.prsuccess !== 1 || rv.pipe.buf_spectag_branch !== 4 ||
           rv.pipe.buf_spectag_ldst !== 4 || rv.pipe.buf_specbit_ldst !== 1 ||
           rv.pipe.issue_ldst !== 0)
          $fatal(1,"Expected a held store on matching branch success");
      end
      if(cycle==56) begin
        if(rv.pipe.stfin !== 1 || rv.pipe.storeaddr !== 1152 ||
           rv.pipe.buf_specbit_ldst !== !repaired)
          $fatal(1,"Unexpected speculation state on retry");
        $display("cycle 56 retry with flag=%b",rv.pipe.buf_specbit_ldst);
      end
      if(cycle==60 && (rv.pipe.prmiss !== 1 || rv.pipe.spectagfix !== 4 ||
         rv.pipe.sb.valid[0] !== 1 || rv.pipe.sb.specbit[0] !== !repaired))
        $fatal(1,"Expected label reuse while slot zero is live");
      if(cycle==61 && rv.pipe.sb.valid[0] !== repaired)
        $fatal(1,"Unexpected buffer state after redirect");
      if(rv.pipe.memoccupy_ld) begin
        loaded=1;
        if(rv.pipe.ldaddr !== 1152 || rv.pipe.hitsb !== repaired)
          $fatal(1,"Unexpected load or forwarding result");
      end
      if(rv.pipe.stcommit) commits=commits+1;
      if(rv.pipe.dmem_we) begin
        if(rv.pipe.dmem_addr !== 1024+4*writes || rv.pipe.dmem_wdata !== 0)
          $fatal(1,"Wrong store order or value at write %0d",writes);
        writes=writes+1;
      end
      @(negedge clk);
    end
    if(!loaded || commits!=33 || rv.pipe.aregfile.regfile.mem[1] !== 23)
      $fatal(1,"Incomplete program");
    if(x2 !== (repaired ? 0 : 85) || writes != (repaired ? 33 : 32))
      $fatal(1,"Unexpected x2=%0d or write count=%0d",x2,writes);
    for(i=0;i<33;i=i+1)
      if(rv.datamemory.mem[256+i] !== ((!repaired && i==32) ? 85 : 0))
        $fatal(1,"Unexpected RAM word %0d",256+i);
    $display("commits=%0d writes=%0d x2=%0d RAM[288]=%0d",
      commits,writes,x2,rv.datamemory.mem[288]);
    $finish;
  end
endmodule

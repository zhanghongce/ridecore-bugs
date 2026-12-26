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
    for(i=0;i<24;i=i+1) put(i,32'h00108093); // addi x1,x1,1
    put(24,32'h00008463); // beq x1,x0,+8
    for(i=0;i<33;i=i+1) begin
      // sw x0,1024+4*i(x0), with the S-type immediate split across two fields
      put(25+i,32'h40002023+((i%8)<<9)+((i/8)<<25));
      rv.datamemory.mem[256+i]=85;
    end
    put(58,32'h40002103); // lw x2,1024(x0)
    repeat(3) @(negedge clk);
    #1 reset_x=1;
    @(negedge clk);
    for(cycle=0;cycle<100;cycle=cycle+1) begin
      if(cycle==54) begin
        $display("cycle 54 full=%b stfin=%b head=%0d incoming=%0d valid=%h dmem_we=%b ptrs=%0d/%0d",
          rv.pipe.sb_full,rv.pipe.stfin,rv.pipe.sb.addr[0],rv.pipe.storeaddr,
          rv.pipe.sb.valid,rv.pipe.dmem_we,rv.pipe.sb.finptr,rv.pipe.sb.retptr);
        if (repaired) begin
          if(rv.pipe.sb_full !== 1 || rv.pipe.sb.valid !== 32'hffffffff ||
             rv.pipe.sb.finptr !== 0 || rv.pipe.sb.retptr !== 0 ||
             rv.pipe.sb.addr[0] !== 1024 || rv.pipe.storeaddr !== 1152 ||
             rv.pipe.stfin !== 0 || rv.pipe.dmem_we !== 0)
            $fatal(1,"Expected the repaired store to wait while full");
        end else begin
          // On the vulnerable pipeline the overwrite and tail advance may
          // already be visible at this sample.
          if(rv.pipe.sb_full !== 0 || rv.pipe.sb.valid !== 32'hffffffff ||
             rv.pipe.sb.finptr !== 1 || rv.pipe.sb.retptr !== 0 ||
             rv.pipe.sb.addr[0] !== 1152 || rv.pipe.storeaddr !== 1152 ||
             rv.pipe.stfin !== 1 || rv.pipe.dmem_we !== 0)
            $fatal(1,"Expected the vulnerable store to overwrite the head");
        end
      end
      if(cycle==55 && rv.pipe.sb.addr[0] !== (repaired ? 1024 : 1152))
        $fatal(1,"Unexpected head address after full-buffer enqueue");
      if(repaired && cycle==56 && rv.pipe.memoccupy_ld !== 0)
        $fatal(1,"Unexpected load timing after the full-buffer stall");
      if(rv.pipe.memoccupy_ld) loaded=1;
      if(rv.pipe.stcommit) commits=commits+1;
      if(rv.pipe.dmem_we) begin
        if(repaired && (rv.pipe.dmem_addr !== 1024+4*writes || rv.pipe.dmem_wdata !== 0))
          $fatal(1,"Wrong store order or value at write %0d",writes);
        writes=writes+1;
      end
      @(negedge clk);
    end
    if(!loaded || commits!=33 || rv.pipe.aregfile.regfile.mem[1] !== 24)
      $fatal(1,"Incomplete program");
    if(x2 !== (repaired ? 0 : 85) || writes != (repaired ? 33 : 32))
      $fatal(1,"Unexpected x2=%0d or write count=%0d",x2,writes);
    for(i=0;i<33;i=i+1)
      if(rv.datamemory.mem[256+i] !== ((!repaired && i<2) ? 85 : 0))
        $fatal(1,"Unexpected RAM word %0d",256+i);
    $display("commits=%0d writes=%0d x2=%0d RAM[256]=%0d RAM[257]=%0d",
      commits,writes,x2,rv.datamemory.mem[256],rv.datamemory.mem[257]);
    $finish;
  end
endmodule

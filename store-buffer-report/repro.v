`include "constants.vh"
module repro;
  reg clk=0, reset_x=0;
  always #5 clk=~clk;
  top rv(.clk(clk),.reset_x(reset_x));
  localparam N=18;
  integer i,cycle;
  reg repaired;
  reg wrote=0, committed=0, loaded=0;
  wire [31:0] x2 = rv.pipe.aregfile.regfile.mem[2];
  wire [31:0] data = rv.datamemory.mem[256];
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
    rv.datamemory.mem[256]=32'h55;
    for(i=0;i<N;i=i+1) put(i,32'h00108093); // addi x1,x1,1
    put(N,32'h00001463); // bne zero zero +8
    put(N+1,32'h40002023); // sw zero 1024(zero)
    for(i=N+2;i<N+6;i=i+1) put(i,32'h00001463);
    put(N+6,32'h00000463); // beq zero zero +8
    put(N+8,32'h40002103); // lw x2 1024(zero)
    repeat(3) @(negedge clk);
    #1 reset_x=1;
    @(negedge clk);
    for (cycle=0;cycle<49;cycle=cycle+1) begin
      if (cycle == 14) begin
        if ({rv.pipe.stfin,rv.pipe.prsuccess,rv.pipe.buf_specbit_ldst} !== 3'b111 ||
            rv.pipe.buf_spectag_branch !== 2 || rv.pipe.buf_spectag_ldst !== 2 ||
            rv.pipe.storeaddr !== 1024 || rv.pipe.storedata !== 0)
          $fatal(1,"Missing concurrent store and prediction success");
        $display("cycle 14 store 0 to 1024 with resolving tag 2");
      end
      if (cycle == 15 && (rv.pipe.sb.valid !== 1 || rv.pipe.sb.specbit[0] !== !repaired))
        $fatal(1,"Unexpected store speculation state");
      if (cycle == 22) begin
        if (rv.pipe.prmiss !== 1 || rv.pipe.buf_pc_branch !== 96 ||
            rv.pipe.spectagfix !== 2 || rv.pipe.sb.valid !== 1)
          $fatal(1,"Missing redirect with reused label");
        $display("cycle 22 mask=%b store flag=%b",rv.pipe.spectagfix,rv.pipe.sb.specbit[0]);
      end
      if (rv.pipe.memoccupy_ld) begin
        if (rv.pipe.ldaddr !== 1024 || rv.pipe.hitsb !== repaired)
          $fatal(1,"Unexpected load address or store buffer hit");
        loaded=1;
        $display("cycle %0d load hit=%b",cycle,rv.pipe.hitsb);
      end
      if (rv.pipe.stcommit) committed=1;
      if (rv.pipe.dmem_we) begin
        if (!committed || wrote || rv.pipe.dmem_addr !== 1024 || rv.pipe.dmem_wdata !== 0)
          $fatal(1,"Unexpected RAM write");
        wrote=1;
      end
      @(negedge clk);
    end
    if (!loaded || !committed || rv.pipe.aregfile.regfile.mem[1] !== N ||
        rv.pipe.rob.comptr !== 27)
      $fatal(1,"Incomplete program");
    if (repaired) begin
      if (x2 !== 0 || data !== 0 || !wrote) $fatal(1,"Store lost");
      $display("Repair passed with x2=0 RAM[256]=0");
    end else begin
      if (x2 !== 85 || data !== 85 || wrote) $fatal(1,"Expected stale word");
      $display("Reproduced stale x2=85 RAM[256]=85");
    end
    $finish;
  end
endmodule

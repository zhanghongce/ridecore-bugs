`include "constants.vh"
module repro;
  reg clk=0, reset_x=0;
  always #5 clk=~clk;
  top rv(.clk(clk),.reset_x(reset_x));
  localparam N=24;
  integer i,cycle;
  reg repaired, mixed;
  integer accepted=0;
  wire [3:0] busy = rv.pipe.busyvec_ldst;
  wire [5:0] tag = rv.pipe.buf_rrftag_ldst;
  task put(input integer k, input [31:0] word);
    rv.instmemory.mem[k/4][(k%4)*32+:32] = word;
  endtask
  initial begin
    mixed = $test$plusargs("mixed");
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
    put(0,32'h40002623); // sw x0,1036
    put(1,32'h40002823); // sw x0,1040
    put(N,32'h40102023); // sw x1,1024
    put(N+1,32'h00001463); // bne
    put(N+2,32'h40002223); // sw x0,1028
    put(N+3,32'h00001463); // bne
    put(N+4,32'h40002423); // sw x0,1032
    for(i=N+5;i<N+8;i=i+1) put(i,32'h00001463);
    put(N+8,32'h00000463); // beq +8
    // A wrong-path store with the same label must still be flushed.
    if (mixed) put(N+9,32'h40002a23); // sw x0,1044
    rv.datamemory.mem[257]=32'h55;
    rv.datamemory.mem[258]=32'h55;
    repeat(3) @(negedge clk);
    #1 reset_x=1;
    @(negedge clk);
    for(cycle=0;cycle<60;cycle=cycle+1) begin
      if (cycle==28 && {rv.pipe.prmiss, busy, rv.pipe.reserv_ldst.specbitvec,
                       rv.pipe.reserv_ldst.spectag_3, rv.pipe.spectagfix}
                       !== {1'b1,(mixed ? 4'b1111 : 4'b1101),
                            (mixed ? 4'b0010 : 4'b0000),5'd2,5'd2})
        $fatal(1,"missing redirect with reused label");
      if (mixed && cycle==28 && rv.pipe.reserv_ldst.spectag_1 !== 5'd2)
        $fatal(1,"missing speculative entry with matching label");
      if (cycle==29 && {busy,rv.pipe.issue_ldst} !==
                       (repaired ? 5'b11010 : 5'b01011))
        $fatal(1,"unexpected station after redirect");
      if (rv.pipe.stfin) begin
        $display("cycle %0d store accepted, tag %0d",cycle,tag);
        case (accepted)
          0,1: if (tag !== accepted[5:0]) $fatal(1,"initial store");
          2: if (tag !== (repaired ? 6'd24 : 6'd28)) $fatal(1,"first store");
          3: if (tag !== (repaired ? 6'd26 : 6'd24)) $fatal(1,"second store");
          4: if (!repaired || tag !== 6'd28) $fatal(1,"third store");
          default: $fatal(1,"extra store");
        endcase
        accepted=accepted+1;
      end
      if (cycle==52 && {rv.pipe.rob.comptr,rv.pipe.stcommit} !== {6'd24,1'b1})
        $fatal(1,"expected tag 24 retirement");
      if (cycle==53) begin
        $display("cycle 53 write [%0d] = %0d",rv.pipe.dmem_addr,rv.pipe.dmem_wdata);
        if ({rv.pipe.dmem_we,rv.pipe.dmem_addr,rv.pipe.dmem_wdata} !==
            (repaired ? {1'b1,32'd1024,32'd22} : {1'b1,32'd1032,32'd0}))
          $fatal(1,"unexpected drain");
      end
      @(negedge clk);
    end
    if (accepted != (repaired ? 5 : 4) ||
        rv.pipe.rob.comptr !== (repaired ? 6'd32 : 6'd26) ||
        {rv.datamemory.mem[256],rv.datamemory.mem[257],rv.datamemory.mem[258]} !==
          (repaired ? {32'd22,32'd0,32'd0} : {32'd85,32'd85,32'd0}))
      $fatal(1,"unexpected final state");
    $display("PASS station label reuse (repaired=%b, mixed=%b)",repaired,mixed);
    $finish;
  end
endmodule

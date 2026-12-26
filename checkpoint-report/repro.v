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

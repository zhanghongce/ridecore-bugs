`include "constants.vh"

// Full simulation top, including the real BTB, Gshare and memory adapter.
// No forces. +control changes only the initial tag in invalid BTB slot 0.
module repro;
  reg clk = 0, reset_x = 0;
  always #5 clk = ~clk;
  top rv(.clk(clk), .reset_x(reset_x));

  integer i, cycle, retired;
  reg control, original, collision;
  wire expect_hit = original && !control;
  wire [31:0] tag_read = rv.pipe.pipe_if.brtbl.tag_data;
  wire [31:0] tag_stored = rv.pipe.pipe_if.brtbl.bia.mem[0];
  wire [31:0] x1 = rv.pipe.aregfile.regfile.mem[1];

  task automatic check_pc(input [31:0] pc);
    reg [31:0] expected;
    begin
      case (retired)
        0, 4: expected = 0;
        1, 5: expected = 4;
        2: expected = 8;
        3: expected = 4096;
        6: expected = expect_hit ? 0 : 8;
        7: expected = expect_hit ? 4 : 4096;
        default: $fatal(1, "Unexpected retirement");
      endcase
      $display("retirement %0d PC=%0d", retired + 1, pc);
      if (pc !== expected) $fatal(1, "Expected PC %0d", expected);
      retired = retired + 1;
    end
  endtask

  initial begin
    control = $test$plusargs("control");
    original = $test$plusargs("original");
    retired = 0;
    collision = 0;
    for (i=0; i<`BTB_IDX_NUM; i=i+1) begin
      rv.pipe.pipe_if.brtbl.bia.mem[i] = 0;
      rv.pipe.pipe_if.brtbl.bta.mem[i] = 0;
    end
    if (control) rv.pipe.pipe_if.brtbl.bia.mem[0] = 32'hffffffff;
    for (i=0; i<`GSH_PHT_NUM; i=i+1) begin
      rv.pipe.pipe_if.gsh.prhisttbl.pht0.mem[i] = 2;
      rv.pipe.pipe_if.gsh.prhisttbl.pht1.mem[i] = 2;
    end
    for (i=0; i<32; i=i+1) rv.pipe.aregfile.regfile.mem[i] = 0;
    for (i=0; i<512; i=i+1) rv.instmemory.mem[i] = {4{32'h00000013}};
    rv.instmemory.mem[0][31:0] = 32'h00108093;    // PC 0     addi x1,x1,1
    rv.instmemory.mem[0][95:64] = 32'h7f90006f;   // PC 8     jal x0,+4088
    rv.instmemory.mem[256][31:0] = 32'h800ff06f;  // PC 4096  jal x0,-4096

    repeat (3) @(negedge clk);
    #1 reset_x = 1;
    for (cycle=0; cycle<40; cycle=cycle+1) begin
      @(negedge clk);
      // Sample before the nonblocking RAM updates, then after they settle.
      if (rv.pipe.combranch && rv.pipe.pc_combranch == 4096 && !collision) begin
        if (rv.pipe.pipe_if.brtbl.valid[0] !== 0) $fatal(1, "Expected cold entry");
        collision = 1;
        #1;
        $display("cycle %0d PC=%0d old=%h stored=%h hit=%b taken=%b npc=%0d",
          cycle, rv.pipe.pc, tag_read, tag_stored, rv.pipe.pipe_if.hit, rv.pipe.prcond, rv.pipe.npc);
        if (rv.pipe.pc !== 0 || rv.pipe.imem_fetch_complete !== 1 ||
            rv.pipe.pipe_if.brtbl.valid[0] !== 1 || tag_stored !== 4096 ||
            tag_read !== (control ? 32'hffffffff : 0) ||
            rv.pipe.pipe_if.hit !== expect_hit || rv.pipe.prcond !== expect_hit ||
            rv.pipe.npc !== (expect_hit ? 0 : 8))
          $fatal(1, "Unexpected BTB collision or prediction");
      end else #1;
      if (!rv.pipe.prmiss) begin
        if (rv.pipe.rob.commit1) check_pc(rv.pipe.rob.inst_pc[rv.pipe.rob.comptr]);
        if (rv.pipe.rob.commit2) check_pc(rv.pipe.rob.inst_pc[rv.pipe.rob.comptr2]);
      end
      if (retired == 8) begin
        @(posedge clk); #1;
        if (!collision || x1 !== (expect_hit ? 3 : 2)) $fatal(1, "Unexpected x1=%0d", x1);
        $display("After eight retirements x1=%0d", x1);
        $finish;
      end
    end
    $fatal(1, "Timed out");
  end
endmodule

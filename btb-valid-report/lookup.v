// Exercise the BTB ports directly. Addresses 0, 4 and 4096 share slot 0.
module lookup;
  reg clk = 1, reset = 1, we = 0, invalid2 = 0;
  reg [31:0] pc = 0, jmpsrc = 0, jmpdst = 0;
  wire hit;
  wire [31:0] jmpaddr;
  btb dut(.*);

  task automatic check_lookup(input expected_hit, input [31:0] expected_target);
    begin
      #5 clk = 0;
      #1;
      if (hit !== expected_hit || (expected_hit && jmpaddr !== expected_target))
        $fatal(1, "Time %0t PC=%0d hit=%b target=%0d expected hit=%b target=%0d",
               $time, pc, hit, jmpaddr, expected_hit, expected_target);
      #4 clk = 1;
    end
  endtask

  initial begin
    check_lookup(0, 0);
    // Train slot 0 while looking up slot 1, then check both lanes.
    reset = 0; pc = 8; we = 1; jmpsrc = 4; jmpdst = 64;
    check_lookup(0, 0);
    pc = 0; we = 0;
    check_lookup(1, 64);
    invalid2 = 1;
    check_lookup(0, 0);
    pc = 4;
    check_lookup(1, 64);

    // Reset leaves tag 4 in RAM. The first write must not revive it.
    pc = 0; invalid2 = 0; reset = 1;
    check_lookup(0, 0);
    reset = 0; we = 1; jmpsrc = 4096; jmpdst = 128;
    check_lookup(0, 0);
    pc = 4096; we = 0;
    check_lookup(1, 128);

    // A replacement returns the previous valid entry on the write edge.
    we = 1; jmpsrc = 0; jmpdst = 256;
    check_lookup(1, 128);
    we = 0;
    check_lookup(0, 0);
    pc = 0;
    check_lookup(1, 256);
    $display("BTB lookup checks passed");
    $finish;
  end
endmodule

// Exhaust the 64 possible head tags and all nonempty retained lengths.
// On a redirect the resolver itself remains in the ROB.
module check_count;
  reg clk = 0, reset = 1;
  reg [5:0] head, tail;
  wire [6:0] free;
  wire [5:0] next_tail;
  rrf_freelistmanager dut(.clk(clk), .reset(reset), .invalid1(1'b1), .invalid2(1'b1),
    .comnum(2'b0), .prmiss(1'b1), .rrftagfix(tail), .stall_DP(1'b0),
    .comptr(head), .rrfptr(next_tail), .freenum(free));

  integer h, kept, errors;
  always #5 clk = ~clk;
  initial begin
    errors = 0;
    @(negedge clk);
    if (free !== 64 || next_tail !== 0) $fatal(1, "Unexpected reset state");
    reset = 0;
    for (h=0; h<64; h=h+1) begin
      for (kept=1; kept<=64; kept=kept+1) begin
        head = h;
        tail = h + kept; // six-bit wraparound
        @(negedge clk);
        if (free !== 64-kept || next_tail !== tail) begin
          errors = errors + 1;
          if (kept != 64 || free !== 64 || next_tail !== tail)
            $fatal(1, "Unexpected result at head=%0d retained=%0d", h, kept);
        end
      end
    end
    if (errors != 0) $fatal(1, "%0d full-window failures in 4096 cases", errors);
    $display("PASS: reset and all 4096 redirect counts");
    $finish;
  end
endmodule

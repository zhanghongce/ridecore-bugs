// Predict each slot independently from its post-enqueue flag and label.
// The next edge must clear the flag of every matching label, including
// a concurrent insertion. Other slots keep their own flag.
generate
  genvar slot;
  for (slot=0; slot<`STBUF_ENT_NUM; slot=slot+1) begin: check_flags
    wire inserting = stfin && (finptr == slot);
    wire flag = inserting ? stspecbit : specbit[slot];
    wire [`SPECTAG_LEN-1:0] label = inserting ? stspectag : spectag[slot];
    reg expected;
    always @(posedge clk)
      expected <= !reset && !prmiss && flag && !(prsuccess && label == prtag);
    always @* assert(specbit[slot] == expected);
  end
endgenerate

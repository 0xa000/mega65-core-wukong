// openXC7 nextpnr-xilinx only packs the dual-port LUTRAM primitives
// (RAM32X1D/RAM64X1D/RAM128X1D); every single-port variant hits
// "Cannot pack unsupported primitive" (pack_dram.cc:434). Rewrite the
// S-variants yosys emits onto RAM128X1D with the dual-read port unused.
//
// This map runs AFTER synth_xilinx, so all glue must be explicit LUT
// primitives — RTL operators would stay as generic $and/$not/$mux cells,
// which nextpnr's timing analyser rejects ("incomplete specification of
// timing ports").

module RAM128X1S (output O,
                  input A0, A1, A2, A3, A4, A5, A6,
                  input D, WCLK, WE);
  parameter [127:0] INIT = 128'h0;
  parameter IS_WCLK_INVERTED = 1'b0;
  RAM128X1D #(.INIT(INIT), .IS_WCLK_INVERTED(IS_WCLK_INVERTED)) ram (
    .SPO(O), .DPO(),
    .A({A6, A5, A4, A3, A2, A1, A0}), .DPRA(7'b0),
    .D(D), .WCLK(WCLK), .WE(WE));
endmodule

module RAM256X1S (output O,
                  input [7:0] A,
                  input D, WCLK, WE);
  parameter [255:0] INIT = 256'h0;
  parameter IS_WCLK_INVERTED = 1'b0;
  wire o0, o1, we_lo, we_hi;
  // we_lo = WE & ~A[7]   (I1=WE, I0=A[7] -> INIT bit index {I1,I0})
  LUT2 #(.INIT(4'b0100)) we_lo_lut (.O(we_lo), .I0(A[7]), .I1(WE));
  // we_hi = WE & A[7]
  LUT2 #(.INIT(4'b1000)) we_hi_lut (.O(we_hi), .I0(A[7]), .I1(WE));
  RAM128X1D #(.INIT(INIT[127:0]), .IS_WCLK_INVERTED(IS_WCLK_INVERTED)) lo (
    .SPO(o0), .DPO(), .A(A[6:0]), .DPRA(7'b0),
    .D(D), .WCLK(WCLK), .WE(we_lo));
  RAM128X1D #(.INIT(INIT[255:128]), .IS_WCLK_INVERTED(IS_WCLK_INVERTED)) hi (
    .SPO(o1), .DPO(), .A(A[6:0]), .DPRA(7'b0),
    .D(D), .WCLK(WCLK), .WE(we_hi));
  // O = A[7] ? o1 : o0  (I2=A[7], I1=o1, I0=o0 -> 8'hCA)
  LUT3 #(.INIT(8'hCA)) out_mux (.O(O), .I0(o0), .I1(o1), .I2(A[7]));
endmodule

// Carve stub: OPL2/OPL3 FM synthesizer (sound tie-off approved for
// bring-up). Replaces opl2.v and its 11 helper modules in verilog.lst —
// the FM core is ~3-4k LCs and carry-chain heavy, which the openXC7
// nextpnr placers cannot afford (FINDINGS #27).
module opl2(clk, reset, opl2_we, opl2_data, opl2_adr,
            kon, channel_a, channel_b, sample_clk, sample_clk_128);
  input         clk;
  input         reset;
  input         opl2_we;
  input [7:0]   opl2_data;
  input [7:0]   opl2_adr;
  output [8:0]  kon;
  output signed [15:0] channel_a;
  output signed [15:0] channel_b;
  output sample_clk;
  output sample_clk_128;

  assign kon = 9'b0;
  assign channel_a = 16'sd0;
  assign channel_b = 16'sd0;
  assign sample_clk = 1'b0;
  assign sample_clk_128 = 1'b0;
endmodule

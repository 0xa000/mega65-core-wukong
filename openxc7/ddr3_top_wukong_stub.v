// Synthesis stub for the UberDDR3 wrapper (attic RAM dropped on openXC7).
// Same interface as src/verilog/ddr3_top_wukong.v; acks every wishbone
// request immediately and returns zero data so slow_devices never hangs.
`default_nettype none

module ddr3_top_wukong #(
        parameter CONTROLLER_CLK_PERIOD = 12_000,
        parameter DDR3_CLK_PERIOD = 3_000
    )
    (
        input wire i_controller_clk,
        input wire i_ddr3_clk,
        input wire i_ref_clk,
        input wire i_ddr3_clk_90,
        input wire i_rst_n,

        input wire i_wb_cyc,
        input wire i_wb_stb,
        input wire i_wb_we,
        input wire[24 - 1:0] i_wb_addr,
        input wire[128 - 1:0] i_wb_data,
        input wire[16 - 1:0] i_wb_sel,
        output wire o_wb_stall,
        output reg o_wb_ack,
        output wire o_wb_err,
        output wire[128 - 1:0] o_wb_data,

        output wire o_ddr3_clk_p, o_ddr3_clk_n,
        output wire o_ddr3_reset_n,
        output wire o_ddr3_cke,
        output wire o_ddr3_cs_n,
        output wire o_ddr3_ras_n,
        output wire o_ddr3_cas_n,
        output wire o_ddr3_we_n,
        output wire[14-1:0] o_ddr3_addr,
        output wire[3-1:0] o_ddr3_ba_addr,
        inout wire[(8*2)-1:0] io_ddr3_dq,
        inout wire[2-1:0] io_ddr3_dqs, io_ddr3_dqs_n,
        output wire[2-1:0] o_ddr3_dm,
        output wire o_ddr3_odt,

        output wire o_calib_complete,
        output wire[31:0] o_debug1
    );

    assign o_wb_stall = 1'b0;
    assign o_wb_err = 1'b0;
    assign o_wb_data = 128'd0;

    always @(posedge i_controller_clk) begin
        if (!i_rst_n)
            o_wb_ack <= 1'b0;
        else
            o_wb_ack <= i_wb_cyc && i_wb_stb;
    end

    // DDR3 bus parked in idle/inhibit state
    assign o_ddr3_clk_p = 1'b0;
    assign o_ddr3_clk_n = 1'b1;
    assign o_ddr3_reset_n = 1'b0;
    assign o_ddr3_cke = 1'b0;
    assign o_ddr3_cs_n = 1'b1;
    assign o_ddr3_ras_n = 1'b1;
    assign o_ddr3_cas_n = 1'b1;
    assign o_ddr3_we_n = 1'b1;
    assign o_ddr3_addr = 14'd0;
    assign o_ddr3_ba_addr = 3'd0;
    assign io_ddr3_dq = 16'bz;
    assign io_ddr3_dqs = 2'bz;
    assign io_ddr3_dqs_n = 2'bz;
    assign o_ddr3_dm = 2'd0;
    assign o_ddr3_odt = 1'b0;

    assign o_calib_complete = 1'b1;
    assign o_debug1 = 32'd0;

endmodule

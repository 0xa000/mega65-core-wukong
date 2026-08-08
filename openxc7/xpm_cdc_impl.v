// Plain-Verilog implementations of the XPM CDC primitives used by
// vga_to_hdmi.vhdl and upscaler.vhdl. Vivado's xpm_cdc.sv no longer parses
// with yosys (macro-heavy SV), so these follow the documented XPM behaviour.

module xpm_cdc_single #(
        parameter DEST_SYNC_FF = 4,
        parameter INIT_SYNC_FF = 0,
        parameter SIM_ASSERT_CHK = 0,
        parameter SRC_INPUT_REG = 1
    ) (
        input wire src_clk,
        input wire src_in,
        input wire dest_clk,
        output wire dest_out
    );

    reg src_ff;
    (* ASYNC_REG = "TRUE" *) reg [DEST_SYNC_FF-1:0] sync_ff;

    generate
        if (SRC_INPUT_REG) begin
            always @(posedge src_clk) src_ff <= src_in;
        end
    endgenerate
    wire src_q = SRC_INPUT_REG ? src_ff : src_in;

    always @(posedge dest_clk) sync_ff <= {sync_ff[DEST_SYNC_FF-2:0], src_q};
    assign dest_out = sync_ff[DEST_SYNC_FF-1];

endmodule

module xpm_cdc_array_single #(
        parameter DEST_SYNC_FF = 4,
        parameter INIT_SYNC_FF = 0,
        parameter SIM_ASSERT_CHK = 0,
        parameter SRC_INPUT_REG = 1,
        parameter WIDTH = 2
    ) (
        input wire src_clk,
        input wire [WIDTH-1:0] src_in,
        input wire dest_clk,
        output wire [WIDTH-1:0] dest_out
    );

    reg [WIDTH-1:0] src_ff;
    (* ASYNC_REG = "TRUE" *) reg [WIDTH-1:0] sync_ff [DEST_SYNC_FF-1:0];
    integer i;

    generate
        if (SRC_INPUT_REG) begin
            always @(posedge src_clk) src_ff <= src_in;
        end
    endgenerate
    wire [WIDTH-1:0] src_q = SRC_INPUT_REG ? src_ff : src_in;

    always @(posedge dest_clk) begin
        sync_ff[0] <= src_q;
        for (i = 1; i < DEST_SYNC_FF; i = i + 1)
            sync_ff[i] <= sync_ff[i-1];
    end
    assign dest_out = sync_ff[DEST_SYNC_FF-1];

endmodule

module xpm_cdc_pulse #(
        parameter DEST_SYNC_FF = 4,
        parameter INIT_SYNC_FF = 0,
        parameter REG_OUTPUT = 0,
        parameter RST_USED = 1,
        parameter SIM_ASSERT_CHK = 0
    ) (
        input wire src_clk,
        input wire src_rst,
        input wire src_pulse,
        input wire dest_clk,
        input wire dest_rst,
        output wire dest_pulse
    );

    // src domain: pulse -> level toggle
    reg src_level;
    always @(posedge src_clk) begin
        if (RST_USED && src_rst)
            src_level <= 1'b0;
        else if (src_pulse)
            src_level <= ~src_level;
    end

    // level through synchronizer
    (* ASYNC_REG = "TRUE" *) reg [DEST_SYNC_FF-1:0] sync_ff;
    always @(posedge dest_clk) sync_ff <= {sync_ff[DEST_SYNC_FF-2:0], src_level};

    // dest domain: edge detect -> pulse
    reg dest_level_prev;
    always @(posedge dest_clk) begin
        if (RST_USED && dest_rst)
            dest_level_prev <= 1'b0;
        else
            dest_level_prev <= sync_ff[DEST_SYNC_FF-1];
    end

    wire pulse_comb = sync_ff[DEST_SYNC_FF-1] ^ dest_level_prev;

    reg pulse_reg;
    always @(posedge dest_clk) begin
        if (RST_USED && dest_rst)
            pulse_reg <= 1'b0;
        else
            pulse_reg <= pulse_comb;
    end

    assign dest_pulse = REG_OUTPUT ? pulse_reg : pulse_comb;

endmodule

module xpm_cdc_handshake #(
        parameter DEST_EXT_HSK = 1,
        parameter DEST_SYNC_FF = 4,
        parameter INIT_SYNC_FF = 0,
        parameter SIM_ASSERT_CHK = 0,
        parameter SRC_SYNC_FF = 4,
        parameter WIDTH = 1
    ) (
        input wire src_clk,
        input wire [WIDTH-1:0] src_in,
        input wire src_send,
        output wire src_rcv,
        input wire dest_clk,
        output reg [WIDTH-1:0] dest_out,
        input wire dest_ack,
        output wire dest_req
    );

    // src domain: capture data while src_send high
    reg [WIDTH-1:0] src_hsdata;
    reg src_sendd;
    always @(posedge src_clk) begin
        if (src_send && !src_sendd)
            src_hsdata <= src_in;
    end
    always @(posedge src_clk) src_sendd <= src_send;

    // send flag to dest domain
    (* ASYNC_REG = "TRUE" *) reg [DEST_SYNC_FF-1:0] req_sync;
    always @(posedge dest_clk) req_sync <= {req_sync[DEST_SYNC_FF-2:0], src_send};
    wire dest_req_i = req_sync[DEST_SYNC_FF-1];

    // capture data into dest domain on req rise
    reg dest_req_d;
    always @(posedge dest_clk) begin
        dest_req_d <= dest_req_i;
        if (dest_req_i && !dest_req_d)
            dest_out <= src_hsdata;
    end
    assign dest_req = dest_req_d;

    // ack path back to src domain
    wire ack_src = DEST_EXT_HSK ? dest_ack : dest_req_d;
    (* ASYNC_REG = "TRUE" *) reg [SRC_SYNC_FF-1:0] ack_sync;
    always @(posedge src_clk) ack_sync <= {ack_sync[SRC_SYNC_FF-2:0], ack_src};
    assign src_rcv = ack_sync[SRC_SYNC_FF-1];

endmodule

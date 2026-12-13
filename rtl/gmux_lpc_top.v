// SPDX-License-Identifier: GPL-3.0-or-later
// Top level: ayilm1/gMUXBypass iGPU-only bypass (unchanged) plus a classic
// Apple gmux LPC register interface and FPGA-generated backlight PWM.
//
// Bypass section copied verbatim from github.com/ayilm1/gMUXBypass
// (impl1/source/gMUXBypass.v, GPL-3.0). See docs/ATTRIBUTION.md.
`timescale 1ns/1ps
`default_nettype none
module gmux_lpc_top #(
    // 0: FPGA PWM from the LPC brightness register (default, no wiring mods)
    // 1: LCD_BKLT_PWM tied high, 100% (ayilm1 USE_PWM=0 behaviour)
    // 2: LCD_BKLT_PWM high impedance, PCH drives it via mod wire (ayilm1 USE_PWM=1)
    parameter integer PWM_MODE        = 0,
    parameter integer PWM_PRESCALE    = 1,
    parameter integer SYNC_WAITS      = 0,
    parameter [7:0]   VER_MAJOR       = 8'd2,
    parameter [7:0]   VER_MINOR       = 8'd0,
    parameter [7:0]   VER_RELEASE     = 8'd0,
    parameter [31:0]  MAX_BRIGHTNESS  = 32'h0002_2D77,
    parameter [31:0]  BRIGHTNESS_INIT = 32'h0001_16BB
)(
    // LVDS input
    input  wire [2:0] LVDS_IG_A_DATA,
    input  wire [2:0] LVDS_IG_B_DATA,
    input  wire       LVDS_IG_A_CLK,
    // Panel control signals input
    input  wire       LVDS_IG_BKL_ON,
    input  wire       LVDS_IG_PANEL_PWR,
    // LVDS output
    output wire [2:0] LVDS_A_DATA,
    output wire [2:0] LVDS_B_DATA,
    output wire       LVDS_A_CLK,
    output wire       LVDS_B_CLK,
    // Panel control signals output
    output wire       LCD_BKLT_EN,
    output wire       LCD_PWR_EN,
    output wire       LCD_BKLT_PWM,
    // dGPU power enable and reset
    output wire       P3V3GPU_EN,
    output wire       P1V5FB1V8GPU_R_EN,
    output wire       P1V0GPU_EN,
    output wire       GPUVCORE_EN,
    output wire       EG_RESET_L,
    // DDC signals
    output wire       LVDS_DDC_SEL_IG,
    output wire       LVDS_DDC_SEL_EG,
    // gmux interrupt output
    output wire       GMUX_INT,
    // LPC bus (pins from roddoart/gMUXBypass gMUXBypass.lpf)
    input  wire       LPC_CLK33M_GMUX,
    input  wire       LPCPLUS_RESET_L,
    input  wire       LPC_FRAME_L,
    inout  wire [3:0] LPC_AD
);
    // ---------------- ayilm1 bypass (unchanged) ----------------
    assign LVDS_A_DATA[2:0] = LVDS_IG_A_DATA[2:0];
    assign LVDS_B_DATA[2:0] = LVDS_IG_B_DATA[2:0];
    assign LVDS_A_CLK  = LVDS_IG_A_CLK;
    assign LVDS_B_CLK  = LVDS_IG_A_CLK;
    assign LCD_BKLT_EN = LVDS_IG_BKL_ON;
    assign LCD_PWR_EN  = LVDS_IG_PANEL_PWR;
    assign P3V3GPU_EN        = 1'b0;
    assign P1V5FB1V8GPU_R_EN = 1'b0;
    assign P1V0GPU_EN        = 1'b0;
    assign GPUVCORE_EN       = 1'b0;
    assign EG_RESET_L        = 1'b0;
    assign LVDS_DDC_SEL_IG   = 1'b1;
    assign LVDS_DDC_SEL_EG   = 1'b0;

    // ---------------- LPC gmux interface ----------------
    wire clk = LPC_CLK33M_GMUX;

    // LRESET#: asynchronous assert, synchronous deassert.
    reg [1:0] rst_sync = 2'b00;
    always @(posedge clk or negedge LPCPLUS_RESET_L)
        if (!LPCPLUS_RESET_L) rst_sync <= 2'b00;
        else                  rst_sync <= {rst_sync[0], 1'b1};
    wire lreset_n = rst_sync[1];

    wire [3:0]  lad_o;
    wire        lad_oe;
    wire [15:0] addr;
    wire [7:0]  wdata, rdata;
    wire        wr_stb, rd_stb;

    assign LPC_AD = lad_oe ? lad_o : 4'bzzzz;

    lpc_periph #(.BASE(16'h0700), .MASK(16'hFF00), .SYNC_WAITS(SYNC_WAITS)) u_lpc (
        .lclk(clk), .lreset_n(lreset_n), .lframe_n(LPC_FRAME_L), .lad_i(LPC_AD),
        .lad_o(lad_o), .lad_oe(lad_oe), .addr(addr), .wdata(wdata),
        .wr_stb(wr_stb), .rd_stb(rd_stb), .rdata(rdata));

    wire [31:0] brightness, max_brightness;
    wire gmux_int_n;

    gmux_regs #(.VER_MAJOR(VER_MAJOR), .VER_MINOR(VER_MINOR), .VER_RELEASE(VER_RELEASE),
                .MAX_BRIGHTNESS(MAX_BRIGHTNESS), .BRIGHTNESS_INIT(BRIGHTNESS_INIT)) u_regs (
        .clk(clk), .off(addr[7:0]), .wdata(wdata), .wr_stb(wr_stb), .rdata(rdata),
        .brightness(brightness), .max_brightness(max_brightness), .gmux_int_n(gmux_int_n));

    // PCH GPIO6/TACH2 is pulled down on the board and expects an active-high
    // interrupt.  gmux_int_n is the internal active-low form; invert it here.
    assign GMUX_INT = ~gmux_int_n;

    wire pwm, pwm_boundary;
    backlight_pwm #(.W(24), .PRESCALE(PWM_PRESCALE)) u_pwm (
        .clk(clk), .level_in(brightness[23:0]), .period_in(max_brightness[23:0]),
        .pwm(pwm), .boundary(pwm_boundary));

    generate
        if (PWM_MODE == 1)      assign LCD_BKLT_PWM = 1'b1;
        else if (PWM_MODE == 2) assign LCD_BKLT_PWM = 1'bz;
        else                    assign LCD_BKLT_PWM = pwm;
    endgenerate

    initial begin
        if (MAX_BRIGHTNESS > 32'h00FF_FFFF || MAX_BRIGHTNESS == 0) begin
            $display("gmux_lpc_top: MAX_BRIGHTNESS must be 1..0xFFFFFF (Linux GMUX_BRIGHTNESS_MASK)");
            $finish;
        end
    end
endmodule
`default_nettype wire

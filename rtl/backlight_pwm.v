// SPDX-License-Identifier: GPL-3.0-or-later
// Backlight PWM: period = period_in * PRESCALE clocks, high for level_in counts
// (duty = level/period, active high). level/period are latched only at the
// period boundary, so a new brightness never produces a partial period.
`timescale 1ns/1ps
`default_nettype none
module backlight_pwm #(
    parameter integer W        = 24,
    parameter integer PRESCALE = 1
)(
    input  wire         clk,
    input  wire [W-1:0] level_in,
    input  wire [W-1:0] period_in,
    output reg          pwm,
    output reg          boundary   // 1-clock pulse aligned with the first pwm clock of a period
);
    localparam integer PW = (PRESCALE > 1) ? $clog2(PRESCALE) : 1;

    reg [PW-1:0] pre   = {PW{1'b0}};
    reg [W-1:0]  cnt   = {W{1'b0}};
    reg [W-1:0]  level = {W{1'b0}};
    reg [W-1:0]  last  = {W{1'b0}};   // period - 1
    reg          bnd   = 1'b0;
    initial pwm = 1'b0;
    initial boundary = 1'b0;

    wire tick = (PRESCALE <= 1) || (pre == PRESCALE - 1);
    wire wrap = tick && (cnt >= last);

    always @(posedge clk) begin
        if (PRESCALE > 1) pre <= tick ? {PW{1'b0}} : pre + 1'b1;
        bnd      <= wrap;
        boundary <= bnd;
        if (wrap) begin
            cnt   <= {W{1'b0}};
            level <= level_in;
            last  <= (period_in == 0) ? {W{1'b0}} : period_in - 1'b1;
        end else if (tick) begin
            cnt <= cnt + 1'b1;
        end
        pwm <= (cnt < level);
    end
endmodule
`default_nettype wire

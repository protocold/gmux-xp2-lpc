// SPDX-License-Identifier: GPL-3.0-or-later
// LPC I/O-cycle target (peripheral). Clean-room implementation written from
// the Intel Low Pin Count Interface Specification r1.1 (I/O read/write only).
// Not derived from the Lattice LPC reference design.
//
// Each state names what is on LAD during the current LCLK period. Inputs are
// sampled on the rising edge that ends the period; outputs (lad_o/lad_oe) are
// registered so they are valid for the whole period they belong to.
`timescale 1ns/1ps
`default_nettype none
module lpc_periph #(
    parameter [15:0] BASE       = 16'h0700,
    parameter [15:0] MASK       = 16'hFF00,  // address bits compared with BASE
    parameter integer SYNC_WAITS = 0          // short-wait (0101) SYNC clocks before READY (0000)
)(
    input  wire        lclk,
    input  wire        lreset_n,              // async assert, sync deassert expected
    input  wire        lframe_n,
    input  wire [3:0]  lad_i,
    output reg  [3:0]  lad_o,
    output reg         lad_oe,
    output reg  [15:0] addr,
    output reg  [7:0]  wdata,
    output reg         wr_stb,                // 1-clock pulse after READY SYNC of an I/O write
    output reg         rd_stb,                // 1-clock pulse when rdata is captured for an I/O read
    input  wire [7:0]  rdata                  // combinational read data for addr
);
    localparam [3:0]
        S_IDLE  = 4'd0,  S_CYC   = 4'd1,
        S_A3    = 4'd2,  S_A2    = 4'd3,  S_A1 = 4'd4, S_A0 = 4'd5,
        S_WD0   = 4'd6,  S_WD1   = 4'd7,
        S_HTAR0 = 4'd8,  S_HTAR1 = 4'd9,
        S_SYNC  = 4'd10, S_RD0   = 4'd11, S_RD1 = 4'd12,
        S_PTAR  = 4'd13;

    localparam [3:0] SYNC_READY = 4'b0000, SYNC_SHORT_WAIT = 4'b0101;
    localparam integer WCW = (SYNC_WAITS > 0) ? $clog2(SYNC_WAITS + 1) : 1;

    reg [3:0]     state;
    reg           is_wr;
    reg [7:0]     rbuf;
    reg [WCW-1:0] wcnt;

    wire [15:0] addr_full = {addr[15:4], lad_i};
    wire        hit       = ((addr_full ^ BASE) & MASK) == 16'h0000;

    always @(posedge lclk or negedge lreset_n) begin
        if (!lreset_n) begin
            state  <= S_IDLE;
            lad_oe <= 1'b0;
            lad_o  <= 4'hF;
            wr_stb <= 1'b0;
            rd_stb <= 1'b0;
            is_wr  <= 1'b0;
            wcnt   <= {WCW{1'b0}};
        end else begin
            wr_stb <= 1'b0;
            rd_stb <= 1'b0;
            if (!lframe_n) begin
                // START (last clock with LFRAME# low wins) or abort: release LAD.
                lad_oe <= 1'b0;
                lad_o  <= 4'hF;
                state  <= (lad_i == 4'b0000) ? S_CYC : S_IDLE;
            end else begin
                case (state)
                S_IDLE:  lad_oe <= 1'b0;
                S_CYC:   if (lad_i[3:2] == 2'b00) begin   // I/O cycle; LAD[1] = direction
                             is_wr <= lad_i[1];
                             state <= S_A3;
                         end else
                             state <= S_IDLE;
                S_A3:    begin addr[15:12] <= lad_i; state <= S_A2; end
                S_A2:    begin addr[11:8]  <= lad_i; state <= S_A1; end
                S_A1:    begin addr[7:4]   <= lad_i; state <= S_A0; end
                S_A0:    begin
                             addr[3:0] <= lad_i;
                             if (!hit)       state <= S_IDLE;  // not ours: never drive
                             else if (is_wr) state <= S_WD0;
                             else            state <= S_HTAR0;
                         end
                S_WD0:   begin wdata[3:0] <= lad_i; state <= S_WD1; end
                S_WD1:   begin wdata[7:4] <= lad_i; state <= S_HTAR0; end
                S_HTAR0: state <= S_HTAR1;                       // host drives 1111
                S_HTAR1: begin                                   // host floats; we drive from next clock
                             state  <= S_SYNC;
                             wcnt   <= SYNC_WAITS;
                             lad_oe <= 1'b1;
                             lad_o  <= (SYNC_WAITS == 0) ? SYNC_READY : SYNC_SHORT_WAIT;
                         end
                S_SYNC:  if (wcnt != 0) begin
                             wcnt  <= wcnt - 1'b1;
                             lad_o <= (wcnt == 1) ? SYNC_READY : SYNC_SHORT_WAIT;
                         end else if (is_wr) begin
                             wr_stb <= 1'b1;
                             state  <= S_PTAR;
                             lad_o  <= 4'hF;
                         end else begin
                             rbuf   <= rdata;
                             rd_stb <= 1'b1;
                             state  <= S_RD0;
                             lad_o  <= rdata[3:0];
                         end
                S_RD0:   begin state <= S_RD1;  lad_o <= rbuf[7:4]; end
                S_RD1:   begin state <= S_PTAR; lad_o <= 4'hF; end
                S_PTAR:  begin state <= S_IDLE; lad_oe <= 1'b0; end  // drove 1111, now float
                default: begin state <= S_IDLE; lad_oe <= 1'b0; end
                endcase
            end
        end
    end
endmodule
`default_nettype wire

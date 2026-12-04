// SPDX-License-Identifier: GPL-3.0-or-later
// Classic (PIO) Apple gmux register file, offsets relative to the 0x700 base.
// Offsets/semantics follow Linux include/linux/apple-gmux.h and
// drivers/platform/x86/apple-gmux.c. Only the registers below are implemented;
// every other offset reads UNIMPL_RD and ignores writes.
`timescale 1ns/1ps
`default_nettype none
module gmux_regs #(
    parameter [7:0]  VER_MAJOR         = 8'd2,
    parameter [7:0]  VER_MINOR         = 8'd0,
    parameter [7:0]  VER_RELEASE       = 8'd0,
    parameter [31:0] HW_ID              = 32'h06bb106b,
    parameter [31:0] MAX_BRIGHTNESS    = 32'h0002_2D77,
    parameter [31:0] BRIGHTNESS_INIT   = 32'h0001_16BB,
    // Read-only status reflecting the hard-wired iGPU routing, encoded the way
    // apple-gmux.c gmux_read_switch_state() decodes them (DDC==1 -> IGD,
    // DISPLAY bit0==0 -> IGD). Writes are ignored.
    parameter [7:0]  SWITCH_DISPLAY_RD = 8'h02,
    parameter [7:0]  SWITCH_DDC_RD     = 8'h01,
    parameter [7:0]  UNIMPL_RD         = 8'h00
)(
    input  wire        clk,
    input  wire [7:0]  off,
    input  wire [7:0]  wdata,
    input  wire        wr_stb,
    output reg  [7:0]  rdata,
    output reg  [31:0] brightness,
    output wire [31:0] max_brightness,
    output wire        gmux_int_n
);
    localparam [7:0] P_VER_MAJOR = 8'h04, P_VER_MINOR = 8'h05, P_VER_RELEASE = 8'h06,
                     P_SWITCH_DISPLAY = 8'h10, P_GET_DISPLAY = 8'h11,
                     P_INTERRUPT_ENABLE = 8'h14, P_INTERRUPT_STATUS = 8'h16,
                     P_SWITCH_DDC = 8'h28, P_SWITCH_EXTERNAL = 8'h40,
                     P_GET_EXTERNAL = 8'h41, P_DISCRETE_POWER = 8'h50,
                     P_MAX_BRIGHTNESS = 8'h70, P_BRIGHTNESS = 8'h74;

    localparam [31:0] INIT_CLAMPED = (BRIGHTNESS_INIT > MAX_BRIGHTNESS) ? MAX_BRIGHTNESS : BRIGHTNESS_INIT;

    assign max_brightness = MAX_BRIGHTNESS;

    reg [23:0] shadow = INIT_CLAMPED[23:0];
    reg [7:0]  shadow_hi = INIT_CLAMPED[31:24];
    reg [3:0]  written = 4'b0000;
    initial brightness = INIT_CLAMPED;

    wire [31:0] shadow32 = {shadow_hi, shadow};
    reg  [31:0] candidate;
    reg  [3:0]  next_written;

    // Commit only after all four brightness bytes have been written, in any
    // order. Linux writes them low-to-high; macOS may use a different host
    // access order, so do not depend on the 0x77 byte being last.
    always @(*) begin
        candidate = shadow32;
        next_written = written;
        case (off)
        P_BRIGHTNESS + 8'd0: begin candidate[7:0]   = wdata; next_written[0] = 1'b1; end
        P_BRIGHTNESS + 8'd1: begin candidate[15:8]  = wdata; next_written[1] = 1'b1; end
        P_BRIGHTNESS + 8'd2: begin candidate[23:16] = wdata; next_written[2] = 1'b1; end
        P_BRIGHTNESS + 8'd3: begin candidate[31:24] = wdata; next_written[3] = 1'b1; end
        default: ;
        endcase
    end

    // Switch/power state is a protocol shadow only: the bypass hardware remains
    // hardwired to the iGPU and the dGPU rails remain off.  Nevertheless the
    // mux command ports must behave like a real gmux because AppleMuxControl
    // waits for switch/power completion state while attaching its services.
    // Display commands use 2 for IGD and 3 for discrete; DDC/external commands
    // use 1/2 and 2/3 respectively.  Completion is reported through interrupt
    // status bit 0.  The discrete-power command sequence is 1 followed by 0
    // (down) or 3 (up), with completion in interrupt status bit 2.
    reg [7:0] interrupt_enable = 8'h00;
    reg [7:0] interrupt_status = 8'h00;
    reg [7:0] power_control = 8'h00;
    reg [7:0] power_state = 8'h00;
    reg [7:0] display_state = 8'h02;
    reg [7:0] ddc_state = 8'h01;
    reg [7:0] external_state = 8'h02;

    // Diagnostic window at offsets 0x80-0x93.  These registers are not part of
    // the Apple protocol; they let Linux inspect whether macOS brightness
    // writes reached the FPGA after a warm reboot.
    reg [31:0] brightness_write_count = 32'h0;
    reg [31:0] brightness_commit_count = 32'h0;
    reg [31:0] last_brightness_candidate = 32'h0;
    reg [7:0]  last_write_offset = 8'h00;
    reg [7:0]  last_write_data = 8'h00;
    reg [31:0] commit_history [0:7];

    integer hist_init;
    initial begin
        for (hist_init = 0; hist_init < 8; hist_init = hist_init + 1)
            commit_history[hist_init] = 32'h0;
    end

    wire [2:0] hist_index = (off - 8'hA0) >> 2;
    wire [31:0] hist_value = commit_history[hist_index];

    assign gmux_int_n = ((interrupt_status & interrupt_enable) == 8'h00);

    wire brightness_write = (off >= P_BRIGHTNESS) && (off <= P_BRIGHTNESS + 8'd3);
    wire commit_write = wr_stb && brightness_write && (next_written == 4'b1111);

    always @(posedge clk) begin
        if (wr_stb) begin
            last_write_offset <= off;
            last_write_data <= wdata;
        end

        if (wr_stb && brightness_write) begin
            {shadow_hi, shadow} <= candidate;
            written <= commit_write ? 4'b0000 : next_written;
            brightness_write_count <= brightness_write_count + 1'b1;
            last_brightness_candidate <= candidate;
            if (commit_write) begin
                brightness <= (candidate > MAX_BRIGHTNESS) ? MAX_BRIGHTNESS : candidate;
                commit_history[brightness_commit_count[2:0]] <= (candidate > MAX_BRIGHTNESS) ? MAX_BRIGHTNESS : candidate;
                brightness_commit_count <= brightness_commit_count + 1'b1;
            end
        end

        if (wr_stb && off == P_INTERRUPT_ENABLE)
            interrupt_enable <= wdata;

        if (wr_stb && off == P_INTERRUPT_STATUS)
            interrupt_status <= interrupt_status & ~wdata;

        if (wr_stb && off == P_SWITCH_DISPLAY &&
            (wdata == 8'h02 || wdata == 8'h03 || wdata == 8'h04 || wdata == 8'h05)) begin
            // The LVDS bypass is physically hardwired to the iGPU.  Acknowledge
            // switch commands for completion/interrupt purposes, but never report
            // that the nonexistent/disabled dGPU became active.
            display_state <= 8'h02;
            interrupt_status[0] <= 1'b1;
        end

        if (wr_stb && off == P_SWITCH_DDC && (wdata == 8'h01 || wdata == 8'h02)) begin
            ddc_state <= wdata;
            interrupt_status[0] <= 1'b1;
        end

        if (wr_stb && off == P_SWITCH_EXTERNAL && (wdata == 8'h02 || wdata == 8'h03)) begin
            external_state <= wdata;
            interrupt_status[0] <= 1'b1;
        end

        if (wr_stb && off == P_DISCRETE_POWER) begin
            power_control <= wdata;
            if (wdata == 8'h00 || wdata == 8'h03) begin
                power_state <= wdata;
                interrupt_status[2] <= 1'b1;
            end
        end
    end

    always @(*) begin
        case (off)
        8'h00:                rdata = HW_ID[7:0];
        8'h01:                rdata = HW_ID[15:8];
        8'h02:                rdata = HW_ID[23:16];
        8'h03:                rdata = HW_ID[31:24];
        P_VER_MAJOR:          rdata = VER_MAJOR;
        P_VER_MINOR:          rdata = VER_MINOR;
        P_VER_RELEASE:        rdata = VER_RELEASE;
        P_SWITCH_DISPLAY:     rdata = display_state;
        P_GET_DISPLAY:        rdata = {7'b0000000, display_state[0]};
        P_INTERRUPT_ENABLE:   rdata = interrupt_enable;
        P_INTERRUPT_STATUS:   rdata = interrupt_status;
        P_SWITCH_DDC:         rdata = ddc_state;
        P_SWITCH_EXTERNAL:    rdata = external_state;
        P_GET_EXTERNAL:       rdata = external_state;
        P_DISCRETE_POWER:     rdata = power_state;
        P_MAX_BRIGHTNESS + 0: rdata = MAX_BRIGHTNESS[7:0];
        P_MAX_BRIGHTNESS + 1: rdata = MAX_BRIGHTNESS[15:8];
        P_MAX_BRIGHTNESS + 2: rdata = MAX_BRIGHTNESS[23:16];
        P_MAX_BRIGHTNESS + 3: rdata = MAX_BRIGHTNESS[31:24];
        P_BRIGHTNESS + 0:     rdata = brightness[7:0];
        P_BRIGHTNESS + 1:     rdata = brightness[15:8];
        P_BRIGHTNESS + 2:     rdata = brightness[23:16];
        P_BRIGHTNESS + 3:     rdata = brightness[31:24];
        8'h80:                rdata = brightness_write_count[7:0];
        8'h81:                rdata = brightness_write_count[15:8];
        8'h82:                rdata = brightness_write_count[23:16];
        8'h83:                rdata = brightness_write_count[31:24];
        8'h84:                rdata = brightness_commit_count[7:0];
        8'h85:                rdata = brightness_commit_count[15:8];
        8'h86:                rdata = brightness_commit_count[23:16];
        8'h87:                rdata = brightness_commit_count[31:24];
        8'h88:                rdata = last_brightness_candidate[7:0];
        8'h89:                rdata = last_brightness_candidate[15:8];
        8'h8a:                rdata = last_brightness_candidate[23:16];
        8'h8b:                rdata = last_brightness_candidate[31:24];
        8'h8c:                rdata = brightness[7:0];
        8'h8d:                rdata = brightness[15:8];
        8'h8e:                rdata = brightness[23:16];
        8'h8f:                rdata = brightness[31:24];
        8'h90:                rdata = last_write_offset;
        8'h91:                rdata = last_write_data;
        8'h92:                rdata = {4'h0, written};
        8'h93:                rdata = interrupt_status;
        default: begin
            if (off >= 8'hA0 && off < 8'hC0) begin
                case (off[1:0])
                2'd0: rdata = hist_value[7:0];
                2'd1: rdata = hist_value[15:8];
                2'd2: rdata = hist_value[23:16];
                default: rdata = hist_value[31:24];
                endcase
            end else begin
                rdata = UNIMPL_RD;
            end
        end
        endcase
    end
endmodule
`default_nettype wire

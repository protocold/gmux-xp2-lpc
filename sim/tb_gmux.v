// SPDX-License-Identifier: GPL-3.0-or-later
// Self-checking testbench: LPC host BFM driving I/O cycles into gmux_lpc_top.
`timescale 1ns/1ps
`default_nettype none
module tb_gmux;
    parameter integer SYNC_WAITS = 0;
    parameter integer PWM_MODE   = 0;
    parameter [31:0]  MAXB       = 32'h0001_4187;
    parameter [31:0]  INITB      = 32'h0000_A0C3;
    parameter integer FULL_PWM   = 1;   // run full-period PWM checks

    localparam [31:0] INITC = (INITB > MAXB) ? MAXB : INITB;

    reg clk = 0; always #15 clk = ~clk;   // 33.3 MHz
    reg lreset_n = 0, lframe_n = 1;
    reg [3:0] host_lad = 4'hF; reg host_oe = 0;
    reg host_phase = 0;                    // 1 = host-owned period (incl. host TAR float)
    tri1 [3:0] LAD;
    assign LAD = host_oe ? host_lad : 4'bzzzz;

    reg [2:0] ia = 0, ib = 0; reg iclk = 0, bkl_on = 0, panel_pwr = 0;
    wire [2:0] oa, ob; wire oca, ocb, bklt_en, pwr_en, bklt_pwm;
    wire p3v3, p1v5, p1v0, vcore, eg_rst, ddc_ig, ddc_eg, gmux_int;

    gmux_lpc_top #(.PWM_MODE(PWM_MODE), .SYNC_WAITS(SYNC_WAITS),
                   .MAX_BRIGHTNESS(MAXB), .BRIGHTNESS_INIT(INITB)) dut (
        .LVDS_IG_A_DATA(ia), .LVDS_IG_B_DATA(ib), .LVDS_IG_A_CLK(iclk),
        .LVDS_IG_BKL_ON(bkl_on), .LVDS_IG_PANEL_PWR(panel_pwr),
        .LVDS_A_DATA(oa), .LVDS_B_DATA(ob), .LVDS_A_CLK(oca), .LVDS_B_CLK(ocb),
        .LCD_BKLT_EN(bklt_en), .LCD_PWR_EN(pwr_en), .LCD_BKLT_PWM(bklt_pwm),
        .P3V3GPU_EN(p3v3), .P1V5FB1V8GPU_R_EN(p1v5), .P1V0GPU_EN(p1v0),
        .GPUVCORE_EN(vcore), .EG_RESET_L(eg_rst),
        .LVDS_DDC_SEL_IG(ddc_ig), .LVDS_DDC_SEL_EG(ddc_eg), .GMUX_INT(gmux_int),
        .LPC_CLK33M_GMUX(clk), .LPCPLUS_RESET_L(lreset_n), .LPC_FRAME_L(lframe_n),
        .LPC_AD(LAD));

    integer errors = 0, checks = 0;
    task fail(input [8*80-1:0] msg); begin errors = errors + 1; $display("FAIL @%0t: %0s", $time, msg); end endtask
    task check32(input [8*40-1:0] what, input [31:0] got, input [31:0] exp);
        begin checks = checks + 1;
            if (got !== exp) begin errors = errors + 1; $display("FAIL @%0t: %0s got %h exp %h", $time, what, got, exp); end
        end endtask

    // Bus-ownership monitor (sampled mid-period).
    always @(negedge clk) begin
        if (dut.lad_oe && host_oe) fail("LAD contention: host and gmux both driving");
        if (dut.lad_oe && host_phase) fail("gmux drove LAD during a host-owned phase");
        if (dut.lad_oe && !lframe_n) fail("gmux drove LAD while LFRAME# low");
    end

    // ---------------- host BFM ----------------
    task drive(input [3:0] v); begin @(negedge clk); host_oe = 1; host_lad = v; host_phase = 1; @(posedge clk); end endtask
    task hfloat;               begin @(negedge clk); host_oe = 0; host_phase = 1; @(posedge clk); end endtask
    task release_bus;          begin @(negedge clk); host_oe = 0; host_phase = 0; lframe_n = 1; end endtask

    task start_cycle(input [3:0] cyctype, input [15:0] a);
        begin
            @(negedge clk); lframe_n = 0; host_oe = 1; host_lad = 4'b0000; host_phase = 1; @(posedge clk);
            @(negedge clk); lframe_n = 1; host_lad = cyctype; @(posedge clk);
            drive(a[15:12]); drive(a[11:8]); drive(a[7:4]); drive(a[3:0]);
        end endtask

    // Returns 1 on READY sync, 0 if no target responded (host would abort).
    task get_sync(output ok);
        integer n; reg [3:0] s; reg done;
        begin ok = 0; done = 0;
            @(negedge clk); host_oe = 0; host_phase = 0;
            for (n = 0; n < 40 && !done; n = n + 1) begin
                @(posedge clk); s = LAD;
                if (s == 4'b0000) begin ok = 1; done = 1; end
                else if (s == 4'b0101 || s == 4'b0110) ;
                else if (s == 4'b1111 && n >= 2) done = 1;   // no response
                else if (s != 4'b1111) begin fail("illegal SYNC value"); done = 1; end
            end
        end endtask

    task abort_cycle;
        begin @(negedge clk); host_phase = 1; lframe_n = 0; host_oe = 0;
            @(negedge clk); @(negedge clk); @(negedge clk); host_oe = 1; host_lad = 4'hF;
            @(posedge clk); release_bus; end endtask

    task tar_back;   // gmux drives 1111 one clock, then floats
        begin @(posedge clk); checks = checks + 1;
            if (LAD !== 4'hF || !dut.lad_oe) fail("TAR-back: expected gmux driving 1111");
            @(negedge clk); if (dut.lad_oe) fail("TAR-back: gmux still driving after 1 clock");
        end endtask

    task io_write(input [15:0] a, input [7:0] d, output ok);
        begin start_cycle(4'b0010, a); drive(d[3:0]); drive(d[7:4]);
            drive(4'hF); hfloat; get_sync(ok);
            if (ok) tar_back; else abort_cycle;
            release_bus; end endtask

    task io_read(input [15:0] a, output [7:0] d, output ok);
        begin start_cycle(4'b0000, a); drive(4'hF); hfloat; get_sync(ok); d = 8'hxx;
            if (ok) begin @(posedge clk); d[3:0] = LAD; @(posedge clk); d[7:4] = LAD; tar_back; end
            else abort_cycle;
            release_bus; end endtask

    reg ok; reg [7:0] b;
    task outb(input [15:0] a, input [7:0] d); begin io_write(a, d, ok); if (!ok) fail("outb: no SYNC"); end endtask
    task inb(input [15:0] a, output [7:0] d); begin io_read(a, d, ok); if (!ok) fail("inb: no SYNC"); end endtask
    task inl(input [15:0] a, output [31:0] v);
        reg [7:0] x; begin inb(a, x); v[7:0] = x; inb(a+1, x); v[15:8] = x; inb(a+2, x); v[23:16] = x; inb(a+3, x); v[31:24] = x; end endtask
    task outl(input [15:0] a, input [31:0] v);   // Linux gmux_pio_write32 order
        begin outb(a, v[7:0]); outb(a+1, v[15:8]); outb(a+2, v[23:16]); outb(a+3, v[31:24]); end endtask

    task expect_no_response_read(input [15:0] a);
        reg [7:0] d; begin io_read(a, d, ok); checks = checks + 1; if (ok) fail("out-of-window read got SYNC"); end endtask
    task expect_no_response_write(input [15:0] a);
        begin io_write(a, 8'h5A, ok); checks = checks + 1; if (ok) fail("out-of-window write got SYNC"); end endtask

    // ---------------- PWM measurement ----------------
    integer hi_cnt = 0, per_cnt = 0, last_hi = -1, last_per = -1;
    always @(posedge clk) begin
        if (dut.u_pwm.boundary) begin last_hi = hi_cnt; last_per = per_cnt; hi_cnt = 0; per_cnt = 0; end
        if (bklt_pwm === 1'b1) hi_cnt = hi_cnt + 1;
        per_cnt = per_cnt + 1;
    end
    task wait_boundary; begin @(posedge clk); while (!dut.u_pwm.boundary) @(posedge clk); end endtask
    task measure_period(output integer hi, output integer per);   // next complete period
        begin wait_boundary; wait_boundary; @(posedge clk); #1 hi = last_hi; per = last_per; end endtask

    reg [31:0] v, vmax; integer hi, per, k; reg [7:0] tmp;
    initial begin
        if ($test$plusargs("vcd")) begin $dumpfile("tb_gmux.vcd"); $dumpvars(0, tb_gmux); end
        repeat (5) @(posedge clk); lreset_n = 1; repeat (4) @(posedge clk);

        // --- Bypass preserved ---
        for (k = 0; k < 16; k = k + 1) begin
            ia = $random; ib = $random; iclk = $random; bkl_on = $random; panel_pwr = $random; #3;
            check32("LVDS_A", oa, ia); check32("LVDS_B", ob, ib); check32("LVDS_A_CLK", oca, iclk);
            check32("LVDS_B_CLK", ocb, iclk); check32("BKLT_EN", bklt_en, bkl_on); check32("PWR_EN", pwr_en, panel_pwr);
            check32("dGPU off", {p3v3,p1v5,p1v0,vcore,eg_rst}, 0); check32("DDC sel", {ddc_ig,ddc_eg}, 2'b10);
        end

        // --- Linux apple_gmux classic probe sequence ---
        inb(16'h0704, b); check32("ver major", b, 2);
        inb(16'h0705, b); check32("ver minor", b, 0);
        inb(16'h0706, b); check32("ver release", b, 0);
        inl(16'h0770, v); check32("max brightness", v, MAXB);
        inl(16'h0774, v); check32("initial brightness", v, INITC);
        inb(16'h0728, b); check32("SWITCH_DDC (IGD)", b, 8'h01);
        inb(16'h0710, b); check32("SWITCH_DISPLAY (IGD)", b, 8'h02);
        inb(16'h0740, b); check32("SWITCH_EXTERNAL", b, 8'h02);
        inb(16'h0741, b); check32("GET_EXTERNAL", b, 8'h02);
        inb(16'h0711, b); check32("GET_DISPLAY", b, 8'h00);
        check32("GMUX_INT idle low", gmux_int, 0);
        outb(16'h0714, 8'hFF); inb(16'h0716, b); check32("INTERRUPT_STATUS", b, 8'h00);
        inb(16'h0714, b); check32("INTERRUPT_ENABLE rw", b, 8'hff);
        check32("GMUX_INT still low after enable", gmux_int, 0);

        // --- unimplemented offsets: 0x00, writes ignored ---
        inb(16'h0700, b); check32("HW_ID byte0", b, 8'h6b);
        inb(16'h0701, b); check32("HW_ID byte1", b, 8'h10);
        inb(16'h0702, b); check32("HW_ID byte2", b, 8'hbb);
        inb(16'h0703, b); check32("HW_ID byte3", b, 8'h06);
        inb(16'h0750, b); check32("power initial", b, 0);
        inb(16'h07CC, b); check32("unimpl 0xCC", b, 0);
        inb(16'h07FF, b); check32("unimpl 0xFF", b, 0);
        outb(16'h0704, 8'h12); inb(16'h0704, b); check32("ver RO", b, 2);
        outb(16'h0770, 8'h01); outb(16'h0773, 8'h01); inl(16'h0770, v); check32("max RO", v, MAXB);
        outb(16'h0750, 8'h01); outb(16'h0750, 8'h03); inb(16'h0750, b); check32("power up sequence", b, 3);
        inb(16'h0716, b); check32("power interrupt status", b, 8'h04);
        check32("GMUX_INT asserted high", gmux_int, 1);
        outb(16'h0716, 8'h04); inb(16'h0716, b); check32("power interrupt clear", b, 0);
        check32("GMUX_INT deasserted low", gmux_int, 0);
        outb(16'h0750, 8'h01); outb(16'h0750, 8'h00); inb(16'h0750, b); check32("power down sequence", b, 0);

        // --- brightness write / readback (outl = 4 byte writes) ---
        vmax = MAXB;
        v = vmax / 3; outl(16'h0774, v); inl(16'h0774, v); check32("brightness rb", v, vmax / 3);

        // --- shadow: partial write does not commit ---
        outb(16'h0774, 8'h01); outb(16'h0775, 8'h00); outb(16'h0776, 8'h00);
        inl(16'h0774, v); check32("partial write not committed", v, vmax / 3);
        outb(16'h0777, 8'h00); inl(16'h0774, v); check32("commit on 0x777", v, 32'h1);

        // --- byte-order-independent commit (macOS may not write low-to-high) ---
        outl(16'h0774, 32'h00000034); inl(16'h0774, v); check32("order test baseline", v, 32'h00000034);
        outb(16'h0777, 8'h00); outb(16'h0776, 8'h00); outb(16'h0775, 8'h00); outb(16'h0774, 8'hF6);
        inl(16'h0774, v); check32("reverse byte order commit", v, 32'h000000F6);

        // --- clamp ---
        outl(16'h0774, 32'hFFFF_FFFF); inl(16'h0774, v); check32("clamp 0xFFFFFFFF", v, MAXB);
        outl(16'h0774, MAXB + 1);      inl(16'h0774, v); check32("clamp max+1", v, MAXB);
        outl(16'h0774, MAXB);          inl(16'h0774, v); check32("exact max", v, MAXB);

        // --- out-of-window / foreign cycles are ignored ---
        expect_no_response_read(16'h06FF); expect_no_response_read(16'h0800);
        expect_no_response_read(16'h0070); expect_no_response_read(16'hF704);
        expect_no_response_write(16'h0F74); expect_no_response_write(16'h0674);
        inl(16'h0774, v); check32("no side effect from foreign writes", v, MAXB);
        // memory read cycle (CYCTYPE 0100) with address 0x00000774: must be ignored
        start_cycle(4'b0100, 16'h0000); drive(4'h0); drive(4'h7); drive(4'h7); drive(4'h4);
        drive(4'hF); hfloat; get_sync(ok); checks = checks + 1; if (ok) fail("memory cycle got SYNC");
        abort_cycle; release_bus;
        inb(16'h0704, b); check32("recovers after foreign cycle", b, 2);

        // --- abort mid write: no write must happen ---
        start_cycle(4'b0010, 16'h0777); drive(4'h0); abort_cycle; release_bus;
        inl(16'h0774, v); check32("abort: no write", v, MAXB);

        // --- LRESET# mid read: gmux releases LAD, brightness kept ---
        start_cycle(4'b0000, 16'h0704); drive(4'hF); hfloat;
        @(negedge clk); host_phase = 0; @(posedge clk); #2 lreset_n = 0; #1;
        checks = checks + 1; if (dut.lad_oe) fail("LAD driven during LRESET#");
        repeat (3) @(posedge clk); release_bus; lreset_n = 1; repeat (3) @(posedge clk);
        inl(16'h0774, v); check32("brightness kept over LRESET#", v, MAXB);

        // --- PWM ---
        if (PWM_MODE == 1) begin #1 check32("PWM_MODE1 high", bklt_pwm, 1'b1); end
        if (PWM_MODE == 2) begin #1 checks = checks + 1; if (bklt_pwm !== 1'bz) fail("PWM_MODE2 must be Hi-Z"); end
        if (PWM_MODE == 0 && FULL_PWM) begin
            v = vmax / 4; outl(16'h0774, v);
            measure_period(hi, per); check32("PWM period", per, MAXB); check32("PWM duty 1/4", hi, vmax / 4);
            outl(16'h0774, 0);    measure_period(hi, per); check32("PWM duty 0", hi, 0);
            outl(16'h0774, MAXB); measure_period(hi, per); check32("PWM duty max", hi, MAXB);
            // glitch-free: commit in mid-period; that period keeps the old duty
            outl(16'h0774, vmax / 2); wait_boundary;
            repeat (vmax / 3) @(posedge clk);
            outl(16'h0774, vmax / 5);
            wait_boundary; @(posedge clk); #1 check32("period with mid commit keeps old duty", last_hi, vmax / 2);
            wait_boundary; @(posedge clk); #1 check32("next period uses new duty", last_hi, vmax / 5);
            // partial write mid-period never reaches the PWM
            outb(16'h0774, 8'h00); outb(16'h0775, 8'h00); outb(16'h0776, 8'h00);
            measure_period(hi, per); check32("partial write: PWM unchanged", hi, vmax / 5);
        end

        $display("RESULT SYNC_WAITS=%0d PWM_MODE=%0d MAX=%h: %0d checks, %0d errors", SYNC_WAITS, PWM_MODE, MAXB, checks, errors);
        if (errors == 0) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
`default_nettype wire

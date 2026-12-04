RTL := rtl/lpc_periph.v rtl/gmux_regs.v rtl/backlight_pwm.v rtl/gmux_lpc_top.v
IV  := iverilog -g2012 -Wall

.PHONY: sim lint clean
sim:
	$(IV) -o sim/tb_default.vvp sim/tb_gmux.v $(RTL) && vvp -n sim/tb_default.vvp | tee sim/tb_default.log | tail -3
	$(IV) -Ptb_gmux.SYNC_WAITS=3 -Ptb_gmux.MAXB=32\'h00000100 -Ptb_gmux.INITB=32\'h00000200 -o sim/tb_wait.vvp sim/tb_gmux.v $(RTL) && vvp -n sim/tb_wait.vvp | tee sim/tb_wait.log | tail -3
	$(IV) -Ptb_gmux.PWM_MODE=1 -Ptb_gmux.MAXB=32\'h00000100 -o sim/tb_mode1.vvp sim/tb_gmux.v $(RTL) && vvp -n sim/tb_mode1.vvp | tee sim/tb_mode1.log | tail -3
	$(IV) -Ptb_gmux.PWM_MODE=2 -Ptb_gmux.MAXB=32\'h00000100 -o sim/tb_mode2.vvp sim/tb_gmux.v $(RTL) && vvp -n sim/tb_mode2.vvp | tee sim/tb_mode2.log | tail -3
	@! grep -q FAIL sim/*.log 2>/dev/null

lint:
	yosys -q -p "read_verilog $(RTL); hierarchy -check -top gmux_lpc_top; proc; opt; check -assert; synth -top gmux_lpc_top; stat" | tail -40

clean:
	rm -f sim/*.vvp sim/*.vcd sim/*.log

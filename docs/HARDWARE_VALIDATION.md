# Hardware validation

## Validation status

The final design has been tested on the target 820-2915 hardware. Results:

1. A Lattice Diamond build targeting `LFXP2-5E-5M132C` completed with all constrained pins locked, 100% routing, no DRC errors, and zero post-route setup/hold errors using 11 ns host-driven LPC input-setup constraints.
2. Linux detected the classic gmux interface and brightness control physically worked.
3. Linux reported the expected maximum brightness of **142711** (`0x22D77`).
4. macOS Sequoia/OCLP detected the gmux after the hardware-ID implementation was added.
5. After display-switch emulation was aligned with the hardwired internal iGPU path, macOS reported `"ActiveGPU" = "IGPU"` and native brightness keys/slider physically controlled the backlight.
6. The design drives all AMD/dGPU power-enable outputs low and holds the external-GPU reset output low during normal operation.
7. A high interrupt rate/high fan-speed symptom exposed an incorrect `GMUX_INT` polarity in the previously tested build. The current source drives the pin inactive-low/assert-high; the user confirmed that this corrected build resolved the symptom on the target machine. Quantitative post-fix GPE-rate measurements have not been recorded.

## Checks for a new board or new build

1. Confirm that the board is a compatible 820-2915 or 820-2914 unit before flashing.
2. Back up the existing gmux configuration and confirm the recovery programming method.
3. For every new Diamond build, confirm target `LFXP2-5E-5M132C`, pin locks including `GMUX_INT` on P14, 100% routing, clean DRC, and zero post-route setup/hold errors.
4. After flashing, first verify that the internal display, EDID, and panel power behavior are normal.
5. In Linux, check raw values rather than relying only on desktop percentages: `/sys/class/backlight/*/max_brightness`, `brightness`, and `actual_brightness` should use the raw 0..142711 range.
6. If brightness behavior is unexpected, measure `LCD_BKLT_PWM` at several brightness levels and record frequency, polarity, and duty ratio.
7. If macOS brightness fails, inspect `ioreg`: the key working-state property is `"ActiveGPU" = "IGPU"`. The FPGA diagnostic window can also be read from Linux after a warm reboot to determine whether macOS brightness writes reached the hardware.
8. After booting macOS or Linux, confirm that the gmux GPE/interrupt rate is near zero when no display or power event is occurring. A continuous high-rate interrupt storm indicates incorrect interrupt polarity, masking, or clearing.

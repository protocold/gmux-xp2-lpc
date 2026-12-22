# gmux-xp2-lpc

Open-source replacement configuration for the Lattice XP2 gmux on MacBookPro8,2 / 8,3 (820-2915 / 820-2914). It keeps the ayilm1/gMUXBypass iGPU-only bypass and adds a classic Apple gmux LPC I/O interface at `0x700`, allowing Linux `apple_gmux` and macOS `AppleMuxControl` to probe the gmux and control internal-panel backlight brightness.

Status: **hardware-validated on 820-2915 with Linux and macOS Sequoia/OCLP**. Native macOS brightness control works with the current design. 

**Compiled JEDEC binary**: impl1/gmux_xp2_lpc_impl1.jed

## Support my work

If this gmux configuration saves you time or helps with your own MacBook
hardware experiments, consider buying me a coffee. Your support helps me
keep experimenting with legacy Apple hardware and sharing the results.

**[Buy me a coffee via PayPal](https://www.paypal.com/cgi-bin/webscr?cmd=_donations&business=hotdealforever%40gmail.com&item_name=Support+gmux-xp2-lpc&currency_code=USD)**

You can also send support directly to my PayPal email:
`hotdealforever@gmail.com`. Contributions are entirely optional.

## Implemented registers

Offsets are relative to the gmux LPC base `0x700`.

| Offset | Access | Meaning |
|---|---|---|
| `0x00-0x03` | RO | hardware ID `0x06bb106b`, required by AppleMuxControl probe/config selection |
| `0x04-0x06` | RO | version major/minor/release, default **2.0.0** |
| `0x10` | RW shadow | display-switch command/state. Commands `0x02-0x05` are acknowledged, but the internal display always remains reported as iGPU because the bypass is hardwired |
| `0x11` | RO | current display bit; bit 0 is zero for iGPU |
| `0x14` | RW | interrupt enable |
| `0x16` | RW1C/RO status | interrupt status; bit 0 display/DDC/external completion, bit 2 power completion |
| `0x28` | RW shadow | DDC switch state, initially `0x01` (IGD) |
| `0x40` / `0x41` | RW/RO shadow | external-display switch state, initially `0x02` |
| `0x50` | RW shadow | discrete-power command/state. `0x00` and `0x03` complete immediately and set interrupt status bit 2 |
| `0x70-0x73` | RO | maximum brightness, little endian, default `0x00022D77` = **142711** |
| `0x74-0x77` | RW | brightness, little endian. The four bytes may be written in any order; the value commits only after all four bytes have been written and is clamped to maximum. Default initial brightness `0x000116BB` = 71355 |
| `0x80-0x93` | RO | diagnostic counters/last-write state, not part of the Apple protocol |
| `0xA0-0xBF` | RO | diagnostic rolling history of the last eight committed brightness values |
| others | RO zero | unimplemented writes are ignored |

The diagnostic window exists to inspect FPGA state after a warm reboot. It is not needed for normal Linux or macOS operation.

## PWM

`LCD_BKLT_PWM` is active high. With the default parameters the period is `MAX_BRIGHTNESS` LPC clocks: approximately `33.333 MHz / 142711 = 233.6 Hz`. New brightness values take effect at a period boundary, so a partial write never produces a malformed pulse.

The LP8550 backlight controller accepts a broad PWM input frequency range and primarily uses the input duty ratio, so this frequency is electrically valid.

`PWM_MODE` values:

- `0`: normal FPGA brightness PWM, default
- `1`: tie `LCD_BKLT_PWM` high, equivalent to ayilm1 NoPWM behavior
- `2`: high impedance, for the optional PCH-PWM wiring approach

The PWM uses LCLK. If the platform stops LCLK through CLKRUN# power management, the output can freeze; this has not caused a problem in the tested configuration.

## macOS compatibility behavior

macOS compatibility required more than simply exposing brightness at `0x774`:

1. AppleMuxControl first reads a hardware ID at `0x700-0x703`. The value `0x06bb106b` selects the `06XX`/Config2 path used by 2011 ATI/Northern Islands MacBook Pro systems.
2. Brightness writes are byte-at-a-time LPC writes. The FPGA therefore commits only after all four bytes have been written, independent of byte order.
3. AppleMuxControl uses display-switch, DDC, external-mux, interrupt, and power-completion registers while attaching its services. These are implemented as protocol shadows even though the physical bypass never changes routing.
4. Most importantly, a hardwired iGPU-only demux must **not** report the disabled dGPU as active. macOS may issue discrete-switch commands during startup; the FPGA acknowledges them for completion purposes but always reports the internal display as iGPU. If it instead reports `GFX0`, AppleMuxControl publishes `"ActiveGPU" = "GFX0"` and user brightness writes never reach `0x774`. With iGPU state forced, macOS publishes `"ActiveGPU" = "IGPU"` and native brightness control works.
5. `GMUX_INT` is driven on P14. The line is inactive low and asserts high when an enabled interrupt-status bit is present.

See `docs/MACOS_COMPATIBILITY.md` for the detailed change history and diagnostic evidence.

## Diamond build

The repository now includes a ready-to-open Lattice Diamond project:

- project: `gmux_xp2_lpc.ldf`
- strategy: `gmux_xp2_lpc1.sty`
- device: `LFXP2-5E-5M132C`
- top: `gmux_lpc_top`
- synthesis: Lattice Synthesis Engine (LSE)

Open the `.ldf`, expand **Export Files**, and run **JEDEC File**. The generated JEDEC normally appears as `impl1/gmux_xp2_lpc_impl1.jed`.

Important constraint note: host-driven LPC `LPC_AD[]` and `LPC_FRAME_L` use an **11 ns input-setup constraint**, matching the LPC host output-valid delay.

Before flashing, verify in the Diamond reports that:

- target is `LFXP2-5E-5M132C` / CSBGA132;
- all constrained pins are locked to the intended balls;
- post-route setup and hold timing have zero errors;
- routing is 100%;
- DRC has no errors;
- `GMUX_INT` is locked to P14.

Always back up the existing gmux configuration before flashing and keep a known-good recovery image available.

## Flashing the JEDEC

Use Lattice Diamond Programmer (the standalone programmer or the programmer included with Diamond):

1. Build/export the JEDEC as `impl1/gmux_xp2_lpc_impl1.jed` and confirm the checks above first.
2. Connect the Lattice programming cable to the board's gmux programming/debug header and power the board as required by your programming setup.
3. Open Diamond Programmer, detect the cable, and scan the JTAG chain. The expected device is an `LFXP2-5E`.
4. If your setup supports configuration readback, save the existing device configuration as a backup before making any change. If readback is unavailable or blocked, keep the board's known-good stock `.jed` recovery image available instead.
5. Select the target XP2 device, choose an erase/program/verify operation, and point it at `impl1/gmux_xp2_lpc_impl1.jed`.
6. Start programming and do not remove power or disturb the cable until erase, programming, and verification all complete.
7. Power-cycle the machine, confirm that the internal display and panel power behave normally, then test brightness control.
8. If verification fails or the display does not work, power off and reprogram the known-good backup image.

The exact menu names vary slightly between Diamond Programmer versions, but the required operation is always erase + program + verify of the `.jed` file.

## Layout

- `rtl/lpc_periph.v` — LPC I/O target FSM, clean-room implementation from the LPC specification
- `rtl/gmux_regs.v` — gmux register file, switch/power/interrupt shadows, brightness commit logic, diagnostics
- `rtl/backlight_pwm.v` — boundary-updated PWM generator
- `rtl/gmux_lpc_top.v` — ayilm1 bypass plus LPC/register/PWM integration
- `constraints/gmux_lpc.lpf` — pin and timing constraints
- `gmux_xp2_lpc.ldf`, `gmux_xp2_lpc1.sty` — Lattice Diamond project/strategy
- `sim/tb_gmux.v` — self-checking LPC host testbench
- `tools/gmux-debug.sh` — Linux `/dev/port` diagnostic-register reader
- `tools/gmux-macos-diag.sh` — macOS ioreg/backlight-state collector
- `docs/` — attribution, reference-project comparison, hardware validation, macOS compatibility notes

## Simulation and lint

    make sim    # iverilog, four configurations
    make lint   # yosys generic synthesis

License: GPL-3.0. See `docs/ATTRIBUTION.md`.

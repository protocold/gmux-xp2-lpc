# macOS compatibility notes

This document describes the macOS-specific behavior implemented in the current design. It focuses on the final architecture rather than stock Apple firmware internals.

## Validated state

The current design was validated on a MacBookPro8,2 / 820-2915 test machine running macOS Sequoia through OpenCore Legacy Patcher:

- Linux `apple_gmux` brightness control works.
- macOS detects the gmux and shows a firmware version.
- Native macOS brightness keys/slider physically change the backlight.
- macOS reports `"ActiveGPU" = "IGPU"` for the working configuration.

macOS Tahoe remains untested.

## Apple hardware ID

AppleMuxControl reads a hardware ID from `0x700-0x703` before using the firmware-version registers. The design returns:

```text
0x06bb106b
```

The high-order `06XX` digits select Config2 in AppleMuxControl, the configuration associated with the 2011 ATI/Northern Islands MacBook Pro generation.

## Version reporting

The current reported version is user-configurable through these parameters in both `gmux_lpc_top.v` and `gmux_regs.v`:

```verilog
VER_MAJOR
VER_MINOR
VER_RELEASE
```

Both files must agree because the top-level values override the register-file defaults. The packaged default is **2.0.0**.

AppleMuxControl displays the bytes using hexadecimal formatting. For example, a decimal release byte of 36 displays as `24`.

## Brightness register behavior

The nominal 32-bit brightness register at `0x774-0x777` is accessed as byte-wide LPC transactions. The FPGA keeps a shadow value and commits only after all four bytes have been written. The commit is order-independent and clamped to `MAX_BRIGHTNESS`.

The target machine uses:

```text
MAX_BRIGHTNESS  = 142711 decimal = 0x00022D77
BRIGHTNESS_INIT = 71355 decimal  = 0x000116BB
```

With a 33.333 MHz LPC clock, the default PWM period is approximately 233.6 Hz. The LP8550 backlight controller accepts a broad PWM input frequency range and uses the input duty ratio.

## Switch, power, and interrupt emulation

AppleMuxControl writes command sequences and expects completion state while attaching its services. The design implements protocol shadows for:

- display commands at `0x710`
- DDC commands at `0x728`
- external-mux commands at `0x740`
- discrete-power commands at `0x750`
- interrupt enable at `0x714`
- interrupt status at `0x716`

Interrupt status uses write-clear bits:

- bit 0: display/DDC/external switch completion
- bit 2: discrete-power completion

`GMUX_INT` is driven on pin P14. The line is inactive high and asserts low when an enabled interrupt-status bit is present.

## Hardwired iGPU display state

The physical bypass connects the internal LVDS panel and DDC path to the iGPU and disables the dGPU power rails. Therefore the logical display state exposed to macOS must match that hardwired routing.

Display-switch commands are acknowledged for completion and interrupt purposes, but the internal display is always reported as iGPU-active. This is required even if macOS issues a discrete-GPU switch command during startup: the disabled dGPU cannot actually become the active display device.

If the FPGA reported GFX0/discrete as active, AppleMuxControl associated the display and backlight path with the wrong GPU object. In that state `"ActiveGPU" = "GFX0"` appeared in the registry and user brightness changes did not reach the hardware brightness register. With the correct hardwired state, the registry shows `"ActiveGPU" = "IGPU"` and native brightness control works.

## Diagnostic window

Offsets `0x780-0x793` and `0x7A0-0x7BF` absolute (`0x80-0x93` and `0xA0-0xBF` relative) expose diagnostic state through `/dev/port` in Linux:

- brightness byte-write count
- complete four-byte commit count
- last candidate value
- currently committed brightness
- last LPC write offset/data
- rolling history of the last eight committed brightness values

These registers are not part of the Apple protocol. FPGA SRAM state survives a warm reboot, so Linux can inspect what macOS wrote before restarting. Use `tools/gmux-debug.sh` to read this window and `tools/gmux-macos-diag.sh` to collect the corresponding macOS registry state.

## Diamond timing constraints

Host-driven LPC inputs use an 11 ns input-setup constraint, matching the LPC host output-valid delay. The constraint applies to `LPC_AD[0:3]` and `LPC_FRAME_L`.

# Reference project comparison

This note summarizes the public reference implementations and evidence used while designing this project. It is retained for provenance; the authoritative description of the current implementation is in `README.md` and `MACOS_COMPATIBILITY.md`.

## LPC feasibility

The target gmux device is connected to the platform LPC clock, four LPC address/data lines, frame, and reset. The seven FPGA ball assignments used here match the constraints in [roddoart/gMUXBypass](https://github.com/roddoart/gMUXBypass). Earlier community experiments also reported successful writes and reads through the classic gmux port in [ayilm1/gMUXBypass issue #8](https://github.com/ayilm1/gMUXBypass/issues/8).

## Verified reference implementations

These repositories were checked directly and exist at the time of writing:

| Repository | License | Relevance |
|---|---|---|
| [ayilm1/gMUXBypass](https://github.com/ayilm1/gMUXBypass) | GPL-3.0 | original iGPU-only bypass and baseline pin constraints |
| [roddoart/gMUXBypass](https://github.com/roddoart/gMUXBypass) | GPL-3.0 repository; embedded LPC files carry a restrictive Lattice reference-design notice | LPC pin constraints and LPC peripheral proof-of-concept source |
| [Sjenja87/dGMUX_BKeys](https://github.com/Sjenja87/dGMUX_BKeys) | GPL-2.0 | alternative hardware-button brightness implementation; not used here |

## Findings carried into this project

1. The iGPU-only bypass itself is mature: multiple implementations route the iGPU LVDS outputs to the panel and use LVDS power/enable lines for panel control.
2. ayilm1's `NoPWM` variant leaves the display controller's PWM input disabled rather than forcing the output to a constant level.
3. roddoart's repository contains an XP2 LPC peripheral implementation and LPC test images, showing that the device can be programmed to receive classic gmux LPC transactions.
4. Linux documents the byte-addressed brightness register at physical offsets `0x774–0x777` in [`include/linux/apple-gmux.h`](https://github.com/torvalds/linux/blob/master/include/linux/apple-gmux.h).
5. None of the open reference implementations provides a complete macOS-compatible gmux emulation by itself.

## Design consequences

This project retains the proven bypass behavior and adds:

- a full byte-addressed classic gmux register interface;
- hardware-ID and version reporting;
- maximum/current brightness registers;
- order-independent four-byte brightness capture;
- coherent display, DDC, external-display, interrupt, and power-state emulation;
- hardwired iGPU-active internal display state matching the bypass architecture;
- regenerated low-frequency backlight PWM;
- diagnostic registers at offsets `0x80–0xA7` for hardware debugging.

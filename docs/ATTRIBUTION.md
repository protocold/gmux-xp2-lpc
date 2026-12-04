# Attribution

| Source | What is used | License |
|---|---|---|
| [ayilm1/gMUXBypass `impl1/source/gMUXBypass.v`](https://github.com/ayilm1/gMUXBypass/blob/master/impl1/source/gMUXBypass.v) | iGPU bypass assignments, verbatim in `rtl/gmux_lpc_top.v` | GPL-3.0 |
| [ayilm1/gMUXBypass `gMUXBypass.lpf`](https://github.com/ayilm1/gMUXBypass/blob/master/gMUXBypass.lpf) | bypass pin constraints, verbatim in `constraints/gmux_lpc.lpf` | GPL-3.0 |
| [roddoart/gMUXBypass `gMUXBypass.lpf`](https://github.com/roddoart/gMUXBypass/blob/master/gMUXBypass.lpf) | LPC pin sites/IO settings (N12, P9, N9, P10, M10, P12, P13) | GPL-3.0 |
| Linux [`drivers/platform/x86/apple-gmux.c`](https://github.com/torvalds/linux/blob/master/drivers/platform/x86/apple-gmux.c) and [`include/linux/apple-gmux.h`](https://github.com/torvalds/linux/blob/master/include/linux/apple-gmux.h) | register offsets, command values, interrupt bits, and access width (reference only, no code copied) | GPL-2.0 |
| Apple `AppleMuxControl.kext` binary behavior | probe hardware ID, virtual brightness register path, switch/power/interrupt sequencing (behavioral reference only, no code copied) | proprietary; not distributed |
| [Intel LPC Interface Specification r1.1](https://www.intel.com/content/dam/www/program/design/us/en/documents/low-pin-count-interface-specification.pdf) | LPC cycle format (reference only) | n/a |

Not used: roddoart [`LPC_Peri.v`](https://github.com/roddoart/gMUXBypass/blob/master/impl1/source/LPC_Peri.v) / [`lpc_peri_tb.v`](https://github.com/roddoart/gMUXBypass/blob/master/impl1/source/lpc_peri_tb.v) (the Lattice reference-design notice restricts use), or [Sjenja87/dGMUX_BKeys](https://github.com/Sjenja87/dGMUX_BKeys) HDL.

This project is GPL-3.0 (see LICENSE, copied from ayilm1/gMUXBypass).

# I, Robot (Atari) on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 23,051 ALMs, 218 M20K blocks. Games that started and showed the right picture: I, Robot. Sound is there; coin (R, not Select) and start work on a pad. Nothing else was checked on the board. "EST" marks an estimate; the build's figures are under "First Quartus build".

The core is Meathax's work. Base: `285fc9c`, upstream's `cores/irobot` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`,
copied unchanged in one commit. Project: `irobot_DE25`; the DE10 project is `Arcade-I-Robot.qsf`.

## Game

The released `I, Robot.mra` works unchanged with this source, by comparison of the file with the text; no ROM was at hand.

| Index | Content | Source |
|---|---|---|
| 0 | 25c20 hex bytes: CPU 0 (a000 fixed, then six banks of 2000), object ROMs 16000 (c000), letters 22000 (800), colour PROM 22800 (20), mathbox PROMs 22820 (13 x 400) | `rtl/irobot_rom_router.sv` |
| 1 | the X2212 NVRAM, 256 bytes of four bits, saved and loaded | `<nvram index="1" size="256"/>` |
| 254 | two switch bytes, `FF,00` | `dip_switches`; without a file FF,FF |

Buttons from bit 4 on: Fire, View, Start 1P, Start 2P, Coin 1, 2, 3, Service. The MRA also names Pause, which the core does not have, on either board.

## Clocks

| PLL | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `pll_i`, output 0 | video board, `hps_io`, `CLK_VIDEO` | 20 MHz | 20 MHz | 0 ppm |
| `pll_i`, output 1 | only the reference of `cpu_pll_i` | not made | 56 MHz | |
| `cpu_pll_i` | CPU board, mathbox, vector generator, sound | 12.096 MHz (fractional) | 12.096 MHz | 0 ppm |

- No PLL makes 12.096 MHz exactly from 50 MHz with whole-number counters. `de25/core_mhz` makes 20 and 56 MHz with one VCO; `de25/vid_casc` makes 56 x 27 / 125.
  Both ends of such a chain need an IO96B site: the first at `IOPLL_X63_Y0_N84`, the second at `IOPLL_X63_Y0_N91`. Never the trimmable V16.
- Rates, as on the DE10: dots 5 MHz, 320 x 256, 15.625 kHz, **61.035 Hz**; 6809 1.512 MHz.
- `vsync_adjust` 1 or 2 with standard 1080p needs 151 MHz; the framework stops at 148.5 MHz and refuses. 720p fits.
- The two clocks stay asynchronous (`irobot_DE25.sdc`), as in upstream's SDC and on the arcade board. The Gray pointers of the download queue have a skew limit here.
- Each PLL's lock goes through two flip-flops of the 20 MHz clock before the reset reads it.
- As on the DE10, the reset itself is made on 20 MHz and read on 12.096 MHz without a synchroniser.

**Two made clocks upstream, none here.** The 6809 runs on the falling edges of E and Q, which are registers of the 12.096 MHz clock. Here it runs on that clock, with
an enable that is high in the clock before E or Q falls. So its registers take what their inputs were **before** the edge. That is also what the DE10 does: its SDC makes E and
Q clocks, and the hold check then keeps data launched by the same edge out. Upstream already launches the interrupts and input ports two clocks earlier.

## RAMs

**The asynchronous RAM is not asynchronous on the DE10.** `irobot_async_cpu_sync_byte_ram` asks for an `altsyncram` with `address_reg_a = "UNREGISTERED"` in an M10K. Intel's
module has no such parameter, and an M10K registers the address of every port: the byte comes one clock after the address. That suits the game: the 6809 holds an address for
eight clocks and reads at the end of them. So the same M20K shape has the DE10's read timing to the clock, and no LUT RAM is needed. (Upstream's own simulation text, without
`IROBOT_QUARTUS`, does read without a clock; it is not what the DE10 builds.)

| RAM | Shape here | M20K (EST) |
|---|---|---|
| program ROM | 90112 x 8, one write and one read port | 44 |
| object ROM, two lanes | 2 x 32K x 8, two ports (`a5_tdp`), one of which never writes: two copies each | 64 |
| picture buffers | 2 x 16 slices of 4096 x 7, written on 12.096 MHz, read on 20 MHz | 64 |
| mathbox RAM, communication RAM | 2 x 4096 x 8, 4 x 2048 x 8, two ports with a write on each | 8 |
| mathbox PROMs | 13 x 1024 x 4 | 13 |
| 6809 RAM, banked RAM | 2048 x 8, 6144 x 8 | 4 |
| letters, characters, colour PROM | the letters twice: no true dual-port RAM on two clocks here, so one copy for the picture and one for the CPU | 4 |
| CRT Adjust, scandoubler, HQ2x | | 8 |
| X2212, polygon colours, AM2901 registers | registers, as they are read without a clock | 0 |

- Each port reads back its own write, as in upstream's `NEW_DATA`. What a port reads in the clock in which the other port writes that byte is promised by neither board.
- The mathbox PROMs had a reset on the read register, which keeps an array out of block RAM here. The RAM is now read without it and the word is cleared behind; the value is the same on each clock.

## SDRAM and DDR

**Neither is used.** The SDRAM pins are at rest with `SDRAM_CKE` low. There is no memory timing and no bench for it.

## Changes

All under `MISTER_DE25`; `tb/de25/irobot_de10_same.sh` shows that the DE10 text outside `sys/` is upstream's, token for token.

| File | Change |
|---|---|
| `Arcade-I-Robot.sv` | the link's token in the menu's first field; SDRAM and SD pins at rest; the PLLs; the build's date in the menu; HBlank for the scandoubler ("Upstream bug") |
| `rtl/cpu/{mc6809i,mc6809e}.v`, `rtl/cpu/irobot_{cpu,cpu_board,cpu_phases}.sv` | E and Q as enables |
| `rtl/cpu/irobot_async_byte_ram.sv`, `rtl/mathbox/irobot_mathbox.sv` | the RAMs |
| `rtl/video/{irobot_framebuffers,crt_adjust}.sv` | "M20K" for "M10K" |
| `rtl/irobot_board.sv` | `shared_dout` declared before its use; an assertion out, as in `rtl/io/irobot_nvram_write_cdc.sv` |

The whole menu stays. CRT Adjust is made for a CRT, but H-Size, H-Position and V-Shift also change what the scaler gets, on the DE10 too.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=5` | OSD rows; downloads. The board takes a byte in about 1.7 clocks of 20 MHz from a queue of eight and holds the link when it is full |
| `IROBOT_QUARTUS` | the DE10's: the RAM modules in place of upstream's simulation text |

Not set: `MISTER_LW_EVT` (no host uses it), disk slots, `MISTER_FB` (upstream does not turn the picture), `MISTER_DE25_DDRAM*`.

## The DE10 project

`Arcade-I-Robot` now builds with the framework's `sys/`, not upstream's older copy; upstream had no file of its own there.
**Not run: a Quartus 17 build and a DE10 board check. Both are owed before a DE10 release from this branch.**

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre irobot_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` (vendor baseline in place) | passed |
| `tb/de25/static.sh` | passed |
| `tb/de25/irobot_de10_same.sh` | passed; `sys/` is not part of it |
| `tb/de25/irobot_top.sh` | passed: `de25_top` elaborates with the project's files and macros; no late, undriven or doubly driven net and no latch in `emu`. `F`: 6 planted faults found |
| `tb/de25/irobot_ram.sh` | passed, also on Intel's own `altera_mf.v`: the four RAM modules in lockstep with upstream's, 389,219 comparisons, 0 differ; 5 planted faults seen |
| `tb/de25/irobot_emu.sh` | passed: `emu` with the real `hps_io`, loaded in the MRA's order at the gap of 5, beside the DE10 text with upstream's video files. CPU, mathbox, vector generator, sound, NVRAM and sticks are the same on every clock of the CPU board, the picture up to the scaler's input on every clock of the video board. Five runs: plain, the same with X as 1, HQ2x, Narrower HV-Integer, CRT Adjust. Every program byte in place, a byte each 5 clocks; the save loaded and read back; buttons, stick, switches, a reset from the menu. Two controls: no button sent, and upstream's own text without VSync ("Upstream bug") |
| `tb/de25/irobot_emu.sh faults` | 7 planted faults, each seen |
| `de25_top` in simulation with this core | **not run**: it is elaborated only |
| Quartus Prime Pro 26.3, `de25/tools/build.sh` | passed, timing met |
| A board, a real game | **not run**. All ROM data are made up (`tb/de25/irobot_prog.py`) |

The 6809's data pins and its address come from one `always` block, so tools see a loop from data through the address decoder back to data. There is none in
use: every address is taken from registers or constants, read line by line in `mc6809i.v`.

On the DE10 side of `irobot_emu.sh` the 6809 sees its inputs 6 ns after the clock's edge, the order that the DE10's hold constraint gives ("Clocks"), and `altsyncram` is a
model that `irobot_ram.sh` checks against Intel's.

## Upstream bug: no VSync with the scandoubler

`crt_adjust` gets `core_hb | core_vb` as its HBlank, and with CRT Adjust off that goes on to `video_mixer`. `sys/scandoubler.v` measures the
line from one end of HBlank to the next, so in the vertical blank, where this signal stays high, its line counter runs on and no VSync comes out.
In simulation of upstream's text, HQ2x gives no VSync for 75 ms. The CRT effects and a forced scandoubler use the same path. The DE25 text gives
`core_hb` alone when the scandoubler is on; HQ2x then gives 512 x 464 dots a frame. The DE10 text is unchanged: this is for the author to decide.

## Risks

1. The first PLL has an output that feeds logic and one that feeds the next PLL: this fits and meets timing, but its lock is not seen on a board yet.
2. `ioctl_din` for the save comes from the 12.096 MHz side straight into `hps_io`, as upstream: it settles long before the host reads it.

## First Quartus build, 2026-12-29

- Passed at the first run: 23,051 ALMs (49 %), 218 M20K (61 %), 39 DSP blocks. Setup 0.376 ns, hold 0.000 ns, recovery 5.309 ns, removal 0.163 ns.
- Every large RAM is in M20K. In registers, as on the DE10 (read without a clock): the four AM2901 register files and the sequencer's stack.
- No net of the core without a driver, no address register of the core with an unsure power-up value.

## First board test

1. Title and attract mode: polygons whole, letters, colours, no torn picture; then coin, start, a level, View.
2. Analog stick, then the pad's directions, "Digital stick slew" both ways.
3. A high score, power off, and there again.
4. A DIP switch, a reset from the menu, the service switch.
5. HQ2x, a CRT effect, each Scale entry, CRT Adjust.
6. The same scenes beside a DE10-Nano, for sound level and pitch.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Read in the files' heads. The folder holds no licence file of its own.

| Part | Licence |
|---|---|
| 40 of Meathax's files in `rtl/` | GPL-3.0-or-later (`rtl/video/crt_adjust.sv`: Umberto Parisi) |
| `Arcade-I-Robot.sv` | GPL-2.0-or-later |
| `rtl/io/pokey_sv.sv` | BSD-2-Clause, after MikeJ's POKEY |
| `rtl/mathbox/mathbox_decode.sv` | BSD-3-Clause |
| `rtl/cpu/mc6809i.v` | none in the file, "Copyright (c) 2016, Greg Miller"; BSD in the author's project, see below |
| `rtl/cpu/mc6809e.v` | none in the file; from the same project |
| `rtl/pll.v`, `rtl/pll/pll_0002.v`, `rtl/irobot_cpu_pll.v` | Altera's tool. Not in the DE25 build |
| `sys/` | GPL-2.0-or-later or later versions, by file; `sys/de25`, `de25/`, `tb/` GPL-3.0-or-later |

`mc6809i.v` and its wrapper `mc6809e.v` are Greg Miller's MC6809 (copyright 2016; https://github.com/cavnex/mc6809). The file names no licence; the author's project offers it under the standard BSD licence
(`documentation/LICENSE.md` there). The notice has to go with the source and with the binaries: `LICENSES/mc6809-BSD.txt` in [MiSTer-de25-ports](https://github.com/mcfbytes/MiSTer-de25-ports) and `NOTICE-mc6809.txt` in the release.

## Framework requests

- `tb/de25/de25_stubs.sv`: the stand-in for `de25_pll_core` has one output, and there is none for `de25_pll_vid`. `irobot_top.sh` brings its own.

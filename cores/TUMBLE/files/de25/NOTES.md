# Tumble Pop (bootleg) and its relatives on the DE25-Nano: port notes

The core is by **Meathax** (`github.com/meathax/meatsauce`, folder `cores/TUMBLE`), with parts by the authors named under "Licences". This branch adds the DE25-Nano build; everything new is under
`MISTER_DE25`, in `de25/` or in `tb/de25/`.

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 26,808 ALMs, 137 M20K blocks. Games that started and showed the right picture: B.C. Story, Choky! Choky!, Cookie & Bibi, Fancy World - Earth of Crisis, Funky Jet, Jump Kids, Magic Purple, Metal Saver, Pang Pang, SD Fighters, Super Trio, Tumble Pop (bootleg with PIC), Tumble Pop (bootleg). Metal Saver shows a white picture at one moment; to be looked at again. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an estimate.

Base: `819bc88`, upstream's `cores/TUMBLE` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one commit. Project: `TUMBLE_DE25`; the DE10 project is `Arcade-Tumble.qsf`.
Marks: READ (in the source), CALCULATED, SIMULATED, EST.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check. The core's own DE10 text is unchanged, token for
token (`tumble_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk48`: CPUs, video, sound, `hps_io`, the SDRAM controller, `CLK_VIDEO`, `DDRAM_CLK` | 48 MHz | 48 MHz | 0 |
| `outclk_1` | `clk48sh`: the SDRAM's clock pin and the register on its data | 48 MHz at 5555 ps | the same | 0 |

- **The DE10's PLL has five outputs and here are two.** `clk24` and `clk96` reach only the registers that make `rst24` and `rst96`, and nothing in the core reads these; `clk96sh` goes nowhere (READ). Under `MISTER_DE25` the first two are
  `clk48` and the third is 0. No part of the machine ran on them, so no clock of the DE10 is missing.
- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. Every CPU and sound clock is upstream's enable on `clk48`.
- `locked` and RESET go through two flops into `clk48`, with a false path to the first, and the resets are synchronous.

## SDRAM

One IS42VM16320G-6 at 1.8 V, behind JTFRAME's controller at 48 MHz (20.83 ns a clock). No wait was added:

| Limit | Chip | Controller |
|---|---|---|
| tCK at CL2 | 10 ns or more | 20.83 ns |
| tRCD, tRP | 18 ns | 1 clock, 20.83 ns: 2.8 ns in hand |
| tRAS, tRC | 42 and 60 ns | 62.5 and 83.3 ns |
| tRFC | 80 ns | 4 clocks, 83.3 ns: 3.3 ns in hand |
| Refresh | 8192 in 64 ms | 1103 in 4 ms, where 512 are needed (SIMULATED under full load) |
| Start-up | 100 us and 2 refreshes | 104 us |

- The word is taken from the pads by a register on the SDRAM's clock, in the I/O cell, and `clk48` takes it on the edge on which the DE10 takes it. No answer comes later than on the DE10 (lockstep, below).
- The data bus has an enable of its own in place of a register that holds Z.
- **A fault of the controller, repaired for this board only.** When the loader leaves no pause at all, an overdue refresh forces its way in, and upstream's text gives the bus to the loader in the same clock: its command goes to a closed bank.
  Here the loader waits. The core's own loader leaves a pause after each byte, so it can hardly meet this; the bench does it on purpose, and sees the fault with upstream's text.
- `SDRAM_nCS` is low all the time and the framework makes `SDRAM_nCS2` its inverse: the second chip is never selected.
- `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller: a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.

### Phase

`tb/de25/tumble_sdram.sh` sweeps each whole nanosecond against a strict model of the chip (tAC 8, tOH 1.8, setup 1.5, hold 1.0 ns):

| Round trip of the pads | Clean | Wrong words |
|---|---|---|
| 3.9, 6.5 and 9.1 ns | 2 to 20 ns, 5.208 and 5.555 among them | 0 and 1 ns |

At 5555 ps the round trip may be 0.2 to 12.6 ns; 13.2 ns fails. With the data taken on `clk48`, as upstream does, it would end at 7 ns.

5555 ps is upstream's own value, and the one that other JTFRAME cores on this board use with the same way of taking the data. `TUMBLE_DE25.sdc` constrains the 16 data inputs (9.0 and 1.8 ns) and 38 outputs (2.0 and -1.5 ns). The board's
traces are in them as 0 to 0.5 ns each way, an **estimate**. A fit that meets timing is no proof of the phase; a board is. If the picture has wrong tiles, change `de25/core_mhz` alone.

## DDR

One user: `screen_rotate`, for a turned picture. It only writes. `MISTER_DE25_DDRAM_LL` is set: with HQ2x this core writes a pixel each 36 to 42 ns, and the normal port takes one in some 72 ns. `tb/de25/tumble_rotate.sh` shows both cases, at
the three pixel rates of the menu's rasters: nothing is lost with a port that takes 42 ns for each write and is away for 2 us in every 20.
With HQ2x at the 60 Hz raster the scandoubler shows one line more (643); its text is the framework's.
`de25/sdc_messages.allow` accepts two messages: nothing reads, so the port's two read queues do not exist in the netlist.

## RAMs

| RAM | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| Work RAM, 64 KB (`jtframe_ram`) | the new word on a write | 32 |
| Sprite, palette, tile and board RAMs (`jtframe_dual_ram`) | `de25/rtl/jtframe_de25_dual_ram.v`: a write lands one clock late and is forwarded meanwhile | 40 |
| Scores (`dpram_hs`) | the two-port form for the table with two writers | 4 |
| The sound filters' histories (`jtframe_fir`) | two MLAB arrays and a ROM in place of one RAM | 4 |
| Sound RAM, PIC program, line buffers, microcode | none | 14 |

`de25/jtframe_ram_check.tcl` stops the build after synthesis if one of the two-port RAMs became registers. `tb/de25/tumble_ram.sh` compares each text with the DE10's on every clock.

**A port that writes.** Upstream's Verilog gives the writing port the old word, but allows Quartus to give the new one (`no_rw_check`). This board's text gives the new word, as a Cyclone V block does with both ports in use.
`tumble_emu.sh` runs the machine with the old word too and reports it: the picture, the sound and the number of the CPU's loops are the same, only the RAMs' own outputs are not. That is a made-up program; a real game may read back in a way it does not.

## Other changes in the text, all under `MISTER_DE25`

- `fx68k`: `Irc` is a `logic` (13458), and three structures are `packed` (only simulators care). Names used above their declaration are declared first (`emu.sv`, `tumble_game.sv`).
- `tumble_game.sv`: `vdump`, `vrender`, `vrender1` and `hcount` are wires. Upstream has them as `reg`, though only the timer's ports drive them, and Quartus Prime Pro refuses that (13458).
- Two ROM ports of the generated wrapper that no part of the core uses (`char`, `scr1`) get a constant.
- `files_de25.qip` leaves out 71 files of upstream's list that no module of this core uses, among them the whole HuC6280 and `jt12`.

## Menu

All of upstream's entries stay: "Scale", "Rotate screen" and "Scandoubler Fx" change the HDMI picture, and there is none for an analog screen alone.

## ROMs

Compared by script with the 13 released MRA files that name `Arcade-Tumble`. The core takes index 0 as a stream (READ in `tumble_dwnld.sv` and the macros of the project):

| Byte | Contents |
|---|---|
| 0x0 | 16-byte header: `TMBL`, 1, profile, the ways tiles, sprites and program are packed, the lengths of tiles and sprites |
| 0x10 | 68000 program, 1 MB, high byte first |
| 0x100010 | sound program (Z80, 64 KB), shared RAM image, PIC program at 0x140010 (Funky Jet), or 0xFF |
| 0x200010 | tiles, 2 MB |
| 0x400010 | sprites, 4 MB |
| 0x800010 | MSM6295 samples |
| 0x900010 | a second sample ROM, where there is one |

| MRA | Profile | Index 0 | Scores (index 3, nvram 4) |
|---|---|---|---|
| Tumble Pop (bootleg) | 01 | 0x880010 | 32 bytes, 163 |
| Tumble Pop (bootleg with PIC) | 02 | 0x900010 | 32, 163 |
| Pang Pang | 03 | 0x900010 | 24, 160 |
| Jump Kids | 05 | 0x980010 | 32, 163 |
| Fancy World | 10 | 0x840010 | 24, 174 |
| Magic Purple | 12 | 0x840010 | 24, 172 |
| Cookie & Bibi | 20 | 0x840010 | 24, 170 |
| SD Fighters | 22 | 0x840010 | 24, 79 |
| B.C. Story | 23 | 0x840010 | none |
| Metal Saver | 25 | 0x840010 | 24, 99 |
| Choky! Choky! | 26 | 0x840010 | none |
| Super Trio | 30 | 0x8B0010 | 24, 90 |
| Funky Jet | 40 | 0x880010 | 32, 352 |

In every file the parts begin at the addresses above, and the profile in the header is the one byte of index 1. The DIP switches are index 254, two bytes (one for Super Trio). Four profiles of the core have no released file: 04, 11, 21 and 24.
No sum or part of a ROM was compared: no ROM was used.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads |
| `MISTER_FB`, `MISTER_DE25_DDRAM_LL` | the turned picture |
| `JTFRAME_*`, `SND_START`, `PCM*_START`, `GFX*_START` | upstream's own, with the same values |

`MISTER_LW_EVT` is not set: no host uses it.

## Size (EST)

| | Core | Whole image | Device |
|---|---|---|---|
| ALMs | 14,000 | 27,000 | 46,800 |
| M20K | 95 | 160 | 358 |

Tens of thousands of ALMs more than here means that a RAM went into registers: search the synthesis report for 276007, 276009 and 276012.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre TUMBLE_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed; it lists that there is no fit report |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/tumble_de10_same.sh` | passed, 318 checks |
| elaboration of `emu` with slang | 0 findings in the core's files |
| `tb/de25/tumble_top.sh` | passed; 10 planted faults seen. `regport.py` looks in every listed file for a `reg` that only a port drives (13458), which the other tools take |
| `tb/de25/tumble_sdram.sh` | passed: 4 ms under load, pads, phases; 7 planted faults seen |
| `tb/de25/tumble_ram.sh` | passed: five RAM texts and the FIR beside their DE10 text; 3 planted faults seen |
| `tb/de25/tumble_rotate.sh` | passed: 3 rasters plain, doubled and with HQ2x, three ways round; none lost; a slow port and a planted fault seen |
| `tb/de25/tumble_emu.sh` | passed: 10 runs of 9 frames, 8 families of boards, all four turns: every signature alike; a wrong ROM word seen |
| `tb/de25/tumble_emu.sh --full` | passed: 0x880010 bytes over the link at gap 7; all 4,456,448 words arrived and the program's were compared; then 9 frames, and the scores saved and read back |
| Quartus, a board, a real game | **not run** |

`tumble_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player at gap 7. It loads the header and the first 32 KB of a made-up image, then puts small sound programs into the SDRAM by hand, and runs a made-up 68000
program for each family of boards. It is built with this board's macros and as the DE10 text, and compares the 68000's bus, the ROM requests, the sound chips' writes, the picture at `emu`'s `VGA_*` pins and the sound on every clock. The DE10 build takes
copies of three files: the RAMs with the new word on a writing port, the controller with its tri-state's enable apart, and `sys/video_mixer.sv` with three nets declared outside their generate block (Verilator shows the file as it is in black).
Both builds take the PIC's and the Z80's text without its `#1` delays, for speed.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: a real ROM set, profiles 03, 04, 11, 12, 21 and 23 to 26, DDR times of this board.

## Risks and the first board test

1. Tiles, sprites and samples whole in all scenes: the SDRAM phase, and the 2.8 ns in hand at tRCD and tRP. Try 4.5 and 7 ns before anything else.
2. One game of each family: Tumble Pop, the set with the PIC, Jump Kids, Fancy World, Cookie & Bibi, Super Trio, Funky Jet. Load each twice.
3. The scores of Tumble Pop: play, open the menu, load the core again.
4. "Rotate screen" with HQ2x.
5. The picture is 321 pixels by 241 lines on both boards: upstream's blanking ends one pixel and one line late (SIMULATED). It is kept.

## Upstream's own faults

- The loader's write beside a forced refresh, above: repaired for this board only.
- The 321st column and the 241st line, above: kept.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Counted by reading the notice in each of the 154 files that the DE10 project lists. The folder has no licence file of its own; `COPYING.GPL3` came with the framework.

| Licence named in the file | Files |
|---|---|
| GPL-3.0-or-later | 97 |
| GPL-3.0 | 16 |
| MIT (`tv80`) | 4 |
| LGPL-2.1-or-later (`PIC16C5x.v`) | 1 |
| Altera's text (`rtl/pll.v`, not used here) | 1 |
| BSD, two clauses (`jtikaopm.v`, which says so of the IKAOPM files it wraps; they do not say it themselves) | 1 |
| none | 34 |

Files that name none:

`rtl/pll/pll_0002.v`, `rtl/tumble/tumble_profiles.sv`, `rtl/tumble/tumble_pll.v`, `rtl/tumble/tumble_pll_0002.v`, `rtl/huc6280/HUC6280_PKG.vhd`, `rtl/huc6280/AddSubBCD.vhd`,
`rtl/huc6280/HUC6280_ALU.vhd`, `rtl/huc6280/HUC6280_AG.vhd`, `rtl/huc6280/HUC6280_MC.vhd`, `rtl/huc6280/HUC6280_CPU.vhd`, `rtl/huc6280/HUC6280.vhd`, `rtl/tumble/tumble_pxlcen.sv`,
`rtl/tumble/tumble_dwnld.sv`, `rtl/tumble/tumble_video_tiles.sv`, `rtl/tumble/tumble_game.sv`, `rtl/tumble/tumble_semicom_z80.sv`, `rtl/tv80/T80s.v`, `rtl/tumble/tumble_main.v`,
`rtl/tumble/tumble_game_sdram.v`, `rtl/cninja/jtdeco16ic_mmr.v`, `rtl/fx68k/fx68k.sv`, `rtl/fx68k/fx68kAlu.sv`, `rtl/fx68k/uaddrPla.sv`, `rtl/ikaopm/IKAOPM_primitives.v`,
`rtl/ikaopm/IKAOPM_timinggen.v`, `rtl/ikaopm/IKAOPM_reg.v`, `rtl/ikaopm/IKAOPM_lfo.v`, `rtl/ikaopm/IKAOPM_pg.v`, `rtl/ikaopm/IKAOPM_eg.v`, `rtl/ikaopm/IKAOPM_op.v`, `rtl/ikaopm/IKAOPM_noise.v`,
`rtl/ikaopm/IKAOPM_acc.v`, `rtl/ikaopm/IKAOPM_timer.v`, `rtl/ikaopm/IKAOPM.v`.

Nor do `fx68k`'s two data files, the filter's coefficients and `rtl/tumble/chokchok_mcu_image.svh`: 512 bytes that, by its comment, were captured from MAME running a game's protection chip. The `fx68k` files name their author, Jorge Cwik, and no licence.

## Framework requests

None.

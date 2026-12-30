# Seta (Seta's 68000 boards of 1987 to 1995) on the DE25-Nano: port notes

The core is by **Meathax** (`github.com/meathax/meatsauce`, folder `cores/Seta`), with parts by the authors named under "Licences". This branch adds the DE25-Nano build; everything new is
under `MISTER_DE25`, in `de25/` or in `tb/de25/`.

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met; not run on a board yet.** Size: 22,677 ALMs, 306 M20K blocks.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an estimate.

Base: `f1d6989`, upstream's `cores/Seta` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one commit. Project: `Seta_DE25`; the DE10 project is `Seta.qsf`.
Marks: READ (in the source), CALCULATED, SIMULATED, EST.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.
The core's own DE10 text is unchanged, token for token (`tb/de25/seta_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: the whole core, `hps_io`, the SDRAM controller | 96 MHz | 96 MHz | 0 ppm |
| `outclk_1` | the SDRAM's clock pin only | 96 MHz at 5208 ps | 96 MHz at 5208 ps | 0 ppm |
| `outclk_2` | `clk_video`: scan doubler, HQ2x, the turned picture, `DDRAM_CLK` | 48 MHz | 48 MHz | 0 ppm |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. The enables of the CPU, the pixels and the sound are upstream's.
- `locked` and `RESET` go through two flops into `clk_sys`, with a false path to the first. The DE10 text uses them asynchronously. The machine starts two clocks later, no more.
- The CPU's paths have three clocks, as in `Seta.sdc`: its enables are three clocks apart or more.

## SDRAM

One IS42VM16320G-6 at 1.8 V, CL2, bursts of four words, one access at a time in eight clocks of 10.42 ns:

| Limit | Chip | Controller |
|---|---|---|
| tCK at CL2 | 10 ns or more | 10.42 ns |
| tRCD | 18 ns | 2 clocks, 20.8 ns |
| tRAS before the auto precharge | 42 ns | upstream's write starts it after 41.6 ns: **the WRITE goes out one clock later here** |
| tRC | 60 ns | 8 clocks, 83.3 ns |
| tRFC | 80 ns | 8 clocks, 83.3 ns |
| Refresh | 7.81 us each | 7.11 us at the longest, SIMULATED under full load |
| Start-up | 200 us, 2 refreshes, mode register | upstream about 2 us and no refresh; **here 208 us and ten refreshes** |

- The access still ends on upstream's clock: the long runs of `seta_sdram.sh` have every answer on the same clock as the DE10 text.
- The data bus is driven from registers of its own, loaded on every clock: an I/O cell has one clock enable (message 14996). The mask pins have their own registers. Both are meant for the pads: look at them in the fit report.
- `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller: a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.
- `SDRAM_nCS` is low all the time and the framework makes `SDRAM_nCS2` its inverse: the second chip is never selected.

### Phase

The pads take each word on `clk_sys`. `tb/de25/seta_sdram.sh` sweeps the phase against a strict model of the chip (tAC 8, setup 1.5, hold 1.0 ns):

| Clock out + data in | Phases that pass, tOH 3.8 ns (SIMULATED) |
|---|---|
| 1.6 ns | 5208 to 8000 ps |
| 3.0 ns | 4000 to 7000 ps |
| 4.2 ns | 3000 to 7000 ps |

- With the data sheet's tOH of 1.8 ns the build's phase has a window only from 3.6 to 7 ns of round trip. 3.8 ns is taken from clean runs of other controllers at 96 to 101.6 MHz: **one board at room temperature.**
- The same runs covered phases of 4.4 to 6.0 ns. 5208 ps is inside, and is the DE10's. The sweep's middle lies nearer 6 ns, and with 1.6 ns of round trip 5208 ps is at the early edge: there the next word
  comes 0.2 ns after the sample (CALCULATED), while setup has 3 ns even at 4.2 ns. If tiles, sprites or the program are wrong, or the timing report fails at the inputs' **hold**, try 6000 ps in `de25/core_mhz`, alone.
  A failure at the inputs' setup would ask for an earlier phase, 4400 ps.
- `Seta_DE25.sdc` constrains the 16 inputs (8.0 and 3.8 ns) and 36 outputs (1.5 and -1.0 ns). The traces of the board are not in them.

## DDR

Two users on one port, both on `clk_video`:

- **The ROM load.** The MRA gives index 0 an address, Main copies the image into the DDR, and the core reads it back one 64-bit word at a time once the reset ends. It has no deadline. `de25/rtl/seta_ldr_ddr.sv` takes the place of
  `ddram_phy`, which loses a request that meets a busy port; it takes the port only when the turned picture has no write waiting. This loader uses a fixed length for each layout, so the length `hps_io` reports does not matter.
- **The turned picture**: the framework's `screen_rotate` in place of `screen_rotate_two.sv`, with its queue of 512 pixels. Same places and pixels. They differ in the buffer that is shown: the framework's repeats the newest whole
  picture, upstream's may show an older one. `tb/de25/seta_rotate.sh`, with a port that is away now and then:

| Effect | Normal port, 72 ns a write | Fast port, 29 ns |
|---|---|---|
| none, or lines doubled | clean | clean |
| HQ2x | **pixels lost** | clean, and to 36 ns |

So `MISTER_DE25_DDRAM_LL` is **set**. HQ2x writes a pixel in 41.7 ns on the average.

## RAMs

| RAM | Change under `MISTER_DE25` |
|---|---|
| Sprite codes and heights (`x1_001`), layer RAMs (`x1_012`), sound registers (`x1_010`), palette | a second array for the second reader, written with the first: one write and one read port each |
| Work RAM: the four words of the aim point | `de25/rtl/seta_ram_tap.sv`, a small copy. A second read port would double 64 blocks |
| Second work RAM: the 128 words of the save file | the same |
| Pairs Love's protection RAM (`seta_prot_pairlove`) | block RAM; a write lands one clock later. The CPU takes a word in the second clock after its request and asks again after five or more |
| `crt_adjust`'s line buffer | `ramstyle` M20K |

`de25/ram_check.tcl` stops the build after synthesis if one of the core's RAMs became registers for want of ports. It was run on the reports of 18 finished builds of other cores and on a planted message, not in Quartus.

## Other changes in the text, all under `MISTER_DE25`

- `status`, `ioctl_download`, `clk_sys` and `gun_game` are declared above their first use.
- `fx68k`: `Irc` is `logic` with one driver, and three structures are packed.
- The debug counters, the tracer, the probe and `pause_control` are not in this board's list. Nothing uses them.

## Menu

"CRT adjust" with its three settings is out and held off: it moves the picture on an analog screen, which this board has not. A value saved on a DE10 has no effect. All else stays.

## ROMs

**No released core and no released MRA of this core was found**: none of the released files names an rbf of it. The table is READ in `Seta.sv` and `rtl/memory/seta_sdram_top.sv`:

| Index | Contents |
|---|---|
| 1 | one byte, the game's number (`rtl/seta_board_cfg.sv`, 0 to 28) |
| 0 | the image, below, with `address="0x30000000"`, or as a byte stream without it |
| 254 | 8 bytes of DIP switches |
| 4 | 256 bytes, the save file (Zombie Raid): words 300100 to 3001FF, high byte first |

Index 1 must come before index 0: the number chooses the layout. Places in the image, in bytes:

| Layout | Games | Program | gfx1 | gfx2 | gfx3 | Samples | Whole length |
|---|---|---|---|---|---|---|---|
| A | 0 to 7 | 0 | 100000 (2 MB) | | | 300000 (1 MB) | 400000 |
| B | 8 to 11 | 0 | 100000 (1 MB) | 200000 (2 MB) | | 400000 (1 MB) | 500000 |
| C | 12 to 19 and 26, 27 | 0 | 200000 (4 MB) | 600000 (2 MB) | 800000 (2 MB) | A00000 (2 MB) | C00000 |
| D | 21 to 25 | 0 | 200000 (2 MB) | 400000 (4 MB) | 800000 (2 MB) | A00000 (1 MB) | B00000 |
| E | 20 | 0 | 200000 (8 MB) | A00000 (2 MB) | C00000 (4 MB) | 1000000 (1 MB) | 1100000 |
| F | 28 | 0 | 200000 (2 MB) | 400000 (3 MB) | 700000 (3 MB) | A00000 (4 MB) | E00000 |

An image must be padded to the whole length: the loader copies all of it. The program's bytes are swapped as MAME's `maincpu` region.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads. The first 64 KB of an image sent as bytes through the real player at this gap, every byte compared (SIMULATED) |
| `MISTER_DE25_DDRAM_LL` | the turned picture with HQ2x, above |
| `MISTER_FB` | the DE10 project's |

`MISTER_LW_EVT` is not set: no host uses it.

## Size (EST)

The core has 253 M20K, counted by yosys with the second arrays, 9,768 registers and 9 multipliers. With some 45 M20K of the framework that is **about 298 of 358**. ALMs were not estimated.

## Checks

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre Seta_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | passed |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/seta_de10_same.sh` | passed, 78 checks |
| `tb/de25/seta_top.sh` | passed; 8 controls seen |
| `tb/de25/seta_sdram.sh` | passed: 40,000 accesses beside the DE10 text, window, phase; 10 planted faults seen |
| `tb/de25/seta_ram.sh` | passed; 7 planted faults seen |
| `tb/de25/seta_rotate.sh` | passed; 3 planted faults seen |
| `tb/de25/seta_emu.sh`, `--full` | passed, below |
| Quartus, a board, a real game | **not run** |

`seta_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player, the strict SDRAM chip and a made-up image. It is built with this board's macros and as the DE10 text. After the load both leave the
reset at the same place of the free counters, and the bench sets the refresh counter in both. Then **buses, sound and picture were alike on every clock** of 14.9 million (9 pictures) in each of four runs:

- Zombie Raid's board with both crosshairs and the save file, sent and read back;
- Strike Gunner's, turned, the image as bytes;
- Pairs Love's, turned, with HQ2x;
- Gundhara's, turned, with two layers.

The words written for the turned picture are counted, none was lost. The comparison copies 128 KB from the DDR and places the rest. `--full` runs the DE25 text alone with a whole image of 4 MB through the DDR and compares the words
in the SDRAM; the 1 MB which that game's image does not use were left out. A wrong word in the program changes the signature.

The Icarus Verilog used here takes a wrong arm of the controller's `casex`; `seta_sdram.sh` writes these arms as `if` in both texts. Verilator runs the text as it is in `seta_emu.sh`.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: real ROM sets, the other 25 games' maps, the light gun's aim, DDR times of this board, layouts C and D.

## Risks and the first board test

1. The SDRAM phase, first of all: a whole picture and a running program. See "Phase".
2. Size: some 298 of 358 M20K is much, and the fit was not tried.
3. 96 MHz for the whole core: timing was not seen.
4. MRA files must be made: none is released.
5. A turned game each way, with and without HQ2x: look for missing dots.
6. Zombie Raid: the gun, the crosshairs, scores saved and loaded.
7. Pairs Love: its protection RAM. Music and samples for ten minutes, beside a DE10.

## Upstream's own faults, kept as they are

- The loader starts when the reset ends. If that happens before any download it copies what the DDR holds, and copies again after the download.
- On the DE10 the SDRAM gets no refresh and 2 us at its start, and a write's auto precharge may start 0.4 ns early. The DE10 text still does so.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

There is no licence file in the folder. Counted by reading the 36 source files of the DE10's list (the two microcode tables, the SDC and the PLL's files apart):

| Licence named in the file | Files |
|---|---|
| GPL 3 or later | 3: `Seta.sv`, `rtl/memory/sdram/sdram.sv`, `rtl/video/crt_adjust.sv` |
| GPL 2 or later | 1: `rtl/video/screen_rotate_two.sv`, not in this board's list |
| none | 32 |

Files that name none:

- `rtl/cpu/fx68k/fx68k.sv`, `fx68kAlu.sv`: a copyright line of Jorge Cwik and no licence. `uaddrPla.sv`, `microrom.mem`, `nanorom.mem`: nothing.
- upstream's own work, by its text: `debug/debug_counter.sv`, `debug/debug_tracer.sv`, `debug/issp_probe.sv`, `pause_control.sv`, `memory/sdram_phy.sv`, `memory/sdram_arbiter.sv`, `memory/sdram_download.sv`, `memory/sdram_narrow_bridge.sv`, `memory/rom_loader.sv`, `memory/ddram_phy.sv`, `cpu/maincpu.sv`, `sound/x1_010.sv`, `video/x1_001.sv`, `video/x1_012.sv`, `video/seta_pal_pkg.sv`, `video/x1_011_index.sv`, `video/seta_palette.sv`, `video/seta_video_timing.sv`, `video/seta_video.sv`, `video/seta_crt.sv`, `memory/gfx_swizzle.sv`, `memory/seta_sdram_top.sv`, `cpu/seta_pit.sv`, `cpu/adc0834.sv`, `cpu/seta_irq.sv`, `seta_board_cfg.sv`, `seta_prot_pairlove.sv`, `seta_prot_thunderl.sv`, `seta_core.sv` (under `rtl/`).

`rtl/pll/pll_0002.v` is Altera's generated file, in the DE10's list only. `sdram.sv` points to a `PROVENANCE.md` that is not in the folder.

New files are GPL-3.0-or-later. 

## Framework requests

None.

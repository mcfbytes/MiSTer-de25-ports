# SetaDowntown (DownTown, Caliber 50, Thundercade and their kin, Seta) on the DE25-Nano: port notes

The core is by **Meathax** (`github.com/meathax/meatsauce`, folder `cores/SetaDowntown`), with parts by the authors named under "Licences". This branch adds the DE25-Nano build; everything new is
under `MISTER_DE25`, in `de25/` or in `tb/de25/`.

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 24,253 ALMs, 218 M20K blocks. Games that started and showed the right picture: Arbalester, Caliber 50, Meta Fox, Thundercade, Twin Eagle. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an estimate.

Base: `7c1c518`, upstream's `cores/SetaDowntown` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one commit. Project: `SetaDowntown_DE25`; the DE10 project is `SetaDowntown.qsf`.
Marks: READ (in the source), CALCULATED, SIMULATED, EST.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.
The core's own DE10 text is unchanged, token for token (`tb/de25/setadowntown_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: the whole core, `hps_io`, the SDRAM controller | 96 MHz | 96 MHz | 0 ppm |
| `outclk_1` | the SDRAM's clock pin only | 96 MHz at 5208 ps | 96 MHz at 5208 ps | 0 ppm |
| `outclk_2` | `clk_video`: scan doubler, HQ2x, the turned picture, `DDRAM_CLK` | 48 MHz | 48 MHz | 0 ppm |
| `outclk_3` | a register on the SDRAM's data | 96 MHz at 8594 ps | **not made** | |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. The enables of the CPU, the pixels and the sound are upstream's.
- `locked` and `RESET` go through two flops into `clk_sys`, with a false path to the first. The DE10 text uses them asynchronously. The machine starts two clocks later, no more.
- The 68000's paths have three clocks and some of the YM2203's phase generator two, as in `SetaDowntown.sdc`.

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

- The access still ends on upstream's clock: the long runs of `setadowntown_sdram.sh` have every answer on the same clock as the DE10 text.
- The data bus is driven from registers of its own, loaded on every clock: an I/O cell has one clock enable (message 14996). The mask pins have their own registers. Both are meant for the pads: look at them in the fit report.
- `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller: a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.
- `SDRAM_nCS` is low all the time and the framework makes `SDRAM_nCS2` its inverse: the second chip is never selected.

### Phase

The DE10 text takes each word on a clock of its own at 8594 ps, then on the falling edge of `clk_sys`. Here one register in the pads takes it on the rising edge between the two, and the controller has it on the same clock as there
(SIMULATED). `tb/de25/setadowntown_sdram.sh` sweeps the phase against a strict model of the chip (tAC 8, setup 1.5, hold 1.0 ns):

| Clock out + data in | Phases that pass, tOH 3.8 ns (SIMULATED) |
|---|---|
| 1.6 ns | 5208 to 8000 ps |
| 3.0 ns | 4000 to 7000 ps |
| 4.2 ns | 3000 to 7000 ps |

- With the data sheet's tOH of 1.8 ns the build's phase has a window only from 3.6 to 7 ns of round trip. 3.8 ns is taken from clean runs of other controllers at 96 to 101.6 MHz: **one board at room temperature.**
- The same runs covered phases of 4.4 to 6.0 ns. 5208 ps is inside, and is the DE10's. The sweep's middle lies nearer 6 ns, and with 1.6 ns of round trip 5208 ps is at the early edge: there the next word
  comes 0.2 ns after the sample (CALCULATED), while setup has 3 ns even at 4.2 ns. If tiles, sprites or the program are wrong, or the timing report fails at the inputs' **hold**, try 6000 ps in `de25/core_mhz`, alone.
  A failure at the inputs' setup would ask for an earlier phase, 4400 ps.
- `SetaDowntown_DE25.sdc` constrains the 16 inputs (8.0 and 3.8 ns) and 36 outputs (1.5 and -1.0 ns). The traces of the board are not in them.

## DDR

Two users on one port, both on `clk_video`:

- **The ROM load.** The MRA gives index 0 an address, Main copies the image into the DDR, and the core reads it back one 64-bit word at a time once the reset ends. It has no deadline. `de25/rtl/seta_ldr_ddr.sv` takes the place of
  `ddram_phy`, which loses a request that meets a busy port; it takes the port only when the turned picture has no write waiting. This loader uses a fixed length for each layout, so the length `hps_io` reports does not matter.
- **The turned picture**: the framework's `screen_rotate` in place of `screen_rotate_two.sv`, with its queue of 512 pixels. Same places and pixels. They differ in the buffer that is shown: the framework's repeats the newest whole
  picture, upstream's may show an older one. `tb/de25/setadowntown_rotate.sh`, with a port that is away now and then:

| Effect | Normal port, 72 ns a write | Fast port, 29 ns |
|---|---|---|
| none, or lines doubled | clean | clean |
| HQ2x | **pixels lost** | clean, and to 36 ns |

So `MISTER_DE25_DDRAM_LL` is **set**. HQ2x writes a pixel in 41.7 ns on the average.

## RAMs

| RAM | Change under `MISTER_DE25` |
|---|---|
| Sprite codes and heights (`x1_001`), layer RAMs (`x1_012`), sound registers (`x1_010`), palette | a second array for the second reader, written with the first: one write and one read port each |
| Caliber 50's battery RAM (`dt_nv`) | the same, a second array for the save file's reader |
| The RAM of the 68000 and the 65C02 (`downtown_shared_ram`) | `de25/rtl/dt_shared_ram.sv` for the `altsyncram` with two writers: two copies with one write port each |
| DownTown's protection RAM | `always` for `always_ff`, since an `initial` block fills it |
| `crt_adjust`'s line buffer | `ramstyle` M20K |

**The shared RAM.** A read gives the old word when the other side writes, a side's own write its new word, and the 65C02 wins a write of both to one place: as the DE10's block and the text around it. When both write on one clock, the
65C02's word waits one clock and is read from its register meanwhile. A write of both sides on two clocks in a row would lose a word and sets `lost`; each CPU writes once in many clocks. `tb/de25/setadowntown_ram.sh` compares it with
the DE10 text on 300,000 clocks, with some 17,000 double writes.

`de25/ram_check.tcl` stops the build after synthesis if one of the core's RAMs became registers for want of ports. It was run on the reports of 18 finished builds of other cores and on a planted message, not in Quartus.

## Other changes in the text, all under `MISTER_DE25`

- Names used above their declaration are declared first: `status`, `ioctl_download`, `clk_sys`, `pause_core` and the rotary controls' wires.
- `dt_tile_bank` and `dt_job` get their value after power-up where they are declared, not from an `initial` block beside `always_ff`.
- `fx68k`: `Irc` is `logic` with one driver, and three structures are packed.
- The debug counters, the tracer, the probe and `pause_control` are not in this board's list. Nothing uses them.

## Menu

"CRT adjust" with its three settings is out and held off: it moves the picture on an analog screen, which this board has not. A value saved on a DE10 has no effect. All else stays.

## ROMs

Released is one MRA for the DownTown board, `DownTown (Twin Stick) (ppriest).mra`, rbf `Arcade-DownTownTwinStick`. It fits this core unchanged (READ, by its parts' lengths):

| Index | Contents | Core |
|---|---|---|
| 1 | one byte, the game's number: 0 | the same; `rtl/downtown/downtown_board_cfg.sv`, 0 to 9 |
| 0 | the image, below, with `address="0x30000000"`; 64C000 bytes | reads 680000. The last 34000 are what the DDR holds; the program's banks do not reach them |
| 254 | DIP switches, default BF, F6, FF | 8 bytes are taken |
| 4 | none in this MRA | 4096 bytes, the save file (Caliber 50), high byte first |

The image, in bytes:

| Part | Place | Length in the core | In the MRA |
|---|---|---|---|
| 68000's program | 0 | 100000 | A0000, then 60000 of filling |
| Sprites | 100000 | 200000 | 200000 |
| Tiles | 300000 | 200000 | 100000, then 100000 of filling |
| Samples | 500000 | 100000 | 80000, then 80000 of filling |
| 65C02's program | 600000 | 80000 | 4C000: 4000 of zeros, 8000, 40000 |

The other games have no released MRA with an rbf of this core: those of Meta Fox and Arbalester name `jtarblst`, `Caliber 50 (Twin Stick).mra` a core of its own, each with another layout. Ours are `de25/TwinEagle.mra`, `MetaFox.mra`,
`Arbalester.mra`, `Caliber50.mra` and `Thundercade.mra`, with the released DownTown file's rbf name, so that one file plays all six. `tb/de25/setadowntown_mra.py` compares them with MAME's places: PASS. The right stick works in DownTown alone; Caliber 50 turns with L and R.

Index 1 must come before index 0: the number chooses the layout of the sprites. The program's bytes are swapped as MAME's `maincpu` region.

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

The core has 173 M20K, counted by yosys with the second arrays, 11,549 registers without the 65C02's, and 16 multipliers. With some 45 M20K of the framework that is **about 218 of 358**. ALMs were not estimated.

## Checks

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre SetaDowntown_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | passed |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/setadowntown_de10_same.sh` | passed, 189 checks |
| `tb/de25/setadowntown_top.sh` | passed; 8 controls seen |
| `tb/de25/setadowntown_sdram.sh` | passed: 40,000 accesses beside the DE10 text, window, phase; 10 planted faults seen |
| `tb/de25/setadowntown_ram.sh` | passed; 7 planted faults seen |
| `tb/de25/setadowntown_rotate.sh` | passed; 3 planted faults seen |
| `tb/de25/setadowntown_emu.sh`, `--full` | passed, below |
| Quartus, a board, a real game | **not run** |

`setadowntown_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player, the strict SDRAM chip and a made-up image. It is built with this board's macros and as the DE10 text. After the load both leave the
reset at the same place of the free counters, and the bench sets the refresh counter and the 1/240 s in both. Then **buses of both CPUs, sound and picture were alike on every clock** of some 14.9 million (9 pictures) in each of three runs:

- DownTown's board: the protection RAM, the tile banks, the shared RAM, the image as bytes, turned;
- Caliber 50's: the two latches, the X1-010 on the 65C02's bus, the save file sent and read back, turned, with HQ2x;
- Thundercade's: the YM2203 and the YM3812 with voices on, 224 lines, not turned.

The 65C02 is a netlist of its VHDL and runs a program of its own beside the 68000's. The FM chips' dividers have no reset, so their place at the start is chance on both boards; the bench waits for the same place.

The words written for the turned picture are counted, none was lost. The comparison copies 128 KB from the DDR and places the rest. `--full` runs the DE25 text alone with the whole image of 6.5 MB through the DDR and compares every word
in the SDRAM. A wrong word in the program changes the signature.

The Icarus Verilog used here takes a wrong arm of the controller's `casex`; `setadowntown_sdram.sh` writes these arms as `if` in both texts. Verilator runs the text as it is in `setadowntown_emu.sh`.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: real ROM sets, the maps of Twin Eagle, Meta Fox and Arbalester, the rotary sticks' steps, DDR times of this board.

## Risks and the first board test

1. The SDRAM phase, first of all: a whole picture and a running program. See "Phase".
2. 96 MHz for the whole core: timing was not seen.
3. DownTown first, it has an MRA: controls, both rotary sticks, service mode, pause.
4. Sound of all three kinds: samples (DownTown), the 65C02's X1-010 (Caliber 50), FM (Thundercade), ten minutes each, beside a DE10.
5. The turned picture each way, with and without HQ2x: look for missing dots.
6. Caliber 50's scores saved and loaded.

## Upstream's own faults, kept as they are

- The loader starts when the reset ends. If that happens before any download it copies what the DDR holds, and copies again after the download.
- On the DE10 the SDRAM gets no refresh and 2 us at its start, and a write's auto precharge may start 0.4 ns early. The DE10 text still does so.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

There is no licence file in the folder. Counted by reading the 145 source files of the DE10's list (the two microcode tables, the SDC and the PLL's files apart):

| Licence named in the file | Files |
|---|---|
| GPL 3 or later | 108: the JT12, JT49 and JTOPL trees, `SetaDowntown.sv`, `sdram.sv`, `crt_adjust.sv`, `rtl/controls/` |
| GPL 2 or later | 1: `rtl/video/screen_rotate_two.sv`, not in this board's list |
| BSD style | 4: T65, `rtl/cpu/t65/` |
| none | 32 |

Files that name none:

- `rtl/cpu/fx68k/fx68k.sv`, `fx68kAlu.sv`: a copyright line of Jorge Cwik and no licence. `uaddrPla.sv`, `microrom.mem`, `nanorom.mem`: nothing.
- `rtl/sound/jt12/hdl/jt12_pcm.v`: in the tree of JT12, whose other files are GPL 3 or later.
- upstream's own work, by its text: `debug/debug_counter.sv`, `debug/debug_tracer.sv`, `debug/issp_probe.sv`, `pause_control.sv`, `memory/sdram_phy.sv`, `memory/sdram_arbiter.sv`, `memory/sdram_download.sv`, `memory/sdram_narrow_bridge.sv`, `memory/rom_loader.sv`, `memory/ddram_phy.sv`, `cpu/maincpu.sv`, `sound/x1_010.sv`, `video/x1_001.sv`, `video/x1_012.sv`, `video/seta_pal_pkg.sv`, `video/x1_011_index.sv`, `video/seta_palette.sv`, `video/seta_video_timing.sv`, `video/seta_video.sv`, `video/seta_crt.sv`, `memory/gfx_swizzle.sv`, `memory/seta_sdram_top.sv`, `cpu/seta_irq.sv`, `seta_core.sv`, `cpu/t65c02.vhd`, `downtown/downtown_board_cfg.sv`, `downtown/downtown_sub.sv`, `downtown/rotary_input.sv` (under `rtl/`).

`rtl/pll/pll_0002.v` is Altera's generated file, in the DE10's list only. The comments point to `PROVENANCE.md` files that are not in the folder.

New files are GPL-3.0-or-later. 

## Framework requests

None.

# Smash T.V. and Total Carnage on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: SmashTV: 31,859 ALMs, 241 M20K blocks; TotalCarnage: 32,118 ALMs, 245 M20K blocks. Games that started and showed the right picture: Smash T.V. Coin, start, moving and firing work on a pad. Games that started and showed the right picture: Total Carnage. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an estimate.

Base: `8861438`, upstream's `cores/smashtv` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one commit.
Marks: READ (in the source), CALCULATED, SIMULATED, EST.

Two projects, one source tree:

| Project | DE10 project | File list | Games by upstream's text |
|---|---|---|---|
| `SmashTV_DE25` | `Arcade-SmashTV.qsf` | `de25/files_de25.qip` | Smash T.V., Trog, High Impact, Super High Impact, Strike Force (header byte 2) |
| `TotalCarnage_DE25` | `Arcade-TotalCarnage.qsf` | `de25/files_totcarn_de25.qip` | Total Carnage |

- `de25/tools/build.sh SmashTV_DE25` or `TotalCarnage_DE25`. **Not both at once from one worktree:** they share the generated PLLs.
- `de25/de10_revision` and `de25/sdc_disposition` can name one DE10 project; the other has the same macros and the same SDC text (compared).
- **The DE10 projects now build with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.
  That build meets one known obstacle: the framework's `sys/pll_q17.qip` reads `rtl/pll.qip`, and this core lists its PLL as `rtl/pll/pll.qip` from `files.qip`.
- **`ext_snd/jt51/` was missing upstream:** both file lists name it and the folder does not hold it. It is Jose Tejada's JT51 as upstream's own NARC folder has it (`modules/jt51`, with its LICENSE), in a commit of its own.
  Upstream's build may have used another version (GUESS).
- The core's own DE10 text is unchanged, token for token (`smashtv_de10_same.sh`).

Upstream's changes in `sys/`, compared with the Template: `ascal.vhd` registers `o_hlast` for timing; `sys_top.v` sets `IHRES(512)` to save RAM and has a switch for the downscaler, which the framework has too. Nothing was
carried over: they are DE10 fitting, and the picture is not changed by them (READ).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk0_clk` | `clk_ram`: SDRAM controller; here also the frame buffer's RAM | 96.634615 MHz | 96.634615 MHz | 0 ppm |
| `outclk1_clk` | `clk_sys`: everything else, `CLK_VIDEO` | 24.158653 MHz | 24.158653 MHz | 0 ppm |
| `outclk2_clk` | the SDRAM's clock pin only | 96.634615 MHz @5174 ps | 96.634615 MHz @5174 ps | 0 ppm |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. `outclk0` is four times `outclk1` with aligned edges, and both boards cross between them directly.
- `locked` goes through two flops into `clk_sys`: the core starts two of its clocks later.
- The pixel (1 of 3), YM2151 and OKI enables are upstream's.

### 6809

On the DE10 the sound board's 6809 is clocked by E and Q, decoded from a counter on `clk_sys`. Here it runs on `clk_sys` with an enable for each falling edge.

- What Q samples (interrupts, halt) is the DE10 text's value on every clock (SIMULATED).
- What E samples (data and reset) is the value just before the edge. The DE10's E is a decoded clock without a constraint (READ), so a value that changes on that very edge can be taken old or new there. The DE10 text in a simulator
  takes the new one. It matters for a reset release, a YM2151 or an OKI status that changes on just that clock: the 6809 then sees it one of its cycles (0.5 us) later. The bench gives the DE10 side the old value too.

## SDRAM

The board's chip is an IS42VM16320G-6 at 1.8 V, CL2, burst 1; one clock is 10.348 ns. One transaction at a time; words 0 to 0x5BFFFF, in two banks of the first chip.

| Limit | Chip | Controller | Margin |
|---|---|---|---|
| tCK at CL2 | 10 ns | 10.35 | 0.35 |
| tRCD | 18 ns | 3 clocks, 31.0 | 13 |
| tRP (precharge all to REFRESH) | 18 ns | 2 clocks, 20.7 | 2.7 |
| tRAS | 42 ns | upstream 41.4, **here 51.7** | 9.7 |
| tRFC | 80 ns | 8 clocks, 82.8 | 2.8 |
| Refresh | 8192 in 64 ms | every 700 clocks, 7.24 us | 7 % |
| Start-up | 100 us, 8 refreshes | 667 us, 8 refreshes | |

- **tRAS.** A single-word READ carries the auto precharge 3 clocks after ACTIVE: 41.4 ns, 0.6 less than this chip wants. Under `MISTER_DE25` that READ goes without it, and a second READ of the same word one clock later, whose data
  nobody takes, carries it. The answer comes on the same clock as on the DE10; the controller waited longer than that anyway.
- `dq_out` is loaded on every clock, and data and enable have no clock enable (Error 14996). The two projects have `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller.
- The second chip: the select is always low, so its inverse never selects the second chip (SIMULATED).

### Phase

Data is taken on the second controller edge after the chip's clock edge: 15.52 ns from edge to capture, and 5.17 ns after the edge before. **180 degrees, upstream's value, is kept.**

- **Covered by measurements on one board at room temperature:** controllers at 86 to 101.6 MHz with this capture ran memory tests clean for phases that make 4.4 to 6.0 ns at this clock. By the sheet's worst case (tAC 8, tOH 1.8 ns) there
  is no safe phase: the hold side fails if the pads' round trip is under 3.4 ns, and fits of other cores show 1.6 to 4.2 ns.
- `SmashTV_DE25.sdc`, for both projects, constrains the pins with the sheet's tAC and the measured tOH of 3.8 ns. The DE10's file has 6.4 and 3.2 ns for its chip.
  Its hold check is one clock looser than here, where the next word must not come before the capture edge. **A build that meets timing does not prove the phase; the first board run does.**

SIMULATED, `smashtv_sdram.sh`, 5174 ps:

| tOH | Clean with a round trip (clock out + data in) of |
|---|---|
| 1.8 ns (sheet) | 3.6 to 7.0 ns; not 2.8, not 8.0 |
| 3.8 ns (measured) | 1.6 to 7.0 ns; not 1.2, not 8.0 |

| Round trip, tOH 3.8 ns | Phases that are clean, whole ns |
|---|---|
| 1.6 ns | 5 to 9 |
| 3.0 ns | 4 to 9 |
| 4.2 ns | 3 to 8 |

At 1.6 ns the lower end is 4.95 ns (CALCULATED), 0.2 ns below the value taken. If a board shows wrong words, 5.5 to 6 ns in `de25/core_mhz` is the first thing to try. In the first fit report, look that `dq_in`, `dq_out`, `dq_oe`, `cmd`,
`SDRAM_A` and `SDRAM_BA` sit in the pads.

## DDR

Not used. The core ties `DDRAM_*` off; the framework's scaler has the port alone.

## RAMs

| RAM | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| Frame buffer 256K x 12 (`dpram_tdp`, an `altsyncram` with two full ports) | `de25/rtl/a5_slot_ram.sv`, see below | **160** |
| CMOS RAM 16K x 16 | one address for its write, the same writes | 16 |
| Palette 4K x 16, one writer, two readers | `ramstyle` | 8 |
| Erase cache 1K x 12 | `ramstyle`; it had none | 1 |
| Sound: work RAM (2 KB, Total Carnage 8 KB), JT51, JT6295 | `ramstyle` | 5 to 10 |

- **Frame buffer.** Agilex 5 has no true dual-port RAM that gives the old word when the other port writes, which `OLD_DATA` asks for. A copy for each reader would take 512 blocks. So one simple dual-port RAM works in the four `clk_ram` clocks of
  each `clk_sys` clock: read A, read B, write A, write B. Both users see what they see on the DE10: the word one clock after the address, their own write as the new word, the other's write of that clock as the old one. Two writes to one word in one
  clock are undefined on the DE10; here port B's stays.
- Bits 9 to 0 fill 2048 x 10 blocks. Bits 11 and 10 of four words share a row, which is read, changed and written back in the same four slots: 160 blocks and not 256.
- The word is there for the last quarter of the `clk_sys` period: 10.35 ns to the palette's address and to the CPU's read register.
- The frame buffer and the CMOS RAM power up with any contents on the DE10. Here Quartus sets them to 0. The game clears them.

## Other changes in the text, all under `MISTER_DE25`

- Declarations moved before their first use (`emu`, `smashtv_core`, `smashtv_vram`, `tms34010_core`, both sound boards). `` `default_nettype none`` left out where ports have no net type.
- `smashtv_gfx_reader`'s row limits: upstream leaves these inputs open, which Quartus 17 reads as 0. Here they are 0 in the text.
- `hc55516` sets two locals in statements and not in their declaration; `cmd_reset` has its start value in its declaration.

## ROMs

`de25/SmashTV.mra` (`Arcade-SmashTV.rbf`) and `de25/TotalCarnage.mra` (`Arcade-TotalCarnage.rbf`) are ours: none is among the released ones we have, and upstream's folder has none. `tb/de25/smashtv_mra.py` builds both from the zips and compares
what the loader puts into the SDRAM with MAME's regions. The core takes the four face buttons for the second stick, not a pad's right stick. From the loader's text (READ, and SIMULATED with made-up images):

| Project | Index | Bytes | Contents | SDRAM word |
|---|---|---|---|---|
| Smash T.V. and the others | 0 | 0 to 0xF | header; byte 2 is the game: 0 Smash T.V., 1 Trog, 2 High Impact, 3 Super High Impact, 4 Strike Force | none |
| | 0 | 0x10, length 0x40000 | program, low byte first | 0 |
| | 0 | from 0x40010 | graphics: 4 bytes for 4 pixels (planes 0-1, 2-3, 4-5, one unused byte); 2 bytes for games 1 and 4 | 0x20000 |
| | 1 | up to 0x90000 | sound ROM | 0x500000 |
| Total Carnage | 0 | 0, length 0x80000 | program, **no header** | 0 |
| | 0 | from 0x80000 | graphics, 4 bytes for 4 pixels | 0x40000 |
| | 1 | up to 0x50000 | sound CPU's ROM | 0x500000 |
| | 2 | up to 0x100000 | OKI samples | 0x540000 |

- No other index is used: no NVRAM file, no DIP switches from the MRA. **The CMOS RAM (settings, scores) is lost at power-off, on the DE10 too.**
- An MRA has to give these indexes in one go; a second load of an index goes on where the first stopped, because the counters clear with the PLL's lock alone (READ).
- `MISTER_OCRAM_FIO_GAP` is 7, the tested pace.

## Menu

Unchanged: aspect ratio, scandoubler effects, pause, reset. `` `SYS_LW_CAPS`` in the first field.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads |

`MISTER_LW_EVT` is not set: no host uses it. The DE10's `MISTER_DOWNSCALE_NN`, `MISTER_DISABLE_ADAPTIVE`, `_YC` and `_ALSA` save area there and are not set (`de25/macro_disposition`).

## Size (EST)

| | Core | Whole image | Device |
|---|---|---|---|
| M20K | 190 to 195 | **about 245** | 358 |
| ALMs | not estimated | | 46,800 |

The CPU keeps its 32-bit registers, its instruction cache and its decoder in logic. If the synthesis report shows tens of thousands of registers more than the DE10's, a RAM was lost: search for 276007, 276009 and 276012.

## Checks

| Check | Result |
|---|---|
| framework files equal `5c409db` | ok |
| `port-check.py --pre`, both projects | passed, 0 findings |
| `lint-a5.sh --strict`, both projects | PASS |
| `tb/de25/static.sh` | PASS |
| `tb/de25/smashtv_de10_same.sh` | PASSED |
| `tb/de25/smashtv_top.sh`: `de25_top` of each project in Verilator, slang and yosys, and every port for a net type (Error 17440) | PASS, 9 planted faults seen in each |
| `tb/de25/smashtv_sdram.sh`: controller beside its DE10 text on a strict chip | PASS, 10 planted faults seen |
| `tb/de25/smashtv_ram.sh`: frame buffer RAM against the `altsyncram`'s settings | PASS, 5 planted faults seen |
| `tb/de25/smashtv_emu.sh`: the real `emu` beside its DE10 text, both games | PASS, 4 planted faults seen in each |
| `tb/de25/smashtv_mra.py`: both MRAs with the real ROMs, from outside the repository | PASS |
| Quartus, a board, a real game | **not run** |

`smashtv_emu.sh` loads made-up ROMs through the real `hps_io` at the build's pace and compares each byte in the SDRAM. A TMS34010 program then uses work RAM, frame buffer, CMOS RAM, palette, blitter with all its modes, graphics window,
inputs, both interrupts, scroll and sound commands; a 6809 program uses the YM2151 and its timer, DAC, CVSD or OKI and the bank registers. Over four pictures, plain and with HQ2x, all buses, the sound and the picture at `VGA_*` are the same on every clock.
What it does not show: real game code, games 1 to 4 of the header, the pads one by one, the DE10 side's `altsyncram` other than by its settings.

The benches need Verilator 5, GHDL, Icarus and yosys with slang on `PATH`.

## Risks and the first board test

1. The SDRAM's phase ("Phase"). Wrong words show as a crash or as wrong pixels in the sprites. Let the attract mode run for half an hour.
2. Timing of the frame buffer's four slots at 96.6 MHz: 160 blocks spread over the device. If it fails there, a register more in the write path is possible: slot 4 has room up to the next slot 1.
3. Total Carnage and Smash T.V.: compare speed, sprites over the erased background, scroll and the sound of the first scenes with a DE10.
4. The pause entry, and the picture while a ROM loads (blue) and before (red).

## Upstream's own faults, kept as they are

- The blitter's row limits are not taken to `smashtv_gfx_reader`: its prefetch works with 0.
- `rom_loaded` rises in the first clock without a download: the CPU runs over an empty SDRAM until the ROM comes. The download resets it, and the blitter and the RAMs have then seen a wild program.
- tRAS on the SDRAM is 0.6 ns under 42 ns; the DE10's usual chips want 37 to 42.
- The CMOS RAM is not saved.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Counted by reading all of the core's listed files, the wrapper of the PLL left out.

| Licence named in the file | `SmashTV_DE25` | `TotalCarnage_DE25` |
|---|---|---|
| none | 29 | 27 |
| a copyright line only (`mc6809i.v`, Greg Miller); see below | 1 | 1 |
| none in the file, wrapper of the 6809 (`mc6809e.v`); see below | 1 | 1 |
| GPL-3.0-or-later (JT51, JT6295) | 22 | 30 |

Without a licence are both `emu` files, all of `rtl/` (the TMS34010, the game board, the SDRAM controller, the sound boards). Upstream's folder has no licence file. That is reported here, not judged.

`mc6809i.v` and `mc6809e.v` are Greg Miller's MC6809 (copyright 2016; https://github.com/cavnex/mc6809). The file names no licence; the author's project offers it under the standard BSD licence
(`documentation/LICENSE.md` there). The notice has to go with the source and with the binaries: `LICENSES/mc6809-BSD.txt` in [MiSTer-de25-ports](https://github.com/mcfbytes/MiSTer-de25-ports) and `NOTICE-mc6809.txt` in the release.

## Framework requests

- `de25/de10_revision` and `de25/sdc_disposition` take one DE10 project: a tree with two games in two projects has its second one unchecked.
- `sys/pll_q17.qip` with a core that lists its own PLL from `files.qip` (see the top).

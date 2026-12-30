# MCR1 on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 17,637 ALMs, 141 M20K blocks. Games that started and showed the right picture: Kick, Solar Fox. Solar Fox shows a green background; to be looked at again. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `1621677`, upstream's `MiSTer-devel/Arcade-MCR1_MiSTer`, unchanged (branch `master`). Framework: Template_MiSTer `5c409db`, copied
unchanged in one commit. Project: `MCR1_DE25`; the DE10 project is `Arcade-MCR1.qsf`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.

## Clocks

| Clock | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `clk_sys` | machine, sound, `hps_io`, downloads | 40 MHz | 40 MHz | 0 ppm |
| `clk_80M` | `CLK_VIDEO`, pixel enable, rotation | 80 MHz | 80 MHz | 0 ppm |

One IOPLL on the board's 50 MHz (BF23), never the trimmable V16. The RAMs of `mcr1` are on the inverted `clk_sys`, as upstream has them.

**One made clock.** Upstream clocks the sound board with `clock_40 and (not pause)`. Here it runs on `clock_40` with an enable
(`de25/rtl/mcr_sound_board_a5.vhd`). `pause` goes through two registers first: `OSD_STATUS` comes from another clock. So the sound board
stops and goes on two `clk_sys` periods (50 ns) after the DE10's, and runs the same number of clocks. Upstream's gate can also give one short
extra pulse when a pause ends; the enable has none.

## SDRAM

Not used, on the DE10 neither. `SDRAM_CKE` is low and `nCS` high.

## DDR

Only the turned picture uses it, and it only writes: no read has a deadline. `MISTER_DE25_DDRAM_LL=1`. `de25/sdc_messages.allow` accepts the
two timing messages of the read queues the build removes.

**The framework's `screen_rotate` loses dots here with HQ2x.** This board's video clock is 80 MHz and HQ2x gives a dot every second clock,
25 ns; the fast port takes a write in 29 to 37 ns (measured on a board with another core). Simulated at 37 ns: a quarter of the writes are lost.
`de25/rtl/mcr_rotate_a5.sv` replaces it on this board: the same framebuffer, addresses and dots, but two neighbours of one 64-bit word go
out as one write. The first of two picture lines waits in a line buffer (2 M20K), and the queue holds 1024 words (4 M20K).
`tb/de25/mcr_rotate.sh` compares the DDR's contents with the DE10 text's after each frame: alike at every dot rate, with HQ2x up to 50 ns a
write and the port away for 2 us of every 20. The first frame after the picture is switched on has no start address on either board and is not
compared.

## RAMs

`rtl/dpram.vhd` writes one memory on two clocks, which this board's block RAM cannot. `de25/rtl/mcr_ram_a5.sv` puts both ports on port a's
clock (all of them are on the inverted `clk_sys`, the program and sound ROM on `clk_sys`):

- Download data reach the graphics ROMs half a clock earlier than on the DE10.
- The work RAM is written from both sides (CPU, and the save file from Main). Port b writes one clock later, and a port reading the word
  the other writes gets the new one: the DE10's order. `tb/de25/mcr_ram.sh` compares the two clock by clock.
- A port b read is there half a clock earlier than on the DE10. Main reads it long after the address.

Estimate: about 70 M20K for the core (program and sound ROM 32, sprites 16, tiles 4, the rest small). Look in the map report that the
inferred RAMs of `gen_ram.vhd` and `a5_tdp` became M20K or MLAB, not registers.

## Copies

`tb/de25/mcr_copies.py` makes them from upstream's files and checks them (`--check`); do not edit them by hand.

| Copy | Change |
|---|---|
| `de25/rtl/mcr1_a5.vhd` | the enable above; `mcr_ram_a5` for `dpram`, with the write inputs upstream leaves open written out; expressions in port maps are signals |
| `de25/rtl/mcr_sound_board_a5.vhd` | the enable |
| `de25/rtl/T80_a5.vhd`, `T80s_a5.vhd` | `entity work.X` for `work.X`; line 614 `x"7"` written as nine bits (Error 13825), as Quartus 17 is expected to pair it (not measured) |

`rtl/T80/T80pa.vhd` and `rtl/dpram.vhd` are not in the DE25 list: nothing instantiates them there.

Edited in place, under `MISTER_DE25` only: `Arcade-MCR1.sv` (the framework's port list, names declared before use, variables with an
initial value moved out of `always` blocks, `ioctl_wait` tied to 0, which had no driver), `rtl/spinner.sv` (`clk` is an input, a declaration moved).

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD and downloads; the script's gap, the core takes a byte on any clock |
| `MISTER_FB` | the DE10's: the rotated picture |
| `MISTER_DE25_DDRAM_LL` | see "DDR" |

No sector or mount slots (no disks), no `MISTER_LW_EVT`, no `MISTER_DE25_DDRAM2`. The DE10 project has no SDC of the core's own.

## ROM indexes (`releases/*.mra`)

Order in the files: 1, 0, 2, 3, 4. Switches (`<switches>`) arrive as index 254.

| Index | Length | Contents |
|---|---|---|
| 1 | 0 or 1 byte | the game: 0 Kick, 1 Solar Fox |
| 0 | 0x1A000 | 0x0000 main program (24 KB and 8 KB of FF), 0x8000 sound program (16 KB and 16 KB of FF), 0x10000 sprites (32 KB), 0x18000 tiles (8 KB) |
| 2, 3 | 0 | empty |
| 4 | 0x800 | the saved work RAM (`<nvram>`) |
| 254 | 2 | switches |

## Checks

| Check | Result |
|---|---|
| `md-import.py check`: framework files, `static.sh`, `mcr1_de10_same.sh`, `port-check.py --pre`, `lint-a5.sh --strict --allow-missing` | passed |
| `md-import.py elab` | 0 findings |
| `tb/de25/mcr_copies.py --check` | passed, 4 copies |
| `tb/de25/mcr_top.sh`, and `F` | `de25_top` elaborates with the project's files and macros; 5 planted faults found |
| `tb/de25/mcr_ram.sh` | passed, 3 planted faults found |
| `tb/de25/mcr_rotate.sh` | passed; the plain port and the framework's writer lose dots with HQ2x, as they must; 6 planted faults found |
| `tb/de25/mcr_emu.sh` | passed: `emu` beside the DE10's text through `hps_io`, 6 frames each turned, turned with HQ2x, flat in Solar Fox's mode, and with the menu opened (pause); a save file loaded mid-run and read back; picture, sound, both CPUs' buses and the turned picture in the DDR alike; 3 controls seen |
| SDRAM controller | does not apply |
| Quartus, a board, a real game | **not run**. All ROM data were made up (`tb/de25/mcr_prog.py`) |

The DE10 side of `mcr_emu.sh` uses a clean form of upstream's clock gate (`mcr_dpram_ref.py`) and the T80 copy, and GHDL's netlists of the VHDL.

## Risks

1. **Quartus Prime Pro has not read the VHDL**; GHDL has. Sign: an analysis error in the first minutes.
2. Paths from `clk_sys` registers to the RAMs on the inverted clock have half a period (12.5 ns). The DE10 has the same, except the save and download ports, which are new.
3. The sound board's counters start where power-up and the reset leave them, on both boards.

## First board test

1. Kick: picture upright, the trackball by pad and spinner, sound.
2. Solar Fox.
3. Open and close the menu during a game: picture stops, sound stops and resumes. Set "Pause when OSD is open" Off and check the game runs.
4. Orientation Horz, Flip Screen, "Deinterlacer Hi-Res", forced scandoubler.
5. Save from the menu, reload the core, check the settings or scores are there.

## Upstream's own faults, kept as they are

- The "Flip Screen" menu line ends with a comma, so "Scandoubler Fx" never appears on the DE10. The DE25 text ends it with a semicolon: the
  menu entry is there on this board, and HQ2x with a turned picture is what the writer above is for.
- `ioctl_wait` has no driver.

## Licences

Read from the head of each file in the DE25 build.

| Part | Licence named |
|---|---|
| `Arcade-MCR1.sv` | GPL-2.0-or-later |
| `rtl/spinner.sv`, `rtl/pause.v` | GPL-3.0-or-later |
| `rtl/T80/*` and its copies | BSD-style (Wallner, Sorgelig) |
| `rtl/YM2149_linmix_sep.vhd` | BSD-style (MikeJ) |
| `rtl/mcr1.vhd`, `rtl/mcr_sound_board.vhd` and their copies | **no licence**: Dar's "Educational use only, do not redistribute synthesized file with roms" |
| `rtl/gen_ram.vhd`, `rtl/cmos_ram.vhd` | a copyright line (Wendrich), **no terms** |
| `rtl/midssio_82s123.vhd`, `rtl/Z80CTC/*` | **none stated** (the CTC files name Dar as author where they name anyone) |
| `sys/` GPL-2.0-or-later in the headers; `sys/de25`, `de25/`, `tb/` | GPL-3.0-or-later |

The repository has `COPYING.GPL3` from the framework import; upstream's folder names no licence file of its own.

## Framework requests

None.

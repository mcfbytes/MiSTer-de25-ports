# ToaplanV25 on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 34,310 ALMs, 324 M20K blocks. Games that started and showed the right picture: Batsugun, Dogyuun, FixEight, Grind Stormer, Knuckle Bash. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported; elaborated and simulated, not built.** No Quartus run, no board run, no game's ROM. Games: Batsugun, Dogyuun, FixEight, Grind Stormer (V-Five), Knuckle Bash.

Base: `ed81eeb`, upstream's `MiSTer-devel/Arcade-ToaplanV25_MiSTer` at `ed81eeb`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `ToaplanV25_DE25`; the DE10 project is `ToaplanV25.qsf`. Every change to the core's text is under `MISTER_DE25` or in `de25/`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.
Upstream's `sys/` was compared with the framework's, line endings aside: it loses only lines the framework itself replaces, nothing of this core's own.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | all core logic and the SDRAM controller; every chip's clock is an enable of it | 81 MHz | 81 MHz | 0 ppm (wanted; the IOPLL report is owed) |
| `outclk_1` | `SDRAM_CLK` pin only, through `de25_sdram_clk` | 81 MHz @2469 ps, inverted in the pad | 81 MHz @9336 ps | 0 ppm |

Both come from the board's 50 MHz at BF23, never from the trimmable V16. The PLL's lock goes through the core's own three flops (`power_reset`); `ToaplanV25_DE25.sdc` cuts the path into the first.

## SDRAM

The controller is the core's own (`rtl/vendor/ikautil_sdram`, behind `rtl/toaplanv25/toaplan_sdram.sv`), CL2, burst 4, both chips of the module kept in the same state. Under `MISTER_DE25`:

- a REFRESH takes 7 clocks (86 ns), not 6 (74 ns): this chip wants 80 ns. One more inhibit word in the refresh rows of the schedule tables;
- a one-word write keeps its word on the pins through its three masked beats, because the pads may move before the clock pin does;
- the pad registers have no clear and no enable (an I/O cell of Agilex 5 has one of each for all its registers), and the qsf forbids Quartus to make one.

| Limit (IS42VM16320G-6) | ns | Clocks here | Time | Margin |
|---|---|---|---|---|
| tRCD, tRP | 18 | 2 | 24.7 | 6.7 |
| tRAS | 42 | 4 | 49.4 | 7.4 |
| tRC | 60 | 6 | 74.1 | 14.1 |
| tRFC | 80 | 7 | 86.4 | 6.4 |
| tWR | 15 | 2 | 24.7 | 9.7 |
| tRRD | 12 | 2 | 24.7 | 12.7 |
| tCK at CL2 | 10 | 1 | 12.35 | 2.35 |
| start-up pause | 200 us | 20000 | 247 us | 47 us |
| refreshes before the mode register | 8 | 8 | | |

**Refresh.** One a chip every 500 clocks (6.17 us). `toaplan_sdram.sv` restarts the count at each frame start without giving a refresh, so one gap a frame is longer (11.2 us on the bench, 892 clocks at most). The chip asks for 8192 in 64 ms: the mean is 6.2 us with real frames, and a row comes round in about 51 ms. Mean: 6.66 us on the bench, whose frames are short, 5392 clocks.

**Phase.** The clock pin is 9336 ps behind the controller's clock, 272 degrees; the DE10 has 8642 ps (2469 ps and an inversion). A word is taken three
clocks after its command left. CALCULATED, T being 12.35 ns: the word of the chip's last edge holds long enough if phase >= T - tOH + 0 - (clock out + data in),
8.95 ns with the shortest delay seen (1.6 ns); the word is there in time if phase <= 2T - tAC - (clock out + data in), 12.4 ns with the longest (4.3 ns);
a command holds if phase <= T - 1.0 - 1.4 = 9.95 ns. The pad delays are those of `Arcade-Toaplan1`'s port, from the timing reports of eleven finished
ports on this board. SIMULATED on two strict chips, `tb/de25/toaplanv25_sdram.sh`:

| Clock out + data in | Pins behind the clock pin | Clock pin behind the pins | Phases that pass (ps, steps of 500) |
|---|---|---|---|
| 0.2 ns | 0 | 0 | 10500 to 11000 |
| 1.6 ns | 0 | 0 | 9000 to 11000 |
| 4.3 ns | 1.1 ns | 0 | 7000 to 12000 |
| 1.6 ns | 0 | 1.4 ns | 9000 to 9500 |
| 4.3 ns | 0 | 1.4 ns | 7000 to 9500 |

9336 ps passes in the last four rows, 0.39 ns above the lower edge and 0.61 ns below the upper one. **That window is narrow**, and it stands on tOH 1.8 ns
and on estimates of the board. The first row is only swept: no fit on this board was that fast, and at 9336 ps it fails. If a board reads wrong words, try 9500 and 9000 first.

`ToaplanV25_DE25.sdc` constrains every SDRAM pin (0 to 0.5 ns of trace each way is an estimate). Quartus has not read it: see in the first build that the report
covers `SDRAM_*`, that no critical warning names this file, and that the registers sit in the pads.

## DDR

| Who | What | Deadline |
|---|---|---|
| `screen_rotate` (turned or flipped picture) | one 8-byte write a pixel: every 12 clocks (148 ns), every 6 (74 ns) with the scandoubler | the queues below |
| save states, slots at 0x3E000000 | 16503 words of 8 bytes, one at a time, in the blanks when the picture is turned | none, the machine is held |

This board's DDR answers later: a read takes about 407 ns on the fast port (457 ns on the plain one) where the DE10 takes 172 ns, a write 16 ns (72 ns on the plain one).
A write needs no answer, so what counts is the rate and how long the port may stand still. The core has no HQ2x.

- `toaplan_state_ddr.sv` made RD and WE out of BUSY. This board's port answers a command with BUSY in the same clock, so that was **a loop of gates**. Here a
  command does not look at BUSY, and one that met BUSY stays until it is taken.
- On the DE10 a pixel that finds that module's 32-entry queue full (2.4 us of standing still) is lost, and the frame is not shown after a restore. Here it waits in
  `screen_rotate`, whose own queue holds 512 more: 544 pixels, 40 us at the scandoubler's rate.

SIMULATED (`tb/de25/toaplanv25_emu.sh stall`), the DDR standing still for part of every 20 us, scandoubler on, the rest at 16.5 ns a word. Dots shown against words written:

| Standing still, of 20 us | DE10 text | This board |
|---|---|---|
| 2 us | none lost | none lost |
| 4 us | 8 % lost | none lost |
| 8 us | 26 % lost | none lost |
| 10 us | 34 % lost | none lost |
| 14 us | 54 % lost | none lost |

## RAMs

| RAM | DE10 | Here | M20K (EST) |
|---|---|---|---|
| work RAM 32K x 16 (`toaplan_work_ram.sv`) | altsyncram, two ports | `a5_toaplan_tdp`, one RAM a byte | 32 |
| shared RAM 32K x 8 (`toaplan_shared_ram.sv`) | altsyncram, two ports | `a5_toaplan_tdp` | 16 |
| palette 2K x 16 (`toaplan_palette_ram.sv`) | altsyncram, two ports, old word on a meeting | two copies of `a5_toaplan_sdp` | 4 |
| text RAMs (`toaplan_text.sv`) | the same | two copies | 1 a byte and copy, by size |
| tile line buffers (`toaplan_tile_lines.sv`) | altsyncram | inferred, M20K | 3 |

Every other `ramstyle` M10K says M20K. `de25/rtl/toaplan_ram_a5.sv` holds the two shapes; every port is on one clock.
Agilex 5 has no two-port RAM that gives the old word when one port reads what the other writes. Where the DE10 counts on that, there are two copies with
one write and one read port each. The work RAM's second port (high scores, save states) instead waits one clock while the 68000 writes; the 68000 never waits.
`tb/de25/toaplanv25_ram.sh` runs them beside the DE10 text with a RAM that answers such a meeting with wrong bits.

## Macros

The shell's: `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`, and the four `MISTER_OCRAM*` with `FIO_GAP=7` (the loader
writes each ROM word twice, and holds the link while it does). `MISTER_DE25_DDRAM_LL`: the fast DDR port, for the turned picture and the save states.
The DE10 project's: `MISTER_FB`; `TOAPLAN_M10K`, which has no effect here (this board's arm comes first); `SYNTHESIS`.

## Other edits under `MISTER_DE25`

- Declarations moved ahead of their first use: `rtl/toaplanv25/toaplan_board.sv` and six files of `rtl/vendor/nuv35/`.
- `default_nettype none` left out (17440); fx68k's `Irc` is `logic` (13458).
- OSD: `SYS_LW_CAPS` and the save-state window both in field 1, where Main looks for them. **"CRT H Offset" and "CRT V Offset" are gone** and count as 0: they move the
  syncs of an analog output, which this board does not have. "CRT Scale" stays: it changes the picture itself.
- `SDRAM_CLK` from `de25_sdram_clk`; the PLL in `de25/rtl/pll.sv`.

## ROM indices

From all 27 files of `releases/`:

| Index | Contents |
|---|---|
| 1 | one byte, the board: 0 Batsugun, 1 Grind Stormer, 2 Dogyuun, 3 FixEight, 4 Knuckle Bash. Sent first |
| 5 | score layout, up to 32 bytes |
| 0 | the image, 2.5 to 8.75 MB: program at 0x000000, graphics at 0x080000, then the second GP9001's graphics and the samples (`toaplan_rom_layout.sv`) |
| 3 | FixEight: the EEPROM's contents for the region, 128 bytes |
| 4 | Knuckle Bash: the V25's program, 32 KB |
| 2 | NVRAM: FixEight's EEPROM (128 bytes) and the scores |
| 254 | DIP switches and region, 3 bytes |

Every loader counts bytes itself; none takes `ioctl_addr` after the end of a download as a length, which this framework's `hps_io` changes by one.

## Licences (read from the head of each listed core file, reported and not judged)

GPL-3.0-or-later 82, GPL-3 text 4, BSD-2-Clause 1, no line in the file 31. The files without one are in folders with a licence of their own:
`rtl/vendor/fx68k` (GPL-3), `rtl/vendor/ikaopm` (BSD-2-Clause), `rtl/vendor/nuv35` (`UPSTREAM.txt`: GPL-2.0-or-later) and `rtl/vendor/raizing` (`NOTICE`:
GPL-3.0-or-later, though the `LICENSE` beside it is the text of version 2).

## Checks

| Check | Result |
|---|---|
| `tb/de25/static.sh`, `toaplanv25_de10_same.sh`, `port-check.py --pre`, `lint-a5.sh --strict` | PASS; no finding |
| `toaplanv25_top.sh`: `de25_top` whole (Verilator, slang, yosys) | PASS: no error, no implicit net, no loop, no double driver in the core; eight controls seen |
| `toaplanv25_sdram.sh`: the SDRAM wrapper on two strict chips, four sets of pad delays, beside the DE10 text | 0 words wrong, 0 limits broken; both texts read the same words, clocks per read within 0.5 % in the mean, the longest wait of the lowest lane up to 12 % longer in this overload; six planted faults seen |
| `toaplanv25_ram.sh` | PASS, 400000 random clocks beside the DE10 text; four planted faults seen |
| `toaplanv25_emu.sh eq` | with the DE10's refresh of 6 clocks: alike on every clock of 13.4 million (68000, sound, syncs, picture), in every turned picture, in the save state's words and in the uploaded score file; twice, with and without the scandoubler. As it must, the chip model objects to that refresh |
| `toaplanv25_emu.sh de25` | as built: PASS, and picture, turned picture, the order of all 68000 bus cycles, state words and upload are still the DE10's; the clock more a refresh takes shows nowhere |
| `toaplanv25_emu.sh stall`, `faults` | table above; three planted faults seen (a command changed under BUSY, the loop of gates, `screen_rotate` not held) |
| Quartus, a board, a real game | **not run** |

The whole-core bench drives the real `hps_io` as Main does (board number, score layout, ROM, switches, options, save, restore, score upload). The program is a small one of our own: it fills the RAMs, moves sprites and layers, answers the interrupts and starts samples. **Only the Batsugun board (two GP9001) was run**, with the V25 on a program of our own; the other four boards, the EEPROM and the Knuckle Bash sound ROM download were read, not run.
A save state is 16503 words of 8 bytes and is taken back with info code 7 (loaded).

## Risks and the first board test

- **The SDRAM phase** has 0.39 ns below it (above).
- fx68k at 81 MHz: its microcode paths have no exception here, as on the DE10.
- Upstream text only Quartus 17 has built: fx68k writes one struct both ways; the V25 (`nuv35`) gives variables an initial block beside their one `always_ff`. The first Quartus Prime Pro build shows whether it passes.
- First on a board: Batsugun: picture, turned picture with the scandoubler, sound, then a save state and its restore; then FixEight for its EEPROM.

## Size (EST)

Not estimated: no fit report of the DE10 build was read.

## Framework requests

None.

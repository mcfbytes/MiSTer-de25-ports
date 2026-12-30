# MCR3 on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 19,211 ALMs, 136 M20K blocks. Games that started and showed the right picture: Discs of Tron, Journey, Tapper, Timber. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch. Every size figure is an estimate.

Base: `1ec8944`, upstream's `MiSTer-devel` core, unchanged (branch `master`). Framework: Template_MiSTer `5c409db`, copied unchanged.
Project: `MCR3_DE25`; the DE10 project is `Arcade-MCR3.qsf`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17
build and a DE10 board check.

## Clocks

| Clock | Use | DE10 | Here |
|---|---|---|---|
| `clk_sys` | machine, sound, music player, `hps_io`, downloads | 40 MHz | 40 MHz |
| `clk_80M` | video, rotation, SDRAM controller | 80 MHz | 80 MHz |
| `clk_ram` | the SDRAM's clock pin | 80 MHz inverted (6250 ps) | 80 MHz, 4750 ps |
| `clk_cap` | the SDRAM's read data, in the pads | `clk_80M` | 80 MHz, 6500 ps |

One IOPLL on the board's 50 MHz. No gated clock in this core.

## SDRAM (the sound program and the sprites)

The chip is an IS42VM16320G-6 at 1.8 V. `rtl/sdram.sv` is one file in MCR3, MCR3Mono and MCR3Scroll: a round of 7 clocks at 80 MHz, a slot
for the sound CPU and one for the sprites. Under `MISTER_DE25`:

| Limit | Chip | Upstream's text on this chip | Here |
|---|---|---|---|
| start-up | 200 us, 8 refreshes | about 3 us, 2 refreshes | 202 us, 8 refreshes |
| average refresh interval | 7.8 us | 10.5 us (the count is meant for 108 MHz) | 7.0 us; the longest one simulated 7.44 us |
| tRCD 18, tRRD 12, tRC 60, tRFC 80 ns | | 25, 37.5, 87.5, 87.5 ns | the same, met |
| read capture | | rising edge | a clock of its own, then the same register on the rising edge: the same clock count |

A refresh takes the slot of port 1 only, and here not while port 1 asks: it never makes the machine wait. The sprites' slot is never taken.
The longest wait of a port 1 read, simulated, is 15 clocks against 18 with the DE10's text. The two texts refresh at different clocks, so
single reads come earlier or later than on the DE10; the sound CPU takes every word later than that (`tb/de25/mcr_emu.sh`: both CPUs do the same at every clock).

`tb/de25/mcr3_sdram.sh` runs both boards' texts and checks the data and every limit.

**Phases.** The first fit of MCR2 (`e27d22d`) took the data on the controller's falling edge and failed: the report has all 36 output registers
of the pins on that edge too. The second one (`b33a8f2`) takes them into `dq_cap`, in the I/O cells, on a rising edge of a PLL output of their
own (clock pin 6 ns, data 7.5 ns): the pins then met their limits, but the way from `dq_cap` to `dq_reg`/`sd_din` missed by 0.55 ns, for a register
in an I/O cell needs about 5.1 ns to the fabric and had 5. Now the clock pin is 4.75 ns behind the controller's clock and `dq_cap`'s clock 6.5 ns.
A word is taken 14.25 ns after the chip's edge, 0.25 ns more than before, and has 6 ns to the controller's edge, 25 ns after the READ's: the same clock
as on the DE10.

| Slack of the worst path | Second fit, MCR2 | CALCULATED for these phases |
|---|---|---|
| read data at the pins, setup | 0.61 ns | 0.36 ns, with 0.5 ns more of input delay in the SDC |
| read data at the pins, hold | 1.84 ns | 1.59 ns |
| `dq_cap` to the controller | -0.55 ns | 0.45 ns |
| commands and write data, setup | 2.89 ns | 1.64 ns |
| commands and write data, hold | 2.04 ns | 3.29 ns |

The SDC counts tAC + 1.5 ns at the pins: on other boards of this kind read data came about 1 ns later than timing analysis says.

SIMULATED, `tb/de25/mcr3_sdram.sh`, which phases pass, in whole ns, the other one at its value:

| Clock pin late | Commands late | Clock out + data in | Clock pin's phase | Data clock's phase |
|---|---|---|---|---|
| 0 ns | 0 ns | 0.2 ns | 5 to 10 ns | 1 to 6 ns |
| 0 ns | 1.1 ns | 4.4 ns | 3 to 6 ns | 5 to 10 ns |
| 1.7 ns | 0.9 ns | 0 ns | 3 to 9 ns | 2 to 8 ns |
| 4.9 ns | 2.2 ns | 0 ns | 0 to 6 ns | 6 to 11 ns |
| 4.4 ns | 2.2 ns | 1.5 ns | 0 to 5, 12 ns | 7 to 12 ns |

The first two rows are guesses; the next two come from the first fit's report, its fast corner's command delay scaled; the last is the second fit's
slow corner with the data 1.5 ns later than tAC. The build's phases are inside every window; the bench asks 0.2 ns to spare on both sides.

`MCR3_DE25.sdc` constrains the pins, with a setup multicycle of 2 to `dq_cap`'s clock (the edge at 19 ns, not the one at 6.5 ns). In the first build look
that no register of the pins is on an "(INVERTED)" clock and that they sit in the pads. If it fails, change `de25/core_mhz` alone and sweep again.
`dq_out` and `dq_oe` load on every clock and may have no clock enable (an I/O cell has one for all its registers, Error 14996). The PLL's lock
goes through two registers before it starts the controller. `SDRAM_nCS` is tied low, so the second chip is never selected.
`ALLOW_SYNCH_CTRL_USAGE OFF` is set on the controller.

Upstream's `emu` drives the SDRAM pins with `'Z` beside the controller; that line is out here.

## DDR

Two users, one port:

- the turned picture (Journey only) writes;
- Journey's music player reads `sound/journey.zip`'s WAV file, which Main puts at 0x30000000 itself (ROM index 2 with an address in the
  `.mra`; `hps_io` sees the start and the end of that load and no bytes). `rtl/ddram.sv` holds two 64-bit words and asks for the next one in
  the horizontal blank. At 44100 Hz mono a word lasts 90 us; the longest wait simulated is in the table of checks.

**Upstream's text switches the port between them by the picture's blank** (`s_act`) and holds a read for one clock. With a port that is
really busy it loses reads and writes (`mcr3_ddr.sh` shows it). `de25/rtl/mcr3_ddr_a5.sv` is an arbiter: a request stands unchanged until the
port has taken it, the player goes first, the picture's words wait in their queue. `MISTER_DE25_DDRAM_LL=1`. The read queues are in use, so
there is no `sdc_messages.allow`.

**The framework's `screen_rotate` loses dots here with HQ2x**: the video clock is 80 MHz and HQ2x gives a dot every 25 ns; the fast port takes a
write in 29 to 37 ns (measured on a board with another core). `de25/rtl/mcr_rotate_a5.sv` replaces it on this board: the same framebuffer,
addresses and dots, but two neighbours of one 64-bit word go out as one write (2 M20K for a line, 4 for a queue of 1024 words).
`tb/de25/mcr_rotate.sh` compares the DDR's contents with the DE10 text's after each frame: alike at every dot rate, with HQ2x up to 50 ns a
write and the port away for 2 us of every 20. The first frame after the picture is switched on has no start address on either board and is not
compared.

## RAMs and copies

`rtl/dpram.vhd` writes one memory on two clocks: `de25/rtl/mcr_ram_a5.sv` puts both ports on port a's (`tb/de25/mcr_ram.sh`: the DE10's
order; a port b read is there half a clock earlier, and download data reach the RAMs half a clock earlier).

`tb/de25/mcr_copies.py` makes and checks (`--check`) the copies: `mcr3_a5.vhd` (those RAMs; expressions in port maps are signals), `T80_a5.vhd`,
`T80s_a5.vhd` (`entity work.X`; a nine-bit literal for Error 13825). In place under `MISTER_DE25`: `Arcade-MCR3.sv`, `rtl/sdram.sv`,
`rtl/ddram.sv`, `rtl/spinner.sv`, `rtl/wave_sound.sv` (`O_READ` is a register).

## ROM indexes (`releases/*.mra`)

Order in the files: 1, 0, 2, 3, 4. Switches arrive as index 254.

| Index | Length | Contents |
|---|---|---|
| 1 | 1 byte | the game: 0 Tapper, 1 Timber, 2 Discs of Tron, 3 Journey |
| 0 | by the RTL's map 0x3A000: 0 main program (56 KB), 0xE000 sound (16 KB), 0x12000 sprites (128 KB), 0x32000 tiles (32 KB) | lengths of the named files were not checked (no ROMs) |
| 2 | a WAV file in Journey, empty in the others | music, straight into the DDR at 0x30000000 |
| 3 | 0 | empty |
| 4 | 0x800 | saved work RAM |

## Checks

| Check | Result |
|---|---|
| `md-import.py check` (framework files, `static.sh`, `mcr3_de10_same.sh`, `port-check.py --pre`, `lint-a5.sh --strict`) | passed |
| `md-import.py elab` | 0 findings |
| `mcr_copies.py --check` | passed, 3 copies |
| `mcr_top.sh`, and `F` | `de25_top` elaborates; 5 planted faults found |
| `mcr3_sdram.sh` | passed, 12 planted faults found; run in MCR3Scroll, all files it uses are the same in the three MCR3 cores |
| `mcr_ram.sh` | passed, 3 planted faults found |
| `mcr_rotate.sh` | passed; the plain port and the framework's writer lose dots with HQ2x, as they must; 6 planted faults found |
| `mcr3_ddr.sh` | passed at 10, 20 and 40 MHz dots with a busy port that stalls: every dot and every music word right; the DE10's text loses dots there and its player hangs. The longest wait of the player at 20 MHz, 215 us, is what the DE10's text gives with a port that is never busy: it asks in the horizontal blank only. 6 planted faults found |
| `mcr_emu.sh` | passed: `emu` beside the DE10's text through `hps_io`, 5 frames each of Tapper's, Timber's and Discs of Tron's mode (HQ2x), 7 of Journey's (turned, with music; also with HQ2x); a save file loaded mid-run and read back; picture, effects, both CPUs' buses and the turned picture in the DDR alike at every clock, the music by its samples (3551 in each run, all one clock of 25 ns from the DE10's), their mix computed in the bench at every clock; no limit of the SDRAM chip broken; 6 controls seen (a wrong byte of each program, dots missing in the DDR, music from the wrong word, a mix without the effects, read data a clock late) |
| `m10k.py` | 0 open |
| Quartus, a board, a game | **not run**; every form of memory in this core has gone into block RAM in a fit of MCR2 or, the 68000's microcode, of another core on this board |

`mcr_emu.sh` runs made-up programs (`mcr3_prog.py`) for each CPU, not the games' ROMs.

## Macros and size

`MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`: the board, its link, pads, picture and sound. `MISTER_OCRAM`,
`_OSD`, `_FIO`, `_FIO_GAP=7`: OSD and downloads. `MISTER_FB`: the DE10's. `MISTER_DE25_DDRAM_LL`: above.

Estimate for the core: about 75 M20K (program ROM 32, tiles 16, picture writer 6, sprite and work RAMs, scandoubler and HQ2x, the rest small).

## First board test

1. Journey, turned: without an effect, with HQ2x and with a CRT effect; no missing dots; the music, whole and at its speed, through all of these.
2. Tapper and Timber: sound effects (their program comes from the SDRAM), sprites without torn lines, for an hour (refresh).
3. Discs of Tron: spinner and buttons. Save from the menu, reload, and look for the settings and scores.

## Upstream's own faults, kept

- `ioctl_wait` has no driver.
- Journey's mix of music and effects: the clip value has 15 bits for a 16-bit register (`{15{...}}`), so a clipped sample jumps to 0 or 0x7FFF.
- `rtl/ddram.sv`'s write path would write back the word it read last; nothing uses it.

## Licences

| Part | Licence named |
|---|---|
| `Arcade-MCR3.sv` | GPL-2.0-or-later |
| `rtl/sdram.sv`, `rtl/spinner.sv`, `rtl/ddram.sv` | GPL-3.0-or-later |
| `rtl/T80/*`, `rtl/YM2149_linmix_sep.vhd` and copies | BSD-style |
| `rtl/mcr3.vhd`, `rtl/mcr_sound_board.vhd` and the copy | **no licence**: "Educational use only, do not redistribute synthesized file with roms" |
| `rtl/gen_ram.vhd`, `rtl/cmos_ram.vhd` | a copyright line, **no terms** |
| `rtl/wave_sound.sv`, `rtl/midssio_82s123.vhd`, `rtl/Z80CTC/*` | **none stated** |

## Framework requests

None.

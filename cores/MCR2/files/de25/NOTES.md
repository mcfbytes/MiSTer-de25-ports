# MCR2 on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 17,999 ALMs, 142 M20K blocks. Games that started and showed the right picture: Domino Man, Kozmik Krooz'r, Satan's Hollow (Set 1), Tron, Wacko. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; two fits, which missed timing around the SDRAM pins (changed since, not built again); not run on a board.** Every size figure is an estimate.

Base: `6a8c78f`, upstream's `MiSTer-devel` core, unchanged (branch `master`). Framework: Template_MiSTer `5c409db`, copied unchanged.
Project: `MCR2_DE25`; the DE10 project is `Arcade-MCR2.qsf`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17
build and a DE10 board check.

## Clocks

| Clock | Use | DE10 | Here |
|---|---|---|---|
| `clk_sys` | machine, sound, `hps_io`, downloads | 40 MHz | 40 MHz |
| `clk_80m` | video, rotation, SDRAM controller | 80 MHz | 80 MHz |
| `clk_ram` | the SDRAM's clock pin | 80 MHz inverted (6250 ps) | 80 MHz, 4750 ps |
| `clk_cap` | the SDRAM's read data, in the pads | `clk_80m` | 80 MHz, 6500 ps |

One IOPLL on the board's 50 MHz. No gated clock in this core.

## SDRAM (the optional background picture, ROM index 2)

The chip is an IS42VM16320G-6 at 1.8 V. Three things of `rtl/sdram.sv` differ under `MISTER_DE25`:

| Limit | Chip | Upstream's text on this chip | Here |
|---|---|---|---|
| start-up wait | 200 us, 8 refreshes | 151 us, 2 refreshes | 202 us, 8 refreshes |
| tRP, tRC at 20 MHz pixels (a read every 4 clocks) | 18 ns, 60 ns | 0 ns, 50 ns in one bank | banks taken in turn (address bits 3:2): 16 clocks per bank |
| tRCD 18, tRAS 42, tRRD 12, tRFC 80 ns | | 2, 4, -, 8 clocks of 12.5 ns | the same, met |
| read capture | | rising edge | a clock of its own, then the same register on the rising edge: the same clock count |

`tb/de25/mcr_sdram.sh` runs both boards' texts and checks the data at every clock.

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

SIMULATED, `tb/de25/mcr_sdram.sh`, which phases pass, in whole ns, the other one at its value:

| Clock pin late | Commands late | Clock out + data in | Clock pin's phase | Data clock's phase |
|---|---|---|---|---|
| 0 ns | 0 ns | 0.2 ns | 5 to 10 ns | 1 to 6 ns |
| 0 ns | 1.1 ns | 4.4 ns | 3 to 6 ns | 5 to 10 ns |
| 1.7 ns | 0.9 ns | 0 ns | 3 to 9 ns | 2 to 8 ns |
| 4.9 ns | 2.2 ns | 0 ns | 0 to 6 ns | 6 to 11 ns |
| 4.4 ns | 2.2 ns | 1.5 ns | 0 to 5, 12 ns | 7 to 12 ns |

The first two rows are guesses; the next two come from the first fit's report, its fast corner's command delay scaled; the last is the second fit's
slow corner with the data 1.5 ns later than tAC. The build's phases are inside every window; the bench asks 0.2 ns to spare on both sides.

`MCR2_DE25.sdc` constrains the pins, with a setup multicycle of 2 to `dq_cap`'s clock (the edge at 19 ns, not the one at 6.5 ns). In the next build look
that no register of the pins is on an "(INVERTED)" clock and that they sit in the pads. If it fails, change `de25/core_mhz` alone and sweep again.

`SDRAM_DQ[4:0]` have no input register: the core shows three bits of a colour, so nothing reads them (`de25/sdram_io.allow`).

`dq_out` and `dq_oe` load on every clock and may have no clock enable (an I/O cell has one for all its registers, Error 14996). The PLL's lock
goes through two registers before it starts the controller.

No refresh in normal running, as upstream: reading the whole picture each frame refreshes it. `SDRAM_nCS` is tied low, so the second chip
is never selected. `ALLOW_SYNCH_CTRL_USAGE OFF` is set on the controller.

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

Satan's Hollow and Tron are the turned games.

## RAMs and copies

`rtl/dpram.vhd` writes one memory on two clocks: `de25/rtl/mcr_ram_a5.sv` puts both ports on port a's (`tb/de25/mcr_ram.sh`: the DE10's
order; a port b read is there half a clock earlier, and download data reach the RAMs half a clock earlier).

`tb/de25/mcr_copies.py` makes and checks (`--check`) the copies: `mcr2_a5.vhd` (those RAMs; expressions in port maps and in one `case` are
signals), `T80_a5.vhd`, `T80s_a5.vhd` (`entity work.X`; a nine-bit literal for Error 13825). In place under `MISTER_DE25`:
`Arcade-MCR2.sv`, `rtl/sdram.sv`, `rtl/spinner.sv`.

## ROM indexes (`releases/*.mra`)

Order in the files: 1, 0 (twice in Two Tigers), 2, 3, 4. Switches arrive as index 254.

| Index | Length | Contents |
|---|---|---|
| 1 | 1 byte | the game, 0 to 5 |
| 0 | from the named ROM files and fill; by the RTL's map 0x1C000: 48 KB program, 16 KB sound, 16 KB tiles, 32 KB sprites | lengths of the named files were not checked (no ROMs) |
| 2 | 0x78000 in Kozmik Krooz'r, empty in the others | background picture, 4 bytes a pixel |
| 3 | 0 | empty |
| 4 | 0x800 | saved work RAM |

## Checks

| Check | Result |
|---|---|
| `md-import.py check` (framework files, `static.sh`, `mcr2_de10_same.sh`, `port-check.py --pre`, `lint-a5.sh`) | passed |
| `md-import.py elab` | 0 findings |
| `mcr_copies.py --check` | passed, 3 copies |
| `mcr_top.sh`, and `F` | `de25_top` elaborates; 5 planted faults found |
| `mcr_sdram.sh` | passed, 7 planted faults found |
| `mcr_ram.sh` | passed, 3 planted faults found |
| `mcr_rotate.sh` | passed; the plain port and the framework's writer lose dots with HQ2x, as they must; 6 planted faults found |
| `mcr_emu.sh` | passed: `emu` beside the DE10's text through `hps_io`, 6 frames each turned, turned with HQ2x, flat in Tron's mode, and with a background picture at 10 and 20 MHz pixels; a save file loaded mid-run and read back; picture, sound, both CPUs' buses, the background's words and the turned picture in the DDR alike; no limit of the SDRAM chip broken; 3 controls seen |
| Quartus | `e27d22d`: timing not met at the SDRAM pins. `b33a8f2`: 18018 ALMs, 142 M20K, all memories in blocks, port-check clean, only `dq_cap` to `dq_reg` missed (-0.55 ns). The change above is **not built** |
| a board, a game | **not run** |

## Macros and size

`MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`: the board, its link, pads, picture and sound. `MISTER_OCRAM`,
`_OSD`, `_FIO`, `_FIO_GAP=7`: OSD and downloads. `MISTER_FB`: the DE10's. `MISTER_DE25_DDRAM_LL`: above. The DE10 project has no SDC of its own.

Estimate for the core: about 80 M20K (program and sound ROM 32, sprites 16, tiles 8, picture writer 6, scandoubler and HQ2x, the rest small).

## First board test

1. Kozmik Krooz'r: the background picture whole and still, at both settings of "Deinterlacer Hi-Res"; then "Background Graphic" off and on.
2. Tron and Satan's Hollow, turned: without an effect, with HQ2x and with a CRT effect; no missing dots. Spinner and sound.
3. Two Tigers, Wacko, Domino Man: controls. Save from the menu, reload, and look for the settings and scores.

## Upstream's own faults, kept

- At 10 MHz pixels the picture logic takes a word as its second half is being written: two of the four colour bytes are the pixel before.
  The DE25 text gives the same values at the same clocks (from the code and the bench's equality check).
- `ioctl_wait` has no driver. The background picture stays on after it was once loaded (`use_bg`).

## Licences

| Part | Licence named |
|---|---|
| `Arcade-MCR2.sv` | GPL-2.0-or-later |
| `rtl/sdram.sv`, `rtl/spinner.sv` | GPL-3.0-or-later |
| `rtl/T80/*`, `rtl/YM2149_linmix_sep.vhd` and copies | BSD-style |
| `rtl/mcr2.vhd`, `rtl/mcr_sound_board.vhd` and the copy | **no licence**: "Educational use only, do not redistribute synthesized file with roms" |
| `rtl/gen_ram.vhd`, `rtl/cmos_ram.vhd` | a copyright line, **no terms** |
| `rtl/midssio_82s123.vhd`, `rtl/Z80CTC/*` | **none stated** |

## Framework requests

None.

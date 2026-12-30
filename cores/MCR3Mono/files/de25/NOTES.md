# MCR3Mono on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 19,054 ALMs, 145 M20K blocks. Games that started and showed the right picture: Demolition Derby (MCR-3 Mono Board Version), Max RPM (v2), Power Drive, Rampage (Rev 3, 860827), Sarge, Star Guards. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch. Every size figure is an estimate.

Base: `6c82a4b`, upstream's `MiSTer-devel` core, unchanged (branch `master`). Framework: Template_MiSTer `5c409db`, copied unchanged.
Project: `MCR3Mono_DE25`; the DE10 project is `Arcade-MCR3Mono.qsf`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17
build and a DE10 board check.

## Clocks

| Clock | Use | DE10 | Here |
|---|---|---|---|
| `clk_sys` | machine, sound, `hps_io`, downloads | 40 MHz | 40 MHz |
| `clk_80M` | video, SDRAM controller | 80 MHz | 80 MHz |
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
single reads come earlier or later than on the DE10; the 68000 and the 6809 take every word later than that (`tb/de25/mcr_emu.sh`: they do the same at every clock).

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

`MCR3Mono_DE25.sdc` constrains the pins, with a setup multicycle of 2 to `dq_cap`'s clock (the edge at 19 ns, not the one at 6.5 ns). In the first build look
that no register of the pins is on an "(INVERTED)" clock and that they sit in the pads. If it fails, change `de25/core_mhz` alone and sweep again.
`dq_out` and `dq_oe` load on every clock and may have no clock enable (an I/O cell has one for all its registers, Error 14996). The PLL's lock
goes through two registers before it starts the controller. `SDRAM_nCS` is tied low, so the second chip is never selected.
`ALLOW_SYNCH_CTRL_USAGE OFF` is set on the controller.

Upstream's `emu` drives the SDRAM pins with `'Z` beside the controller; that line is out here.

## DDR

Not used: no game of this board is turned, and the project has no `MISTER_FB`. The core ties the port's outputs to 0.

## RAMs and copies

`rtl/dpram.vhd` writes one memory on two clocks: `de25/rtl/mcr_ram_a5.sv` puts both ports on port a's (`tb/de25/mcr_ram.sh`: the DE10's
order; a port b read is there half a clock earlier, and download data reach the RAMs half a clock earlier).

`tb/de25/mcr_copies.py` makes and checks (`--check`) the copies: `mcr3mono_a5.vhd` (those RAMs; expressions in port maps are signals),
`pia6821_a5.vhd`, `sounds_good_a5.vhd`, `turbo_cheap_squeak_a5.vhd` (expressions in port maps; the 68000's component declared in the file;
the PIA's edge selects as signals, a precaution), `T80_a5.vhd`, `T80s_a5.vhd` (`entity work.X`; a nine-bit literal for Error 13825) and
`steering_control_rev_a5.vhd`: **`gas_reverse` is a `std_logic` generic, and a value set from Verilog arrives there as 'X'**, which would turn the
gas pedal of Max RPM the wrong way round; the copy has the 1 written in. In place under `MISTER_DE25`: `Arcade-MCR3Mono.sv`, `rtl/sdram.sv`,
`rtl/spinner.sv`, `rtl/FX68K/fx68k.sv`.

**68000.** `rtl/FX68K/fx68k.sv` is upstream's; `Irc` is a `logic` here (a port alone drives it, Error 13458). `rtl/FX68K/fx68k.sdc`'s multicycles
are in `MCR3Mono_DE25.sdc` by instance name: the entity names it uses match nothing in Quartus Prime Pro. They stay valid: the enables are 2 and 3
clocks of 40 MHz apart. `rtl/FX68K/fx68k.vhd` is not in the project: a VHDL file that declares the component itself needs no package.

## ROM indexes (`releases/*.mra`)

Order in the files: 1, 0, 2, 3, 4. Switches arrive as index 254.

| Index | Length | Contents |
|---|---|---|
| 1 | 1 byte | the game: 0 Rampage, 1 Sarge, 2 Power Drive, 3 Max RPM, 4 Demolition Derby, 5 Star Guards |
| 0 | by the RTL's map, Sounds Good (0, 2, 5): 0 main program (64 KB), 0x10000 sprites (256 KB), 0x50000 tiles (64 KB), 0x60000 68000 program (two halves of 64 KB, more in Star Guards' map); Turbo Cheap Squeak (1, 3, 4): sprites 128 KB, 0x30000 tiles, 0x40000 6809 program | lengths of the named files were not checked (no ROMs) |
| 2 | 0 | empty |
| 3 | 0 | empty |
| 4 | 0x800 | saved work RAM |

## Checks

| Check | Result |
|---|---|
| `md-import.py check` (framework files, `static.sh`, `mcr3mono_de10_same.sh`, `port-check.py --pre`, `lint-a5.sh --strict`) | passed |
| `md-import.py elab` | 0 findings |
| `mcr_copies.py --check` | passed, 7 copies |
| `mcr_top.sh`, and `F` | `de25_top` elaborates; 5 planted faults found |
| `mcr3_sdram.sh` | passed, 12 planted faults found; run in MCR3Scroll, all files it uses are the same in the three MCR3 cores |
| `mcr_ram.sh` | passed, 3 planted faults found |
| `mcr_emu.sh` | passed: `emu` beside the DE10's text through `hps_io`, 5 frames in each of the six games' modes, one of them with HQ2x and one at 20 MHz pixels; analog sticks moving; a save file loaded mid-run and read back; picture, sound, the buses of the Z80 and of the game's own sound CPU (68000 or 6809) and all inputs alike; the board a game has not runs on the other's words, unheard, and is not compared; no limit of the SDRAM chip broken; 4 controls seen (a wrong byte of each kind of program, read data a clock late) |
| `m10k.py` | 0 open |
| Quartus, a board, a game | **not run**; every form of memory in this core has gone into block RAM in a fit of MCR2 or, the 68000's microcode, of another core on this board |

`mcr_emu.sh` runs made-up programs (`mcr3_prog.py`) for each CPU, not the games' ROMs.

## Macros and size

`MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`: the board, its link, pads, picture and sound. `MISTER_OCRAM`,
`_OSD`, `_FIO`, `_FIO_GAP=7`: OSD and downloads. `MISTER_FB` is not set, as on the DE10.

Estimate for the core: about 95 M20K (program ROM 32, tiles 32, 68000 microcode 5, its and the 6809's RAM 6, sprite and work RAMs, scandoubler and HQ2x).

## First board test

1. Rampage and Star Guards: speech and effects (the 68000's program comes from the SDRAM), sprites without torn lines, for an hour (refresh).
2. Max RPM: gas pedals and gears, digital and analog: a pressed pedal must speed up. This is where the copy with `gas_reverse` shows.
3. Sarge (both control modes), Demolition Derby (four players, wheels), Power Drive (gears). Save from the menu, reload, look for the settings.

## Upstream's own faults, kept

- `ioctl_wait` has no driver. The `emu` names a port `video_blankn` that `mcr3mono.vhd` has not; it is left open and gone here.

## Licences

| Part | Licence named |
|---|---|
| `Arcade-MCR3Mono.sv` | GPL-2.0-or-later |
| `rtl/sdram.sv`, `rtl/spinner.sv`, `rtl/cpu09l_128a.vhd` | GPL-3.0-or-later |
| `rtl/FX68K/*` | GPL-3.0-or-later by `fx68k.txt`; the sources name a copyright only |
| `rtl/T80/*` and copies | BSD-style |
| `rtl/mcr3mono.vhd` and the copy | **no licence**: "Educational use only, do not redistribute synthesized file with roms" |
| `rtl/gen_ram.vhd`, `rtl/cmos_ram.vhd` | a copyright line, **no terms** |
| `rtl/sounds_good.vhd`, `rtl/turbo_cheap_squeak.vhd`, `rtl/pia6821.vhd`, `rtl/steering_control.vhd` and copies, `rtl/Z80CTC/*` | **none stated** |

## Framework requests

None.

# Xybots on the DE25-Nano: port notes

The core is by **Meathax** (`github.com/meathax/meatsauce`, folder `cores/Xybots`), with parts by the authors named under "Licences". This branch adds the DE25-Nano build; everything new is under
`MISTER_DE25`, in `de25/` or in `tb/de25/`.

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 19,921 ALMs, 226 M20K blocks. Games that started and showed the right picture: Xybots. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an estimate.

Base: `0821328`, upstream's `cores/Xybots` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one commit. Project: `Xybots_DE25`; the DE10 project is `Xybots.qsf`.
Marks: READ (in the source), CALCULATED, SIMULATED, EST, COMPILE (from another core's fit).

**MiSTer-devel has a core of the same board, Arcade-Xybots.** This port is of Meathax's folder. The two were not compared. Upstream has not released this one: there is no `.rbf` and no MRA file of it.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check. The core's own DE10 text is unchanged, token for
token (`xybots_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: CPUs, video, sound, `hps_io`, the SDRAM controller, `CLK_VIDEO`, `DDRAM_CLK` | 57.272727 MHz | 57.272727 MHz (50 x 63 / 55) | +0.005 ppm |
| `outclk_1` | the SDRAM's clock pin and the register on its data | the same at 13095 ps | the same at 8730 ps | the same |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. The enables of the 68000, the 6502, the YM2151 and the pixels are upstream's, from this one clock.
- `locked` and the reset go through two flops into `clk_sys`, with a false path to the first. The DE10 text uses them asynchronously. The machine starts two clocks later, no more.

## SDRAM

One IS42VM16320G-6 at 1.8 V, for tiles and sprites only. The controller's own steps meet it at 17.46 ns a clock, so no wait was added:

| Limit | Chip | Controller |
|---|---|---|
| tCK at CL2 | 10 ns or more | 17.46 ns |
| tRCD | 18 ns | 3 clocks, 52.4 ns |
| WRITE with auto precharge to the next ACTIVE | 33 ns | 4 clocks, 69.8 ns |
| tRFC | 80 ns | 6 clocks, 104.8 ns; at the start 5 clocks, 87.3 ns |
| Refresh | 8192 in 64 ms: 7.8125 us each | 7.787 us in the mean, longest gap 8.07 us (SIMULATED under full load) |
| Start-up | 100 us and 2 refreshes | 200 us, 8 refreshes |

- The word is taken from the pads by a register on the SDRAM's clock, in the I/O cell, and `clk_sys` takes it on the edge on which the DE10 takes it. No answer comes later than on the DE10 (lockstep, below).
- `CKE` is a constant 1. The address and bank registers load on every clock, as a clock enable in an SDRAM pad beside a register without one is refused (14996). The chip looks at them only with a command.
- `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller: a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.

### Phase

`tb/de25/xybots_sdram.sh` sweeps each whole nanosecond against a strict model of the chip (tAC 8, tOH 1.8, setup 1.5, hold 1.0 ns). The delays are those of other cores' fits (COMPILE):

| Clock out + data in, command skew | Phases that pass (SIMULATED) |
|---|---|
| 0.2 ns, 0 | 2 to 16 ns |
| 4.2 ns, 1.1 ns | 3 to 17 ns |
| 9.1 ns, 0 (an older guess, kept as a worst case) | 2 to 16 ns |

The value taken is **8.73 ns**, half a period, near the middle of all three. The DE10's 13.095 ns also passes, but leaves the data register 4.4 ns to `clk_sys` where this one has 8.7. `Xybots_DE25.sdc` constrains the 16 data
inputs (9.0 and 1.8 ns) and the outputs (2.0 and -1.5 ns). The board's traces are in them as 0 to 0.5 ns each way, an **estimate**. If the picture has wrong tiles, change `de25/core_mhz` alone.

## DDR

One user: `screen_rotate`, for "Orientation" at 180 degrees. It only writes. `MISTER_DE25_DDRAM_LL` is set. `tb/de25/xybots_rotate.sh` runs it behind the core's own mixer with a port that takes 42 ns for each write and is away for 2 us in
every 20: nothing is lost, with CRT Adjust off, at H-Size 0, 15 and -16, and with the scandoubler forced (at most 29 of 512 entries in use).
`de25/sdc_messages.allow` accepts two messages: nothing reads, so the port's two read queues do not exist in the netlist.

## RAMs

`de25/rtl/xybots_sdp.sv` (one write port, one read port, the old word on a read during a write) is the one new shape.

| RAM | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| Program ROM, 192 KB | `ramstyle` | 96 |
| Sound ROM, 64 KB; sound RAM | `ramstyle` | 36 |
| Video RAM, 16 KB, two readers (`xybots_dpram_be`) | a copy for each reader, byte lanes apart | 16 |
| Characters, 8 KB; palette | `ramstyle` | 8 |
| EEPROM, 512 bytes | a copy for the save file's reader, which gets its byte one clock later; `hps_io` waits longer than that | 2 |
| Line buffers, CRT Adjust, microcode | `ramstyle` | 10 |

`tb/de25/xybots_ram.sh` compares the video RAM and the EEPROM with their DE10 text on every clock.

## Other changes in the text, all under `MISTER_DE25`

- `fx68k`: `Irc` is a `logic` (13458), and three structures are `packed` (only simulators care). Names used above their declaration are declared first.
- **The HBlank that the mixer gets.** Upstream gives it "HBlank or VBlank". While VBlank lasts, no line begins for the framework's scandoubler, and it makes no VSync at all (SIMULATED). So with
  `forced_scandoubler=1` in the ini file the picture has no VSync on the DE10. Here the plain HBlank goes there while CRT Adjust is off, which it always is with the scandoubler. The picture without the scandoubler is the same.

## Menu

- "CRT V-Shift" is out and its value 0: it moves only the sync pulse, and this board has no analog video.
- "CRT Adjust", "H-Size" and "H-Position" stay: they change the HDMI picture.

## ROMs

`de25/Xybots.mra` (rbf name `Arcade-Xybots`) is this port's. MiSTer-devel's `Arcade-Xybots_MiSTer` has `releases/Xybots.mra` with the same image, for the rbf name `Xybots`. `tb/de25/xybots_mra.py` builds the image from the zip and compares it with
the loader's places and MAME's: PASS. A pad's right stick turns too. What the core takes (READ in `xybots_rom_loader.sv`, loaded whole in `xybots_emu.sh`):

| Index | Contents | Size |
|---|---|---|
| 0 | 68000 program, big-endian words, high byte first | 0x30000 |
| | 6502 program | 0x10000 |
| | tiles | 0x40000 |
| | sprites | 0x80000 |
| | characters | 0x2000 |
| | EEPROM as it leaves the factory, 0xFF | 0x200; whole file **0x102200** |
| 2 | the EEPROM, saved (nvram) | 0x200, read and written |

There are no DIP switches: the settings are in the EEPROM, from the game's own service menu.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads. The loader raises `ioctl_wait` in time at this gap: `xybots_emu.sh` loads a whole image and compares every byte |
| `MISTER_FB`, `MISTER_DE25_DDRAM_LL` | the flipped picture |

`MISTER_LW_EVT` is not set: no host uses it. `VERILOG_CONSTANT_LOOP_LIMIT` is 200000, because the loops that fill a RAM run up to 98,304 times and Quartus Prime Pro stops at 5,000.

## Size (EST)

| | Core | Whole image | Device |
|---|---|---|---|
| ALMs | 8,000 | 21,000 | 46,800 |
| M20K | 170 | 230 | 358 |

Tens of thousands of ALMs more than here means that a RAM went into registers: search the synthesis report for 276007, 276009 and 276012.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Xybots_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed; it lists that there is no fit report |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/xybots_de10_same.sh` | passed, 132 checks |
| elaboration of `emu` with slang | 0 findings in the core's files |
| `tb/de25/xybots_top.sh` | passed: `de25_top` elaborates with this project's macros and files; no undriven or doubly driven net, no latch, no loop. 8 controls seen |
| `tb/de25/xybots_sdram.sh 40000` | passed: three pad delays, 40,000 requests each, in lockstep with the DE10 text; the phase sweep; 7 planted faults seen |
| `tb/de25/xybots_ram.sh` | passed: two modules beside their DE10 text, 5 planted faults seen |
| `tb/de25/xybots_rotate.sh` | passed: 5 pictures; a slow port and a planted fault seen |
| `tb/de25/xybots_emu.sh` | passed: 8 frames as it is and flipped, alike at all 41 signatures (7.8 million clocks each) |
| Quartus, a board, a real game | **not run** |

`xybots_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player at gap 7. It loads a made-up image of the full size and a save file, with small test programs for the 68000 and the 6502, moves the stick, opens the
menu and reads the save file back. It is built with this board's macros and as the DE10 text, and runs as it is and flipped. **Both CPUs' buses, the SDRAM requests, the picture at `emu`'s `VGA_*` pins and the sound were alike on every clock.** Of the
flipped picture's writes to the DDR their number is checked, not their content. One wrong program word changes the result. The DE10 build of the bench takes a copy of `sys/video_mixer.sv` with three nets declared outside their generate block:
Verilator shows the file as it is in black (Quartus 17 does not). It gets its PLL lock two clocks later, as its text lacks the two flops.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: a real ROM set, the slapstic's banks as the game uses them, CRT Adjust in the whole core, DDR times of this board.

## Risks and the first board test

1. The game itself: nobody has a released build of this source to compare with. Compare it with a DE10 build of this branch, or with MiSTer-devel's core.
2. Tiles and sprites whole in all scenes: the SDRAM phase. Try 6 and 11 ns before anything else.
3. The settings: change one in the service menu, save, load the core again.
4. "Orientation" at 180 degrees; "CRT Adjust" on with "H-Size" at both ends.

## Upstream's own faults

- No VSync with a forced scandoubler, above: repaired for this board only.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Counted by reading the notice in each of the core's 77 listed files. The folder has no licence file; many files point to a `LICENSE` and a `NOTICE.md` that it does not have. `COPYING.GPL3` came with the framework.

| Licence named in the file | Files |
|---|---|
| GPL-3.0-or-later | 69 |
| BSD, three clauses (the T65 CPU) | 4 |
| none | 4 |

Files that name none: `rtl/lib/T65/T65_wrap.vhd`, `rtl/lib/fx68k/fx68k.sv`, `rtl/lib/fx68k/fx68kAlu.sv`, `rtl/lib/fx68k/uaddrPla.sv`, and `fx68k`'s two data files (`microrom.mem`, `nanorom.mem`).
The `fx68k` files name their author, Jorge Cwik, and no licence. 

## Framework requests

None.

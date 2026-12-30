# ThunderJaws on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 27,910 ALMs, 323 M20K blocks. Games that started and showed the right picture: ThunderJaws. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an
estimate.

Base: `98d512a`, upstream's `cores/ThunderJaws` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `ThunderJaws_DE25`; the DE10 project is `Template.qsf`. Marks: READ (in the source), CALCULATED, SIMULATED, EST, COMPILE (from another core's fit).

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy (upstream had changed no file of it). Owed before a DE10 release from this branch:
a Quartus 17 build and a DE10 board check. The core's own DE10 text is unchanged, token for token (`thunderjaws_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: CPUs, video, sound, `hps_io`, the SDRAM controller, `CLK_VIDEO`, `DDRAM_CLK` | 42.954545 MHz | 42.954545 MHz | 0 ppm (50 x 189 / 220) |
| `outclk_1` | the SDRAM's clock pin only | the same, turned over: 5820 ps after `clk_sys` | the same at 6000 ps | 0 ppm |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16.
- `locked` goes through two flops into `clk_sys`, and the start-up reset is synchronous. The DE10 text clears it asynchronously. The core starts two clocks later.
- The CPU, pixel and sound enables are upstream's, from this one clock.

## SDRAM

The board's chip is an IS42VM16320G-6 at 1.8 V. The controller's own steps meet it at 23.28 ns a clock, so no wait was added:

| Limit | Chip | Controller |
|---|---|---|
| tRCD | 18 ns | 2 clocks, 46.6 ns |
| WRITE with auto precharge to the next ACTIVE (tWR + tRP) | 33 ns | 3 clocks, 69.8 ns |
| tRFC | 80 ns | 5 clocks, 116 ns; at the start 4 clocks, 93 ns |
| Refresh, longest gap | 7.81 us | 7.73 us SIMULATED under full load |
| Start-up | 200 us, 8 refreshes | the same |
| CAS latency 2 | tCK 10 ns or more | 23.28 ns |

`dq_in` samples the pads on every clock and nothing sits between it and `rdata`. `valid` comes on the same clock as on the DE10. `CKE` is a constant 1: the DE10's register
only added a power-up edge.

### Phase

The chip has the word on its pins from 23.28 + phase + 8 ns, and the pads take it at 46.56 ns. Fits of other cores on this board (COMPILE) show clock-out plus data-in between
0.2 and 4.4 ns, and commands that leave up to 1.1 ns later than the clock pin. `tb/de25/thunderjaws_sdram.sh` sweeps every whole nanosecond:

| Clock out + data in, command skew | Phases that pass (SIMULATED) |
|---|---|
| 0.2 ns, 0 | 2 to 15 ns |
| 4.2 ns, 1.1 ns | 3 to 11 ns |
| 9.1 ns, 0 (an older guess, kept as a worst case) | 2 to 6 ns |

6 ns passes in all three. `ThunderJaws_DE25.sdc` constrains the pins in the way of the DE10's `Template.sdc`, with this chip's figures: the timing report covers the phase. If a build
fails there, change `de25/core_mhz` alone. In the fit report, look that `dq_in` and the outputs sit in the pads.

The DE10's file adds the way between the FPGA and its SDRAM module to the chip's figures (1 ns each way). Here the chips are soldered to the board and nothing gives their
trace lengths, so 0 to 0.5 ns each way is an **estimate** (0.5 ns is some 70 mm of trace). It is in the input's 9.0 ns (0.5 + 8 + 0.5) and 1.8 ns, and in the output's 2.0 ns (1.5 + 0.5) and
-1.5 ns (-1 - 0.5). The sweep above has no such time of its own: 1 ns more there and back takes 1 ns off the late end of each window (CALCULATED). 6 ns stays inside the first two; with the older guess of 9.1 ns it would not.

## DDR

Upstream's `thunderjaws_rotate` writes the turned picture through the core's DDR port and never reads. It drops a whole frame when its 1,024 entries are full. `tb/de25/thunderjaws_rotate.sh`
runs it behind the real mixer, with a port that is away for 2 us in every 20:

| Effect | Normal port, 72 ns a write | `MISTER_DE25_DDRAM_LL`, 42 ns |
|---|---|---|
| none | nothing lost | nothing lost, 15 entries used |
| doubled | not run | nothing lost, 30 entries |
| HQ2x | **every frame dropped** | nothing lost, 211 entries |

So the fast port is set. The write times are the framework's figures, not measured with this core.

`de25/sdc_messages.allow` accepts two messages: nothing reads, so the port's two read queues do not exist in the netlist.

## RAMs

Agilex 5 has no true dual-port block RAM that this text could use as it is. `de25/rtl/thunderjaws_sdp.sv` (one write port, one read port) is the one shape used instead.

| RAM | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| Video RAM banks and palette with their snapshots (`thunderjaws_snapshot_ram`) | a copy for each reader; the writer merges the bytes first and writes whole words | 142 |
| Shared RAM, 64 KB | byte lanes in two RAMs; a write clears the answer as before | 32 |
| Characters, 64 KB; sound ROM, 64 KB | none; `ramstyle` | 64 |
| Sound RAM, EEPROM, save file, scores | EEPROM: a copy for the save file's reader, which gets the old byte | 12 |
| Rotation queue, line buffers, gamma, program cache, microcode, CRT line | gamma: the table's read register is in the RAM, the way round behind it | 21 |

- `dpram_hs` in `hiscore.sv` has two write ports. A write to the word the other port reads goes round the RAM, so that port reads the **new** byte where the DE10 reads the old
  one, for that one read. No state of the module looks at it (READ).
- `tb/de25/thunderjaws_ram.sh` gives X where a block RAM leaves a read undefined. No user looks at one (SIMULATED).

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=5` | the mailbox, OSD rows, downloads. The loader raises `ioctl_wait` in time at gap 5: `thunderjaws_emu.sh` loads a whole image |
| `MISTER_FB`, `MISTER_DE25_DDRAM_LL` | the turned picture |

`MISTER_LW_EVT` is not set: no host uses it.

Two more lines in the qsf: `VERILOG_CONSTANT_LOOP_LIMIT`, because the loops that fill a RAM run up to 65,536 times and Quartus Prime Pro stops at 5,000; and
`ALLOW_SYNCH_CTRL_USAGE OFF` on the controller, because a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.

## Menu

- "H-Position" and "V-Shift" are out, and their values are 0: they move only the sync pulses, and this board has no analog video.
- "CRT Adjust" and "H-Size" stay: they change the HDMI picture.

## Size (EST)

| | Core | Whole image | Device |
|---|---|---|---|
| ALMs | 15,000 | 28,000 | 46,800 |
| M20K | 271 | **323** | 358 |

**M20K is the first risk of the first fit.** 90 percent has been built and shipped with another core. If it does not fit or does not meet timing, `MISTER_DE25_DDRAM_LL` gives 8 back, at the price of HQ2x with
a turned picture. Tens of thousands of ALMs more than here means that a RAM went into registers: search the synthesis report for 276007, 276009 and 276012.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre ThunderJaws_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed; it lists that the baseline is not fetched here and that there is no fit report |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/thunderjaws_de10_same.sh` | passed, 151 checks |
| `tb/de25/thunderjaws_top.sh` | passed: `de25_top` elaborates with this project's macros and files; no name used early, no undriven or doubly driven net, no loop, no missing input. 9 controls seen |
| `tb/de25/thunderjaws_sdram.sh` | passed: strict chip, lockstep with the DE10 text, 100,000 requests at each of three pad delays, phase sweep, 7 planted faults seen |
| `tb/de25/thunderjaws_ram.sh` | passed: six modules beside their DE10 text, 6 planted faults seen |
| `tb/de25/thunderjaws_rotate.sh` | passed: 6 rates, 1 planted fault seen |
| `tb/de25/thunderjaws_emu.sh` (10 minutes) | passed, see below |
| Quartus, a board, a real game | **not run** |

`thunderjaws_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player at gap 5. It loads a made-up image of the full size (0x380000 bytes), a score entry and a save file, with
small test programs for both 68000s and the 6502. It is built with this board's macros and as the DE10 text. **Both CPUs' buses, the sound CPU's, the SDRAM requests, the core's own picture, the final picture at `emu`'s `VGA_*` pins and the sound were alike on every clock** of 6.7 million
(10 frames), without and with the turned picture. Of the turned picture's writes to the DDR their number is compared, not their content. The programs read back the saved EEPROM and scores, and the save file was put together again without a wrong byte. One wrong program word changes the result.
The DE10 text gets its PLL lock two clocks later there, because the sound's clock divider runs from power-up.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: a real ROM set, controls and keyboard, the save file's way to the host, HQ2x and CRT Adjust in the whole core, DDR times of this board.

## Risks and the first board test

1. The fit: M20K, above.
2. SDRAM: the timing report covers it for the first time in this form. If the game does not start or its graphics are wrong, try builds at 4 and 9 ns before anything else.
3. A whole game with sound, beside a DE10. The core's fault lamp (user LED) shows a late graphics read, a full rotation queue or a load error.
4. The picture turned both ways, with HQ2x: a dropped frame shows as a stutter.
5. Service test, high scores and settings saved, the core loaded again.
6. "H-Size" with "CRT Adjust" on.

## Upstream's own faults, kept as they are

None found that this port had to work around. The PLL in `rtl/pll/` is not used by the core on either board.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Counted from the first 6000 characters of each of the core's listed files. The folder has no licence file of its own; `COPYING.GPL3` came with the framework.

| Licence named in the file | Files |
|---|---|
| Altera | 1 |
| none | 8 |
| GPL-3.0-or-later | 68 |
| GPL-3.0 | 17 |
| BSD | 4 |

Files that name none:

- `rtl/pll/pll_0002.v`
- `rtl/thunderjaws_pixel_clock.sv`
- `rtl/cpu/fx68k/fx68k.sv`
- `rtl/cpu/fx68k/fx68kAlu.sv`
- `rtl/cpu/fx68k/uaddrPla.sv`
- `rtl/sound/thunderjaws_sound.sv`
- `rtl/sound/thunderjaws_sound_ce.sv`
- `rtl/framework/thunderjaws_pll.sv`

The three `fx68k` files name their author (Jorge Cwik) and no licence. The four files with BSD terms are the T65 CPU's. `donors/`
holds files from two other cores of the same author, both GPL 3 or later. Several files point to a `NOTICE.md` and a `LICENSE` that the folder does not have. 

## Framework requests

None.

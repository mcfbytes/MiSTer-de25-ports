# SteelForce on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 26,570 ALMs, 233 M20K blocks. Games that started and showed the right picture: Steel Force, Mortal Race. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an
estimate.

Base: `9111a1f`, upstream's `cores/SteelForce` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `SteelForce_DE25`; the DE10 project is `SteelForce.qsf`. The core plays Steel Force and Mortal Race. Marks: READ (in the source), CALCULATED, SIMULATED, EST, COMPILE (from
another core's fit).

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check. Upstream's copy differed in two files.
`hq2x.sv` declared the output of its `Blend` module as `output reg`, because an `always` block assigns it; the framework has that in its `MISTER_DE25` form alone, and its DE10 text is the Template's.
The Quartus 17 build that is owed covers it. `video_mixer.sv` declared three nets one level higher; for this core both texts give the same 8-bit values (READ). Nothing was carried over.
The core's own DE10 text is unchanged, token for token (`steelforce_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: CPU, video, sound, `hps_io`, the SDRAM controller, `CLK_VIDEO`, `DDRAM_CLK` | 45.6 MHz | 45.6 MHz | 0 ppm (50 x 228 / 250) |
| `outclk_1` | the SDRAM's clock pin only | 45.6 MHz at 5482 ps | 45.6 MHz at 6000 ps | 0 ppm |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16.
- `locked` goes through two flops into `clk_sys`, and the start-up reset is synchronous. The DE10 text clears it asynchronously. The core starts two clocks later.
- The CPU, pixel and sound enables are upstream's, from this one clock.

## SDRAM

The board's chip is an IS42VM16320G-6 at 1.8 V. The controller's own steps (CL2, burst 4, one transaction at a time) meet it at 21.93 ns a clock, so no wait was added:

| Limit | Chip | Controller |
|---|---|---|
| tRCD | 18 ns | 2 clocks, 43.9 ns |
| READ with auto precharge to the next ACTIVE | 4 clocks + 18 ns | 8 clocks |
| WRITE with auto precharge to the next ACTIVE (tWR + tRP) | 33 ns | 7 clocks |
| tRFC | 80 ns | 6 clocks, 131.6 ns |
| Refresh, longest gap | 7.81 us | 6.78 us SIMULATED under full load |
| Start-up | 200 us, 8 refreshes | 421 us; upstream makes 2 refreshes, **here 8**: the start is 36 clocks longer |
| CAS latency 2 | tCK 10 ns or more | 21.93 ns |

`doutReg` samples the pads on every clock, two clocks after the READ leaves, as on the DE10. The data bus is driven from one register and one enable register.

### Phase

The chip has the word on its pins from 21.93 + phase + 8 ns, and the pads take it at 43.86 ns. Fits of other cores on this board (COMPILE) show clock-out plus data-in between
0.2 and 4.4 ns, and commands that leave up to 1.1 ns later than the clock pin. `tb/de25/steel_sdram.sh` sweeps every whole nanosecond:

| Clock out + data in, command skew | Phases that pass (SIMULATED) |
|---|---|
| 0.2 ns, 0 | 2 to 13 ns |
| 4.2 ns, 1.1 ns | 3 to 9 ns |

6 ns is the middle of the common window. With an older guess of 9.1 ns for clock-out plus data-in the limit would be 4.8 ns (CALCULATED); no fit has shown such a figure. `SteelForce_DE25.sdc`
constrains the pins in the way of the DE10's `SteelForce.sdc`, with this chip's figures: the timing report covers the phase. If a build fails there, change `de25/core_mhz` alone.
In the fit report, look that `doutReg` and the outputs sit in the pads.

The DE10's file adds the way between the FPGA and its SDRAM module to the chip's figures (0 to 1.5 ns each way). Here the chips are soldered to the board and nothing gives their
trace lengths, so 0 to 0.5 ns each way is an **estimate** (0.5 ns is some 70 mm of trace). It is in the input's 9.0 ns (0.5 + 8 + 0.5) and 1.8 ns, and in the output's 2.0 ns (1.5 + 0.5) and
-1.5 ns (-1 - 0.5). The sweep above has no such time of its own: 1 ns more there and back takes 1 ns off the late end of each window (CALCULATED), and 6 ns stays inside.

### The second chip

The board has two chips and `SDRAM_nCS2` is the inverse of `SDRAM_nCS`. The controller lifts its select for one clock after each reset, with RAS, CAS and WE low: to the second chip that is a LOAD MODE REGISTER with a reserved
bit set. The DE10 text sends the same to a 128 MB module. Under `MISTER_DE25` the three lines are high in that clock, which is a NOP for the second chip and nothing for the first. `steel_sdram.sh` watches it.

## DDR

Two users on one port, both on `clk_sys`; the reader goes first (upstream's text):

- **The ROM load** (`steel_ddr_rom`). The MRA gives index 0 an address, Main copies the image into the DDR, and this module reads it back, one 64-bit word at a time. It has no deadline. Eight bytes take the
  loader about 80 clocks (1.75 us), and a read here answers within that, so the SDRAM sets the pace, as on the DE10: 1.7 s for a whole image with a DDR that answers in some 600 ns (SIMULATED).
- **"DDR load length"**: this framework's `hps_io` adds one to the address when a download ends without data. This core takes the length when the download **starts**, so nothing is subtracted. SIMULATED with the real `hps_io`.
- **The turned picture**: the framework's `screen_rotate`, with its queue of 512 pixels. `tb/de25/steel_rotate.sh` runs it at this core's rates (a pixel in 6 clocks, 366 of 500 shown), with a port that is away for 2 us in every 20:

| Effect | Normal port, 72 ns a write |
|---|---|
| none | nothing lost, 15 waiting at most |
| doubled (all three "CRT" effects) | nothing lost, 88 waiting at most |

The core has no HQ2x, so the normal port is enough and `MISTER_DE25_DDRAM_LL` is **not** set. That saves about 1,500 ALMs and 8 M20K. Doubled, a line needs 72 ns out of 90 ns for each pixel. The 72 ns is the framework's figure, not
measured with this core: if a turned picture with an effect loses dots on the board, set the macro and copy `de25/sdc_messages.allow` from a core that has it.

## RAMs

Agilex 5 has no true dual-port block RAM that this text could use as it is. `de25/rtl/steel_sdp.sv` (one write port, one read port) is the one shape used instead.

| RAM | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| Work RAM, 3 banks of 64 KB (`steel_dpram8`, an altsyncram on the DE10) | two copies: the CPU's side and the video's | **192** |
| Palette, sprite buffers, sprite list, line buffers (`steel_dpram8`) | one copy: nobody reads the other side | 28 |
| ROM caches | none | 28 |
| Credits' text (`de25/rtl/credits_rom.sv`, an altsyncram on the DE10) | the same words in the text, a copy for each reader | 2 |
| Audio filter table, CRT line, microcode, rotation queue, scores, EEPROM | `ramstyle`; the two-port ones below | 20 |

- `dpram_hs` (scores) and `jt9346_dual_ram` (EEPROM) have two write ports. A write to the word the other port reads goes round the RAM, so that port reads the **new** word where the DE10 reads the old one, for
  that one read. No state of either user looks at it (READ).
- The DE10's work RAM powers up with any contents; here it is 0. The program clears it.
- With `STEEL_SDP_X` a simulated RAM gives a wrong word where the block RAM leaves a read undefined. No user looks at one, in `steel_ram.sh` and in the whole core (SIMULATED).

## Other changes in the text, all under `MISTER_DE25`

- `hiscore.v` mixed `=` and `<=` for three registers in one block. They all take `<=`; nothing reads them after the assignment, so the values are the same.
- `fx68k.sv` declares `Irc` as `logic`: only a submodule's port drives it, and Quartus Prime Pro refuses a `reg` there (Error 13458). None of the scripts below sees this one.
- `ram_addr` and `board_reset` are declared before their first use.
- `credits/tools/generate.py` writes the DE10's file only. After a new run, `de25/rtl/credits_rom.sv` must be written anew; `steel_ram.sh` shows it if that was forgotten.

## Menu

"CRT Adjust" with "H-Size", "H-Position" and "V-Shift" is out and held off. It re-times the same 366 pixels for an analog screen, so the HDMI picture does not change, and this board has no analog video.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads. The ROM comes through the DDR, so the slower gap costs nothing |
| `MISTER_FB` | the turned picture |

`MISTER_LW_EVT` is not set: no host uses it. Two more lines in the qsf: `VERILOG_CONSTANT_LOOP_LIMIT`, because the loops that fill a RAM run up to 32,768 times and Quartus Prime Pro stops at 5,000; and
`ALLOW_SYNCH_CTRL_USAGE OFF` on the controller, because a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.

## Size (EST)

| | Core | Whole image | Device |
|---|---|---|---|
| ALMs | 16,000 | 27,000 | 46,800 |
| M20K | 270 | **315** | 358 |

**M20K is the first risk of the first fit.** 319 has been built and shipped with another core. If it does not fit or does not meet timing, the 24 small RAMs of `steel_dpram8` (sprites and lines, 256 or 512 bytes each) can go to MLABs.
Tens of thousands of ALMs more than here means that a RAM went into registers: search the synthesis report for 276007, 276009 and 276012.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre SteelForce_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed; it lists that the baseline is not fetched here and that there is no fit report |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/steelforce_de10_same.sh` | passed, 125 checks |
| `tb/de25/steel_top.sh` | passed: `de25_top` elaborates with this project's macros and files; no name used early, no undriven or doubly driven net, no loop, no missing input. 9 controls seen |
| `tb/de25/steel_sdram.sh` | passed: strict chip, lockstep with the DE10 text, 100,000 requests at each of two pad delays, phase sweep, no command to the second chip, 8 planted faults seen |
| `tb/de25/steel_ram.sh` | passed: work RAM, palette, EEPROM, scores and credits beside their DE10 text, 6 planted faults seen |
| `tb/de25/steel_rotate.sh` | passed: 7 rates; a slow port and a planted fault seen |
| `tb/de25/steel_emu.sh` | passed, see below |
| `tb/de25/steel_emu.sh --full` | passed: 75 million clocks for the load, every byte right, then 5 frames; this board's text alone |
| Quartus, a board, a real game | **not run** |

`steel_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player: the game number, the ROM from the DDR, the save file, the score entry and the MRA's last byte, then a small 68000 program
that uses ROM, work RAM, palette, sprites and the sound chip. It is built with this board's macros and as the DE10 text. **The CPU's bus, the SDRAM requests, the core's own picture, the sound and the final picture at `emu`'s `VGA_*` pins were alike on every clock** of 7.4 million (10 frames), once plain
and once with turbo, flip and the turned picture. For that the DE10 build takes a copy of `sys/video_mixer.sv` with three nets declared outside their generate block: Verilator shows the file as it is in black (Quartus 17 does not).
**The turned picture's writes to the DDR are not compared**: the DE10 text has no queue there and loses about half of them at the bench's DDR port. On this board's build their number is checked, 87,840 a frame, and `steel_rotate.sh` checks that none is lost. No line was drawn late. The program read the saved scores back, and the whole save file came back through `hps_io` byte for byte. One wrong program word changes the result.
The comparison loads the first 128 KB (the size in a copy of `steel_rom_download.sv`) and finds the rest in the SDRAM; `--full` loads a whole image of 0x680000 bytes with the module as it is and checks every byte.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: real ROM sets, Mortal Race's memory map in the whole core, controls and keyboard, the credits' picture, the ROM sent byte by byte, DDR times of this board.

## Risks and the first board test

1. The fit: M20K, above.
2. SDRAM: if a game does not start or its graphics are wrong, try builds at 4 and 8 ns before anything else.
3. The ROM load through the DDR needs a Main that copies an image to the address in the MRA. The user LED stays on if the image was refused.
4. Both games with sound, beside a DE10; "CPU Turbo" on and off.
5. The picture turned both ways, with each effect: look for missing dots.
6. Settings and high scores saved, the core loaded again; the credits.

## Upstream's own faults, kept as they are

None found that this port had to work around. The PLL in `rtl/pll/` is not used by the core on either board.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Counted from the first 6000 characters of each of the core's listed files. `LICENSE` in the folder is the text of GPL **version 2**, while 29 files name GPL 3: the two do not combine unless "or later" is meant.

| Licence named in the file | Files |
|---|---|
| Altera | 1 |
| none | 31 |
| GPL-3.0 | 2 |
| GPL-3.0-or-later | 27 |
| MIT | 1 |

Files that name none:

- `rtl/pll/pll_0002.v`
- `rtl/steel_timing.sv`
- `rtl/steel_cpu_board.sv`
- `rtl/fx68k/fx68k.sv`
- `rtl/fx68k/fx68kAlu.sv`
- `rtl/fx68k/uaddrPla.sv`
- `rtl/steel_memory.sv`
- `rtl/steel_board.sv`
- `rtl/steel_sprite_buffer.sv`
- `rtl/steel_sprite_list.sv`
- `rtl/steel_tile_line.sv`
- `rtl/steel_sprite_line.sv`
- `rtl/steel_video_line.sv`
- `rtl/steel_palette.sv`
- `rtl/steel_scroll_shadow.sv`
- `rtl/steel_video.sv`
- `rtl/steel_raster.sv`
- `rtl/steel_controls.sv`
- `rtl/steel_hiscore.sv`
- `rtl/steel_game.sv`
- `rtl/steel_rom_scatter.sv`
- `rtl/steel_rom_download.sv`
- `rtl/steel_sdram_backend.sv`
- `rtl/steel_rom_storage.sv`
- `rtl/steel_rom_cache.sv`
- `rtl/steel_rom_arbiter.sv`
- `rtl/steel_rom_clients.sv`
- `rtl/steel_memory_fabric.sv`
- `rtl/steel_pll.sv`
- `credits/generated/credits_rom.sv`
- `rtl/steel_audio_output.sv`

The three `fx68k` files name their author (Jorge Cwik) and no licence. `rtl/steel_sdram_chip.sv` is a rewrite after Josh Bassett's Cave core, `rtl/vendor/crt_adjust/` is rmonic79's. `credits/rtl/credits_overlay.sv` is MIT. Most of the core's own files name none.

## Framework requests

None.

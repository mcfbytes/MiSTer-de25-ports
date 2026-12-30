# AirBuster on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 25,525 ALMs, 321 M20K blocks. Games that started and showed the right picture: Air Buster. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an estimate.

Base: `0dcc007`, upstream's `cores/AirBuster` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `AirBuster_DE25`; the DE10 project is `AirBuster.qsf`. Marks: READ (in the source), CALCULATED, SIMULATED, EST.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check. Upstream's copy is an older
Template; nothing in it was made for this core (READ), so nothing was carried over. The core's own DE10 text is unchanged, token for token (`airbuster_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: CPUs, video, sound, `hps_io`, the SDRAM controller, `CLK_VIDEO`, `DDRAM_CLK` | 48 MHz | 48 MHz | 0 ppm |
| `outclk_1` | the SDRAM's clock pin only | 48 MHz at 6250 ps | 48 MHz at 7000 ps | 0 ppm |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. The CPU, pixel and sound enables are upstream's, from this one clock.
- `locked` and `RESET` go through two flops into `clk_sys`, and the start-up reset is synchronous. The DE10 text clears it asynchronously.
- Against the time the PLL locks, the machine starts 98 clocks (2 us) later than on the DE10: two flops, and 96 clocks for more SDRAM refreshes. 96 is a multiple of 16, so the sound chip's free-running
  divider meets the machine in the same phase.

## SDRAM

The board has two IS42VM16320G-6 at 1.8 V. The controller's own steps (CL3, burst 4, one transaction at a time) meet the chip at 20.83 ns a clock, so no wait was added:

| Limit | Chip | Controller |
|---|---|---|
| tRCD | 18 ns | 2 clocks, 41.7 ns |
| READ with auto precharge to the next ACTIVE | 4 clocks + 18 ns | 6 clocks |
| WRITE with auto precharge to the next ACTIVE (tWR + tRP) | 33 ns | 3 clocks, 62.5 ns |
| tRFC | 80 ns | 6 clocks, 125 ns |
| Refresh | 8192 in 64 ms, 7.81 us on average | 372 clocks, 7.75 us on average. One gap can reach 9.8 us after a long transaction; the next is shorter (SIMULATED) |
| Start-up | 200 us, 8 refreshes | 200 us and more; upstream makes 2 refreshes for each chip, **here 8** |
| CAS latency 3 | tCK 6 ns or more | 20.83 ns |

The pads are sampled on every clock and the word is used three clocks after the READ, as on the DE10. `dq_out` is loaded on every clock (it holds what a transaction saved); the DE10 text loads it with the enable.

The controller is Heavy Unit's, line for line but for its names.

**The second chip.** `SDRAM_nCS2` is the inverse of `SDRAM_nCS`. The controller starts both chips by itself, precharge, refreshes and mode, and refreshes them in turn as a 128 MB module needs it. No READ or WRITE goes to the second (SIMULATED).

### Phase

`tb/de25/airbustr_sdram.sh` sweeps every whole nanosecond against a strict model (tAC 5.5, tOH 1.8, setup 1.5, hold 1.0 ns). Fits of other cores on this board show clock-out plus data-in between 0.2 and 4.4 ns, and
commands that leave up to 1.1 ns later than the clock pin.

| Clock out + data in, command skew | Phases that pass (SIMULATED) |
|---|---|
| 0.2 ns, 0 | 2 to 15 ns |
| 4.2 ns, 1.1 ns | 3 to 11 ns |

7 ns is the middle of the common window. `AirBuster_DE25.sdc` constrains the pins in the way of the DE10's `AirBuster.sdc`, with this chip's figures: input 6.5 and 1.8 ns, output 2.0 and -1.5 ns. The outputs are 38 pins: address, bank, data, DQML and DQMH, commands,
and `SDRAM_nCS2`, which the framework makes as the inverse of `SDRAM_nCS`. `SDRAM_CKE` is left out: it is tied high and has no path. The board's traces are in them as 0 to
0.5 ns each way, an **estimate**. Without those constraints a build that meets timing says nothing about the phase; with them it says as much as the estimate is good for. In the fit report, look that the constraints
were taken, on DQML, DQMH and nCS2 too, and that the SDRAM registers sit in the pads. nCS2 has an inverter behind its register: see where that register went. If a build fails there, change `de25/core_mhz` alone.

## DDR

One user in practice, on `clk_sys` (`rtl/airbustr_ddr_owner.sv`, upstream's): **the turned picture**, 90 degrees either way. The picture as it is and at 180 degrees goes to the scaler and makes no DDR writes (SIMULATED).

- A turned picture is one word for each pixel, a write each 166 ns, taken before any effect. The plain port takes one in some 72 ns (the framework's figure), so `MISTER_DE25_DDRAM_LL` is **not** set.
- **`screen_rotate` is the core's own.** Upstream changed it: the output goes to the newest finished picture and never back to an older one, as the stock triple buffer did when HDMI (60 Hz) outran the game (57.44 Hz).
  The framework's module has the same rule by now, but on this board it holds a write until the port takes it, and this core's queue would take a held write many times. So the core keeps its own:
  `de25/rtl/airbustr_screen_rotate.v` is upstream's logic with its names declared first and its widths written out. It gives a pulse for each pixel as on the DE10, and the owner's queue holds it.
  `airbustr_ram.sh` runs both beside each other and fails if the stock rule is put back.
- **That queue holds 512 words here, 64 on the DE10.** This board's DDR port can stay busy for longer than a pixel. With 64, a stall of 600 clocks (12.5 us) lost words and set an error flag which blanks the picture until a reset
  (SIMULATED). With 512, as in the framework's `screen_rotate`, a stall of 5,500 clocks (114 us) at any of six places in the frame loses nothing; 6,500 clocks (135 us) lose words. How long the port can really stay busy has
  not been measured.
- **The ROM load does not use the DDR.** The released MRAs give index 0 no address, and the image comes through `hps_io` word by word. The core also has Heavy Unit's reader for an image in the DDR, but with Heavy Unit's size
  (0x2C1000, this game's is 0x220000), so an MRA with an address would be refused, on the DE10 too.

`rtl/video_vendor/airbustr_*` are renamed copies of `sys/` files (`arcade_video`, `video_mixer`, `scandoubler`, `hq2x`). They are not in this board's list; the framework's own files take their place. The final picture was alike, HQ2x included (SIMULATED).

## RAMs

| RAM | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| Main and sub program (`airbustr_loader`, `airbustr_cpu_rom_cache`) | `ramstyle` | 130 |
| Sprite planes (`airbustr_pandora`) | `ramstyle` | 64 |
| Object, tile and palette RAM: one write, two reads | a second copy for the renderer | 28 |
| Work and shared RAM, line buffers | `ramstyle` | 18 |
| DDR write queue, 512 x 101 (64 on the DE10, read without a clock) | read with a clock, the oldest word in a register | 3 |
| Scores (`dpram_hs`, two write ports), credits' text, CRT line, HQ2x, sound tables | below | 16 |

- `dpram_hs`: a write to the word the other port reads goes round the RAM, so that port reads the **new** byte where the DE10 reads the old one, for that one read. Nothing in the module looks at it (READ).
- `credits/tools/generate.py` writes the DE10's file only. After a new run, write `de25/rtl/credits_rom.sv` anew; `airbustr_ram.sh` shows it if that was forgotten.
- `airbustr_memory.q` has 16 entries and 11 are RAMs. The other five are driven with 0: nothing reads them, and Quartus Prime Pro reports a net without a driver.

## Other changes in the text, all under `MISTER_DE25`

- Names used above their declaration are declared first (`command`, `chip`, `op_result_hd`, `ram_addr`, `sync_qualified`, `presentation_video_rotated` and others).
- `hiscore.sv` mixed `=` and `<=` for three registers in one block. They take `<=`; nothing reads them after the assignment.

## Menu

"CRT Adjust" and its three settings are out and held off: they re-time the lines for an analog screen, which this board has not. "Scandoubler Fx" stays: the scaler gets the core's own video, so its effects are seen on HDMI unless the picture is turned.

## ROMs, from the released MRA files

Compared with the two released MRAs (World, Japan). They work with this core unchanged:

| Index | Contents | Core |
|---|---|---|
| 1 | the set's number, 0 or 1 | 0 to 2 are taken; 2 (a bootleg without the CALC1 chip) has no released MRA |
| 3 | 24 bytes, the score entry: address 0xE160, 64 bytes, first 0x01, last 0x01 | the same through 16-bit `hps_io` |
| 4 | 64 bytes, the saved scores (nvram) | see "Upstream's own faults" |
| 0 | no address, 0x220000 bytes: main 0x20000, sub 0x20000, sound 0x20000, samples 0x40000, tiles 0x80000, sprites 0x90000 and 0x70000 of zeros | the same size and places |
| 254 | DIP switches, default FF FF | the same bits |

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads. The core raises `ioctl_wait` and holds two words more; the load ran without a lost word at this gap (SIMULATED) |
| `MISTER_FB` | the turned picture |

`MISTER_LW_EVT` is not set: no host uses it. One more line in the qsf, `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller: a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.

## Size (EST)

| | Core | Whole image | Device |
|---|---|---|---|
| ALMs | 14,000 | 25,000 | 46,800 |
| M20K | 259 | **306** | 358 |

Tens of thousands of ALMs more than here means that a RAM went into registers: search the synthesis report for 276007, 276009 and 276012.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre AirBuster_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed; it lists that the baseline is not fetched here and that there is no fit report |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/airbuster_de10_same.sh` | passed, 155 checks |
| `tb/de25/airbustr_top.sh` | passed: `de25_top` elaborates with this project's macros and files; no name used early, no undriven or doubly driven net, no loop. 8 controls seen |
| `tb/de25/airbustr_sdram.sh 12000` | passed: two strict chips, lockstep with the DE10 text at two pad delays, phase sweep, 9 planted faults seen |
| `tb/de25/airbustr_ram.sh` | passed: the machine's RAMs, `screen_rotate`, scores and credits beside their DE10 text, 6 planted faults seen |
| `tb/de25/airbustr_rotate.sh` | passed: the wrapper, the core's rotation and the owner with a DDR stall of 0, 600 and 5,500 clocks in each of 6 frames, both turns: each pixel once, at its place; 8,000 clocks must lose words. 5 planted faults seen, among them the queue of 64 and the framework's `screen_rotate` |
| `tb/de25/airbustr_emu.sh` | passed, see below |
| `tb/de25/airbustr_emu.sh --full` | passed: a whole image of 0x220000 bytes loaded, every word right, then 12 frames turned; this board's text alone |
| Quartus, a board, a real game | **not run** |

`airbustr_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player, in the MRA's order: set number, score entry, saved scores, the ROM word by word, DIP switches. The image is made up
(`airbustr_prog.py`): noise for the graphics and samples, and three small programs that use the ROM banks, all RAMs, interrupts, the latches, both sound chips and the CALC1 chip. It is built with this board's macros and as the DE10 text.
**The CPU buses, the SDRAM requests, the sample chip's reads, the picture at `emu`'s `VGA_*` pins and the sound were alike on every clock** of 11.6 million (12 frames), in six runs: as it is, with HQ2x, with CRT 25%, turned both ways and at
180 degrees. The turned picture's words in the DDR, 57,344 a frame, were alike in their order. The saved scores were in the game's RAM, and the score file came back through `hps_io` byte for byte. One wrong program word changes the result.
The comparison loads the first 0x60000 bytes and finds the rest in the SDRAM; `--full` loads all. The DE10 build takes a copy of `airbustr_hiscore_hps_words.sv` with this board's 32 words ("Upstream's own faults"); with upstream's 20 the two builds were alike as well, and the last 24 saved bytes were wrong in both.

The scripts need Verilator 5, Icarus Verilog and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: real ROM sets, set 2, the credits' picture, direct video, the three-second watchdog, DDR times of this board.

## Risks and the first board test

1. The fit: M20K, above.
2. SDRAM: if a game does not start or its graphics are wrong, try builds at 5 and 9 ns before anything else.
3. Both sets with sound beside a DE10; the samples as well as the music. The user LED stays on if the image was refused.
4. The picture as it is with each "Scandoubler Fx"; turned both ways: look for missing dots and for steps back in a scrolling scene. Leave it turned for half an hour: a picture that goes black until a reset, with the user LED on, is the error flag under "DDR".
5. Settings and high scores saved, the core loaded again: all eight entries of the table. The credits.

## Upstream's own faults

**One is repaired here, not kept:** `rtl/airbustr_hiscore_hps_words.sv` counts 64 bytes of scores everywhere, but its two buffers have 20 words (40 bytes, Heavy Unit's size). The last three of the table's eight entries come from words that do
not exist: after a restore they are not what was saved (SIMULATED: zeros). What a DE10 shows there is Quartus's choice. Under `MISTER_DE25` the buffers have 32 words. A score file written by a DE10 may hold wrong
bytes in those entries; this board shows them as they are. The same change would repair the DE10.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Counted from the first 6000 characters of each file in this board's list. **The folder has no `LICENSE` file**; every file but one names a licence. 

| Licence named in the file | Files |
|---|---|
| GPL 3 or later | 90 |
| GPL 2 or later (`AirBuster.sv`, `airbustr_screen_rotate.v`) | 2 |
| MIT (`credits/rtl/credits_overlay.sv`) | 1 |
| none | 1 |

The file that names none: `rtl/cpu_vendor/t80/T80s.v` (a translation of T80 by Daniel Wallner, whose own licence is BSD style). The DE10's list adds Altera's `rtl/pll/pll_0002.v`.

## Framework requests

None.

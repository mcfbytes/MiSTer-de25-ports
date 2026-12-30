# HeavyUnit on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 22,646 ALMs, 315 M20K blocks. Games that started and showed the right picture: Heavy Unit. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an estimate.

Base: `48fbe6a`, upstream's `cores/HeavyUnit` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `HeavyUnit_DE25`; the DE10 project is `HeavyUnit.qsf`. Marks: READ (in the source), CALCULATED, SIMULATED, EST.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check. Upstream's copy is an older
Template; nothing in it was made for this core (READ), so nothing was carried over. The core's own DE10 text is unchanged, token for token (`heavyunit_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: CPUs, 8051, video, sound, `hps_io`, the SDRAM controller, `CLK_VIDEO`, `DDRAM_CLK` | 48 MHz | 48 MHz | 0 ppm |
| `outclk_1` | the SDRAM's clock pin only | 48 MHz at 6250 ps | 48 MHz at 7000 ps | 0 ppm |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. The CPU, 8051, pixel and sound enables are upstream's, from this one clock.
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

**The second chip.** `SDRAM_nCS2` is the inverse of `SDRAM_nCS`. The controller starts both chips by itself, precharge, refreshes and mode, and refreshes them in turn as a 128 MB module needs it. No READ or WRITE goes to the second (SIMULATED).

### Phase

`tb/de25/heavyunit_sdram.sh` sweeps every whole nanosecond against a strict model (tAC 5.5, tOH 1.8, setup 1.5, hold 1.0 ns). Fits of other cores on this board show clock-out plus data-in between 0.2 and 4.4 ns, and
commands that leave up to 1.1 ns later than the clock pin.

| Clock out + data in, command skew | Phases that pass (SIMULATED) |
|---|---|
| 0.2 ns, 0 | 2 to 15 ns |
| 4.2 ns, 1.1 ns | 3 to 11 ns |

7 ns is the middle of the common window. `HeavyUnit_DE25.sdc` constrains the pins in the way of the DE10's `HeavyUnit.sdc`, with this chip's figures: input 6.5 and 1.8 ns, output 2.0 and -1.5 ns. The outputs are 38 pins: address, bank, data, DQML and DQMH, commands,
and `SDRAM_nCS2`, which the framework makes as the inverse of `SDRAM_nCS`. `SDRAM_CKE` is left out: it is tied high and has no path. The board's traces are in them as 0 to
0.5 ns each way, an **estimate**. Without those constraints a build that meets timing says nothing about the phase; with them it says as much as the estimate is good for. In the fit report, look that the constraints
were taken, on DQML, DQMH and nCS2 too, and that the SDRAM registers sit in the pads. nCS2 has an inverter behind its register: see where that register went. If a build fails there, change `de25/core_mhz` alone.

### The 8051's multicycle paths

`HeavyUnit.sdc` gives the 8051's register-to-register paths 8 clocks, because it runs on one enable in 8. The DE25 file has the same sets. Synthesis can move a set into a RAM or rename it; then the file says so in the log
and its paths stay at one clock, which is safe.

## DDR

Two users on one port, both on `clk_sys` (`rtl/heavyunit_ddr_owner.sv`, upstream's):

- **The ROM load.** The MRA gives index 0 the address 0x30000000, Main copies the image into the DDR, and the core reads it back. No deadline. The core compares the address with the image's size when the
  download **starts**, so this framework's "DDR load length" needs no correction here. SIMULATED with the real `hps_io`.
- **The picture.** This core always shows its picture through the framebuffer, turned or not, one word for each pixel: a write each 166 ns, and the plain port takes one in some 72 ns (the framework's figure). So
  `MISTER_DE25_DDRAM_LL` is **not** set.

**A change was needed.** `screen_rotate` has a queue on this board and holds its write until the port takes it; on the DE10 it pulses. `heavyunit_reference_framebuffer.sv` queues every clock with a write, and would have
queued a held one many times. Under `MISTER_DE25` it takes the write only on a clock without BUSY.

**The owner's queue holds 512 words here, 64 on the DE10.** `screen_rotate`'s own queue would save the words, but the wrapper counts a frame's words as they enter the owner's queue. With 64, a stall late in the last line left words
of the old picture behind the frame's end; that sets an error flag which blanks the picture until a reset (SIMULATED at 5,500 clocks). With 512, a stall of 5,500 clocks (114 us) at any of six places in the frame
loses nothing and sets no flag; 6,500 clocks (135 us) at a bad place set the flag. How long this board's DDR port can really stay busy has not been measured.

`rtl/video_vendor/heavyunit_*` are renamed copies of `sys/` files (`arcade_video`, `video_mixer`, `scandoubler`, `hq2x`, `gamma_corr`, `video_freezer`). They are not in this board's list; the framework's own files take their place.

## RAMs

| RAM | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| Main and sub program (`heavyunit_loader`, `heavyunit_cpu_rom_cache`) | `ramstyle` | 100 |
| Sprite planes (`heavyunit_pandora`) | `ramstyle` | 64 |
| **8051 microcode, 32768 x 48, read without a clock** | below | 48 |
| Object, tile and palette RAM: one write, two reads | a second copy for the renderer | 16 |
| Work and shared RAM, the 8051's RAM, line buffers | `ramstyle`; the 8051's RAM with one address for each port | 16 |
| DDR write queue, 512 x 101 (64 on the DE10, read without a clock) | read with a clock, the oldest word in a register | 3 |
| Scores (`dpram_hs`, two write ports), credits' text, rotation queue, CRT line, sound tables | below | 14 |

- **Microcode.** No block RAM here reads without a clock. The word is now read on the edge that loads its address, from the same next address, so `ucode_data` is alike on every clock. Only the first 20,480 of the 32,768 words are
  stored (`de25/rtl/jt8051_a5.hex`, made from `jt8051.uc`): the rest is empty and the program cannot reach it (CALCULATED over all jumps: 2,967 words, the highest 0x4994). `heavyunit_ram.sh` compares the file with
  `jt8051.uc` and runs all 2,967 words beside the DE10 text.
- `dpram_hs`: a write to the word the other port reads goes round the RAM, so that port reads the **new** byte where the DE10 reads the old one, for that one read. Nothing in the module looks at it (READ).
- `credits/tools/generate.py` writes the DE10's file only. After a new run, write `de25/rtl/credits_rom.sv` anew; `heavyunit_ram.sh` shows it if that was forgotten.

## Other changes in the text, all under `MISTER_DE25`

- Names used above their declaration are declared first (`command`, `chip`, `op_result_hd`, `ram_addr`, `sync_qualified`, `presentation_video_rotated` and others).
- `hiscore.sv` mixed `=` and `<=` for three registers in one block. They take `<=`; nothing reads them after the assignment.

## Menu

"Scandoubler Fx", "CRT Adjust" and its three settings are out and held off. They change only the analog picture: HDMI shows the framebuffer, which is taken before them, and this board has no analog video.

## ROMs, from the released MRA files

Compared with the five released MRAs (World, Japan three times, US). They work with this core unchanged:

| Index | Contents | Core |
|---|---|---|
| 3 | 24 bytes, the score entry: address 0x190, 40 bytes, first 0x00, last 0x50 | the same through 16-bit `hps_io` |
| 4 | 40 bytes, the saved scores (nvram) | read and written |
| 1 | the set's number, 0 to 4 | 0 to 4 are taken |
| 0 | address 0x30000000, 0x2C1000 bytes: main 0x20000, sub 0x10000, sound 0x10000, 8051 0xE00 and 0x200 of zeros, sprites 0x200000, tiles 0x80000 | the same size and places |
| 254 | DIP switches, default FE F7 | the same bits |

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads. The ROM comes through the DDR, so the slower gap costs nothing |
| `MISTER_FB` | the framebuffer |

`MISTER_LW_EVT` is not set: no host uses it. One more line in the qsf, `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller: a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.

## Size (EST)

| | Core | Whole image | Device |
|---|---|---|---|
| ALMs | 14,000 | 25,000 | 46,800 |
| M20K | 261 | **308** | 358 |

Tens of thousands of ALMs more than here means that a RAM went into registers: search the synthesis report for 276007, 276009 and 276012.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre HeavyUnit_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed; it lists that the baseline is not fetched here and that there is no fit report |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/heavyunit_de10_same.sh` | passed, 164 checks |
| `tb/de25/heavyunit_top.sh` | passed: `de25_top` elaborates with this project's macros and files; no name used early, no undriven or doubly driven net, no loop. 8 controls seen |
| `tb/de25/heavyunit_sdram.sh 12000` | passed: two strict chips, lockstep with the DE10 text at two pad delays, phase sweep, 9 planted faults seen |
| `tb/de25/heavyunit_ram.sh` | passed: the machine's RAMs, the 8051 with its microcode, scores and credits beside their DE10 text, 7 planted faults seen |
| `tb/de25/heavyunit_rotate.sh` | passed: the wrapper, `screen_rotate` and the owner with a DDR stall of 0, 600 and 5,500 clocks in each of 6 frames, three rotations: each pixel once, at its place. 5 planted faults seen, among them the write taken without looking at BUSY and the queue of 64 |
| `tb/de25/heavyunit_emu.sh` | passed, see below |
| `tb/de25/heavyunit_emu.sh --full` | passed: a whole image of 0x2C1000 bytes loaded, every word right, then 12 frames; this board's text alone |
| Quartus, a board, a real game | **not run** |

`heavyunit_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player, in the MRA's order: score entry, saved scores, set number, the ROM from the DDR, DIP switches. The image is made up
(`heavyunit_prog.py`): noise for the graphics and four small programs that use the ROM banks, all RAMs, interrupts, the sound chip and the 8051's commands and answers. It is built with this board's macros and as the DE10 text.
**The CPU buses, the 8051's program counter and ports, the SDRAM requests, the picture at `emu`'s `VGA_*` pins and the sound were alike on every clock** of 11.5 million (12 frames), for each of the four rotations, and the framebuffer's
settings and its words in the DDR, 57,344 a frame, were alike in their order. The saved scores were in the game's RAM, and the score file came back through `hps_io` byte for byte. One wrong program word changes the result.
The comparison loads the first 0x41000 bytes and finds the graphics in the SDRAM; `--full` loads all. Its DDR is never busy for long: that is `heavyunit_rotate.sh`.

The scripts need Verilator 5, Icarus Verilog and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: real ROM sets, the credits' picture, the ROM sent byte by byte, direct video, DDR times of this board.

## Risks and the first board test

1. The fit: M20K, above; the 8051's one-clock paths from its microcode.
2. SDRAM: if a game does not start or its graphics are wrong, try builds at 5 and 9 ns before anything else.
3. The ROM load through the DDR needs a Main that copies an image to the address in the MRA. The user LED stays on if the image was refused.
4. A game with sound beside a DE10. The 8051 reads the controls and coins: test each button and the DIP switches.
5. The picture as it is, turned both ways and at 180 degrees: look for missing dots. Leave each turned for half an hour: a picture that goes black until a reset, with the user LED on, is the error flag under "DDR".
6. Settings and high scores saved, the core loaded again; the credits.

## Upstream's own faults, kept as they are

None found that this port had to work around.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Counted from the first 6000 characters of each file in this board's list, with the `.vh` files they include. `LICENSE` in the folder is the text of GPL **version 2**; the files say "or later", so the whole is GPL 3 or later.

| Licence named in the file | Files |
|---|---|
| GPL 3 or later | 90 |
| GPL 2 or later (`HeavyUnit.sv`) | 1 |
| MIT (`credits/rtl/credits_overlay.sv`) | 1 |
| none | 2 |

Files that name none: `rtl/cpu_vendor/t80/T80s.v` (a translation of T80 by Daniel Wallner, whose own licence is BSD style) and `rtl/cpu_vendor/jt8051/jt8051.vh` (part of Jotego's jt8051, GPL 3 or later).
The DE10's list adds Altera's `rtl/pll/pll_0002.v`.

## Framework requests

None.

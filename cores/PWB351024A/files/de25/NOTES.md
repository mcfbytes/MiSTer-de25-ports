# PWB351024A (The Main Event and Devastators, Konami) on the DE25-Nano: port notes

The core is by **Meathax** (`github.com/meathax/meatsauce`, folder `cores/KonamiPWB351024A`), with parts by the authors named under "Licences". This branch adds the DE25-Nano build; everything new is under `MISTER_DE25`, in `de25/` or in `tb/de25/`, but for one SDRAM fix for both boards.

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 27,076 ALMs, 161 M20K blocks. Games that started and showed the right picture: The Main Event, Devastators. Devastators ran to its ranking and its demo, The Main Event to its ratings and its demo fight. Sound, coin and start were checked only with an earlier build, of 2026-12-29: sound was there; on a pad, coin and start worked in Devastators and the coin in The Main Event. Nothing else was checked on the board.

Base: `bdc608e`, upstream's `cores/KonamiPWB351024A` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one commit. Project: `PWB351024A_DE25`; the DE10 project is `PWB351024A.qsf`.
Marks: READ (in the source), CALCULATED, SIMULATED, EST.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check. That project brings its own `osd.v`, `mcp23009.sv` and `pwb_sys_top.sdc`, made for an older Template: look at them first. The core's own DE10 text is unchanged, token for token, but for one SDRAM fix (`pwb351024a_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: the whole core, `hps_io`, the SDRAM controller, `CLK_VIDEO`, `DDRAM_CLK` | 48 MHz | 48 MHz | 0 ppm |
| `outclk_1` | the SDRAM's clock pin and the register on its data | 48 MHz at 5208 ps | 48 MHz at 5555 ps | 0 ppm |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. The enables of the 6809, the pixels and the sound are upstream's, from this one clock.
- `locked` and `RESET` go through two flops into `clk_sys`, with a false path to the first. The DE10 text uses them asynchronously. The machine starts two clocks later, no more.

## SDRAM

One IS42VM16320G-6 at 1.8 V. JTFRAME's controller (`HF=1`) runs at CL2 with bursts of two words. One fault in it is repaired for this board (below); its steps are upstream's:

| Limit | Chip | Controller at 20.83 ns |
|---|---|---|
| tCK at CL2 | 10 ns or more | 20.83 ns |
| tRCD, tRP | 18 ns | 2 clocks, 41.7 ns |
| tRAS, tRC | 42 ns, 60 ns | 4 clocks, 6 clocks and more |
| tRFC | 80 ns | 11 clocks at the start, 6 and more later; the strict chip is kept |
| Refresh | 8192 in 64 ms | 9 every 3072 clocks (64 us) from a counter of its own, 8.2 needed |
| Start-up | 100 us and 2 refreshes | 208 us, 2 refreshes |

- The word is taken from the pads by a register on the SDRAM's clock (`sdram_sample`), which has no reset and so fits in the I/O cell; `clk_sys` takes it on its next edge, 15.3 ns later. This is upstream's own way.
- **A fault of JTFRAME's bank module, repaired on both boards** (`jtframe_sdram64_bank.v`). When a refresh is overdue (`help`), an idle bank keeps its state. But a request raised one clock before is still granted, so its READ goes
  out with no state behind it and nothing marks the data bus as busy. A second bank that waits for the bus then goes on without a READ of its own and takes the first one's word: a wrong tile or sprite word, once in about
  30,000 reads when all readers ask without a pause (SIMULATED). An idle bank now sends no command under `help`; it asks again after the refresh. The long run is clean with this and fails without it. The text is Chris Watson's fix from `jotego/jtcores` `cb38d5f2f`, that change only.
  The first build had the same logic under `MISTER_DE25`: yosys proves the two equal, so it was not built again.
- `SDRAM_nCS` is low all the time and the framework makes `SDRAM_nCS2` its inverse: the second chip is never selected.
- `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller: a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.

### Phase

`tb/de25/pwb351024a_sdram.sh` sweeps each whole nanosecond against a strict model of the chip (tAC 8, tOH 1.8, setup 1.5, hold 1.0 ns):

| Round trip of the pads | Clean | Wrong words |
|---|---|---|
| 3.9, 6.5 and 9.1 ns | 2 to 20 ns, 5.208 and 5.555 among them | 0 and 1 ns |

The window is this wide because the register on the data runs on the chip's own clock. At 5555 ps the round trip may be 0.2 to 12.6 ns; 13.2 ns fails. With the data taken on `clk_sys` it would end at 7 ns.

5555 ps is what Simpsons, Escape Kids and SPY use with the same way of taking the data. `PWB351024A_DE25.sdc` constrains the 16 data inputs (9.0 and 1.8 ns) and 38 outputs (2.0 and -1.5 ns). The board's traces are in them as 0 to
0.5 ns each way, an **estimate**. If the picture has wrong tiles, change `de25/core_mhz` alone.

### The K051733's path

Devastators' arithmetic chip divides and takes a square root in one block of logic. `pwb_math_timing.sdc` of the DE10 gives its 48 operand registers 4 clocks to the 8 result registers, because an operand is written and
a result taken on the 6809's Q, 8 clocks apart and more. `PWB351024A_DE25.sdc` has the same. If synthesis renamed a register, the log says so and that path stays at one clock, which is safe.

The DE10's other files, `pwb_osd_cdc.sdc`, `pwb_board_io.sdc` and `pwb_sys_top.sdc`, are for its own OSD, HDMI pins and I/O board. This build has the framework's `osd.v` and constraints in their place.

## DDR

One user: `screen_rotate`, for a turned picture. **Devastators is turned as delivered** ("Rotation: Game"). It only writes. `MISTER_DE25_DDRAM_LL` is **set**: with HQ2x this core writes a pixel each 42 ns, and the normal port takes one in some 72 ns. `tb/de25/pwb351024a_rotate.sh` shows both cases.
Upstream's `pwb_ddr_write_fifo` is left out here: this board's `screen_rotate` has a queue of 512 words of its own, and holds a write while the port is busy, which that FIFO would have stored many times.

## RAMs

| RAM | Change under `MISTER_DE25` |
|---|---|
| Main ROM 64 KB, sound ROM 32 KB, sprite zoom table 32768 x 16 | `ramstyle` M20K |
| Work RAM, tile RAMs, sprite RAM, palette, line buffers (`jtframe_dual_ram`) | `de25/rtl/jtframe_de25_dual_ram.v`: a write lands one clock late and is forwarded meanwhile |
| The PCM's and the FM chip's small RAMs (`jtframe_ram`) | the new word on a write |
| Sound CPU's RAM, 1 KB, read without a clock | read with a clock: the address stands 13 clocks and more before the Z80 takes the byte |
| Scores (`dpram_hs`) | the two-port form for the table with two writers |
| Credits' text | `de25/rtl/credits_rom.sv`, a plain array in place of the `altsyncram` |

`de25/jtframe_ram_check.tcl` stops the build after synthesis if one of the two-port RAMs became registers.

**A port that writes.** Upstream's Verilog gives the writing port the old word, but allows Quartus to give the new one (`no_rw_check`). This board's text gives the new word, as a Cyclone V block does with both ports in use.
`tb/de25/pwb351024a_emu.sh` ran the whole machine with each of the two words: 89 signatures of buses, sound and picture, none different. That is a made-up program; a real game may read back in a way it does not.

## Other changes in the text, all under `MISTER_DE25`

- Names used above their declaration are declared first (`profile`, `variant`, `ram_addr`). The unused write ports of the score module's four tables are tied to 0, as are port b of its buffer and a missing address bit of `jtframe_rom_1slot`.

## Menu

"CRT Adjust" with its three settings is out and held off: it is for an analog screen, which this board has not. A value saved on a DE10 has no effect. "Scandoubler Fx", "Rotation" and "Scaling" stay: HDMI shows them.

## ROMs, from the released MRA files

`The Main Event.mra` and `Devastators.mra`, with `The Main Event (4 Players ver. F)`, `The Main Event (2 Players ver. X)`, `Devastators (ver. V)`, `(ver. 2)` and `(ver. X)` as alternatives; rbf `Arcade-PWB351024A`. They work with this core unchanged:

| Index | Contents | Core |
|---|---|---|
| 0 | 0x320000 bytes: main 0x10000, sound 0x8000, tiles 0x100000, objects 0x100000, samples 0x80000 and 0x80000 | the same size; any other lights the user LED |
| 1 | the game: bit 0 The Main Event, bit 1 two players, bit 2 cocktail | the machine waits for it |
| 3 | 24 bytes, the place of the scores (0x415D, 69 bytes; 0x41C4, 46 bytes) | the same |
| 4 | 69 or 46 bytes, the saved scores (nvram) | read and written |

The MRAs' own remark says "Development scaffold ... no playable-core ... claimed".

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads. The loader holds one byte and raises `ioctl_wait`; whole image of 0x320000 bytes loaded through the real player at this gap, every byte compared (SIMULATED, `pwb351024a_emu.sh --full`) |
| `MISTER_DE25_DDRAM_LL` | the turned picture with HQ2x, above |
| `MISTER_FB` | the DE10 project's: the framebuffer of a turned picture |

`MISTER_LW_EVT` is not set: no host uses it.

## Size

First build, 2026-12-29, Quartus Prime Pro 26.3: all of `build.sh`'s checks passed.

| ALMs | M20K | DSP | Setup | Hold |
|---|---|---|---|---|
| 27,122 of 46,800 (58 %) | 161 of 358 | 39 of 188 | 3.112 ns | 0.000 ns |

## Checks

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre PWB351024A_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | passed |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/pwb351024a_de10_same.sh` | passed, 230 checks |
| `tb/de25/pwb351024a_top.sh` | passed; 8 controls seen |
| `tb/de25/pwb351024a_ram.sh` | passed; 4 planted faults seen |
| `tb/de25/pwb351024a_sdram.sh` | passed: 4 ms, pads, phase; 9 planted faults seen, the bank module's own among them |
| `tb/de25/pwb351024a_rotate.sh` | passed; 3 planted faults seen |
| `tb/de25/pwb351024a_emu.sh`, `--full` | passed, below |

`pwb351024a_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player, a strict SDRAM chip and a made-up image. It loads, sends the scores' places and the saved scores, runs 9 million clocks (12 pictures)
and reads the scores back. It is built with this board's macros and as the DE10 text, and runs Devastators turned as delivered and the other way, The Main Event as it is and at 180 degrees. **Buses, sound and picture were alike on every clock**, and so were the words written for the
turned picture. The DE10 build of the bench takes the new word on a writing port, as said under "RAMs". The bank module's fault changed no word in these runs, or the texts would differ. A wrong word in the program changes the signature.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: real ROM sets, the credits' picture, DDR times of this board.

## Risks and the first board test

1. Shadows of sprites first, beside a DE10: they are where the old or the new word could show.
2. Tiles and sprites whole in all scenes, flip screen on and off: the SDRAM phase.
3. Music and samples for ten minutes, beside a DE10.
4. The picture as it is, turned both ways and at 180 degrees, each with HQ2x: look for missing dots.
5. Devastators in play: enemies, shots and distances (the 051733). The Main Event's speech (the 7759) and four players. Pause, service mode, the DIP switches.
6. Scores saved, the core loaded again; the credits.

## Upstream's own faults, kept as they are

The board has an HD6309. The core runs a 6809 in its place and stops on the 6309's own instructions (`pwb_main.sv` says so). The same here.

The fault of the SDRAM's bank module, described under "SDRAM", is repaired in the DE10 text too. JTFRAME has the fix already.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

There is no licence file in the folder. Counted over this board's list and the files it includes:

| Licence named in the file | Files |
|---|---|
| GPL 3 or later | 155 |
| GPL 3 | 1 |
| BSD 3-clause (`rtl/bus/pwb_k051733.sv`) | 1 |
| MIT (`credits_overlay.sv`) | 1 |
| none | 15 |

Files that name none:

- `rtl/bus/pwb351024_mainbus.sv`, `rtl/bus/pwb_watchdog.sv`, `rtl/cpu/pwb_main.sv`, `rtl/sound/pwb_sound.sv`, `rtl/sound/pwb_sound_bus.sv`, `donors/sound/spy/spy_pcm.sv`, `spy_pcm_prefetch.sv`: upstream's own work, by their text.
- `rtl/framework/pwb_emu_body.vh`, `pwb_dip_menu.vh`, `credits/credits_rom.sv`, `credits/credits_layout.vh`: the same; the last two are made by a script.
- `donors/cpu/mc6809i.v`: Greg Miller's 6809, whose own licence is BSD (https://github.com/cavnex/mc6809). The notice has to go with the source and with the binaries: `LICENSES/mc6809-BSD.txt` in [MiSTer-de25-ports](https://github.com/mcfbytes/MiSTer-de25-ports) and `NOTICE-mc6809.txt` in the release.
- `donors/sound/support/T80s.v`: a translation of T80 by Daniel Wallner, whose own licence is BSD style.
- `rtl/framework/osd/osd.v`, `rtl/framework/mcp23009/mcp23009.sv`: MiSTer's, changed, in the DE10's list only.

`pwb_k051733.sv` names `donors/cpu/K051733_LICENSE.txt` for the full BSD notice; that file is not in upstream's folder.

New files are GPL-3.0-or-later. 

## Framework requests

None.

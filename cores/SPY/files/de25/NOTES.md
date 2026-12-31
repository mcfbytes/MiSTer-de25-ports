# SPY (S.P.Y.: Special Project Y, Konami) on the DE25-Nano: port notes

The core is by **Meathax** (`github.com/meathax/meatsauce`, folder `cores/SPY`), with parts by the authors named under "Licences". This branch adds the DE25-Nano build; everything new is under `MISTER_DE25`, in `de25/` or in `tb/de25/`, but for one SDRAM fix for both boards.

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 25,930 ALMs, 217 M20K blocks. Games that started and showed the right picture: S.P.Y. - Special Project Y. Sound, coin and start were checked only with an earlier build, of 2026-12-29: sound was there, and coin and start worked on a pad. Nothing else was checked on the board.

Base: `3463d09`, upstream's `cores/SPY` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one commit. Project: `SPY_DE25`; the DE10 project is `SPY.qsf`.
Marks: READ (in the source), CALCULATED, SIMULATED, EST.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check. The core's own DE10 text is unchanged, token for token, but for one SDRAM fix (`spy_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: the whole core, `hps_io`, the SDRAM controller, `CLK_VIDEO`, `DDRAM_CLK` | 48 MHz | 48 MHz | 0 ppm |
| `outclk_1` | the SDRAM's clock pin and the register on its data | 48 MHz at 5208 ps | 48 MHz at 5555 ps | 0 ppm |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. The enables of the 6809, the 052591, the pixels and the sound are upstream's, from this one clock.
- `locked` and `RESET` go through two flops into `clk_sys`, with a false path to the first. The DE10 text uses them asynchronously. The machine starts two clocks later, no more.

## SDRAM

One IS42VM16320G-6 at 1.8 V. JTFRAME's controller (`HF=1`) runs at CL2 with bursts of two words. One fault in it is repaired for this board (below); its steps are upstream's:

| Limit | Chip | Controller at 20.83 ns |
|---|---|---|
| tCK at CL2 | 10 ns or more | 20.83 ns |
| tRCD, tRP | 18 ns | 2 clocks, 41.7 ns |
| tRAS, tRC | 42 ns, 60 ns | 4 clocks, 6 clocks and more |
| tRFC | 80 ns | 11 clocks at the start, 6 and more later; the strict chip is kept |
| Refresh | 8192 in 64 ms | 9 for each line of 64 us, 8.2 needed |
| Start-up | 100 us and 2 refreshes | 208 us, 2 refreshes |

- The word is taken from the pads by a register on the SDRAM's clock (`sdram_sample`), which has no reset and so fits in the I/O cell; `clk_sys` takes it on its next edge, 15.3 ns later. This is upstream's own way.
- **A fault of JTFRAME's bank module, repaired on both boards** (`jtframe_sdram64_bank.v`). When a refresh is overdue (`help`), an idle bank keeps its state. But a request raised one clock before is still granted, so its READ goes
  out with no state behind it and nothing marks the data bus as busy. A second bank that waits for the bus then goes on without a READ of its own and takes the first one's word: a wrong tile or sprite word, once in about
  30,000 reads when all readers ask without a pause (SIMULATED). An idle bank now sends no command under `help`; it asks again after the refresh. The long run is clean with this and fails without it. The text is Chris Watson's fix from `jotego/jtcores` `cb38d5f2f`, that change only.
  The first build had the same logic under `MISTER_DE25`: yosys proves the two equal, so it was not built again.
- `SDRAM_nCS` is low all the time and the framework makes `SDRAM_nCS2` its inverse: the second chip is never selected.
- `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller: a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.

### Phase

`tb/de25/spy_sdram.sh` sweeps each whole nanosecond against a strict model of the chip (tAC 8, tOH 1.8, setup 1.5, hold 1.0 ns):

| Round trip of the pads | Clean | Wrong words |
|---|---|---|
| 3.9, 6.5 and 9.1 ns | 2 to 20 ns, 5.208 and 5.555 among them | 0 and 1 ns |

The window is this wide because the register on the data runs on the chip's own clock. At 5555 ps the round trip may be 0.2 to 12.6 ns; 13.2 ns fails. With the data taken on `clk_sys` it would end at 7 ns.

5555 ps is what Simpsons and Escape Kids use with the same way of taking the data. `SPY_DE25.sdc` constrains the 16 data inputs (9.0 and 1.8 ns) and 38 outputs (2.0 and -1.5 ns). The board's traces are in them as 0 to
0.5 ns each way, an **estimate**. If the picture has wrong tiles, change `de25/core_mhz` alone.

## DDR

One user: `screen_rotate`, for a turned picture. It only writes. `MISTER_DE25_DDRAM_LL` is **set**: with HQ2x this core writes a pixel each 42 ns, and the normal port takes one in some 72 ns. `tb/de25/spy_rotate.sh` shows both cases.
Upstream's `spy_ddr_write_fifo` is left out here: this board's `screen_rotate` has a queue of 512 words of its own, and holds a write while the port is busy, which that FIFO would have stored many times.

## RAMs

| RAM | Change under `MISTER_DE25` |
|---|---|
| Main ROM 160 KB, sound ROM 32 KB, sprite zoom table 32768 x 16 | `ramstyle` M20K |
| Work RAM, tile RAMs, sprite RAM, palette, line buffers, the 052591's RAM (`jtframe_dual_ram`) | `de25/rtl/jtframe_de25_dual_ram.v`: a write lands one clock late and is forwarded meanwhile |
| The 052591's program (`jtframe_ram`) | the new word on a write |
| Sound CPU's RAM, 2 KB, read without a clock | read with a clock: the address stands 13 clocks and more before the Z80 takes the byte |
| Scores (`dpram_hs`) | the two-port form for the table with two writers |
| Credits' text | `de25/rtl/credits_rom.sv`, a plain array in place of the `altsyncram` |

`de25/jtframe_ram_check.tcl` stops the build after synthesis if one of the two-port RAMs became registers.

**A port that writes.** Upstream's Verilog gives the writing port the old word, but allows Quartus to give the new one (`no_rw_check`). This board's text gives the new word, as a Cyclone V block does with both ports in use.
`tb/de25/spy_emu.sh` ran the whole machine with each of the two words: 104 signatures of buses, sound and picture, none different. That is a made-up program; a real game may read back in a way it does not.

## Other changes in the text, all under `MISTER_DE25`

- Names used above their declaration are declared first (`work_state`, `ram_addr`). The unused write ports of the score module's four tables are tied to 0, as are port b of its buffer and a missing address bit of `jtframe_rom_1slot`.

## Menu

"CRT Adjust" with its three settings and "Direct video180" are out and held off: they are for an analog screen, which this board has not. A value saved on a DE10 has no effect. "Scandoubler Fx", "Rotation" and "Scaling" stay: HDMI shows them.

## ROMs, from the released MRA files

`S.P.Y. - Special Project Y.mra` (setname `spy`) and `S.P.Y. - Special Project Y. (US ver. M).mra`, rbf `Arcade-SPY`. They work with this core unchanged:

| Index | Contents | Core |
|---|---|---|
| 0 | 0x230100 bytes: main 0x28000, tiles 0x80000, objects 0x100000, sound 0x8000, samples 0x80000, PROM 0x100 | the same size; any other is refused and lights the user LED |
| 3 | 32 bytes, the places of the scores (0x9A0, 80 bytes; 0x836, 4 bytes) | the same |
| 4 | 84 bytes, the saved scores (nvram) | read and written |

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads. The loader holds one byte and raises `ioctl_wait`; whole image of 0x230100 bytes loaded through the real player at this gap, every byte compared (SIMULATED, `spy_emu.sh --full`) |
| `MISTER_DE25_DDRAM_LL` | the turned picture with HQ2x, above |
| `MISTER_FB`, `SPY_GAME_STATE`, `SPY_SOUND_INTEGRATED`, `SPY_HISCORE_VALIDATED` | the DE10 project's |

`MISTER_LW_EVT` is not set: no host uses it.

## Size

First build, 2026-12-29, Quartus Prime Pro 26.3: all of `build.sh`'s checks passed.

| ALMs | M20K | DSP | Setup | Hold |
|---|---|---|---|---|
| 25,864 of 46,800 (55 %) | 217 of 358 | 39 of 188 | 3.076 ns | 0.000 ns |

## Checks

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre SPY_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | passed |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/spy_de10_same.sh` | passed, 163 checks |
| `tb/de25/spy_top.sh` | passed; 8 controls seen |
| `tb/de25/spy_ram.sh` | passed; 4 planted faults seen |
| `tb/de25/spy_sdram.sh` | passed: 4 ms, pads, phase; 9 planted faults seen, the bank module's own among them |
| `tb/de25/spy_rotate.sh` | passed; 3 planted faults seen |
| `tb/de25/spy_emu.sh`, `--full` | passed, below |

`spy_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player, a strict SDRAM chip and a made-up image. It loads, sends the scores' places and the saved scores, runs 10.5 million clocks (12 pictures)
and reads the scores back. It is built with this board's macros and as the DE10 text, and runs as it is, turned both ways and at 180 degrees. **Buses, sound and picture were alike on every clock**, and so were the words written for the
turned picture. The DE10 build of the bench takes the new word on a writing port, as said under "RAMs". The bank module's fault changed no word in these runs, or the texts would differ. A wrong word in the program changes the signature.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: real ROM sets, the credits' picture, DDR times of this board.

## Risks and the first board test

1. Shadows of sprites first, beside a DE10: they are where the old or the new word could show.
2. Tiles and sprites whole in all scenes, flip screen on and off: the SDRAM phase.
3. Music and samples for ten minutes, beside a DE10.
4. The picture as it is, turned both ways and at 180 degrees, each with HQ2x: look for missing dots.
5. The 3D driving and shooting stages: the 052591 works there. Pause, service mode, the DIP switches.
6. Scores saved, the core loaded again; the credits.

## Upstream's own faults, kept as they are

The fault of the SDRAM's bank module, described under "SDRAM", is repaired in the DE10 text too. JTFRAME has the fix already.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

There is no licence file in the folder. Counted over this board's list and the files it includes:

| Licence named in the file | Files |
|---|---|
| GPL 3 or later | 87 |
| GPL 3 | 1 |
| MIT (`credits_overlay.sv`) | 1 |
| none | 12 |

Files that name none:

- `rtl/sound/spy_pcm.sv`, `spy_pcm_prefetch.sv`, `spy_sound.sv`, `spy_sound_bus.sv`, `spy_ym_timers.sv`: upstream's own work, by their text.
- `rtl/framework/spy_emu_body.vh`, `spy_dip_menu.vh`, `credits/credits_rom.sv`, `credits/credits_layout.vh`: the same; the last two are made by a script.
- `rtl/vendor/mc6809/mc6809i.v`: Greg Miller's 6809; its BSD licence (https://github.com/cavnex/mc6809) is in `rtl/cpu/spy_cpu.sv`. The notice has to go with the source and with the binaries: `LICENSES/mc6809-BSD.txt` in [MiSTer-de25-ports](https://github.com/mcfbytes/MiSTer-de25-ports) and `NOTICE-mc6809.txt` in the release.
- `rtl/vendor/sound/T80s.v`: a translation of T80 by Daniel Wallner, whose own licence is BSD style.
- `rtl/pll/pll_0002.v`: Altera's generated file, in the DE10's list only.

New files are GPL-3.0-or-later. 

## Framework requests

None.

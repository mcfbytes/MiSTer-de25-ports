# BigFight on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 34,258 ALMs, 306 M20K blocks. Games that started and showed the right picture: Big Fight. Sound is there; coin and start work on a pad. Nothing else was checked on the board.

The core plays Big Fight - Big Trouble In The Atlantic Ocean (Tatsumi, 1992) and is by **Meathax**. Its text also holds a mode for Cycle Warriors, which the released MRA does not choose.

Base: `8c87a48`, upstream's `cores/BigFight` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `BigFight_DE25`; the DE10 project is `platform/BigFight.qsf`. Marks: READ (in the source), CALCULATED, SIMULATED, EST, COMPILE (from a fit).

The DE10 project keeps its own framework files in `platform/sys`; the import and the port do not touch them, so nothing is owed on the DE10. Every change to the core's text stands under
`MISTER_DE25`, and `tb/de25/bigfight_de10_same.sh` shows that the DE10 text is the same, token for token.

**The core brings its own `ascal.vhd`** (`platform/sys/ascal.vhd`); this build uses the framework's. Upstream's copy differs from the Template's in two comparisons, rewritten so that Quartus 17 meets
timing; both forms give the same result for every value of the counters (READ). So no picture is lost by it.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: CPUs, video, sound, `hps_io`, the SDRAM controller, `CLK_VIDEO`, `DDRAM_CLK` | 50 MHz | 50 MHz | 0 ppm |
| `outclk_1` | the SDRAM's clock pin only | `clk_sys` inverted | 50 MHz at 10000 ps | 0 ppm |
| `outclk_2` | samples the SDRAM's data pins only | `clk_sys`'s falling edge | 50 MHz at 10000 ps | 0 ppm |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16.
- The pixel enable is upstream's, one clock in eight: 6.25 MHz, 400 x 261, 59.866 Hz.
- `locked` goes through upstream's two flops (`lock_sys`); `BigFight_DE25.sdc` cuts the path to the first.

## SDRAM

The board's chips are IS42VM16320G-6 at 1.8 V. The controller's own steps (CL2, burst 4, one transaction at a time) meet them at 20 ns a clock, so no wait was added:

| Limit | Chip | Controller |
|---|---|---|
| tRCD | 18 ns | 2 clocks, 40 ns |
| READ with auto precharge to the next ACTIVE | 4 clocks + 18 ns | 7 clocks |
| WRITE with auto precharge to the next ACTIVE (tWR + tRP) | 33 ns | 5 clocks, 100 ns |
| tRFC | 80 ns | 6 clocks, 120 ns |
| Refresh, on average | 7.81 us | 7.6 us |
| Start-up | 200 us, 8 refreshes | upstream 102 us and 2 refreshes; **here 204.8 us and 8**, chip after chip |
| CAS latency 2 | tCK 10 ns or more | 20 ns |

The DE10 text samples the data pins on the falling edge of `clk_sys`. Here `outclk_2` rises at that moment, so the word arrives at the same time and the rest of the pipeline is upstream's. The register is a plain
one, without reset or enable, as an I/O cell wants it. The data bus has one data and one enable register a pin, both loaded on every clock (warning 14996).

### Phase

`tb/de25/bigfight_sdram.sh` sweeps both phases in whole nanoseconds, at two sets of pad delays: 0.2 ns of clock-out plus data-in with no command skew, and 4.2 ns with 1.1 ns.

| Clock out + data in, command skew | Clock pin's phase that passes | Sampling phase that passes (SIMULATED) |
|---|---|---|
| 0.2 ns, 0 | 8 to 19 ns | 0 to 12 ns |
| 4.2 ns, 1.1 ns | 4 to 17 ns | 3 to 16 ns |

CALCULATED: the word is on the pins from 20 + phase + 8 ns to 40 + phase + 1.8 ns, the pads take it at 50 ns. `BigFight_DE25.sdc` constrains the pins, so the timing report covers the phase; the chips are
soldered to the board and nothing gives the trace lengths, so 0 to 0.5 ns each way is an **estimate**. If a build fails there, change `de25/core_mhz` alone.

The DE10's `BigFight.sdc` also restores the single-cycle check on a few counters of its `sys/osd.v`. That concerns upstream's own framework files; it is not carried over.

## DDR

One user, the turned picture (`bigfight_screen_rotate`, upstream's own), which only writes. The ROM comes byte by byte over the link into the SDRAM, not through the DDR.
A full queue loses the frame, and the last good one is shown again. With HQ2x the picture turned makes a pixel each 40 ns, and the framework's normal port takes 72 ns for a write, so
`MISTER_DE25_DDRAM_LL=1` is set (29 to 42 ns). The queue is 1024 pixels long here, 256 on the DE10; it sits in a block RAM that is read one clock ahead, and gives the same word on the same clock.
`de25/sdc_messages.allow` takes two timing messages about the read queues, which synthesis removes because nobody reads.

## RAMs

All in `de25/rtl/bigfight_ram_a5.sv`; Agilex 5 has neither the Cyclone V's `altsyncram` modes nor its MLAB primitive in these forms.

| RAM | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| Work RAM, eight banks (`bigfight_work_ram_plane`) | an inferred true dual-port RAM, both read enables outside the array | **148** |
| ROM caches' data | `ramstyle` | 32 |
| Line buffers with byte enables (tiles, sprites) | an inferred simple dual-port RAM | 24 |
| Command lists, palette, sound RAM, filter table, CRT width, microcode | `ramstyle` where it names M10K | 40 |
| Scores | the same true dual-port RAM | 6 |
| Turned picture's queue | block RAM, see above | 2 |
| Cache tags and small tables (`bigfight_mlab_dp`) | MLABs in rows of 32 words | 0 |

- A port that never writes makes Quartus build a second copy of the whole RAM. A register that is always 0 and must be kept (`never`) stands in its write enable, so that the work RAM stays one copy. The fit report shows it (COMPILE).
- The scores' RAMs: a read of a word that the other port writes on the same clock gives the **new** word, the old one on the DE10. No state of the score machine does both at once (READ).
- With `BIGFIGHT_RAM_X` a simulated RAM gives a wrong word where the block RAM leaves a read undefined.

## Other changes in the text, all under `MISTER_DE25`

- `fx68k.sv` declares `Irc` as `logic`: only a submodule's port drives it, and Quartus Prime Pro refuses a `reg` there (Error 13458). The two microcode files are found beside the source.
- `fx68k.sv`'s three structs are `packed`: their fields are driven by different blocks, and tools differ about that for unpacked ones. The fields are only used by name. `dbgPc`, which nobody reads, is 0 instead of open.
- `bigfight_rom_cache64.sv` and `bigfight_rom_arb64.sv` give three local variables a value in the arms that do not use them, so that no latch can come of them.
- `BigFight.sv` declares `rotated_90` before its first use and takes the framework's `emu_ports.vh`; upstream's text would find the one in `platform/sys`.

## Menu

"CRT H-Position" and "CRT V-Position" are out and held at 0: they move the syncs of an analog picture, which this board has not. "CRT H-Size" stays: it changes the pixels that HDMI shows.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads. The loader holds one word and takes some 5 clocks for it, more when a refresh comes between |
| `MISTER_DE25_DDRAM_LL` | see "DDR" |
| `MISTER_FB`, `BIGFIGHT_CPU_RECOVERY`, `BIGFIGHT_EMPTY_E0` | the DE10 project's |

One more line in the qsf: `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller, because a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.
The DE10 project's `MAX_FANOUT` and DSP settings only help its fit and are not carried over.

## The released MRA

`Big Fight Big Trouble In The Atlantic Ocean.mra`, set `bigfight`. Its indexes are the ones that this core reads (READ):

| Index | Bytes | Use |
|---|---|---|
| 0 | 0x800000 | the image: tiles, Z80 at 0x080000, samples at 0x090000, sprites at 0x100000 and 0x300000, main CPU at 0x500000, second CPU at 0x700000 |
| 3 | 24 | where the high scores lie |
| 4 | 58 | the saved scores |
| 254 | 3 | the switches |

Index 1 chooses Cycle Warriors; this MRA has none.

## Size and timing (COMPILE)

| | Whole image | Device |
|---|---|---|
| ALMs | 34,258 (73 %) | 46,800 |
| M20K | 306 (85 %) | 358 |
| DSP | 78 | 188 |

Worst setup slack 0.141 ns, in the framework's HDMI output; the core's clock has 2.737 ns. Worst hold slack 0.000 ns, on the board's 50 MHz clock. SDRAM pins: setup 6.9 ns and hold 5.5 ns for what the chip takes, 6.7 and 3.3 ns for
its data. Those registers sit in the pads. All sixteen planes of the work RAM are one true dual-port copy.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre`, `lint-a5.sh --strict`, `tb/de25/static.sh` | passed |
| `tb/de25/bigfight_de10_same.sh` | passed: the DE10 text is upstream's, token for token |
| `tb/de25/bigfight_top.sh` | passed: `de25_top` elaborates with this project's macros and files; no name used early, no undriven or doubly driven net, no loop, no missing input. 8 controls seen |
| `tb/de25/bigfight_sdram.sh` | passed: two strict chips, lockstep with the DE10 text, 100,000 requests at each of two pad delays, both sweeps, 10 planted faults seen |
| `tb/de25/bigfight_ram.sh` | passed: every changed RAM module beside its DE10 text, 6 planted faults seen |
| `tb/de25/bigfight_rotate.sh` | passed: 8 rates, the queue like the DE10 text's on every clock; 3 planted faults and a slow port seen |
| `tb/de25/bigfight_emu.sh` | passed, see below |
| Quartus Prime Pro 26.3 | built, timing met, see "Size and timing" |
| A board, a real game | **not run** |

`bigfight_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player: 64 KB of an image, the score entry, saved scores and switches, then small programs for both 68000s and the Z80
that use ROM, work RAM, tile maps, palette, eight sprites, the other CPU's RAM and both sound chips. It is built with this board's macros and as the DE10 text. **The CPUs' bus, the ROM requests, the core's own picture, the sound and the
final picture at `emu`'s `VGA_*` pins are alike on every clock**, once plain and once turned with HQ2x. No line was drawn late, and no word came while the loader held one: that covers `FIO_GAP=7` with `WAIT` (a player that ignores `WAIT` loses words).
For that the DE10 build takes copies of three files that Verilator cannot read as they are (`sys/video_mixer.sv`, `fx68k.sv`, `bigfight_sdram_ctrl.sv`); the script says what it changes in them.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: the real ROM set, Cycle Warriors, controls, the whole 8 MB through the loader (`bigfight_emu.sh --full` would), DDR times of this board.

## Risks and the first board test

1. The game starts at all: that proves the SDRAM's phase. If not, or with wrong graphics, look at the timing report's `SDRAM_CLK` part first, then try other phases.
2. The user LED must be off while the game runs: it shows a late line, a lost byte or a memory fault.
3. Attract mode and a road scene with sound, beside a DE10; four players.
4. The picture turned by 90 degrees and by 180, with HQ2x: a frame that stands still means a full queue.
5. "CRT H-Size" at each value; scores saved with "Autosave Scores" and the core loaded again; reset from the menu.

## Upstream's own faults, kept as they are

None found that this port had to work around. `platform/rtl/pll*` (20 MHz) is not used by the core on either board.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

The author is **Meathax**: the core comes from `meathax/meatsauce`, folder `cores/BigFight`. The author's names, headers and credits are unchanged, and so is every file under `donors/`.
Files written for this port are GPL-3.0-or-later. `COPYING.GPL3` is the text of the GPL 3, `platform/LICENSE` that of the GPL 2, `platform/rtl/fx68k/LICENSE` fx68k's own,
and the donors' folders have theirs. The folder names no licence for itself as a whole.

39 of the 95 files name no licence, most of them the core's own; and files under GPL-3.0-only stand beside others under the GPL 2 or later.

Counted from the first 6000 characters of each of the core's listed files:

| Licence named in the file | Files |
|---|---|
| Altera | 1 |
| none | 39 |
| GPL-3.0-or-later | 36 |
| MIT | 6 |
| GPL-2.0-or-later | 2 |
| GPL-3.0 | 10 |
| GPL (version not read) | 1 |

Files that name none:

- `platform/rtl/pll/pll_0002.v`
- `donors/Asylum-TV80-CE/tv80s_ce.v`
- `platform/rtl/fx68k/fx68k.sv`
- `platform/rtl/fx68k/fx68kAlu.sv`
- `platform/rtl/fx68k/uaddrPla.sv`
- `rtl/bigfight_cpu_pair.sv`
- `rtl/bigfight_device_bus.sv`
- `rtl/bigfight_io.sv`
- `rtl/bigfight_cxd1095.sv`
- `rtl/bigfight_registers.sv`
- `rtl/bigfight_raster.sv`
- `rtl/bigfight_irq.sv`
- `rtl/bigfight_board.sv`
- `rtl/bigfight_sound_mix.sv`
- `rtl/bigfight_audio_coeffs.sv`
- `rtl/bigfight_audio_resample.sv`
- `rtl/bigfight_sound_ram.sv`
- `rtl/bigfight_sound.sv`
- `rtl/bigfight_machine.sv`
- `rtl/bigfight_work_ram.sv`
- `rtl/bigfight_program_rom.sv`
- `rtl/bigfight_ram_machine.sv`
- `rtl/bigfight_cpu_recovery.sv`
- `rtl/bigfight_tile_math.sv`
- `rtl/bigfight_tile_scanline.sv`
- `rtl/bigfight_pixel_mixer.sv`
- `rtl/bigfight_palette_rgb.sv`
- `rtl/bigfight_video_line.sv`
- `rtl/bigfight_video_tables.sv`
- `rtl/bigfight_video_producer.sv`
- `rtl/bigfight_video_pixel_fetch.sv`
- `rtl/bigfight_video_vram_arb.sv`
- `rtl/bigfight_video_pipeline.sv`
- `rtl/bigfight_video_machine.sv`
- `rtl/bigfight_frame_prepare.sv`
- `rtl/bigfight_video_scanout.sv`
- `rtl/bigfight_game.sv`
- `rtl/bigfight_empty_snapshot_proof.sv`
- `platform/bigfight_pll.v`

## Framework requests

None.

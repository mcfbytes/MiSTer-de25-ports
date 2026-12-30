# TaitoZ on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 36,788 ALMs, 279 M20K blocks. Games that started and showed the right picture: Battle Shark (World), Double Axle (US, Rev 1), Racing Beat (World), Special Criminal Investigation (World set 1). Special Criminal Investigation shows large square dots at one moment, perhaps a fade; to be looked at again. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made. Every size figure is an estimate.
Marks: READ (in the source), CALCULATED, SIMULATED, EST.

Base: `5d4ac33`, upstream's `MiSTer-devel/Arcade-TaitoZ_MiSTer`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one commit.
Project: `TaitoZ_DE25`; the DE10 project is `Arcade-TaitoZ.qsf` (revision in `de25/de10_revision`).

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and
a DE10 board check. The core's own DE10 text is unchanged, token for token (`tb/de25/taitoz_de10_same.sh`).

As upstream says (`Readme.md`), the core is work in progress: four of the ten games are supported and have MRAs.

**Submodules.** Upstream has no git submodule at this commit: `rtl/jt12` and `sim/imgui` are ordinary files of the repository, and every file of
upstream's `5d4ac33` outside `sys/` is in the base commit. The import's `differs from master` lines were the check's own fault: it compared a
symbolic link with the file behind it, and `sim/imgui/.gitattributes` checks some files out with CRLF. The check compares git's content now.

## Clocks

`de25/core_up` (the core's PLL cascaded from `pll_up` on BF23; no core clock comes from the trimmable V16):

| Output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | SDRAM controller | 106.744 MHz | 106.743994 MHz | -0.055 ppm |
| `outclk_1` | `clk_sys`, video, DDR port | 53.372 MHz | 53.371997 MHz | -0.055 ppm |
| `outclk_2` | the SDRAM's clock pin | inverted `outclk_0` (`altddio_out`) | `outclk_0` + 6533 ps | -0.055 ppm |

The core makes no clock from a register: its enables are upstream's (READ).

## SDRAM

IS42VM16320G-6, 1.8 V, two chips; the core's SDRAM regions end below 32 MB, so only the first holds data. 9.368 ns a clock, CL3, burst 4.

| Limit | Chip | DE10 text | Here |
|---|---|---|---|
| tRCD | 18 ns | 2 clocks | 2 clocks (read), 3 (write) |
| READ with auto precharge to the next ACTIVE | BL + tRP | 6 clocks after READ | unchanged |
| tRAS at a WRITE's auto precharge | 42 ns | 37.5 ns | 46.8 ns |
| WRITE to the next ACTIVE (tDAL 30, tRC 60) | | 3 clocks after WRITE, 5 after ACTIVE | 5 and 8 |
| tRFC | 80 ns | 7 clocks (65.6 ns), 8 at start-up | 10, 12 at start-up |
| Start-up | 200 us, 8 refreshes | 113 us, 2 a chip | 206 us, 8 a chip |

**What the core sees.** A read takes the same clocks from ACTIVE to its ack on each channel as on the DE10 (SIMULATED: 10, 7, 10, 10; channel 1
reads four words here). A request
that arrives during a refresh now waits up to 3 clocks (28 ns) longer. A write (the ROM load only) takes 3 clocks more. The start is 93 us later.

The data bus is one output register, loaded on every clock, and one enable register that lasts one clock longer than its WRITE. `ALLOW_SYNCH_CTRL_USAGE OFF` is set on the controller.

### Phase

**Phase.** The clock pin is 6533 ps (251 degrees) behind the controller's clock; it was 7493 ps in this port's first text. Reading wants it early
(2T - phase >= tAC + clock out + data in), holding a command wants T - phase >= 1 ns plus the skew. What the pads take was read from the timing
reports of eleven finished ports on this board: clock out + data in 1.6 to 4.3 ns, the command pins up to 0.9 ns behind the clock pin, an estimated
1.4 ns ahead of it at most, and the pads' release about 3 ns ahead. So the word stays driven one clock longer than its WRITE (`dq_keep`), and the
phase is about T - 3 ns, T being 9.37 ns. SIMULATED on the strict chip, `tb/de25/taitoz_sdram.sh`:

| Clock out + data in | Pins behind the clock pin | Clock pin behind the pins | Phases that pass |
|---|---|---|---|
| 0.2 ns | 0.0 ns | 0.0 ns | 7 to 8.5 ns |
| 1.6 ns | 0.0 ns | 0.0 ns | 5.5 to 8.5 ns |
| 4.3 ns | 1.1 ns | 0.0 ns | 3 to 8.5 ns |
| 1.6 ns | 0.0 ns | 1.4 ns | 5.5 to 7 ns |
| 4.3 ns | 0.0 ns | 1.4 ns | 3 to 7 ns |

The first row is only swept: no fit on this board was that fast. `TaitoZ_DE25.sdc` constrains the pins (0 to 0.5 ns of trace each way is an
estimate) with one clock more of hold for the output enable. Quartus has not read it: in the first build, see that the report covers `SDRAM_*`,
that no critical warning names this file, and that the data and enable registers sit in the pads. A board trial is owed.

## DDR

The HPS DDR (`DDRAM`, `MISTER_DE25_DDRAM_LL`) holds the sprite graphics, sprite map and zoom ROMs, the two sprite frame buffers and the savestates;
the ROM image passes through it at load. Addresses `0x3000_0000` to `0x3FFF_FFFF`, inside the framework's window. Road, tiles, sound and both CPUs'
ROMs are in SDRAM.

**The sprite engine reads in real time** (`rtl/sprite_draw.sv`). Sprites wait in a 512-entry FIFO, and a list must be drawn before its buffer is
shown. The sprite chip's own rate bounds a list (`rtl/tc0370mso.sv`, READ): 43 readings a line, one reading for each line of a sprite's height (at
least 4), at most 512 sprites. A list has two frames (1,777,000 `clk_sys` clocks; less about 6 lines) in Special Criminal Investigation, Double
Axle and Racing Beat, and one frame in Battle Shark (888,700; about 872,000 from the list's start to the buffer swap, CALCULATED).

On the DE10 text the engine reads the 2 or 4 chunks of a sprite's row one after another and waits out the DDR's answer each time. At this board's
answer (404 ns against 172) Battle Shark's fullest list would be late. Under `MISTER_DE25` `rtl/sprite_draw.sv` asks for a row's chunks in one go and takes
the words in the same order; `ddr_ll` queues 8 reads. A reset still waits until every word asked for has come.

`tb/de25/taitoz_sprites.sh` runs the engine alone on the fullest lists, the picture's line reads and clears going on beside it (SIMULATED). Every
sprite is 64 pixels wide and on screen. The port answers a read's first word after a fixed time and then gives a word a clock, with 4 clocks lost
between two queued reads. Clocks for the whole list:

| List: sprites x lines | DE10 (read 9 clocks) | DE10 text, read 22 | this port, read 22 (`ddr_ll`) | this port, read 33 | time it has |
|---|---|---|---|---|---|
| 348 x 64 (30 Hz games) | 916,650 | 1,076,519 | 890,960 | 930,310 | 1,742,000 |
| 512 x 43 (30 Hz games) | 1,022,664 | 1,259,068 | 985,798 | 1,041,540 | 1,742,000 |
| 172 x 64 (Battle Shark) | 454,921 | 534,019 | 442,207 | 461,875 | 872,000 |
| 512 x 21 (Battle Shark) | 684,972 | 915,649, late | 645,739 | 701,495 | 872,000 |

- Every list is drawn sooner than on the DE10, and still in time with a read half as slow again.
- The picture is the same: 400 random sprites (zoom, flips, both widths) leave the DE10 text's frame buffer at four sets of DDR times.
- Not in the model: the scaler and audio on the same port, a refresh of the DDR, a savestate.

## RAMs

| RAM | Under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| 68000 work, shared, sprite, tile, road and colour RAMs (`m68k_ram`) | two byte arrays each, inferred | 130 |
| Sound ROM (128 KB) and sound RAM (`singleport_ram`) | inferred | 68 |
| Line buffers, rotation queue, small FIFOs (`dualport_ram_unreg`), the sprite FIFO | the framework's `a5_tdp`, inferred | 15 |

- The DE10's `altsyncram` leaves a read during a write `DONT_CARE`. Here each RAM does what the text's own `VERILATOR` model does: `m68k_ram` gives
  the new byte, `singleport_ram` the old word. On TaitoF2, with the same file, the old word in
  `m68k_ram` changed pixels of the picture (SIMULATED), so something reads in such a clock. What a Cyclone V gives there is not known; a board comparison is the test.
- The inferred byte arrays and `a5_tdp` have not been through Quartus. Look in the map report that none became registers.

## Size (EST)

M20K: about 215 for the core's RAMs and about 60 for the framework, so **about 275 of 358**. ALMs: **no figure**. There is no DE10 fit report in the
repository. Two 68000s, the Z80, the YM2610, the Taito chips, the sprite engine and the savestate logic come on top of the framework's 12K to 13K.
Fit is the first risk.

## Other changes in the text, all under `MISTER_DE25`

- Names used before their declaration are declared first. Some were silent: `op_result_hd` in `rtl/jt10_auto_ss.sv` (a generate block would have made
  its own 1-bit net, cutting the FM sum) and savestate nets in the same file. `rtl/jt10_auto_ss.sv` and `rtl/tv80_auto_ss.sv` are generated files:
  a new run of the generator loses this.
- Every file that uses `system_consts` imports it itself. Outputs that a block assigns are `output reg`.
- Nets nothing drives get the 0 they have on the DE10 (`mame_p*` bits, `LED_USER`, `FB_FORCE_BLANK`, unused chip pins, `ioctl_upload_index`).
- `rtl/fx68k`: `Irc` is `logic` (13458). `savestate_ui.sv`: `alt` is declared at module scope. `bg_prio_dot` has a default. These change no value.
- **SDRAM:** channel 1 reads four words, as in the DE10 text.
- **DDR load length:** this framework's `hps_io` adds one to the address at the end of a download without data, so the loader takes `ioctl_addr - 1`.

## Menu

"Consumer CRT Sync", "Analog Video H-Pos" and "V-Pos" are out; their values are held at the defaults, so a value saved on a DE10 cannot act.
Everything else is kept, "Scandoubler Fx", "Scale" and "Orientation" included.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD rows and downloads; the ROM comes through the DDR, so the slower gap costs little |
| `MISTER_DE25_DDRAM_LL` | the sprite engine (see "DDR") |
| `MISTER_DE25_UP` | the cascade of `de25/core_up` |
| `MISTER_FB`, `USE_AUTO_SS` | the DE10 project's |

`MISTER_LW_EVT` is not set. The DE10 project's one SDC, `Arcade-TaitoZ.sdc` (two multicycles of the audio filters), is ported in `TaitoZ_DE25.sdc` (`de25/sdc_disposition`);
it warns if Quartus finds no such registers.

## ROM

The 15 `.mra` files under `releases/` load index 0 at `0x30000000`; 11 also have index 1 (the gear indicator's images, streamed). Index 0 goes to the
DDR and the core copies it out: two bytes of board configuration, then for each region one byte of region number, three of length, and the data.
Lengths go from 5,835,050 to 9,373,998 bytes, below `ioctl_addr`'s 32 MB. The region order differs by game; the loader reads the numbers. DIP
switches: index 254 (Main, from `<switches>`).

## Checks

| Check | Result |
|---|---|
| `md-import.py check` (framework files, `static.sh`, `de10_same`, `port-check.py --pre`, `lint-a5.sh --strict`) | passed |
| `md-import.py elab` | 0 findings |
| `tb/de25/taitoz_top.sh` | passed: `de25_top` elaborates with the project's macros and files; controls seen |
| `tb/de25/taitoz_sdram.sh` | passed: strict chips, four sets of pad delays, the DE10 text's latencies, 9 planted faults seen |
| `tb/de25/taitoz_ram.sh` | passed: the three RAMs beside the text's model, 3 faults seen |
| `tb/de25/taitoz_emu.sh 8000000` | passed: the game module beside its DE10 text, 9 frames, equal hashes of CPU buses, picture, sound, SDRAM requests, DDR writes |
| `tb/de25/taitoz_sprites.sh` | passed: the DE10 text's frame buffer, the fullest lists in time, 1 planted fault seen |
| the top with the real `hps_io` (load through the DDR, menu, video path) beside the DE10 text | **not run** |
| review by another model | **not done** |
| Quartus, a board, a real game | **not run** |

`taitoz_emu.sh` runs a small program of this port's own on Special Criminal Investigation's address map: no game code, no sound commands, no savestate.

## First board test

1. Special Criminal Investigation and Double Axle: load, picture, sprites, road, sound (FM and samples), steering and gears.
2. Battle Shark, its busiest scenes: sprites that drop out or flicker would mean the DDR is slower than the model.
3. Racing Beat (4 MB sprite graphics); savestate save and load.

## Upstream's own faults, kept as they are

- `rtl/sdram.sv`: the DE10 text breaks this chip's tRFC, tRAS (writes) and start-up times; corrected here only.
- A symbolic link in `rtl/jt12/jt49/lab/kicad` points to nothing.

## Licences

`LICENSE` is GPL-2.0, `COPYING.GPL3` came with the framework, `rtl/jt12/LICENSE` and `rtl/fx68k/LICENSE` are GPL-3.0. The core's listed files, by what
each file itself says (read whole):

| In the file | Files |
|---|---|
| GPL-2.0-or-later | `Arcade-TaitoZ.sv`, `rtl/ram.sv`, `rtl/rom_loader.sv`, `rtl/mame_keys.sv` |
| GPL-3.0-or-later | `rtl/pause.sv`, `rtl/sdram.sv`, `rtl/jtframe_resync.v` |
| no licence named | the other 37, among them `rtl/TaitoZ.sv`, `rtl/sprite_draw.sv`, every `rtl/tc*.sv`, `rtl/fx68k/hdl/*` with its two `.mem` tables (the folder has a licence), `rtl/jt10_auto_ss.sv`, `rtl/tv80_auto_ss.sv` |

## Framework requests

None.

# TaitoF2 on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 34,891 ALMs, 330 M20K blocks. Games that started and showed the right picture: Ah Eikou no Koshien (Japan), Cameltry (World, YM2610), Crayon Shinchan Orato Asobo (Japan), Dead Connection (World), Dino Rex (World), Don Doko Don (World, rev 1), Drift Out (Europe), Euro Champ '92 (World), Final Blow (World), Football Champ - Euro Football Champ (World), Growl (World, Rev 1), Gun & Frontier (World), Liquid Kids (World), Mega Blast (World), Metal Black (World), PuLiRuLa (World, dual PCB), Quiz Chikyu Bouei Gun (Japan), Quiz Crayon Shinchan (Japan), Quiz H.Q. (Japan), Quiz Jinsei Gekijoh (Japan), Quiz Quest - Hime to Yuusha no Monogatari (Japan), Quiz Torimonochou (Japan), Solitary Fighter (World), Super Space Invaders '91 (World, revised code, Rev 1), The Ninja Kids (World), Thunder Fox (World, rev 1). Metal Black shows a green shape at one moment of the demo; to be looked at again. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made. Every size figure is an estimate.
Marks: READ (in the source), CALCULATED, SIMULATED, EST.

Base: `9438df9`, upstream's `MiSTer-devel/Arcade-TaitoF2_MiSTer`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one commit.
Project: `TaitoF2_DE25`; the DE10 project is `Arcade-TaitoF2.qsf` (revision in `de25/de10_revision`).

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and
a DE10 board check. Upstream's `sys/iir_filter.v` differed only in two lint comments; nothing was carried over.
The core's own DE10 text is unchanged, token for token (`tb/de25/taitof2_de10_same.sh`).

**Submodules.** Upstream has no git submodule at this commit: `rtl/jt12` and `sim/imgui` are ordinary files of the repository, and every file of
upstream's `9438df9` outside `sys/` is in the base commit. The import's `differs from master` lines were the check's own fault: it compared a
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

IS42VM16320G-6, 1.8 V, two chips; the core's image ends below 64 MB, so only the first holds data. 9.368 ns a clock, CL3, burst 4.

| Limit | Chip | DE10 text | Here |
|---|---|---|---|
| tRCD | 18 ns | 2 clocks | 2 clocks (read), 3 (write) |
| READ with auto precharge to the next ACTIVE | BL + tRP | 6 clocks after READ | unchanged |
| tRAS at a WRITE's auto precharge | 42 ns | 37.5 ns | 46.8 ns |
| WRITE to the next ACTIVE (tDAL 30, tRC 60) | | 3 clocks after WRITE, 5 after ACTIVE | 5 and 8 |
| tRFC | 80 ns | 7 clocks (65.6 ns), 8 at start-up | 10, 12 at start-up |
| Start-up | 200 us, 8 refreshes | 113 us, 2 a chip | 206 us, 8 a chip |

**What the core sees.** A read takes the same clocks from ACTIVE to its ack on each channel as on the DE10 (SIMULATED: 8, 7, 10, 10). A request
that arrives during a refresh now waits up to 3 clocks (28 ns) longer. A write (the ROM load only) takes 3 clocks more. The start is 93 us later.

The data bus is one output register, loaded on every clock, and one enable register that lasts one clock longer than its WRITE. `ALLOW_SYNCH_CTRL_USAGE OFF` is set on the controller.

### Phase

**Phase.** The clock pin is 6533 ps (251 degrees) behind the controller's clock; it was 7493 ps in this port's first text. Reading wants it early
(2T - phase >= tAC + clock out + data in), holding a command wants T - phase >= 1 ns plus the skew. What the pads take was read from the timing
reports of eleven finished ports on this board: clock out + data in 1.6 to 4.3 ns, the command pins up to 0.9 ns behind the clock pin, an estimated
1.4 ns ahead of it at most, and the pads' release about 3 ns ahead. So the word stays driven one clock longer than its WRITE (`dq_keep`), and the
phase is about T - 3 ns, T being 9.37 ns. SIMULATED on the strict chip, `tb/de25/taitof2_sdram.sh`:

| Clock out + data in | Pins behind the clock pin | Clock pin behind the pins | Phases that pass |
|---|---|---|---|
| 0.2 ns | 0.0 ns | 0.0 ns | 7 to 8.5 ns |
| 1.6 ns | 0.0 ns | 0.0 ns | 5.5 to 8.5 ns |
| 4.3 ns | 1.1 ns | 0.0 ns | 3 to 8.5 ns |
| 1.6 ns | 0.0 ns | 1.4 ns | 5.5 to 7 ns |
| 4.3 ns | 0.0 ns | 1.4 ns | 3 to 7 ns |

The first row is only swept: no fit on this board was that fast. `TaitoF2_DE25.sdc` constrains the pins (0 to 0.5 ns of trace each way is an
estimate) with one clock more of hold for the output enable. Quartus has not read it: in the first build, see that the report covers `SDRAM_*`,
that no critical warning names this file, and that the data and enable registers sit in the pads. A board trial is owed.

## DDR

The HPS DDR (`DDRAM`, `MISTER_DE25_DDRAM_LL`) holds the sprite graphics, the sprite engine's two frame buffers, the turned picture and the
savestates; the ROM image passes through it at load. Addresses `0x3000_0000` to `0x3FFF_FFFF`, inside the framework's window.

**The sprite engine reads in real time** (`rtl/tc0200obj.sv`). Its list has 835 entries; entry `i` may start no earlier than `i` x 256 cycles of the
13.3 MHz enable, a slot of 1024 `clk_sys` clocks (19.19 us). For each drawn entry it reads one tile (16 beats at 4 bpp, 32 at 6 bpp) and writes
up to 80 single words with byte enables. A late entry delays only those after it, until a skipped or short one. SIMULATED with the whole game module
and a simple port model (a fixed time to a read's first word, then one word a clock; a gap after each write), all entries drawn 16x16 at 4 bpp:

| Port: read, write (clocks of 18.7 ns) | like | longest entry | slot |
|---|---|---|---|
| 9, 1 | the DE10 (172 ns, 16.5 ns) | 553 clocks | 1024 |
| 22, 0 | this board, `ddr_ll` (404 ns, 16 ns) | 579 | 1024 |
| 25, 4 | this board, plain port (457 ns, 72 ns) | 738 | 1024 |
| 40, 4 | 750 ns a read | 768 | 1024 |
| 80, 8 | 1.5 us a read | 1160 | **over** |

At 6 bpp a tile read is 16 beats longer (CALCULATED). The list ended 886,956 clocks after its DMA in every run; a frame is 888,700.
**Not in the model:** the scaler and audio on the same port, a refresh of the DDR, `ddr_ll`'s own queueing. On a board, watch for sprites that
flicker or vanish in crowded scenes.

**The line read** of the sprite frame buffer is 128 words in a line of 3,391 clocks; it waits at most for one entry of the engine (CALCULATED).

**The turned picture** goes through the core's own queue of 1024 words (`rtl/video_path.sv`), which ignores `BUSY` as on the DE10. With `ddr_ll` a
write takes one clock and a pixel arrives every two clocks at most (HQ2x), so the queue drains; while the engine holds the port for one entry
(up to about 600 clocks) about 300 words gather (CALCULATED). **Not simulated.**

## RAMs

| RAM | Under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| 68000 work, sprite, two tile, pivot and colour RAMs (`m68k_ram`) | two byte arrays each, inferred | 150 |
| Sound ROM (128 KB) and sound RAM (`singleport_ram`) | inferred | 68 |
| Line buffer, dirty bits, rotation queue, small FIFOs (`dualport_ram_unreg`) | the framework's `a5_tdp` | 12 |

- The DE10's `altsyncram` leaves a read during a write `DONT_CARE`. Here each RAM does what the text's own `VERILATOR` model does: `m68k_ram` gives
  the new byte, `singleport_ram` the old word. With the old word in `m68k_ram` the picture of `taitof2_emu.sh` differed from the DE10 text's in 13
  lit pixels of 293,867 (SIMULATED), so something reads in such a clock. What a Cyclone V gives there is not known; a board comparison is the test.
- The inferred byte arrays and `a5_tdp` have not been through Quartus. Look in the map report that none became registers.

## Size (EST)

M20K: about 230 for the core's RAMs and about 60 for the framework, so **about 290 of 358**. ALMs: **no figure**. There is no DE10 fit report in the
repository. The YM2610, the Z80, the 68000, the Taito chips and the savestate logic come on top of the framework's 12K to 13K. Fit is the first risk.

## Other changes in the text, all under `MISTER_DE25`

- Names used before their declaration are declared first. Two were silent: `op_result_hd` in `rtl/jt10_auto_ss.sv` (a generate block would have made
  its own 1-bit net, cutting the FM sum) and savestate nets in the same file. `rtl/jt10_auto_ss.sv` and `rtl/tv80_auto_ss.sv` are generated files:
  a new run of the generator loses this.
- Every file that uses `system_consts` imports it itself. Outputs that a block assigns are `output reg`.
- Nets nothing drives get the 0 they have on the DE10 (`mame_p*` bits, `LED_USER`, `FB_FORCE_BLANK`, unused chip pins, `ioctl_upload_index`).
- `rtl/fx68k`: `Irc` is `logic` (13458). `savestate_ui.sv`: `alt` is declared at module scope. `match_addr_n` is `automatic`; `bg_prio_dot` has a
  default. The two change no value.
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
| `MISTER_DE25_DDRAM_LL` | the sprite engine's writes and the turned picture |
| `MISTER_DE25_UP` | the cascade of `de25/core_up` |
| `MISTER_FB`, `USE_AUTO_SS` | the DE10 project's |

`MISTER_LW_EVT` is not set. The DE10 project's one SDC, `Arcade-TaitoF2.sdc`, has nothing of the core's own (`de25/sdc_disposition`).

## ROM

Every one of the 63 `.mra` files under `releases/` has one `<rom>`: index 0, address `0x30000000`. It goes to the DDR and the core copies it out: two bytes
of board configuration, then for each region one byte of region number, three of length, and the data. Lengths go from 983,058 to 12,124,186 bytes
(Dino Rex), below `ioctl_addr`'s 32 MB. Region orders differ by game; the loader reads the numbers. DIP switches: index 254 (Main, from
`<switches>`).

## Checks

| Check | Result |
|---|---|
| `md-import.py check` (framework files, `static.sh`, `de10_same`, `port-check.py --pre`, `lint-a5.sh --strict`) | passed |
| `md-import.py elab` | 0 findings |
| `tb/de25/taitof2_top.sh` | passed: `de25_top` elaborates with the project's macros and files; controls seen |
| `tb/de25/taitof2_sdram.sh` | passed: strict chips, four sets of pad delays, the DE10 text's latencies, 9 planted faults seen |
| `tb/de25/taitof2_ram.sh` | passed: the three RAMs beside the text's model, 3 faults seen |
| `tb/de25/taitof2_emu.sh 8000000` | passed: the game module beside its DE10 text, 9 frames, equal hashes of CPU bus, picture, sound, SDRAM requests, DDR writes |
| the top with the real `hps_io` (load through the DDR, menu, video path) beside the DE10 text | **not run** |
| rotation queue bench | **not run** |
| review by another model | **not done** |
| Quartus, a board, a real game | **not run** |

`taitof2_emu.sh` runs a small program of this port's own on FINALB's address map: no game code, one sprite pattern, no sound commands, no savestate.

## First board test

1. A horizontal game (Growl, Final Blow): load, picture, sound (FM and samples), pads.
2. A crowded scene, for sprites that drop out; then with the turned picture on a vertical game.
3. A 6 bpp game (Metal Black), Cameltry (paddle, rotation layer), Dondokod; savestate save and load.

## Upstream's own faults, kept as they are

- `rtl/sdram.sv`: the DE10 text breaks this chip's tRFC, tRAS (writes) and start-up times; corrected here only.
- A symbolic link in `rtl/jt12/jt49/lab/kicad` points to nothing.

## Licences

`LICENSE` is GPL-2.0, `COPYING.GPL3` came with the framework, `rtl/jt12/LICENSE` and `rtl/fx68k/LICENSE` are GPL-3.0. The compiled core files, by
what each file itself says (read whole):

| In the file | Files |
|---|---|
| GPL-2.0-or-later | `Arcade-TaitoF2.sv`, `rtl/ram.sv`, `rtl/rom_loader.sv`, `rtl/mame_keys.sv` |
| GPL-3.0-or-later | `rtl/pause.sv`, `rtl/sdram.sv`, `rtl/jtframe_resync.v` |
| no licence named | the other 36, among them `rtl/F2.sv`, every `rtl/tc*.sv`, `rtl/fx68k/hdl/*` (copyright Jorge Cwik; the folder has a licence), `rtl/jt10_auto_ss.sv`, `rtl/tv80_auto_ss.sv` |

## Framework requests

None.

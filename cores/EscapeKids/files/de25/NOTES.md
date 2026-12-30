# Escape Kids on the DE25-Nano: decisions, numbers and open points

The core is `cores/escapekids` of meathax/meatsauce at 00383ea (`master`, 3788016, is that folder unchanged). It is a MiSTer template core
built on modules of Jotego's JTFRAME. The framework is Template_MiSTer 5c409db, in one commit of its own and unchanged. 151 of its files are
also in the Simpsons core of the same authors; the DE25 changes of our Simpsons port were taken over and only what differs was worked out anew.
Project: `EscapeKids_DE25`. DE10 project: `EscapeKids.qsf`, revision EscapeKids.

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 25,147 ALMs, 105 M20K blocks. Games that started and showed the right picture: Escape Kids. Coin, start and controls react on a pad. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: **State: ready for a first Quartus build. No Quartus run, no board run and no run of the real game was made.** "Checks" has what was run.

## Decisions

- **The DE10 text does not change.** Core files get their DE25 text under `` `ifdef MISTER_DE25``; all else is in `de25/`, `tb/de25/`
  and the `EscapeKids_DE25` project. `tb/de25/escapekids_de10_same.sh` compares the text the DE10 build sees with upstream's.
- **The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Every file of upstream's `sys/` is an older version from the
  Template's own history, so no own feature is lost. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.
- **`hps_io` and `osd` are the framework's.** The vendored `hps_io` does not know the bridge or the OCRAM transfers. The menu is
  `escapekids_confstr.vh`: upstream's text with the `LW` field and without the CRT H and V offset lines. All status bits keep their numbers.
- **"CRT scale" stays in the menu, the CRT offsets do not.** The scale changes the picture itself, so HDMI shows it on the DE10 too. The
  offsets move the syncs, and the board has no analog video. With the scale on, the H offset also moves the picture inside its frame by up
  to a pixel or so (seen in a simulation for the Simpsons port); that is lost.
- **No pace module at the download.** `ioctl_wait` already holds the host while a word is written. `escapekids_top.py` sends bytes at the player's
  fastest pace (`MISTER_OCRAM_FIO_GAP=7`): the loader's queue loses nothing.
- **Reset during a load.** A load over the link resets the game from its first byte, a load from DDR does not. The host holds the core in
  reset (status bit 0) while it loads, on both boards.
- **SDRAM read data is taken on the SDRAM's clock**, then on the next controller clock at the same edge as before. The latency in clocks
  is the DE10's.
- **DB15 and the user port are off** (`JTFRAME_NO_DB15`, a switch that upstream has). The board has no user port.
- **Nets without a driver.** `dbg_hist_index` and `dbg_reg_index` (debug only, open upstream) and `joy_out` (never read with DB15 off) stopped
  the first Simpsons build. They have a driver here under `MISTER_DE25`, and so have `video_rotated` and `st_lpbuf`.
- **`jtframe_dial.v`** has one parameter list split over lines, with the same tokens: the lint cannot read an `` `ifdef`` in mid-line.
- **`jt053246_scan.sv`** needs no change here: this copy declares everything before its use.
- **As on the DE10:** the pad has no Pause (its two extra buttons are Service and Test), only the keyboard's P; the menu has no J1 line; the
  core never asks the host for a save of the EEPROM.

## DDR load

DDR holds the ROM file only while it loads, so its longer latency costs load time and nothing else. Two things changed under `MISTER_DE25`:

- `ddr_len` is `hps_addr-1`: this framework's `hps_io` adds one to the address when a download ends without data.
- **An upstream fault is repaired.** `jtframe_mister_dwnld.v` counts what is in the loader's queue: this copy adds one for each byte sent
  and takes one off for each word written, and a word has two bytes. At a count of 48 it stops for ever. In `escapekids_load.sh` the DE10's text
  stops after 48 of 640 words; the DE25's brings all, and also 131,072 of 131,072 with nothing lost in the queue. The DE25 text is upstream's own
  later rule, from its Simpsons core. **The DE10 text keeps the fault.** It is met only by a load through DDR (an MRA with an `address`);
  a load over the link does not use the counter.

## Clocks

All core clocks come from one integer PLL on the board's 50 MHz: M 48, N 1, VCO 2400 MHz. None comes from V16, the video clock that the
framework trims.

| clock | upstream | here | error |
|---|---|---|---|
| system, SDRAM controller | 48 MHz | 48.000000 | 0 ppm |
| CPU | 24 MHz | 24.000000 | 0 ppm |
| 96 MHz | 96 MHz | 96.000000 | 0 ppm |
| SDRAM chip | 48 MHz, 5208 ps late | 48 MHz, 5555 ps late | 0 ppm |

Upstream's 6 MHz and its shifted 96 MHz drive nothing and are left out. The SDRAM clock's phase belongs to the board's traces, not to the
game: "SDRAM" has its window. 5555 ps is the DE10 phase of JTFRAME's own 48 MHz PLL (`pll6000`), which our other JTFRAME ports at 48 MHz have too;
this core's DE10 project has 5208 ps. The PLL moves phase in steps, so the fitter's report has the real value.

## SDRAM

All ROMs are in the first SDRAM chip; work RAM, video RAM and EEPROM are in block RAM. Chip: IS42VM16320G-6, 1.8 V, CL2. One clock is 20.83 ns.

| figure | sheet | controller | margin |
|---|---|---|---|
| tCK at CL2 | 10 ns | 20.8 | 10.8 |
| tRCD, tRP | 18 ns | 1 clock, 20.8 | 2.8 |
| tRFC | 80 ns | 4 clocks, 83.3 | 3.3 |
| wait after power-up | 100 us | 5000 clocks, 104 | 4 |

No wait had to grow, so the controller's timing is upstream's; its text is that of the Simpsons port, which has been fitted.
`tb/de25/escapekids_sdram.sh` runs the real `jtframe_board_sdram` against a chip model that refuses each breach, tRAS, tRC, tRRD, tDPL, tDAL,
tIS and tIH among them. With a 5 ns round trip: no error, no wrong word, 1078 refreshes where 512 are needed, all in blanking.

**Read window** (SDRAM clock out plus data in): right for every round trip tried from 0.2 to 12.6 ns, wrong at 13.2 ns. With upstream's
capture edge it is 0.2 to 7 ns. The board's round trip is about 3.9 to 9.1 ns, from the timing report of another port.

**Clock phase.** `escapekids_sdram.sh <folder> phase` tries every whole nanosecond, 5.208 and 5.555, with the latency unchanged, at round trips
of 3.9, 6.5 and 9.1 ns. All three are clean from 2 to 20 ns and wrong at 0 and 1 ns; a period is 20.83 ns. **Value taken: 5.555 ns**, 3.5 ns above the lower end.

- The lower end is the chip's 1.5 ns of setup plus the 0.5 ns by which the bench lets commands and data leave after the clock.
- The bench has no delay inside the FPGA. Late phases leave less time from the read register, on the SDRAM's clock, to the controller's clock (at 20 ns
  only 0.8 ns), so the real upper end is lower. At 5.555 ns that path has 15.3 ns.
- 5.208 and 5.555 ns do not differ in the model. Only a board can say more.

`escapekids.sdc` constrains the `SDRAM_*` pins with the chip sheet's figures and no trace delays. **A build that meets timing still says little
about the phase; only a trial on a board does.** Look in the fit report that the SDRAM registers sit in the pads.

**Long open rows.** Some rows stay open for over 100 us (tRAS maximum): 17 with all banks asking without a pause, 5 in 3 ms of the whole core.
Upstream's controller does that on the DE10 too.

## RAMs

Every RAM with two ports has one clock (48 MHz) on both, and its clock enable is always 1. The top bench checks the clocks. The core's
arrays take 49 M20K at most, plus the framework's. `tb/de25/escapekids_ram.sh` compares each DE25 form with upstream's Verilog text; when one
port writes the word that the other reads, the reader gets the old word on both.

**What a port reads in the clock in which it writes matters in this core.** Upstream's Verilog says the old word, but marks the RAMs
`no_rw_check`, which leaves the choice to Quartus. The DE25 forms give the new word. That is what we understand Cyclone V's block RAM to give on its
own port; **no map report of the DE10 build confirms it.**

- Where it is seen: the line buffer of the sprites with depth (`jtframe_obj_buffer`, `ZMODE=1`). It decides on the next shadow pixel with the
  word it reads at the address that it wrote one clock before.
- `escapekids_game.py` runs both readings against the DE25 text. With the new word on the DE10 side no clock differs. With the old word 2568 clocks of
  498,856 differ, all of them in the picture, at shadows. CPU, sound and SDRAM requests are the same in both.
- So **the first thing to compare with a DE10 is the shadows under the sprites.** If they differ, `jtframe_de25_dual_ram.v` has to give the old word
  for this buffer.

The DMA's list of depths (`jt053246_dma.v`, 256 x 9, `MLAB, no_rw_check`): by reading the state machine, no value read in the clock of a write is
used. No bench shows that by itself.

Quartus Pro can make registers of a two-port RAM and only gives an Info (276012). `preserve_syn_only` in `jtframe_de25_dual_ram.v` prevents the known
cause, an address bit that is always 0. `de25/jtframe_ram_check.tcl` stops the flow after synthesis if a RAM is lost for another reason.
The loader's queue (64 words) and the list of depths are registers or MLAB on purpose.

## Macros and constraints

| macro | reason |
|---|---|
| `MISTER_*` | the framework's: board, bridge with registers at the pads, video and Si5332, OCRAM for the OSD and for downloads. `FIO_GAP=7` is the tested pace |
| `CORENAME`, `GAMETOP`, `JTFRAME_*`, `PCM_START`, `GAME_ROM_LEN` | the DE10 project's, same values |
| `JTFRAME_BA0_LEN`, `JTFRAME_BA2_PRIO`, `JTFRAME_RFSH_HBLANK`, `JTKCPU_DEBUG` | set upstream only in `rtl/esckids/jtframe_macros.vh`, which the first file includes; here the qsf says them for every file. **Not verified** for the DE10 build, see below |
| `JTFRAME_NO_DB15` | no user port |

**The four macros of the second last row are an assumption about the DE10 build.** `EscapeKids.qsf` does not have them, and
`jtframe_board_sdram.v`, `jtsimson_game_sdram.v`, `jtsimson_main.v` and `jtkcpu.v` are files of their own in `files.qip`. They see the header's
macros only if Quartus Standard carries macros from one file to the next. The header's comments say that this is what its author wants; no DE10
map report shows it. If it does not, the DE10 has no priority for bank 2, forces refreshes while the line is drawn too and has no double-word
cache in bank 0's ROM slot (`SLOT0_DOUBLE`), and the DE25 differs from it there. `JTKCPU_DEBUG` only opens ports. The burst length is 32 bits
either way. The benches cannot see such a difference: they give both texts the same macros. The Quartus 17 build that is owed has to answer it:
look in its map report for `BA2_PRIO` of `jtframe_sdram64` and `SLOT0_DOUBLE` of `u_bank0`, and in the netlist for `lhbl` at `rfsh_win` in
`jtframe_board_sdram`.

`escapekids.sdc` has the constraints of our JTFRAME target. `de25/sdc_disposition` names it as the port of `EscapeKids.sdc`; two parts of that file are
not in it:

- `joy_db15_clk`, the clock of the DB15 reader: `JTFRAME_NO_DB15` takes that reader out of the build.
- The exclusive clock groups: the framework's `de25/de25_lw.sdc` sets the groups on this board, and puts all clocks made inside `emu` in one of their own.

No timing run has read either file with this project.

## Size (EST)

The Simpsons port built at 26,190 ALMs (56 %), 104 M20K and a setup slack of 0.163 ns. This core lacks the Simpsons' credits, score saver and
extra zoom geometry and adds the depth buffer, the PCM prefetch and the crop. About the same size is expected; it should fit.

## Checks

All on the PC, with made-up bytes and no ROM. **Not run: Quartus (synthesis, fit, timing), the board, the real game.**

| check | result |
|---|---|
| framework files against 5c409db | equal |
| `de25/tools/port-check.py --pre EscapeKids_DE25` | passed, 0 findings |
| `tb/de25/escapekids_lint.py` (lint-a5.sh --strict, also on a copy with mid-line directives split) | PASS, 30 lines listed |
| `tb/de25/static.sh` | PASS, 17919 checks |
| `tb/de25/escapekids_de10_same.sh` | PASS: 12 files, 111 comparisons, upstream's tokens each time |
| `tb/de25/escapekids_drive.py` | PASS: no undriven net, double driver, latch or loop beyond the listed open inputs; three controls seen |
| `tb/de25/escapekids_load.sh` | PASS; the DE10 text's stop is seen |
| `tb/de25/escapekids_sdram.sh` | PASS; phases 2 to 20 ns clean, 0 and 1 refused; six planted faults seen |
| `tb/de25/escapekids_ram.sh` | PASS: 766,796 words, 233,204 own-write clocks left out; two planted faults seen |
| `tb/de25/escapekids_game.py` | PASS: 498,856 clocks, none differs; three planted faults seen |
| `tb/de25/escapekids_top.py --no-scaler --ms 3` | PASS |

`escapekids_game.py` runs the game, the SDRAM controller and a strict chip twice side by side: this board's text and the DE10's. The two CPUs run a
program of our own: registers, palette, 32 sprites with shadows and depth, tile writes, sound chips, interrupts and the sprite DMA. It covers 10.5 ms:
three short frames of 64 lines, two interrupts, four DMAs. It does not go through `emu` and `hps_io`.
**A planted "no old word beside a late write" in the RAM text is not seen there**; `escapekids_ram.sh` sees it.

`escapekids_top.py` elaborates the real `de25_top` (236 Verilog files, no implicit net, no name used before its declaration), and the framework's bench
HPS drives it: menu text, a load of 1284 bytes through DDR and 1618 over the link with every word right in the chip, header, mod, DIP, reset, EEPROM
restore and read back, menu options, buttons, sprite DMA, 384 pixels a line with 321 active and 288 on the screen, reads of all four banks, nothing
refused by the chip. It has no planted faults and does not show the HDMI side, a whole frame or the sound.

## Risks

- The sprites' shadows, above.
- The SDRAM read window rests on another port's figures.
- Setup slack: the Simpsons fit had 0.163 ns to spare.
- The PLL's location in the qsf is that of our simson build. If the fitter refuses it, take the assignment out.

## Board test plan

1. Boot the core, load the game: title, attract mode, and the picture against a DE10 for a few minutes. Look at the sprites' shadows first.
2. The same with an MRA that loads through DDR.
3. Sound: music and voices in play. The PCM voices are the hardest load on SDRAM bank 1. "Mute One-Two Voice" on and off.
4. Pads, coin and start of each player, Auto Run, Service and Test from the pad, Service mode from the menu, Pause on key P.
5. CRT scale on HDMI, on and off, against the DE10. DIP lines of the MRA.
6. Change a setting in the test menu, save, power off and on: the EEPROM is back.
7. An hour of attract mode, warm board. Any wrong tile points to the SDRAM read window.

## Upstream findings

- The DDR load stops after 48 words (above). Repaired here under `MISTER_DE25`; the DE10 text keeps it.
- The unused second slot of SDRAM banks 0 and 3, dump inputs 1 to 5, a second address of the sound CPU's RAM and the line-buffer outputs of
  `jtframe_mister` are open. Synthesis reads 0, on both boards.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

`files.qip` lists 161 files: 150 name the GPL and 11 name no licence. Eight more files without one come in by `` `include``. The upstream folder has no
licence file. Each of the 19 was searched for a licence, GPL or SPDX text:

- `EscapeKids.sv` and the listed `rtl/esckids/*.sv`: `escape_kids_presentation_crop`, `_auto_run`, `_rom_ready`, `_pcm_prefetch`, `_voice_mute`,
  and `jtk053252_mmr` (generated by JTFRAME)
- `jtsimson_game_sdram.v` (generated by JTFRAME), `T80s.v` (generated from the T80's VHDL), `ps2_intf_v.v`
- `joydb15.v` (names its author, no licence)
- included: `rtl/esckids/escape_kids_emu.sv` and `rtl/esckids/jtframe_macros.vh`
- included, JTFRAME's `hdl/inc/`: `jtframe_common_ports.inc`, `jtframe_game_ports.inc`, `jtframe_mem_ports.inc`, `mem_ports.inc`
- included, JTKCPU's `hdl/`: `jtkcpu.inc`, `jtkcpu_ucode.inc`

`de25/escapekids_confstr.vh` holds the menu of upstream's `cfgstr.hex`, a data file that names no licence either.

`rtl/pll/pll_0002.v` is Altera's. The DE10 project gets it from `sys/pll_q17.qip`, not from `files.qip`, and `emu` uses its own `altera_pll`
instead. The DE25 build does not have it.

## Framework requests

- `de25/tools/qfiles.py`: `preprocess` raises IndexError when an `` `ifdef`` starts in mid-line and its `` `else`` starts a line.

# Simpsons on the DE25-Nano: decisions, numbers and open points

The core is `cores/Simpsons` of meathax/meatsauce at 00383ea, a MiSTer template core built on modules of Jotego's JTFRAME.
The framework is Template_MiSTer 5c409db, in one commit of its own and unchanged. The board changes of the JTFRAME modules
come from the DE25 target of our jtcores branch (`modules/jtframe/target/de25`, 61b13ec16), fitted to this older copy.

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 26,190 ALMs, 104 M20K blocks. Games that started and showed the right picture: The Simpsons, The Simpsons (4 Players World, set 2). Coin, start and controls react on a pad. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: **State: ready for a first Quartus build. No Quartus run and no board run was made.** "Checks" has what was run.

## Decisions

- **The DE10 text does not change.** Core files get their DE25 text under `` `ifdef MISTER_DE25``; all else is in `de25/`, `tb/de25/`
  and the `Simpsons_DE25` project. `tb/de25/simpsons_de10_same.py` compares the core's text the DE10 build sees with upstream's.
- **The DE10 build does get newer `sys/` files**, those of framework 5c409db. They are not upstream's text, and the script leaves them
  out. Under the DE10's macros `sys_top.v`, `hps_io.sv`, `arcade_video.v`, `yc_out.sv` and `mcp23009.sv` differ, and so do `ascal.vhd` and
  `sys_analog.tcl`. No Quartus 17 build of the DE10 project was made with them; it needs one, and a board check, before it is released.
- **The project lists the core's files directly.** `Simpsons.sv` includes `rtl/esckids/escape_kids_emu.sv`; the DE25 project names that
  file, because `port-check.py` finds `emu` only in a listed file.
- **`hps_io` and `osd` are the framework's.** Upstream has its own `rtl/features/meat_osd.v` and the vendored `hps_io`. They do not know the
  bridge or the OCRAM transfers. The menu is `simpsons_confstr.vh`: upstream's text with the `LW` field, and without the CRT H and
  V offset lines. All status bits keep their numbers.
- **"CRT scale" stays in the menu, the CRT offsets do not.** The scale changes the picture itself, so HDMI shows it on the DE10 too. The
  offsets move only the syncs, and the board has no analog video. One exception: with the scale on, the H offset also moves the
  picture inside its frame. In a simulation of `jtframe_resync` and `jtframe_hsize` that was one pixel at an offset of 5.
- **No pace module at the download.** Our jtcores target needs one because its loader takes bytes without asking. Here upstream's
  `ioctl_wait` already holds the host while a word is written. `simpsons_top.py` sends bytes at the player's fastest pace
  (`MISTER_OCRAM_FIO_GAP=7`): the loader's queue loses nothing.
- **DDR load length.** This framework's `hps_io` adds one to the address when a download ends without data, so `ddr_len` is
  `hps_addr-1`. Without that one byte too many would be loaded.
- **Reset during a load.** A load over the link resets the game from its first byte. A load from DDR does not: upstream's board logic
  sees only the link's bytes. The host holds the core in reset (status bit 0) while it loads, on both boards.
- **SDRAM read data is taken on the SDRAM's clock**, then on the next controller clock at the same edge as before. The latency
  in clocks is the DE10's, so the CPUs and the video fetches wait as long as there.
- **Persistence, pause, credits, zoom and the voice code** are upstream's and unchanged. The game is horizontal; upstream has no rotation.
- **DB15 and the user port are off** (`JTFRAME_NO_DB15`, a switch that upstream has). The board has no user port.
- **`jtframe_dial.v`** has one parameter list split over lines, with the same tokens: the lint cannot read an `` `ifdef`` in mid-line.
- **`jt053246_scan.sv`** used `y` and `ymove` before their declaration. The DE25 text has the same line after them.

## Clocks

All core clocks come from one integer PLL on the board's 50 MHz: M 48, N 1, VCO 2400 MHz. No core clock is on the video clock that the
framework trims.

| clock | upstream | here | error |
|---|---|---|---|
| system, SDRAM controller | 48 MHz | 48.000000 | 0 ppm |
| CPU | 24 MHz | 24.000000 | 0 ppm |
| 96 MHz | 96 MHz | 96.000000 | 0 ppm |
| SDRAM chip | 48 MHz, 5208 ps late | 48 MHz, 5555 ps late | 0 ppm |

Upstream's 6 MHz and its shifted 96 MHz drive nothing and are left out. The SDRAM clock's phase belongs to the board's traces, not to
the game. The PLL moves phase in steps, so the fitter's report has the real value.

## Memory

All ROMs are in the first SDRAM chip; work RAM, video RAM, EEPROM and scores are in block RAM. DDR holds the ROM file only while it loads.

Chip: IS42VM16320G-6, 1.8 V, CL2. One clock at 48 MHz is 20.83 ns.

| figure | sheet | controller | margin |
|---|---|---|---|
| tCK at CL2 | 10 ns | 20.8 | 10.8 |
| tRCD, tRP | 18 ns | 1 clock, 20.8 | 2.8 |
| tRFC | 80 ns | 4 clocks, 83.3 | 3.3 |
| wait after power-up | 100 us | 5000 clocks, 104 | 4 |

No wait had to grow, so the controller's timing is upstream's. The bench checks these and tRAS, tRC, tRRD, tDPL, tDAL, tIS and tIH.

`tb/de25/simpsons_sdram.sh` runs the real `jtframe_board_sdram` against a chip model that refuses each breach. With a 5 ns round trip:
no error, no wrong word, 1078 refreshes where 512 are needed, all in blanking. Six planted faults were all seen.

**Read window** (SDRAM clock out plus data in): right for every round trip tried from 0.2 to 12.6 ns, wrong at 13.2 ns. With upstream's
capture edge it is 0.2 to 7 ns. The board's round trip is about 3.9 to 9.1 ns, from the timing report of another port, so upstream's edge
would not do. No fit of this core has confirmed the figure.

**Long open rows.** With all banks asking without a pause, 17 rows stayed open for over 100 us (tRAS maximum). Upstream's controller
does that on the DE10 too. In the simulated game no row did.

## RAMs

Every RAM with two ports has one clock (48 MHz) on both, and its clock enable is always 1. The top bench checks the clocks.

`tb/de25/simpsons_ram.sh` compares each DE25 form with upstream's Verilog text, clock by clock. Two ports on one address are part of that:
the port that only reads gets the old word.

**Not tested: what a port reads in the clock in which it writes.** Upstream's text says the old word; the DE25 forms of `jtframe_ram` and
`jtframe_dual_ram` give the new one, and the bench leaves those clocks out. The new word is what we understand Cyclone V's block RAM to
give on its own port, but no DE10 fit confirms it: upstream marks these RAMs `no_rw_check`, which leaves the choice to Quartus. If a map
report of the DE10 build turns up, check the read-during-write mode of these RAMs there.

The credits' text was read from a MIF through an `altsyncram`. The DE25 uses the plain array that upstream has for simulation. The
bench compares the two: 2048 words, all equal.

## RAM inference

Quartus Pro can make registers of a two-port RAM and only gives an Info: "RAM logic ... is uninferred due to too many ports".
The build may still end well, tens of thousands of registers larger. It happens when an address bit of one port is always 0. The
`preserve_syn_only` attribute in `jtframe_de25_dual_ram.v` prevents that. `de25/jtframe_ram_check.tcl` stops the flow after
synthesis if a RAM is lost for another reason; the instance is in its message.

Small arrays that become registers or MLAB on purpose: the loader's queue (64 words, read without a clock), the zoom slots of
`jt053246_dma.v` (256 x 9, `MLAB, no_rw_check` upstream).

## Macros and constraints

- `JTFRAME_BA0_LEN`, `JTFRAME_BA2_PRIO`, `JTFRAME_RFSH_HBLANK` and `JTKCPU_DEBUG` are set upstream only in `rtl/esckids/jtframe_macros.vh`, which the
  first file includes; Quartus Standard carries them over to the later files. Here they are in the qsf and hold for every file.
- `Simpsons_list.qsf` is no project. It lists the DE10 build's macros and constraints for `port-check.py`, which cannot read the
  names that `simpsons_platform.qip` computes. `tb/de25/simpsons_de10_list.py --check` tells if it is out of date.
- `simpsons.sdc` has the constraints from our JTFRAME target. No timing run has read it with this project.

## Size

Not built, so this is an estimate. Our build of Jotego's own simson core for this board takes 24,623 ALMs (53 %), 104 RAM blocks and 47
DSP blocks. This core adds the zoom path, the credits and the score saver. That should fit.

## Risks

- Timing of the zoom path (`simpsons_zoom_geometry.sv`): 19 by 4 bit products and a 1024-word table. Unknown until a fit.
- The PLL's location in the qsf is that of our simson build. If the fitter refuses it, take the assignment out.
- The SDRAM read window rests on another port's figures; see "Memory".

## Framework requests

- `de25/tools/qfiles.py`: `preprocess` raises IndexError when an `` `ifdef`` starts in mid-line and its `` `else`` starts a line.
- `de25/tools/port-check.py` cannot follow a QIP that computes its file names, nor an `emu` that is included by the top file.

## Upstream findings, not changed

- Files without a licence or author line: `rtl/esckids/*`, `rtl/features/meat_osd.v`, `jtsimson_game_sdram.v`, `jtk054000_mmr.v`, `T80s.v`,
  `ps2_intf_v.v`, `joydb15.v` (names its author, no licence). The upstream repository has no licence file at its root.
- The unused second slot of SDRAM banks 0 and 3, the score tables' second ports and the line-buffer outputs of `jtframe_mister`
  have open inputs or outputs. Synthesis reads 0, on both boards.

## Checks

All on the PC. **Not run: Quartus (synthesis, fit, timing) and the board.**

| check | result |
|---|---|
| `de25/tools/port-check.py --pre Simpsons_DE25` | passed, 0 findings |
| `tb/de25/simpsons_lint.py` (lint-a5.sh --strict, also on a copy with mid-line directives split) | PASS; 30 lines listed, all of the framework |
| `tb/de25/static.sh` | PASS, 17919 checks |
| `tb/de25/simpsons_de10_list.py --check` | up to date |
| `tb/de25/simpsons_de10_same.py` | PASS: 15 files, 113 comparisons, upstream's tokens each time |
| `tb/de25/simpsons_sdram.sh` | PASS; six planted faults seen |
| `tb/de25/simpsons_ram.sh` | PASS: 1,166,796 words against upstream's text, 233,204 own-write clocks left out; two planted faults seen |
| Yosys with the slang reader on `emu`, without `video_freak` and `video_freezer` | reads; no loop, no net with two drivers, no latch |
| `tb/de25/simpsons_top.py` | PASS |

`simpsons_top.py` elaborates the real `de25_top` with 244 files: no implicit net, no name used before its declaration, one clock on every
two-port RAM. Then the framework's bench HPS drives it with made-up bytes:

- the menu text is read over the link; 1284 bytes load through DDR and 1618 over the link, each word written once and right in the chip;
- index 1 (mod and volume), index 254 (DIP), index 3 (score map) and index 2 (128 bytes EEPROM, 80 bytes scores) arrive; opening the OSD
  asks for a save, and the host reads back 208 bytes with a changed score;
- Service mode, CRT scale, buttons, Coin, Pause and the Credits line act;
- the main CPU runs a four-jump program from its reset vector; random tiles and 32 sprites give coloured lines, 384 pixels with 320 visible,
  then blanking and VS. All four SDRAM banks are read, and the chip refuses nothing.

What the top bench does not show: the real game (no ROM was used), sound output, the HDMI side (run with `--no-scaler`, an empty scaler),
a whole frame (the line counter is moved forward), the CPU's eight-frame hold at power-up (cut short), and the sprite DMA (the bench writes
the sprite table and turns the sprite ROM over to the video, which the game does with a register). It has no planted faults.

## Board test plan

1. Boot the core, load the parent MRA through DDR: title, attract mode, and the picture against a DE10 for a few minutes.
2. Sound: music and voices, in the attract mode with sound on and in play. The PCM voices are the hardest load on SDRAM bank 1.
3. Four pads, coin and start of each, Pause, Service mode and Test from the menu and the pad.
4. Volume and DIP lines of the MRA. Credits from the menu. CRT scale on HDMI, on and off, against the DE10.
5. Set a high score, open the OSD, power off and on: the score and the EEPROM settings are back.
6. Zoomed sprites (the first stage's boss) and the bonus stages, against the DE10.
7. An hour of attract mode, warm board. Any wrong tile points to the SDRAM read window.

## First Quartus build, 2026-12-29

26,190 ALMs (56 %), 104 M20K, setup slack 0.163 ns. The build stopped at two nets without a driver (16788). Both get one under `MISTER_DE25`:
`joy_out` (never read, because `JTFRAME_NO_DB15` sets `db15_en` to 0) and `dbg_hist_index` and `dbg_reg_index` (upstream leaves both debug
indexes open; the first report named only one of the two).

## Licences

The author of the core is Meathax. The port is published with Meathax's permission. Upstream's folder has no licence file; most files name the GPL.

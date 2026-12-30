# Mr. Do's Castle hardware (Universal) on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 18,968 ALMs, 227 M20K blocks. Games that started and showed the right picture: Mr. Do's Castle, Do! Run Run, Mr. Do's Wild Ride, Jumping Jack, Kick Rider, Indoor Soccer. Sound was heard on the recording of Indoor Soccer only. Coin and start work on a pad in all of these but Do! Run Run, which was not tried. The board test used another build of the same source. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `b7bfccb`, upstream's `cores/mrdo` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `DoCastle_DE25`; the DE10 project is `DoCastle.qsf`.

## Games

The nine released MRA files of `Arcade-DoCastle` work unchanged with this source, by comparison of the files with the text; no ROM was at hand.

| Index | Content | Source |
|---|---|---|
| 0 | 48400 hex bytes: main CPU 0, sub CPU 10000, sprite CPU 14000 (200), tiles 14200, sprites 18200 (20000), samples 38200 (10000), PROM 48200 (200) | the same places in `rtl/docastle_rom.sv`; gaps are zeros in the MRA |
| 1 | the game: 00 Mr. Do's Castle, 01 Mr. Do! vs. Unicorns, 02 Do! Run Run, 03 Mr. Do's Wild Ride, 04 Jumping Jack, 05 Kick Rider, 06 Super Pierrot, 07 Indoor Soccer, 08 American Soccer | `rtl/docastle_profile.sv`: three memory maps. The board stays in reset until it has the byte |
| 254 | two switch bytes, `DF,FF`, soccer `FF,FF` | `sw[0]`, `sw[1]`, passed on as they are |

Button order, in both: Button 1, Button 2, Start 1, Start 2, Coin 1, Coin 2, Service Mode, Pause, second stick Left, Right, Up, Down, Service Credit. There is nothing to save.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_1` | everything: board, `hps_io`, `CLK_VIDEO`, `DDRAM_CLK` | 49.152 MHz | 49.152 MHz | 0 ppm |
| `outclk_0`, `outclk_2` | nothing, upstream too | 98.304, 24.576 MHz | not made | |

- One IOPLL cannot make 49.152 MHz from 50 MHz, so `de25/core_up` is a chain: 50 MHz (BF23) x 64 / 125 = 25.6 MHz, x 96 / 50 = 49.152 MHz, exact. Never the trimmable V16.
- Rates, as on the DE10: dots 4.9152 MHz, 312 x 264, 15.754 kHz, **59.67 Hz**; Z80s 4 MHz and the sprite chip 9.828 MHz by fractional enables.
- **There is one made clock upstream, and it is not here**: `JOY_CLK` of the DB15 splitter on the user port, which this board has not. Every register is on `outclk_1`.
- `vsync_adjust` with standard 1080p needs about 147.7 MHz, below the framework's limit of 148.5 MHz.

## Changes

All under `MISTER_DE25`; `tb/de25/docastle_de10_same.sh` shows that the DE10 text outside `sys/` is upstream's, token for token.

| File | Change |
|---|---|
| `Universal_DoCastle.sv` (`emu`; `DoCastle.sv` only includes it) | the framework's port list; the link's token in the menu's first field; SDRAM pins at rest; the PLL; user port and CRT V offset off; `ioctl_download` declared before use |
| `rtl/docastle_{rom,main,sub,spritecpu}.sv` | the RAMs, below |
| `rtl/docastle_video.sv` | the RAMs; the framebuffer renderer left out |
| `rtl/docastle_core.sv` | `ce_cpu` declared before use |
| `rtl/jtframe_osd/jtframe_rpwp_ram.v` | "M20K" for "m9k" |

- **User port, DB15 Joystick**: not in this board's menu, and tied off, so a status word saved on a DE10 cannot switch it on.
- **CRT V offset**: the same. It moves the analog picture only: `docastle_emu.sh crt` shows the same dots at the scaler with it, with CRT scale on or off.
- **CRT H offset and CRT scale** stay. The scale changes the scaler's picture too, and with it on, so does the H offset. With the scale off, the H offset does nothing here.
- `docastle_pcb_sprite.sv` draws into two 64K x 9 fields. Upstream's wrapper ties its enable to 0, so its output is never chosen; it is not built here (about 60 M20K).
- Not listed, because nothing uses them: the other T80 wrappers, `jt12_*`, `jt5205_interpol2x.v`, `joy_db15.v`. `T80_Pack.vhd` comes first in the list.
- **Upstream's two changes in `sys/` are not carried over**: `osd.v`'s other menu tint (`OSD_COLOR` 3F), a matter of looks, and `ascal.vhd`'s timing rewrites, made for an older scaler.

## RAMs

Each is an `sdp_a5` (one write port, one read port, M20K, old data on a read during a write).

| RAM | Shape | M20K (EST) |
|---|---|---|
| ROMs | 64K, 16K, 512, 16K, 128K, 64K, 512, all x 8 | 146 |
| CPU work RAMs, the sprite CPU's list | 8K, 2K, 2K, 512 x 8 | 7 |
| Tiles and colours, a copy each for the CPU and the picture | 4 x 1K x 8 | 4 |
| Sprite list | 4 x 128 x 8, was MLAB 128 x 32 | 4 |
| Line buffers | 4 x 128 x 10, was MLAB | 4 |
| CRT scale, gamma, scandoubler, HQ2x, the turned picture's queue | | 11 |

The sprite list and the line buffers are read without a clock on the DE10. This family's MLAB does not do that reliably from this text, so both changed shape:

- **Sprite list**: read at the scan's *next* index; a byte written in that clock goes round the RAM. The answer is upstream's on every clock.
- **Line buffers**: the word is read in the state that wrote it and written one clock later if it was free; the engine's next read comes later still. The state machine is not changed, not by a clock.
  The picture side has its dot one clock later of the ten that a dot lasts; it is taken at the tenth, so the picture is the same at each dot.

**Look at 276007, 276009 and 276012 in the first synthesis report**: thousands of registers more than expected means a RAM was not found.

## SDRAM and DDR

- **SDRAM: not used.** Upstream leaves the pins floating; here they are at rest with `SDRAM_CKE` low. There is no memory timing and no bench for it.
- **DDR: the turned picture only**, written by `screen_rotate`: a dot every 203 ns, every 102 ns with a CRT effect, every 51 ns with HQ2x, on average. The plain port takes
  a word in about 72 ns, the fast one in 29 to 37 ns (measured on a board with another core). With HQ2x the plain port loses dots and the fast one
  none (`docastle_rotate.sh`, `docastle_emu.sh`). So `MISTER_DE25_DDRAM_LL` is set.
- Nothing reads the DDR: `de25/sdc_messages.allow` accepts the two timing messages about read queues that do not exist, as in the Mad Planets port.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`, `MISTER_DE25_UP` | picture and sound; the PLL chain |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD rows; downloads. The core takes a byte on any clock; simulated at 7 only |
| `MISTER_DE25_DDRAM_LL` | above |
| `MISTER_FB`, `JTFRAME_WIDTH=240` | the DE10's: the turned picture; the CRT offset block's width |

Not set: `MISTER_LW_EVT` (no host uses it), disk slots, `MISTER_DE25_DDRAM2`.

SDC: `DoCastle.sdc` holds what the framework's files do, and false paths to the two PLL outputs that are not made here.

## The DE10 project

`DoCastle` now builds with the framework's `sys/`, not upstream's copy, and so without the two changes named above.
**Not run: a Quartus 17 build and a DE10 board check. Both are owed before a DE10 release from this branch.** The picture up to the scaler's input is the
same with upstream's video files and with the framework's (`docastle_emu.sh`).

## Size (EST)

About 176 M20K for the core and 230 to 245 of 358 (64 to 68 %) with the framework; 9,000 to 12,000 ALMs for the core (three Z80s, four sound chips),
21,000 to 26,000 of 46,800 (45 to 56 %) with it.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre DoCastle_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` (vendor baseline in place) | passed |
| `tb/de25/static.sh` | passed |
| `tb/de25/docastle_de10_same.sh` | passed; `sys/` is not part of it |
| `tb/de25/docastle_top.sh`, and `F` | `de25_top` elaborates with the project's files and macros; no late, undriven or doubly driven net, no loop and no latch in `emu`; 6 planted faults found |
| `tb/de25/docastle_ram.sh` | passed: `docastle_rom.sv` and `docastle_video.sv` in lockstep with the DE10 text, 12.5 million clocks; CPU writes aimed at the sprite entry being read, crowded lines, a scan cut off by a short line, resets; 10 planted faults seen |
| `tb/de25/docastle_emu.sh` | passed: `emu` with the real `hps_io`, loaded in the order of the MRA files, beside the DE10 text with upstream's video files: three CPUs, inputs, sprite engine, picture at the scaler's input and sound the same on every clock, the turned picture's DDR words the same. Five runs: castle, the same with X as 1, run run with HQ2x turned the other way, soccer with a CRT effect, soccer with CRT scale and H offset. 32 pad buttons, switches, pause, a reset from the menu; two controls |
| `tb/de25/docastle_emu.sh faults` | 7 planted faults, each seen |
| `tb/de25/docastle_emu.sh crt` | passed, 10 settings without CRT scale and 2 with it |
| `tb/de25/docastle_rotate.sh` | passed, 3 planted faults seen |
| `de25_top` in simulation with this core | **not run**: it is elaborated only |
| Vertical crop, the 10 s dimming, analog sticks | **not run**: their text is upstream's and the framework's |
| Quartus Prime Pro, a board, a real game | **not run**. All ROM data were made up (`tb/de25/docastle_prog.py`) |

The benches use a netlist that GHDL makes of the VHDL Z80, the same on both sides; Quartus reads the VHDL itself.

## Risks

1. RAM inference, above.
2. The path from the sprite list's RAM through the line comparison to the same RAM's address, in one 20.3 ns clock. The next to look for: the CPUs' read multiplexers behind the 64K ROM.
3. The first PLL of the chain needs a legal place beside the framework's PLLs: `port-check.py` rule P reads it from the first fit report.

## First board test

1. `Mr. Do's Castle.mra`: title, colours, sprites in front of and behind the tiles, sounds, coin, start, hammer.
2. Turned picture; clockwise; HQ2x and a CRT effect with it; each Scale entry; CRT scale.
3. `Do! Run Run.mra` and `Jumping Jack.mra` (another memory map); a switch, then a reset.
4. `Indoor Soccer.mra`: both sticks, the crowd's samples, sprites in 16 colours.
5. The same scenes beside a DE10-Nano, for sound level and pitch.

## Upstream's own faults, kept as they are

None found that a player would notice. One module is dead: the framebuffer renderer, above.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Read in the files' heads. The folder holds no licence of its own for the author's files.

| Part | Licence |
|---|---|
| `Universal_DoCastle.sv`, `DoCastle.sv`, all 13 `rtl/docastle_*.sv` | **none stated in the file** |
| `rtl/jt89/`, `rtl/jt5205/`, `rtl/jtframe/`, `rtl/jtframe_osd/jtframe_*.v` | GPL-3.0-or-later, Jose Tejada |
| `rtl/pause.v` | GPL-3.0-or-later |
| `rtl/t80/` | BSD-style, Daniel Wallner; `Z80.vhd` states none and is not in the DE25 build |
| `rtl/jtframe_osd/joy_db15.v` | none stated. Not in the DE25 build |
| `rtl/pll.v`, `rtl/pll/pll_0002.v` | Altera's tool. Not in the DE25 build |
| `sys/` | GPL-2.0-or-later or later versions, by file; `sys/de25`, `de25/`, `tb/` GPL-3.0-or-later |

## Framework requests

- `tb/de25/de25_stubs.sv`: the stand-in for `de25_pll_core` has no `permit_cal`, which `make-ip.sh` gives that PLL when `de25/core_up` is there. `docastle_top.sh` adds it in a copy.

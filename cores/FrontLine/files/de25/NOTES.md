# Taito System SJ (Front Line) on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 20,955 ALMs, 153 M20K blocks. Games that started and showed the right picture: Front Line, The Tin Star, Wild Western. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `fda1947`, upstream's `cores/FrontLine` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `FrontLine_DE25`; the DE10 project is `Arcade-TaitoSJ.qsf`.

**One port for three folders.** `cores/TinStar` equals `cores/FrontLine` file for file, `sys/` included. `cores/WildWestern` differs in one file, the DE10's `.qsf`: three
lines about how the DE10 bitstream is written (`GENERATE_RBF_FILE`, two compression settings). No source file differs.

## ROMs and downloads

`de25/FrontLine.mra`, `TinStar.mra` and `WildWestern.mra` (all with the rbf name `Arcade-FrontLine`) are this port's; `tb/de25/frontline_mra.py` builds them from the zips and compares them with the loader's places and MAME's: PASS.
The right stick aims, the four face buttons too; fire is R, the second button L. No cocktail switch: the core has no pad for its second player.

MiSTer-devel's `Arcade-TaitoSystemSJ_MiSTer` has MRA files of the same image for the rbf name `TaitoSJ`. **Its files of 2026-03 have bit 0 of index 1 the other way round** (upright games 1, others 0) than its files of 2024 and than this text
wants, READ in `Arcade-TaitoSJ.sv`: set, the picture is not turned. Ours have it as in 2024. The first board run decides.

The core reads:

| Index | Bytes (hex) | Content, from `rtl/rom_loader.sv` |
|---|---|---|
| 0 | 0, 8000 | main CPU, 0000-7FFF |
| | 8000, 8000 | main CPU behind the bank switch (`D50E` bit 7), the whole of 0000-7FFF: a set with one switched 8K at 6000 repeats its first 6000 here |
| | 10000, 8000 | graphics ROM, read through `D404`-`D407` |
| | 18000, 4000 | sound CPU |
| | 1C000, 100 | layer PROM |
| | 1C100, 700 | gap. It must be there: these bytes go to the 68705's ROM too, and the next part overwrites them |
| | 1C800, 800 | 68705 |
| | 1D000, 1000 | main CPU, E000-EFFF (Front Line). All that follows wraps into the same 4K |
| 1 | 1 | bit 0: the other orientation. Bit 1: Alpine Ski's protection answers. Bit 2: the 68705 is there |
| 254 | up to 8 | switches: byte 1 is `DIP1` (read at `D40A`), 2 and 3 `DIP2`, `DIP3` (ports of the first sound chip). Byte 0 is unused; 5 and 6 reach a debug input that nothing reads |
| 3, 4 | hiscore table, scores | `rtl/hiscore.v`. See "Upstream's own faults" |

The set length for index 0 is 1E000 with the last part, 1D000 without. Front Line and The Tin Star need bit 2 of index 1; Wild Western has no 68705.

Button order, both boards: Button 1, Button 2, Coin A, Start 1P, Coin B, Start 2P, Service, Pause, Gun Right, Gun Left, Gun Down, Gun Up.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`, `CLK_VIDEO`, picture, sound, 68705 | 48 MHz | 48 MHz | 0 ppm |
| `outclk_1` | main Z80 and its side of the RAMs | 32 MHz | 32 MHz | 0 ppm |
| `outclk_2` | nothing | 6 MHz | not made | |

- `de25/core_mhz` is `48 32`: one IOPLL on the board's 50 MHz (BF23), no cascade, no reconfiguration, never the trimmable V16.
- Rates, as on the DE10: dots 6 MHz, 384 x 264, 15.625 kHz, **59.19 Hz**; main Z80 4 MHz, sound Z80 3 MHz, sound chips 1.5 MHz, 68705 750 kHz.
- `vsync_adjust` with standard 1080p needs about 146.5 MHz, below the framework's limit of 148.5 MHz.
- The two dividers start at one common edge of both clocks, after the PLL's lock (`de25/rtl/start_a5.v`). On the DE10 they start while the PLL locks, so their
  relation is not fixed there; the one here is the one both dividers would have from a common start.

## One edge

Upstream clocks about 40 groups of registers from other registers and from gates: `clkm_6MHZ`, `clkb_6MHZ`, `clkm_1p5MHZ`, `clkm_4MHZ`; a chain from `HPIX[0]` over `nVINC` and `VPIX[4]` to `VBL`;
`PH01`, `PH45`, `PH67`, `~HPIX[0]`; every write strobe of the main CPU (`SPH1`, `SMD12`, `SOFF`, `EPORT1`...), which clocks its register as `WR_n` rises; gates before the hit registers. Here all of them run on
48 or 32 MHz with an enable that is high in the clock before the made clock would rise.

- **A register takes what its input was before that edge.** Data of the same edge come later than the made clock only if the DE10's routing makes it so; no constraint of the DE10
  project says it (its SDC knows one of these clocks). It is the reading under which the picture works: `CD_CHA` takes the scroll phase that its tile was read with, not the next one.
- `de25/rtl/T80pa_a5.vhd` is `T80pa.vhd` with two more outputs, `WR_END` and `RD_END`: `WR_n` or `RD_n` rises at the next edge. So a register behind a strobe changes in the same clock as on the DE10.
- **Asynchronous clears** (`HTCLR`, the interrupt acknowledges, `WR5000`, `U68B`, `OBJOFF`, `EXROM2`): the register clears at the next clock, and a gate at its output shows the clear at once.
- **The hit registers' clock** is a gate with `clkm_6MHZ` in it. The gate closes just after the edge that closes it, so the DE10's register gets a second, short pulse there. It brings the same bits again, so it matters only
  if the CPU clears the hits in between. The port counts it; whether a given DE10 build does is the routing's affair.
- `PROT_SEL` (Space Cruiser's answer) turns its byte over when the address arrives; a gate shows it in the same clock.
- The watchdog's counter is cleared and never counts upstream (it is 0 for ever), so it is a constant here.

## RAMs

This family has no RAM with two ports on two clocks that both write, or that both read while one writes. `de25/rtl/mem_a5.v` replaces `rtl/dpram_dc.vhd`:

| RAM | Shape | M20K (EST) |
|---|---|---|
| ROMs | 3 x 32K, 16K, 4K, 2K, 256 x 8 | 60 |
| Character RAM, written at 32 MHz, read at 48 | 3 x 4K x 8 | 6 |
| Tile map; column scroll; sprite list: a second copy for the CPU's own reads | 2 x 4K, 2 x 256, 2 x 256 x 8 | 8 |
| Colours | 64 x 16 | 1 |
| Work RAM, both ports write | 2K x 8 | 1 |
| Kick Start's RAM, sound RAM | 2K, 1K x 8 | 2 |
| Line buffers | 2 x 256 x 4 | 2 |
| Audio filters: coefficients and samples, two of each | 512 x 16, 128 x 32 | 4 |
| Hiscore, scandoubler, HQ2x, gamma, the turned picture's queue | | 15 |

- **Work RAM**: the 68705's port runs on 32 MHz here, not 48. Its address, data and strobe come from the 68705, whose clock is 750 kHz, and stand still for a microsecond and more. The byte is in the RAM up to one clock
  sooner or later than on the DE10, while the main CPU is off the bus.
- **`jtframe_fir.v`** reads its array without a clock. Here the coefficients and the samples are two block RAMs, read one clock ahead at an address that already stands: the same output in the same clock.
- The 68705's 112 bytes are read without a clock and stay in registers.
- A read of a character, tile, sprite or colour byte in the very clock in which the CPU writes it is undefined on the DE10 (two clocks) and here.

**Look at 276007, 276009 and 276012 in the first synthesis report**: thousands of registers more than expected means a RAM was not found.

## SDRAM and DDR

- **SDRAM: not used.** Upstream leaves the pins floating; here they are at rest with `SDRAM_CKE` low. There is no memory timing and no bench for it.
- **DDR: the turned picture only**, written by `screen_rotate`: a dot every 167 ns, every 83 ns with a CRT effect, every 42 ns with HQ2x. The plain port takes a word in about 72 ns, the fast one in 29 to 37 ns
  (measured on a board with another core). With HQ2x the plain port loses dots and the fast one none, up to 41 ns (`frontline_rotate.sh`). So `MISTER_DE25_DDRAM_LL` is set.
- Nothing reads the DDR: `de25/sdc_messages.allow` accepts the two timing messages about read queues that do not exist, as in the Mad Planets port.

## Other changes

All under `MISTER_DE25`; `tb/de25/frontline_de10_same.sh` shows that the DE10 text outside `sys/` is upstream's, token for token.

- `Arcade-TaitoSJ.sv`: the framework's port list, the link's token in the menu's first field, SDRAM pins at rest, the PLL. No menu entry is gone.
- Names declared before their first use: `Arcade-TaitoSJ.sv`, `TaitoSJCore.v`, `TaitoSJ_objbus.v`, `TaitoSJ_game_sound.v`, `mcu_glue.v`, `hiscore.v`.
- Inputs without a driver upstream get the 0 that they have there: `hs_data_out`, the ports A and B of three sound chips, the third input of the second audio filter, the unused ports of the hiscore RAMs.
- Not listed, because nothing uses them: the other T80 wrappers. `T80_Pack.vhd` comes first in the list.
- SDC: `FrontLine_DE25.sdc` has one line, no timing into the first of the two flip-flops that take the PLL's lock.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads with both sticks |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD rows; downloads. The core takes a byte on any clock; simulated at 7 only |
| `MISTER_DE25_DDRAM_LL` | above |
| `MISTER_FB` | the DE10's: the turned picture |

Not set: `MISTER_LW_EVT` (no host uses it), disk slots, `MISTER_DE25_DDRAM2`.

## The DE10 project

`Arcade-TaitoSJ` now builds with the framework's `sys/`, not upstream's copy. Upstream had changed four files there, `pll_audio` and `pll_hdmi` with their `.qip`: a newer wizard (24.1) wrote them again, for the same
frequencies. They are not carried over. **Not run: a Quartus build for the DE10 and a DE10 board check. Both are owed before a DE10 release from this branch.**

## Size (EST)

About 100 M20K for the core and 155 to 170 of 358 with the framework; 6,000 to 9,000 ALMs for the core (two Z80s, a 68705, four sound chips, two filters), 18,000 to 23,000 of 46,800 (38 to 49 %) with it.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre FrontLine_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` (vendor baseline in place) | passed |
| `tb/de25/static.sh` | passed |
| `tb/de25/frontline_de10_same.sh` | passed, 84 checks; `sys/` is not part of it |
| `tb/de25/frontline_top.sh`, and `F` | `de25_top` elaborates with the project's files and macros; no late, undriven or doubly driven net, no loop and no latch in `emu`; 6 planted faults found |
| `tb/de25/frontline_start.sh` | passed: 126 moments of the PLL's lock; 2 planted faults seen |
| `tb/de25/frontline_emu.sh` | passed: `emu` with the real `hps_io` and the project's macros beside upstream's text, on every edge of both clocks from the end of the download on, 0 differences in 22 groups of signals: both Z80s, 68705, latches, scroll, layers, sprites, line buffers, hits, sound, the scaler's input, the turned picture's DDR words in their order. Three runs of 6 to 9 frames: with the 68705, 16 pad buttons, both sticks, autofire, pause, a reset from the menu; without it, HQ2x; the other orientation, CRT 75 %. One control |
| `tb/de25/frontline_emu.sh faults` | 14 planted faults, each found (run before the sticks and the menu's reset were added to the first run) |
| `DLY=0 tb/de25/frontline_emu.sh +frames=3` | ends in FAIL, as it should: data after the made clocks give another picture ("One edge"), first in the scroll, one edge after a write of the CPU. Both Z80s, the 68705 and the sound stay equal |
| `tb/de25/frontline_mra.py`: the three MRAs with the real ROMs, from outside the repository | PASS |
| `tb/de25/frontline_rotate.sh` | passed, 3 planted faults seen |
| The same bench with Front Line's own ROMs from outside this repository (`ROM=`) | 0 differences in 13 frames from the start; the game's picture was still black then |
| The core alone (`taitosj_fpga` of this port, no upstream beside it) with each game's own ROMs from outside this repository | looked at, one frame in 20 or 30: Front Line (1000 frames), The Tin Star and Wild Western (900 each) show title, coin text and attract play. Wild Western first shows a screen of mixed tiles for about 3 s; whether the DE10 does too was not compared |
| `de25_top` in simulation with this core | **not run**: it is elaborated only |
| The dimming after 10 s, a hiscore table | **not run** |
| Quartus Prime Pro, a board | **not run** |

`frontline_emu.sh` edits upstream's side so that a simulator can run it (`frontline_ref.py` lists the edits): the input of each register behind a made clock is 3 ns late, the hit gate 4 ns, and the dividers start with this board's.
What a read of a RAM gives in the clock of a write is the bench's own model on the upstream side, not Altera's.

The benches use a netlist that GHDL makes of the VHDL Z80; Quartus reads the VHDL itself, which GHDL also accepts as VHDL-93.

## Risks

1. **Paths between the two clocks have 10.4 ns.** The longest: the 32K ROMs and the read multiplexer (48 MHz) into the Z80 (32 MHz); the Z80's address into the ROMs. The DE10 has the same limit.
2. RAM inference, above.
3. "One edge": if a DE10 build routes a made clock later than its data, its picture can differ in single dots beside a CPU write. The port has the constant answer.

## First board test

1. Front Line: title, colours, soldiers in front of and behind the ground, the scrolling field, both sticks, firing, sounds, a coin.
2. The Tin Star (another 68705), Wild Western (none).
3. "Orientation", HQ2x and a CRT effect with the picture turned and not turned; pause by pad and by the menu, the dimming after 10 s; aim speed, deadzone, autofire.
4. The same scenes beside a DE10-Nano, for sound level and pitch.

## Upstream's own faults, kept as they are

- **High scores do nothing.** The core never connects the hiscore module to the game's RAM: it reads 0 and its writes go nowhere. With a score table in the MRA the menu shows "Autosave Hiscores", without effect, on both boards.
- The dim timer is told 38 MHz and runs at 48, so the picture dims after 7.9 s, not 10.
- Player 2 has no controls of its own.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Read in the files' heads. The folder holds no licence of its own for the author's files.

| Part | Files in this build | Licence |
|---|---|---|
| `Arcade-TaitoSJ.sv`, `rtl/{TaitoSJCore,TaitoSJ_objbus,TaitoSJ_sync_bus,TaitoSJ_hit_bus,TaitoSJ_game_sound,TaitoSJ_ram,ttl_chips,mcu_glue,Mc68705p3}.v` | 10 | **none stated** |
| `modules/sound-jt49/hdl/*`, `rtl/jtframe_{fir,dcrm,jt49_filters}.v` | 11 | GPL-3.0-or-later, Jose Tejada |
| `rtl/hiscore.v`, `rtl/pause.v` | 2 | GPL-3.0-or-later |
| `rtl/controls/*` | 3 | GPL-3.0-or-later |
| `modules/cpu-t80/{T80,T80_ALU,T80_MCode,T80_Pack,T80_Reg}.vhd`, `de25/rtl/T80pa_a5.vhd` after `T80pa.vhd` | 6 | BSD style, Daniel Wallner; a second copyright line, Sorgelig, in four |
| `rtl/rom_loader.sv` | 1 | MIT, Kitrinx |
| `rtl/firjt49.hex` | data | none stated |
| `sys/` | | GPL-2.0-or-later or later versions, by file; `sys/de25`, `de25/`, `tb/` GPL-3.0-or-later |

Not in this build: `rtl/dpram_dc.vhd` (none stated), `rtl/pll.v` (Altera's notice), `rtl/pll/pll_0002.v` (none stated), `modules/cpu-t80/Z80.vhd` (none stated), the other T80 wrappers (BSD style).

## Framework requests

None.

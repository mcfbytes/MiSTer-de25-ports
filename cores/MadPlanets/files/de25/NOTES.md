# Mad Planets on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 20,482 ALMs, 153 M20K blocks. Games that started and showed the right picture: Mad Planets (Twin Stick). Coin, start and controls react on a pad. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `4663fc9`, upstream's `cores/MadPlanets` unchanged (`meathax/meatsauce` `00383ea`), built on a public Q*bert core. Framework:
Template_MiSTer `5c409db`, copied unchanged in one commit. Project: `MadPlanets_DE25`; the DE10 project is `Arcade-QBert`.

The core runs the Gottlieb boards of `mod` 0 to 7 (Q*bert, Mad Planets with twin-stick controls, Krull, Reactor and others). All menu
options, DIP switches, pause, score saving and the rotated picture are there. Only the analog video output, which this board has not, is missing.

## Clocks

| Clock | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `clk_sys` | video, sound, downloads, `hps_io`, `CLK_VIDEO` | 40 MHz | 40 MHz | 0 ppm |
| `core_clk` | the 8088's `CORE_CLK` | 80 MHz | 80 MHz | 0 ppm |
| 50 and 25 MHz | nothing | made | not made | |

- `de25/core_mhz` is `40 80`: one IOPLL on the board's 50 MHz (BF23), integer counters, no cascade, no reconfiguration, never the trimmable V16.
- The rates that follow are the DE10's: pixel 5 MHz, 318 dots x 256 lines, 15.72 kHz, **61.42 Hz**, 8088 5 MHz, 6502 894,886.25 Hz.
- `vsync_adjust` 1 or 2 with standard 1080p needs 152 MHz; the framework stops at 148.5 MHz and refuses. 720p fits.

## One clock

Upstream clocks about 20 groups of registers from other registers and from gates (`clk_10`, `clk_5`, `sound_clk`, `HBLANK`, `~CLK & G8_nQ2`,
`WR_n`...). On this board each of them runs on `clk_sys` (the 8088's side on `core_clk`) with an enable that is high in the clock before the
made clock would rise. So a register takes what its input was **before** that edge.

- That is the only reading under which the board works. The sprite line buffers J10 and J11 are written with `CLK5 | CLK` as write enable at `CLK`'s own
  edge: seen after the edge, the enable is always off and no sprite is ever stored.
- `negedge PHI2` of the RIOT follows the same rule (`CE_N`).
- `WR_n` as a clock: `biu_min.v` gives out `WR_END`, high in the `core_clk` period before `WR_n` rises.
- The dividers wait for the PLL's lock, so CPU, pixel and picture counters keep upstream's power-up relation.
- **Where the DE10 is not certain itself.** The 8088 writes the colour RAM while the picture reads it, across clocks that no constraint relates, so the
  dot drawn while its byte changes may show the old or the new colour, depending on the DE10's routing. `TD=0 mp_lock.sh` gives upstream the other order.
  With `mod` 2 over 6 frames the picture then differs in 8 of 3.9 million clocks: two dots, each during a palette write (one dot with seed 2, one with seed 3).
  With `mod` 7 it differs in none. The sprite buffers, counters, both CPUs, the sound, the scores and every RAM stay equal. A run with differences ends in FAIL.

## Copies

Files whose clocking changes are copies in `de25/rtl/`, listed in the originals' place. `tb/de25/mp_copies.py` makes them from upstream's files and
checks them; do not edit them by hand.

| Copy | Change |
|---|---|
| `mylstar_board_a5.v`, `ma216_board_a5.v`, `cpu6502_a5.v`, `riot_a5.v` | the enables. The first: names declared before use. The second: `SB1` (no driver upstream) is 0, and `audio_out_u`, a port `VotraxSound` has not, is out |
| `votrax_sound_a5.vhd` | the 64-bit division by a constant, in one clock, is a table of 256 words |
| `iir_filter_slow_a5.vhd` | two `report` statements out |
| `sc01a_a5.vhd` | an expression in a port map is a signal: it is not VHDL-93 |

Written by hand: `ttl_a5.v` (the clocked 74xx cells with an enable), `mem_a5.v` (the RAMs), `pll.sv`.

Edited in place, under `MISTER_DE25` only: `Arcade-QBert.sv`, `rtl/hiscore.v`, `rtl/8088/{biu_min,i8088,mcl86_eu_core}.v`. `tb/de25/mp_de10_same.sh` shows
that the DE10 text outside `sys/` is upstream's, token for token.

**The DE10 project is affected by the framework import.** `Arcade-QBert` now builds with the framework's `sys/`, not upstream's older copy. Upstream had no
change of its own there: each of its `sys/` files is in the Template's history. **Not run: a Quartus 17 build and a DE10 board check. Both are owed before a DE10 release from this branch.**

- The latch on `IP4740` ("Diagonal joystick" on, in games that have no such mode) is a register with the same answer.
- Nets without a driver (`ioctl_wait`, three bits of `system_signals`) are tied to 0, which Quartus 17 gives them.

## Memory plan

**The core has no SDRAM controller and uses no SDRAM**: ROMs and RAMs are all block RAM, on the DE10 too. The SDRAM pins are idle with `SDRAM_CKE`
low, so there is no SDRAM timing to recompute and no bench for it. DDR is used by the rotated picture only.

| RAM | Shape | M20K (EST) |
|---|---|---|
| 8088 ROMs, tile ROM | 6 x 8K x 8 | 24 |
| Sprite ROMs | 4 x 16K x 8 | 32 |
| Sound ROMs, work RAM | 2 + 6 of 2K x 8 | 8 |
| 8088 microcode, `microcode.mem` beside `eu_rom.v` | 3962 x 32 | 8 |
| Tile RAM with its CPU copy, sprite RAM, line buffers | | 7 |
| Scores: two of 4K x 8, tables | the framework's `a5_tdp` | 8 |
| Scandoubler, HQ2x | | 6 |
| Colour RAM, the 16 x 4 cells, the RIOT's 128 x 8 | registers | 0 |

A read during a write gives the old byte, as in upstream's text. The score RAM is a true dual-port on one clock; a port reads back its own write.

## Host links and macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads with both sticks |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=5` | OSD; downloads. The core takes a byte on any clock and never raises `ioctl_wait` |
| `MISTER_FB` | the DE10's: the rotated picture |
| `MISTER_DE25_DDRAM_LL` | the fast DDR port, next section |

Not set: `MISTER_LW_EVT` (no host uses it), sector and mount slots (no disks), `MISTER_DE25_DDRAM2`.

Download indexes, as upstream: 0 ROM set, 1 `mod`, 254 DIP switches, 3 score table, 4 score file (also read back).

## The rotated picture

`screen_rotate` writes one DDR word a dot: every 200 ns, 100 ns with a scandoubler effect, **50 ns with HQ2x**. The plain port takes a word in about 72 ns and
the fast one in 29 to 37 ns (measured on a board with another core). `tb/de25/mp_rotate.sh`: the plain port loses 12 % of the words with HQ2x, the fast one none, up to 41 ns.

## Size (EST)

About 5,000 to 8,000 ALMs and 95 M20K for the core; 17,000 to 21,000 ALMs of 46,800 and 150 M20K of 358 with the framework. DSP use of the speech chip's filters is not estimated.
Thousands of ALMs more means a RAM went into registers.

## Checks

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre MadPlanets_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict` (vendor baseline in place) | passed |
| `tb/de25/static.sh` | passed |
| `tb/de25/mp_de10_same.sh` | passed: 5 files token for token, the rest byte-identical; `sys/` is not part of it |
| `python3 -I tb/de25/mp_copies.py`, `--control` | passed, 7 copies; each hand edit is found |
| `tb/de25/mp_top.sh`, and `F` | `de25_top` elaborates with the project's files and macros; no late, undriven or doubly driven net and no latch in `emu`; 6 planted faults found |
| `tb/de25/mp_lock.sh` | passed: `emu` beside upstream's, on every clock from the ROM download on: picture, sync, scaler input, sound, both CPUs' buses, latches, scores, RAMs. `mod` 0, 1, 2, 5, 7; flip, HQ2x, CRT effect, pause; 4 to 8 frames each |
| `tb/de25/mp_lock.sh sound` | passed: 1 second of the sound board, 43 phonemes, 0 differences; the speech table, 256 of 256 |
| `tb/de25/mp_lock.sh faults` | 8 planted faults, each found |
| `tb/de25/mp_boot.sh` | passed: `emu` with the real `hps_io` and the project's macros, started over `HPS_BUS` as Main does; nine pad buttons, each alone on its own input bit. `+nopad` fails, as it must |
| `tb/de25/mp_rotate.sh` | passed, 3 planted faults found |
| `de25_top` in simulation with this core | **not run**: it is elaborated only. The framework's `tb/de25/top.sh` simulates it with the Template's `emu` |
| The DE10 project with the new `sys/`: Quartus 17, a DE10 board | **not run** ("Copies") |
| Quartus, a board, a real game | **not run**. All ROM data were made up (`tb/de25/mp_prog.py`) |

`mp_lock.sh` edits upstream's side so that a simulator can run it: made clocks come 1 ns after their register and data 6 ns after (`tb/de25/mp_ref.py`). The bench ends
the reset just after a VSync: an NMI before a program has set its vector goes astray, on every board.

## Risks

1. **`core_clk` at 80 MHz.** The MCL86's microcode loop and the 8088's read path must close in 12.5 ns. Upstream registered some of them for the DE10; the first timing report decides.
2. **The speech chip's filters** at 40 MHz are the other long paths.
3. HQ2x together with the scaler's own DDR load is measured with other cores only.
4. At 61.42 Hz `vsync_adjust` 1 and 2 need 720p ("Clocks").

## First board test

1. Mad Planets: picture upright, sprites whole, both sticks, dial aim, speech and effects; then "Orientation: Horz", flip, HQ2x.
2. DIP switches, pause by pad and menu; a score saved, power off, and there again.
3. Q*bert (`mod` 0) and Reactor (`mod` 7), which has the other address map.
4. The same scenes beside a DE10-Nano, for sound level and speech pitch.

## Upstream's own faults, kept as they are

- `VotraxSound` is told 50 MHz and gets 40, so the speech clock is 0.8 of the intended one, on both boards.
- `E13_Q` and `SB1` have no driver; `jtag.cdf` is named but not in the repository.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

| Part | Licence |
|---|---|
| `Arcade-QBert.sv`, `sys/` | GPL-2.0-or-later in the headers; `sys/de25`, `de25/`, `tb/` GPL-3.0-or-later |
| `rtl/hiscore.v`, `rtl/controls/*` | GPL-3.0-or-later |
| `rtl/8088/biu_min.v`, `mcl86_eu_core.v` | MIT, MicroCore Labs |
| `rtl/sc01a/{sc01a,sc01a_filter,sc01a_resamp,iir_filter_slow}.vhd` | BSD-3-Clause, shufps |
| `rtl/6502/cpu6502.v` | Arlet Ottens' own permissive notice; `ALU.v` has none |
| `rtl/{mylstar_board,ma216_board,dpram,ram,riot,sc01}.v`, `rtl/votrax_sound.vhd`, `rtl/7400/*`, `rtl/8088/{i8088,eu_rom}.v`, `microcode.mem`, the ROM tables of `rtl/sc01a` | **none stated** |

## Framework requests

None.

## First Quartus build, 2026-12-29

20,482 ALMs (44 %), 153 M20K, setup slack 3.135 ns. The build stopped at the timing messages: `screen_rotate` never reads, so the DDR port's two read
queues do not exist in the netlist and their rule finds nothing. `de25/sdc_messages.allow` accepts these two messages.

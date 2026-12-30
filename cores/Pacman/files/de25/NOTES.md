# Pacman on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 19,084 ALMs, 129 M20K blocks. Games that started and showed the right picture: Ali Baba and 40 Thieves, Birdiy, Crush Roller (Set 2), Dream Shopper, Eeek! (Pac-Man Conversion), Eggor, Eyes (US, Set 1), Jr. Pac-Man, Jump Shot, Lizard Wizard, Mr. TNT, Ms. Pac-Man, Number Crash, Pac-Man - Puck Man (JP, Set 1), Pac-Man Club- Club Lambada (AR), Pac-Man Plus, Pac-Manic Miner, Ponpoko, Super Glob (Pac-Man, German) [bl], Van-Van Car, Woodpecker (Set 1). Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `6b5ccb0`, upstream's `MiSTer-devel/Arcade-Pacman_MiSTer`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `Pacman_DE25`; the DE10 project is `Arcade-Pacman`.

All game numbers, menu options that change the HDMI picture, DIP switches, pause, score saving and the rotated picture are there.
"CRT H-sync Adjust" and "CRT V-sync Adjust" move only the analog picture, which this board has not: they are out of the menu and tied to 0.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17
build and a DE10 board check.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_vid`: `CLK_VIDEO` | 48.648 MHz | 48.648 MHz | 0.012 ppm |
| `outclk_1` | `clk_sys`: the board, `hps_io`, downloads | 24.324 MHz | 24.324 MHz | 0.012 ppm |

`de25/core_up`: the core's IOPLL is cascaded from the framework's `pll_up` on the board's 50 MHz (BF23). A single IOPLL misses by 13.3 ppm.
Never the trimmable V16. The top gives the PLL `PLL_UPCLK`, `CLK_50M` and `PLL_UPLOCKED`. No clock is made from logic.

## Memory

**No SDRAM**: ROMs and RAMs are block RAM, on the DE10 too. The SDRAM pins rest with `SDRAM_CKE` low, so there is no controller to check.

**DDR**: only `screen_rotate` writes it, and nothing reads it. No deadline. At 6 MHz pixels HQ2x sends a word every 41 ns: the normal port
(72 ns) loses words, the fast one (29 to 37 ns) none (`tb/de25/pacman_rotate.sh`), hence `MISTER_DE25_DDRAM_LL`. `de25/sdc_messages.allow`
accepts the two messages about the read queues, which are not in the netlist.

## RAMs

All of the core's RAMs are on one clock. `rtl/dpram.vhd` (`altsyncram`) is not listed. The four VHDL files that use it are copied to
`de25/rtl/*_a5.vhd`, made and checked by `tb/de25/pacman_copies.py`.

| RAM | Shape | Here | M20K (estimate) |
|---|---|---|---|
| Jr. Pac-Man program ROM | 64K x 8 | simple dual port (`dpram_difclk`) | 26 |
| program ROM, two halves | 16K x 8 | the same | 16 |
| graphics ROM | 16K x 8 | the same | 8 |
| colour PROMs, wave PROM, Jr. palettes | 32 to 256 x 8 | the same | 5 |
| video, colour and work RAM (CPU on port A, scores on port B) | 4K x 8 | `pacman_ram_a5`: port B's enable gates its write, and its output is held outside the RAM | 2 |
| Ali Baba's RAM | 1K x 8 | `pacman_spe_a5`: one port with an enable | 1 |
| sprite line buffer | 256 x 6 | `pacman_sdp_a5` | 1 |
| sprite positions, sound registers | 16 x 8, 16 x 4 | `pacman_sdp_a5` | 3 or LABs |

`rtl/dpram.vhd` sets no mixed-port mode, so what one port reads of a word the other writes on the same edge is not defined on the DE10.
It is not defined here either.

## Other changes in the core's text

| Where | Change | Why |
|---|---|---|
| the four `_a5.vhd` copies | `entity` before `work.`; `library UNISIM` out (nothing uses it); `entity pacman` in small letters | not VHDL as upstream writes it; GHDL stops on each |
| `Arcade-Pacman.sv` | names declared before use (`mod` and the `mod_*` flags at module scope), SDRAM and SD pins driven | Quartus Prime Pro |
| `rtl/ym2149.sv` | `addr`, `ymreg`, `dout` declared before use | the same |
| `rtl/hiscore.v` | `ram_addr` declared before use, unused RAM ports tied off | the same |

## Host links and macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, the pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD and downloads |
| `MISTER_DE25_DDRAM_LL` | the rotated picture, above |
| `MISTER_DE25_UP` | the cascaded clock |
| `MISTER_FB` | the DE10's |

The DE10 project lists no SDC file of the core's own.

## ROM indices, against `releases/*.mra`

Order in the files: 1, 0, 2 (empty), 3, 4; then the DIP switches (254). `Pac-Man Plus.mra` has no index 2; `Jr. Pac-Man.mra` has 1 and 0 only.

| Index | Contents | Length |
|---|---|---|
| 1 | game number: none (0) or 01 to 12 hex across the 21 files | 0 or 1 |
| 0 | program (to 7FFF), graphics (from 8000), PROMs (to D3FF); Jr. Pac-Man: program to 9FFF, graphics to DFFF, PROMs E000 to E3FF | D400 or less, E400 for Jr., from the core's decode |
| 3 | score configuration: 16 bytes of header, entries of 8 | by game |
| 4 | score file (also read back); the MRA's `nvram size` | 5 to 2048 by game |
| 254 | DIP switches, three bytes in the MRA | 3 |

The ROM files were not seen, so the exact length of index 0 was not checked against them.

## Size (estimate)

About 3,000 to 5,000 ALMs and 62 M20K for the core; with the framework 15,000 to 19,000 of 46,800 ALMs.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Pacman_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` | passed |
| `tb/de25/static.sh` | passed |
| `tb/de25/pacman_de10_same.sh` | passed |
| `tb/de25/pacman_copies.py`, `--control` | passed; a hand edit is found |
| `tb/de25/pacman_top.sh`, `F` | `de25_top` elaborates with the project's files and macros; 4 planted faults found |
| `tb/de25/pacman_ram.sh` | the changed RAMs beside a model of the DE10's, 400,000 cycles; 5 planted faults seen |
| `tb/de25/pacman_rotate.sh` | no lost write at each video rate with the fast port; 3 planted faults seen |
| `tb/de25/pacman_emu.sh`, `maps`, `faults` | passed: the whole `emu` beside the DE10 text through the real `hps_io`, made-up programs, six runs over five game numbers alike in machine, sound and picture; 2 controls; 3 planted faults seen |
| SDRAM controller against a strict chip | none: the core has no controller |
| `de25_top` in simulation with this core | **not run** |
| The DE10 project with the new `sys/`: Quartus 17, a DE10 board | **not run** |
| Quartus, a board, a real game | **not run** |

The DE10 side of the benches uses a written model of `altsyncram` (`tb/de25/pacman_models.sv`), not Intel's, and the VHDL turned into
Verilog by GHDL with the edits of the second table that GHDL asks for (`tb/de25/pacman_net.sh`).

## Risks and first board test

1. The cascade: see that the picture is stable and the sound pitch right.
2. Pac-Man, Ms. Pac-Man, Jr. Pac-Man (scrolling, download decryption), Van-Van Car and Dream Shopper (other sound parts, other turn).
3. A score saved with "Autosave Hiscores" on, power off, and there again.

## Licences

Counted by reading the files `files.qip` lists, and `Arcade-Pacman.sv`. Every one names a licence.

| Named in the file | Files |
|---|---|
| GPL-2.0-or-later | `Arcade-Pacman.sv` |
| GPL-3.0-or-later | `rtl/hiscore.v`, `rtl/pause.v` |
| BSD-style (MikeJ and others) | `rtl/pacman*.vhd` (5), `rtl/ym2149.sv` |
| BSD-style (Daniel Wallner) | the six files of `rtl/cpu/` |
| BSD-style (Arnim Laeuger) | the six files of `rtl/sn76489/` |
| Altera megafunction notice | the PLL files, `rtl/dpram.vhd` (a wrapper of `altsyncram`) |

The repository has `COPYING.GPL3`.

## Framework requests

None.

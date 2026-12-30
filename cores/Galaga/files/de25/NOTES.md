# Galaga on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 22,170 ALMs, 105 M20K blocks. Games that started and showed the right picture: Galaga (Midway, Set 1). Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `7f89f57`, upstream's `MiSTer-devel/Arcade-Galaga_MiSTer`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one commit.
Project: `Galaga_DE25`; the DE10 project is `Arcade-Galaga`.

All game functions, menu options that change the HDMI picture, DIP switches, pause, score saving and the rotated picture are there.
The H and V sync adjustments move only the analog picture, which this board has not: they are out of the menu and tied to 0.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17
build and a DE10 board check.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_48m`: `CLK_VIDEO`, pixel enable | 48 MHz | 48 MHz | 0 ppm |
| `outclk_1` | `clk_sys`: the board, `hps_io`, downloads | 18 MHz | 18 MHz | 0 ppm |

`de25/core_mhz`: one IOPLL on the board's 50 MHz (BF23), no cascade, never the trimmable V16. The core's own `not clock_18` is the falling
edge of the same clock, as on the DE10. No clock is made from logic.

## Memory

**No SDRAM**: ROMs and RAMs are block RAM, on the DE10 too. The SDRAM pins rest with `SDRAM_CKE` low, so there is no controller to check.

**DDR**: only `screen_rotate` writes it, and nothing reads it. No deadline. At 6 MHz pixels HQ2x sends a word every 41.7 ns: the normal port
(72 ns) loses words, the fast one (29 to 37 ns) none (`tb/de25/galaga_rotate.sh`), hence `MISTER_DE25_DDRAM_LL`. `de25/sdc_messages.allow`
accepts the two messages about the read queues, which are not in the netlist.

## RAMs

Agilex 5 has no true dual-port RAM on two clocks. `rtl/galaga.vhd` is copied to `de25/rtl/galaga_a5.vhd` (made and checked by
`tb/de25/galaga_copies.py`), and `rtl/dpram.vhd` is not listed.

| RAM | Shape | Here | M20K (estimate) |
|---|---|---|---|
| CPU 1 ROM | 16K x 8 | simple dual port, written on the rising edge, read on the falling one | 8 |
| CPU 2, CPU 3 ROMs | 4K x 8 | the same | 4 |
| tile and sprite graphics | 8K x 8 | the same | 8 |
| the two MCU programs | 1K x 8 | the same | 2 |
| tile RAM, work RAM 1 (CPU and video on port A, scores on port B) | 2K, 1K x 8 | `de25/rtl/galaga_ram_a5.sv` | 2 |
| work RAM 2 and 3, sprite line buffers, sound registers, constant ROMs | | inferred as upstream writes them | about 12 |

`galaga_ram_a5`: on the DE10 port A (CPU, video) is clocked on the falling edge of `clock_18` and port B (score system) on the rising edge.
Here both are on the falling edge; port B's address, data and write enable are registered on the rising edge first. Every value the core
reads at a rising edge is the DE10's. What both ports do to one word on one edge is answered in logic:

- Port A reads the byte port B writes: forwarded.
- Both write: port A's byte stays, as on the DE10, where port A writes half a cycle later.
- Port B reads the byte port A writes: it gets its previous answer, which is the DE10's byte when port B held that address the cycle before
  and port A did not write it then. The score system holds each address for several clocks, and reads only with the CPUs paused.

## Other changes in the core's text

| Where | Change | Why |
|---|---|---|
| `galaga_a5.vhd`, two tile palette addresses | `'1' & (hcnt xor flip)` | upstream writes 3 bits `xor` 2 bits, an error in Quartus Prime Pro |
| `galaga_a5.vhd`, NMI of CPU 3 | `nmion_n` is a clock enable | upstream writes it as an asynchronous branch that assigns nothing |
| `Arcade-Galaga.sv` | names declared before use, `rgb_out` a `reg`, `dn_addr` 16 bits, SDRAM and SD pins driven | Quartus Prime Pro |
| `rtl/hiscore.v` | `ram_addr` declared before use, unused RAM ports tied off | the same |

**Assumption, not shown**: Quartus 17 reads the 3-bit `xor` 2-bit expression as the 2 bits extended by a zero (as it does for `or`). Any other
reading would leave the DE10 with wrong tile colours. No Quartus 17 run checked it.

## Host links and macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, the pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD and downloads |
| `MISTER_DE25_DDRAM_LL` | the rotated picture, above |
| `MISTER_FB`, `PAUSE_OUTPUT_DIM` | the DE10's |

The DE10 project lists no SDC file of the core's own.

## ROM indices, against `releases/Galaga (Midway, Set 1).mra`

In the file's order: 1 (empty), 0, 2 (empty), 3, 4; then the DIP switches (254).

| Index | Contents | Length |
|---|---|---|
| 0 | `3200a` to `3500d` (CPU 1, 4 x 4K), `3600e`, `3700g` (CPU 2 and 3, 4K each), `2800l`, `2700k` (sprites), `2600j` twice (tiles), `51xx`, `54xx` (1K each) | A800 hex, from the core's address decode |
| 3 | score configuration: 16 bytes of header, two entries of 8 | 32 |
| 4 | score file (also read back) | 51 |
| 254 | DIP switches, three bytes used | |

The ROM files themselves were not seen; their sizes are the ones the core's decode gives.

## Size (estimate)

About 4,000 to 6,000 ALMs and 36 M20K for the core; with the framework 17,000 to 20,000 of 46,800 ALMs.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Galaga_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` | passed |
| `tb/de25/static.sh` | passed |
| `tb/de25/galaga_de10_same.sh` | passed |
| `tb/de25/galaga_copies.py`, `--control` | passed; a hand edit is found |
| `tb/de25/galaga_top.sh`, `F` | `de25_top` elaborates with the project's files and macros; 4 planted faults found |
| `tb/de25/galaga_ram.sh` | the changed RAMs beside a model of the DE10's, 400,000 cycles; 5 planted faults seen |
| `tb/de25/galaga_rotate.sh` | no lost write at each video rate with the fast port; 3 planted faults seen |
| `tb/de25/galaga_emu.sh`, `faults` | the `emu` beside its DE10 text through `hps_io`, 3 option sets: CPUs, score system, sound, picture and DDR words alike; 2 controls; 3 planted faults seen |
| SDRAM controller against a strict chip | none: the core has no controller |
| `de25_top` in simulation with this core | **not run** |
| The DE10 project with the new `sys/`: Quartus 17, a DE10 board | **not run** |
| Quartus, a board, a real game | **not run** |

### The DE10 side of the benches

Its RAMs are a written model of `altsyncram` (`tb/de25/galaga_models.sv`), not Intel's. `tb/de25/galaga_net.sh` turns the VHDL into Verilog
with GHDL, and for the DE10 side writes `entity` where upstream leaves it out and zero-extends the `xor` above.

## Risks and first board test

1. Timing has no first report yet: the half-cycle paths between `clock_18` and its falling edge are the ones to read.
2. Galaga: stars, sprites, the explosion (54xx) and the wave sound; coins and both players (51xx); upright and horizontal, flip, HQ2x.
3. A score saved with "Autosave Hiscores" on, power off, and there again.

## Licences

Counted by reading the files `files.qip` lists, and `Arcade-Galaga.sv`.

| Named in the file | Files |
|---|---|
| GPL-2.0-or-later | `Arcade-Galaga.sv` |
| GPL-3.0-or-later | `rtl/hiscore.v`, `rtl/pause.v` |
| BSD-style (Daniel Wallner) | the six files of `rtl/cpu/` |
| Altera megafunction notice | the PLL files, `rtl/dpram.vhd` (a wrapper of `altsyncram`) |
| "Educational use only. Do not redistribute synthetized file with roms. Do not redistribute roms whatever the form. Use at your own risk" (Dar) | `rtl/galaga.vhd`, `rtl/mb88.vhd` |
| **none** | `rtl/{bg_palette,gen_ram,gen_video,rgb,sound_lpf,sound_machine,sound_samples,sound_seq,sp_palette,stars,stars_machine,galaga_video}.vhd` |

`rtl/gen_ram.vhd` carries a copyright line (Peter Wendrich) and no licence. The repository has `COPYING.GPL3`.

## Framework requests

None.

# Donkey Kong on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 19,740 ALMs, 144 M20K blocks. Games that started and showed the right picture: Donkey Kong (US, Set 1), Radar Scope (rev. D). Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `737a576`, upstream's `MiSTer-devel/Arcade-DonkeyKong_MiSTer`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `DonkeyKong_DE25`; the DE10 project is `Arcade-DonkeyKong`.

Donkey Kong, Donkey Kong Junior, Donkey Kong 3, Radar Scope and Pest Place (the `mod` byte), all menu options that change the HDMI
picture or the sound, pause, score saving and the rotated picture are there. "Analog Video H-Pos" and "V-Pos" move only the sync pulses of
the analog picture, which this board has not: they are out of the menu and tied to 0.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17
build and a DE10 board check.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_49`: `CLK_VIDEO` | 49.147727 MHz | 49.147727 MHz | as `de25/rtl/pll.sv` |
| `outclk_1` | `clk_sys`: the board, `hps_io`, downloads | 24.573864 MHz | 24.573863 MHz | under 0.1 ppm |

One IOPLL on the board's 50 MHz (BF23), never the trimmable V16.

### Clocks that upstream makes from logic

| Upstream | Here (`MISTER_DE25`) |
|---|---|
| `dkong_obj.v`: `CLK_4L`, `CLK_3E`, `W_5F2_Q[0]`, `W_5F2_Q[2]` (registers on the falling edge) | the same falling edge of `CLK_24M`, enabled where the register would rise |
| `dkong_obj.v`: `CLK_5L` (a gate of `CLK_12M`) | the rising edge of `CLK_24M` with `CLK_12M` high, where `CLK_5L` rises |
| `dkong_top.v`: the sound board's clock `W_CLK_24576M & ~paused` | `de25_clkgate`, the device's clock gate (enable latched while the clock is low) |

A register so takes what its input was **before** the edge. A made clock reaches its register after the clock that made it, and in upstream's
logic the data that change on that edge (the line buffer's read data through two adders) change later still; a zero-delay simulator sees the
new values instead. The DE10 side of the benches therefore has those data late (`#3`). With that, `tb/de25/donkeykong_obj.sh` finds no
difference. The text itself points the same way: `W_FLIP_4` is the vertical flip's constant while `W_5F2_Q[0]` is low and the horizontal one's after
it, and the line buffer's address has moved from a sprite's first byte (Y) to its second by that edge. Only the values from before the edge
make `W_8H_Q` a sprite's row. No board has shown it yet: **the sprites are the first thing to look at.**

The one known difference: upstream's `clk & ~paused` makes a late pulse when the pause ends while the clock is high; the clock gate does not,
so the sound board resumes one clock later. The emu bench gates the DE10 side's copy the same way.

`radarscp_stars.v` already uses enables when not simulating. Registers on the falling edge of `CLK_24M` and the RAM port on `~CLK_24M`
are half-cycle paths, as on the DE10.

## Memory

**No SDRAM**: ROMs, samples and RAMs are block RAM, on the DE10 too. The SDRAM pins rest with `SDRAM_CKE` low.

**DDR**: only `screen_rotate` writes it, and nothing reads it. No deadline. The samples are block RAM, not DDR. HQ2x at 6 MHz pixels needs
the fast port (`MISTER_DE25_DDRAM_LL`, `tb/de25/donkeykong_rotate.sh`).

## RAMs

`rtl/dpram.vhd` (`altsyncram`) is not listed. `de25/rtl/dkong_dpram.vhd` has its name, generics, ports and port defaults over
`dkong_ram_a5.sv`: the framework's inferred true dual-port form on one clock, with each port's enable gating its write and its output held
outside the RAM. In every instance both ports are on one clock, or port B is unused. A read of a word the other port writes on the same edge
is undefined, as `rtl/dpram.vhd` leaves it too.

| RAM | Shape | M20K (estimate) |
|---|---|---|
| program ROM, sample ROM | 32K x 8, 64K x 8 | 16, 32 |
| sound program, sprite ROMs (4), tile ROMs (2), stars | 4K x 8 (6), 2K x 8 | 13 |
| work, video, sprite RAMs | 1K x 8 (6) | 6 |
| colour PROMs, line buffers, small RAMs | up to 512 x 9 | about 6 |

Each instance also has a register per data bit and port for the held output.

## Other changes in the core's text

All under `MISTER_DE25`, or in a copy.

| Where | Change | Why |
|---|---|---|
| `Arcade-DonkeyKong.sv`, `dkong_top.v`, `dkong_vram.v`, `dkong_obj.v`, `hiscore.v` | names declared before use; SDRAM and SD pins driven | Quartus Prime Pro |
| `dkong_top.v` | unconnected inputs tied: the T80's `OUT0`, `R800_mode`, `DIRSet`, `DIR`; `I_AB`, `I_RSTn`, `I_PALBNK`, `W_W0_WE`, `W_W1_WE`, `W_CNF_EN` (none read, or the VHDL default) | the same |
| `dkong_top.v`, `i8035ip.v` | connections to ports that are not there (`I_DB`, `p2_low_imp_o`) left out | an error in Pro |
| `dkong_wav_sound.sv` | `status0` assigned with `<=` only; the comparison reads the new low bits and the old bit 2, as upstream's did | `=` and `<=` on one variable |
| `dkong_soundboard.sv` | the sound CPU's step as an integer before its size cast | a size cast of a real |
| `mister-discrete/dk_walk.sv` | an unsigned copy of the mixer's two inputs | signed array on an unsigned port |
| `de25/rtl/T80_a5.vhd` (`tb/de25/donkeykong_copies.py`) | `ioq and x"7"` written with nine bits | operands of different lengths |

## Host links and macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, the pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD and downloads |
| `MISTER_DE25_DDRAM_LL` | the rotated picture, above |
| `MISTER_FB` | the DE10's |

The DE10 project lists no SDC file of the core's own.

## ROM indices, against `releases/*.mra`

Order in the files: 1, 0, 2 (empty), 3, 4; then the DIP switches (254, one byte, default 80).

| Index | Contents | Length |
|---|---|---|
| 1 | game number: none or empty (Donkey Kong), 03 (Radar Scope) | 0 or 1 |
| 0 | program from 0, graphics from A000, sound program at E000, PROMs from F000, samples from 10000, by the core's decode | by game; the ROM files were not seen |
| 3 | score configuration, 80 bytes | 80 |
| 4 | score file (also read back): `nvram size` | 179 (Donkey Kong), 171 (Radar Scope) |

## Size (estimate)

About 6,000 to 9,000 ALMs and 75 M20K for the core; with the framework 18,000 to 24,000 of 46,800 ALMs.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre DonkeyKong_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` | passed |
| `tb/de25/static.sh` | passed |
| `tb/de25/donkeykong_de10_same.sh` | passed |
| `tb/de25/donkeykong_copies.py`, `--control` | passed; a hand edit is found |
| `tb/de25/donkeykong_top.sh`, `F` | `de25_top` elaborates with the project's files and macros; 4 planted faults found |
| `tb/de25/donkeykong_obj.sh` | sprite generator and sample player beside upstream's text; 4 planted faults seen |
| `tb/de25/donkeykong_ram.sh` | the RAM beside a model of the DE10's, 400,000 cycles; 3 planted faults seen |
| `tb/de25/donkeykong_rotate.sh` | no lost write at each video rate with the fast port; 3 planted faults seen |
| `tb/de25/donkeykong_emu.sh`, `maps`, `more`, `faults` | passed: the whole `emu` beside the DE10 text through the real `hps_io`, six runs (Donkey Kong, with HQ2x and Flip Screen, Junior's map with emulated effects, Radar Scope, Donkey Kong 3's and Pest Place's maps) alike in machine, sound and picture; 2 controls; 3 planted faults seen |
| SDRAM controller against a strict chip | none: the core has no controller |
| `de25_top` in simulation with this core | **not run** |
| The DE10 project with the new `sys/`: Quartus 17, a DE10 board | **not run** |
| Quartus, a board, a real game | **not run** |

Limits of the emu bench: made-up programs and ROMs, the sound processor runs random bytes; the RAM model is written, not Intel's. The
program is written for Donkey Kong's map, so Donkey Kong 3 and Pest Place run it with fewer of their own parts in use.

## Risks and the first board test

1. Sprites: position, shape, the first column of each (the made clocks above), with Flip Screen too.
2. Sound: walk, jump and stomp samples, the effects in both settings, pause and resume.
3. The clock gate is placed by Quartus; `lint-a5.sh` counts it after a fit. Signals cross between the gated and the free clock: read the
   timing report for them.
4. A score saved with "Autosave Hiscores" on, power off, and there again.

## Licences

Counted by reading the files the project lists. **Several say non-commercial, and several name no licence.**

| Named in the file | Files |
|---|---|
| "freeware for non-commercial use" (Katsumi Degawa) | `rtl/dkong_{top,obj,vram,adec,logic,hv_count,col_pal,sound,wav_sound}`, `i8035ip.v`, `radarscp_stars.v` |
| GPL-2.0-or-later | `Arcade-DonkeyKong.sv` |
| GPL-3.0-or-later | `rtl/hiscore.v`, `rtl/pause.v` |
| GPLv3 (Jegor van Opdorp) | 7 files of `rtl/mister-discrete/`, `natural_log.sv` among them |
| "Free to use & modify" | `rtl/mister-discrete/Log2highacc.sv` |
| MIT | `rtl/dkongjr_iir_filter.v` |
| BSD-style | the 13 files of `rtl/T80/`, 17 of the 25 files of `rtl/t48/` (`rtl/t48/COPYING` is GPL version 2) |
| Altera notice | `rtl/dpram.vhd`, the PLL files |
| **none named** | `rtl/dkong_{bram,dma,soundboard}`, `dkongjr_dac.sv` (an author only in the last two), `rtl/mister-discrete/{LFSR,rate_of_change_limiter}.sv`, the 8 package files of `rtl/t48/` |

The repository has `COPYING.GPL3`. The non-commercial terms hold for every build of this core.

## Framework requests

None.

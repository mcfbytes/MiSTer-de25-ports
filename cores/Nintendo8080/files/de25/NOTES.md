# Sheriff on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 17,169 ALMs, 85 M20K blocks. Games that started and showed the right picture: Sheriff. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `a7c8b85`, upstream's `cores/sheriff` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `Nintendo8080_DE25`; the DE10 project is `Nintendo8080.qsf`.

## Which games

**This source is Sheriff only.** The released core `Arcade-Nintendo8080` serves five games, so it was built from a newer source than the one upstream published.

| Released MRA | With this source |
|---|---|
| Sheriff | works unchanged, below |
| HeliFire, Space Fever, SF-HiSplitter, Space Launcher | **do not work.** They choose a machine with index 5 (`00` is Sheriff) and send switches on index 254. Nothing in this source reads either, and it has one machine's inputs, sounds and colours |

The port must not be released in place of a core that runs all five. It waits for upstream's newer source, or is released for Sheriff alone.

`Sheriff.mra` against the source:

| Index | Content | Source |
|---|---|---|
| 5 | one byte, `00` | not read |
| 0 | 4800 hex bytes: CPU 0000 to 3FFF (2400 of ROM, then zeros), sound CPU 4000, colour PROM 4400 | the same places in `rtl/n8080_board.sv` |
| 3 | 24 bytes, the score table's place: 3 bytes at 60F1 | `hiscore.v` |
| 4 | the saved scores, 3 bytes | `hiscore.v`, read back over the same index |
| - | no switches: the DIP switches are menu entries here | `status[10:8]`, `status[40:36]` |

Button order: Fire, Start 1, Start 2, Coin, Aim Right, Left, Up, Down, Pause, in both.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | everything: board, `hps_io`, `CLK_VIDEO`, `DDRAM_CLK` | 50.4 MHz | 50.4 MHz | 0 ppm |

- `de25/core_mhz` is `50.400000`: one IOPLL on the board's 50 MHz (BF23), for example M 252, N 5, C 50. Never the trimmable V16.
- Rates, as on the DE10: dots 5.04 MHz, 320 x 256 lines, 15.75 kHz, **61.52 Hz**; 8080 2.016 MHz; sound CPU's crystal 6 MHz; sound samples 48 kHz.
- **There is no made clock.** The survey counted 25 nets used with `posedge`. They are `clk` under six names, `reset`, and 18 nets of `t48_core.v` that are each
  `~res_i`, its asynchronous reset. Every register is on the PLL's one output; all rates are enables already.
- `vsync_adjust` 1 or 2 with standard 1080p needs about 152 MHz; the framework stops at 148.5 MHz and refuses. 720p fits.

## Changes

All under `MISTER_DE25`; `tb/de25/nintendo8080_de10_same.sh` shows that the DE10 text outside `sys/` is upstream's, token for token.

| File | Change |
|---|---|
| `Nintendo8080.sv` | the link's token in the menu's first field; SDRAM pins at rest; `game_paused` and `board_audio` declared before use; CRT Adjust off |
| `rtl/n8080_board.sv`, `rtl/n8080_mcs48.sv` | the RAMs, below |
| `rtl/n8080_rotation.sv` | `screen_rotate` drives the DDR port itself. It has a queue here, so upstream's second queue is not needed. Upstream's also drops a waiting write when the game is reset, which this port does not allow |
| `rtl/n8080_video_mixer.sv`, `rtl/vendor/hiscore/hiscore.v` | names used before their declaration |
| `rtl/n8080_crt_adjust.sv` | "M20K" for "M10K" |

- **CRT Adjust** (on/off, H-Size, H-Position, V-Position) is not in this board's menu. It is made for the analog picture, which this board has not.
  On the DE10 the scaler gets the same dots with most settings (`nintendo8080_emu.sh crt`), but not with all: a picture that is wider and not far enough to the right meets the
  next HSync and loses the end of each line, on HDMI too. That is H-Size +1 at H-Position -12 and less, +2 at -4 and less, +3 below +8 (6 of 256 dots at 0), +4 below +16 (13 at 0);
  from a run of every pair of the two, V-Position at 0. That crop is upstream's and has no use on HDMI, so it is not offered here. A status word saved on a DE10 cannot switch it on.
- `rtl/vendor/vm80a/vm80a.v` and `rtl/vendor/crt_adjust/crt_adjust.sv` are the originals of two adapted files. Nothing uses them, so they are not listed.

## RAMs

Each is an `sdp_a5` (one write port, one read port, M20K, old data on a read during a write). The answers are the same on every clock.

| RAM | Shape | M20K (EST) |
|---|---|---|
| CPU ROM | 16K x 8 | 8 |
| Work and picture RAM, a copy for each reader | 2 x 16K x 8 | 16 |
| Colour PROM, sound ROM, sound RAM | 1K x 8, 1K x 8, 64 x 8 | 3 |
| Gamma, scandoubler, HQ2x, the turned picture's queue | | 10 |

Upstream fills its RAMs with 0 by a loop. The `sdp_a5` has none: these blocks start at 0 on this family. The score tables (4 x 8 and 2 x 24 bits) are registers.
**Look at 276007, 276009 and 276012 in the first synthesis report**: thousands of registers more than expected means a RAM was not found.

## SDRAM and DDR

- **SDRAM: not used.** Upstream leaves the pins floating; here they are at rest with `SDRAM_CKE` low. There is no memory timing and no bench for it.
- **DDR: the turned picture only**, written by `screen_rotate`: a dot every 198 ns, every 99 ns with a CRT effect, every 50 ns with HQ2x, on average. The plain port takes
  a word in about 72 ns, the fast one in 29 to 37 ns (measured on a board with another core). With HQ2x the plain port loses dots and the fast one
  none (`nintendo8080_rotate.sh`, `nintendo8080_emu.sh`). So `MISTER_DE25_DDRAM_LL` is set.
- Nothing reads the DDR: `de25/sdc_messages.allow` accepts the two timing messages about read queues that do not exist, as in the Mad Planets port.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads with both sticks |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD rows; downloads. The core takes a byte on any clock; simulated at 7 only |
| `MISTER_DE25_DDRAM_LL` | above |
| `MISTER_FB` | the DE10's: the turned picture |

Not set: `MISTER_LW_EVT` (no host uses it), disk slots, `MISTER_DE25_DDRAM2`.

SDC: `Nintendo8080.sdc` holds `derive_pll_clocks` and `derive_clock_uncertainty` only; the framework's files do that.

## The DE10 project

`Nintendo8080` now builds with the framework's `sys/`, not upstream's older copy of the Template's. Upstream had no change of its own there.
**Not run: a Quartus 17 build and a DE10 board check. Both are owed before a DE10 release from this branch.** The picture up to the scaler's input is the
same with upstream's video files and with the framework's (`nintendo8080_emu.sh`).

## Size (EST)

About 4,000 to 6,000 ALMs and 37 M20K for the core; 16,000 to 20,000 ALMs of 46,800 (34 to 43 %) and 90 to 105 M20K of 358 with the framework.
The Mad Planets port, a larger core, came to 20,482 ALMs and 153 M20K in its first fit.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Nintendo8080_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` (vendor baseline in place) | passed |
| `tb/de25/static.sh` | passed |
| `tb/de25/nintendo8080_de10_same.sh` | passed: 7 files token for token, the rest byte-identical; `sys/` is not part of it |
| `tb/de25/nintendo8080_top.sh`, and `F` | `de25_top` elaborates with the project's files and macros; no late, undriven or doubly driven net, no loop and no latch in `emu`; 6 planted faults found |
| `tb/de25/nintendo8080_emu.sh` | passed: `emu` with the real `hps_io`, loaded in the order of `Sheriff.mra`, beside the DE10 text with upstream's video files: CPU, inputs, scores, picture at the scaler's input and sound the same on every clock, the turned picture's DDR words the same. Four runs: plain, X as 1, HQ2x turned the other way, CRT effect not turned. 24 pad buttons, pause, scores restored and read back, a reset from the menu |
| `tb/de25/nintendo8080_emu.sh faults` | 7 planted faults, each seen |
| `tb/de25/nintendo8080_emu.sh crt` | passed: 8 settings with the same dots, 4 with the crop named above |
| `tb/de25/nintendo8080_rotate.sh` | passed, 3 planted faults seen |
| `de25_top` in simulation with this core | **not run**: it is elaborated only |
| Keyboard, analog sticks, "Rotate" aiming, gamma tables | **not run**: their text is upstream's and the framework's |
| Quartus Prime Pro, a board, a real game | **not run**. All ROM data were made up (`tb/de25/nintendo8080_prog.py`) |

## Risks

1. The sound chip's model (`rtl/sheriff_sn76477.sv`) does four 36-bit steps, a multiplication and a table in one 19.8 ns clock. It is the longest path to look for.
2. RAM inference, above.
3. At 61.52 Hz `vsync_adjust` 1 and 2 need 720p.

## First board test

1. `Sheriff.mra`: title, colours, both sticks, shots, sounds, coin and starts, the cocktail switch.
2. Turned picture; clockwise; 180 degrees; HQ2x and a CRT effect with it; each Scale entry.
3. A new high score, OSD open, power off, and there again.
4. The same scenes beside a DE10-Nano, for sound level and pitch.
5. `HeliFire.mra`: expected **not** to work ("Which games").

## Upstream's own remarks

Its files say that the sync position and the interrupt's phase are not confirmed on a real board. `rtl/sheriff_sn76477.sv` names `docs/licenses/MAME-BSD-3-Clause.txt`, which the folder
does not hold.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Read in the files' heads.

| Part | Licence |
|---|---|
| `Nintendo8080.sv`, `rtl/n8080_{board,controls,cpu,mcs48,rotation}.sv`, `rtl/sheriff_sn76477.sv` (values after MAME, BSD-3-Clause) | GPL-2.0-or-later |
| `rtl/n8080_{gamma_guard,interrupt_path,video}.sv`, `rtl/n8080_crt_adjust.sv` and `rtl/vendor/crt_adjust/` (Umberto Parisi) | GPL-3.0-or-later |
| `rtl/vendor/hiscore/hiscore.v` | GPL-3.0-or-later, Alan Steremberg, Jim Gregory |
| `rtl/n8080_{scaling,video_mixer}.sv` | "GPL", after the Template's files |
| `rtl/n8080_vm80a_ce.v`, `rtl/vendor/vm80a/vm80a.v` | CC-BY 3.0, 1801BM1 |
| `rtl/vendor/t48/t48_core.v`, `rtl/sheriff_sn_constants.svh` | **none stated in the file.** `rtl/n8080_mcs48.sv` calls the first "the BSD T48 kernel" |
| `rtl/pll.v`, `rtl/pll/pll_0002.v` | Altera's tool. Not in the DE25 build |
| `sys/` | GPL-2.0-or-later or later versions, by file; `sys/de25`, `de25/`, `tb/` GPL-3.0-or-later |

## Framework requests

None.

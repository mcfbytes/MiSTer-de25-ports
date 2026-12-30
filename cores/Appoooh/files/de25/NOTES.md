# Appoooh on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 16,865 ALMs, 239 M20K blocks. Games that started and showed the right picture: Appoooh, Robo Wres 2001. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `d0c83a4`, upstream's `cores/appoooh` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `Appoooh_DE25`; the DE10 project is `Arcade-Appoooh.qsf`.

The core runs Appoooh (ROM set at download index 0) and Robo Wres 2001 (index 1, with the 315-5179's decryption). Nothing is left out but the analog
video output, which this board has not.

## Clocks

| Clock | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `CLK_50M` | everything: board, `hps_io`, `CLK_VIDEO`, `DDRAM_CLK` | the board's 50 MHz | the board's 50 MHz at BF23 | 0 ppm |

- **The core has no PLL.** `rtl/pll.v` (20 MHz) is in the DE10 project and nothing uses it. So this project has no `de25/core_mhz`, does not list
  `de25_pll_core.ip` and gives no place for it. `make-ip.sh` writes that file all the same; it is not part of the build.
- `CLK_50M` is BF23 behind the framework's gate, never the trimmable V16. It has no edge before the fabric is released; the core needs none.
- All rates are enables from three 32-bit accumulators, as on the DE10: CPU and PSGs 3.072 MHz, ADPCM 384 kHz, dots 4.9152 MHz.
  320 dots x 256 lines, 15.36 kHz, **60.00 Hz**.
- Every register is on `posedge CLK_50M`. There is no made clock, no `negedge` clock and no crossing inside the core. `running` clears the CPU
  asynchronously, from registers on the same clock. `RESET` comes from another register on BF23.

## RAMs

`rtl/appoooh_memory.sv` puts the choice between ROMs, or a fixed value, between the RAM and its output register. That needs Quartus to move registers
to find block RAM. Not relied on here: `de25/rtl/appoooh_memory_a5.sv` is listed in its place. Each RAM is an `sdp_a5` (one write port, one read port, M20K, old
data on a read during a write) and the choice comes behind it, from registers. The answers are the same on every clock (`appoooh_ram.sh`).
The line buffer in `rtl/appoooh_video.sv` is changed the same way, under `MISTER_DE25`.

| RAM | Shape | M20K (EST) |
|---|---|---|
| CPU ROMs | 9 x 8K x 8 | 36 |
| Work and picture RAM, a copy for each reader | 2 x 8K x 8 | 8 |
| Graphics | 6 x 32K x 8 | 96 |
| Samples | 64K x 8 | 32 |
| Palette PROM, lookup PROM, line buffer | 32 x 8, 512 x 4, 512 x 9 | 3 |
| Scandoubler, HQ2x | | 6 |

All ROMs are block RAM on the DE10 too. The CPU's registers and the ADPCM step table (49 x 11, read without a clock) are logic, as there.

**Look at 276007, 276009 and 276012 in the first synthesis report**: thousands of registers more than expected means a RAM was not found.

## SDRAM and DDR

- **SDRAM: not used.** Upstream leaves the pins floating; here they are driven at rest with `SDRAM_CKE` low. There is no memory timing and no bench for it.
- **DDR: the turned picture only**, written by `screen_rotate`. Dots come every 203 ns, every 102 ns with a CRT effect and every 51 ns with HQ2x, on average.
  The plain port takes a word in about 72 ns, the fast one in 29 to 37 ns (measured on a board with another core). With HQ2x the plain port loses dots and the fast
  one none, up to 41 ns (`appoooh_rotate.sh`; `appoooh_emu.sh` at the core's own rate). So `MISTER_DE25_DDRAM_LL` is set.
- Nothing reads the DDR: `de25/sdc_messages.allow` accepts the two timing messages about read queues that do not exist, as in the Mad Planets port.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD rows; downloads. The loader counts rising edges of `ioctl_wr`, so it needs a clock without a write between two bytes; seven leave six. Simulated at 7 only |
| `MISTER_DE25_DDRAM_LL` | above |
| `MISTER_FB` | the DE10's: the turned picture |
| `TV80_REFRESH` | the DE10's (`files.qip`): the CPU's refresh cycles |

Not set: `MISTER_LW_EVT` (no host uses it), disk slots, `MISTER_DE25_DDRAM2`. Download indexes: 0 Appoooh, 1 Robo Wres, 254 DIP switches.

The menu is upstream's. Every entry acts on the HDMI picture or the game, so none goes; field 1 has the link's token.

## The DE10 project

`tb/de25/appoooh_de10_same.sh` shows that the DE10 text outside `sys/` is upstream's, token for token. **`Arcade-Appoooh` now builds with the framework's `sys/`**, not
upstream's copy. Upstream had changed six files there, against the nearest Template version:

| File | Upstream's change | Decision |
|---|---|---|
| `arcade_video.v`, `scandoubler.v` | inputs that were open are tied to 0 (`HDMI_FREEZE`, `Hq2x.mono`) | dropped, below |
| `video_mixer.sv` | `R_in`, `G_in`, `B_in` declared outside the generate block | dropped: the framework does it under `MISTER_DE25`; Quartus 17 finds them either way |
| `hq2x.sv` | `Blend`'s `Result` is an `output reg` | dropped: the same, under `MISTER_DE25` |
| `hps_io.sv` | PS/2 nets declared earlier, tied to 0 without `PS2DIV` | dropped: the core does not use them |
| `sys_top.v` | the clock switches for direct video and for VGA take their two inputs in another order and select | dropped with the rest of `sys/`; this board has neither switch. **The DE10 build probably needs it**, below |

- **The DE10 build of this branch is expected to fail in the fitter; not run.** `CLK_VIDEO` is `CLK_50M`, a clock pin (`FPGA_CLK2_50`). The framework's `sys_top.v`
  puts it on `inclk[3]` of `hdmi_clk_sw` and `vga_clk_sw`. As we know the Cyclone V clock select block, inputs 0 and 1 take clock pins and 2 and 3 take PLL
  outputs only. Upstream has it on `inclk[1]`, with `clkselect` to match. Only Appoooh and Dr. Micro of upstream's folders do that, and only they run
  `CLK_VIDEO` from the pin. `sys/` is not patched here: see "Framework requests". `Appoooh_DE25` does not contain these switches.
- `HDMI_FREEZE` and `Hq2x.mono` are open in the framework's DE10 text; its DE25 text ties `HDMI_FREEZE` only. An open input reads 0 in Quartus, which is
  upstream's value, and `mono` is used only with `HALF_DEPTH`, which is 0 here (`DW` is 24).

**Not run: a Quartus 17 build and a DE10 board check. Both are owed before a DE10 release from this branch.** The picture up to the scaler's input is
the same with upstream's video files and with the framework's (`appoooh_emu.sh`).

## Size (EST)

About 2,500 to 4,000 ALMs and 181 M20K for the core; 15,000 to 18,000 ALMs of 46,800 (32 to 38 %) and 235 to 245 M20K of 358 with the framework. A few DSP blocks at most.
The Mad Planets port, a larger core, came to 20,482 ALMs and 153 M20K in its first fit.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Appoooh_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` (vendor baseline in place) | passed |
| `tb/de25/static.sh` | passed |
| `tb/de25/appoooh_de10_same.sh` | passed: two files token for token, the rest byte-identical; `sys/` is not part of it |
| `tb/de25/appoooh_top.sh`, and `F` | `de25_top` elaborates with the project's files and macros; no late, undriven or doubly driven net, no loop and no latch in `emu`; 6 planted faults found |
| `tb/de25/appoooh_ram.sh` | passed: 4.3 million clocks beside upstream's memory, both ROM layouts, every byte, 142,000 reads of the byte being written; 6 planted faults seen |
| `tb/de25/appoooh_emu.sh` | passed: `emu` with the real `hps_io`, loaded and started as Main does it, beside the DE10 text with upstream's video files: CPU bus, inputs, picture at the scaler's input and sound the same on every clock. Both games, plain, HQ2x, CRT effect, turned; 19 pad buttons; a reset from the menu; a short ROM file is refused |
| `tb/de25/appoooh_emu.sh faults` | 5 planted faults, each seen |
| `tb/de25/appoooh_rotate.sh` | passed, 3 planted faults seen |
| `de25_top` in simulation with this core | **not run**: it is elaborated only |
| Quartus Prime Pro, a board, a real game | **not run**. All ROM data were made up (`tb/de25/appoooh_prog.py`) |
| Keyboard and gamma tables | **not run**: their text is upstream's and the framework's |

The CPU has values that upstream marks as "do not care" (`'bx`). The core ran the same with all of them 0 and all of them 1.

## Risks

1. **The first port without a PLL of its own.** The framework's checks before the build accept it. Whether every script after the fit does is not known.
2. RAM inference, above.
3. The decryption is new logic between a block RAM and the CPU's data register. It has 20 ns.

## First board test

**MRA files are needed first: neither upstream's folder nor this repository holds one.** They must send the ROM set as one packed stream in this order (bytes, hex):

| Part | Appoooh, `index="0"` | Robo Wres 2001, `index="1"` |
|---|---|---|
| CPU | 12000 | 18000 |
| First graphics set, planes 0, 1, 2 | 3 x 4000 | 3 x 8000 |
| Second graphics set, planes 0, 1, 2 | 3 x 4000 | 3 x 8000 |
| Samples | A000 | 8000 |
| Palette PROM, lookup PROM | 20, 200 | 20, 200 |
| **Whole length** | **34220** | **50220** |

`rtl/appoooh_pkg.sv` and the write side of `rtl/appoooh_memory.sv` are the reference. A wrong length on index 0 or 1 leaves the board in reset with `LED_USER` on;
another index is ignored, in reset without the LED. A wrong order inside the right length is not noticed. DIP switches: index 254, two bytes, defaults 60 FF.

1. Appoooh: title, sprites, sound and speech, both players' buttons, coins and starts.
2. Robo Wres 2001: it starts only if the decryption and the bank pages are right.
3. "Orientation: Vertical", then HQ2x and a CRT effect with it.
4. DIP switches (the first byte is the one the game reads), both reset entries.
5. The same scenes beside a DE10-Nano, for sound level and pitch.

## Upstream's own faults, kept as they are

- With a Scandoubler Fx some lines get one dot more than the line buffer of `sys/hq2x.sv` holds (260), because 50 MHz is not a whole multiple of the dot rate. The dot is
  written and read past the declared 260 words, with a 9-bit address. In simulation its value is undefined; what the block RAM of either board gives was not
  checked. The DE10 text does the same.
- The second DIP byte is taken and never used. `AUDIO_R` is `AUDIO_L`.
- Files name `THIRD_PARTY_NOTICES.md`, `docs/audio.md` and `rtl/vendor/jt89`, which upstream's folder does not hold.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Read in the files' heads.

| Part | Licence |
|---|---|
| `Arcade-Appoooh.sv`, `rtl/appoooh_*.sv`, `rtl/sn76496_jt89.sv` (after JT89, with MAME's values under BSD-3-Clause) | GPL-3.0-or-later |
| `rtl/vendor/jt5205/*`, `rtl/derived/jt5205_adpcm.v` | GPL-3.0-or-later, Jose Tejada |
| `rtl/vendor/tv80/*`, `rtl/derived/tv80_*.v` | MIT, Guy Hutchison |
| `rtl/segacrp2_315_5179.sv` | BSD-3-Clause, after MAME |
| `sys/` | GPL-2.0-or-later or later versions, by file; `sys/de25`, `de25/`, `tb/` GPL-3.0-or-later |
| `rtl/pll.v`, `rtl/pll/pll_0002.v` | none stated, written by Altera's tool. Not in the DE25 build |

## Framework requests

1. DE10, `sys/sys_top.v`: a macro for cores whose `CLK_VIDEO` is a clock pin, which gives `hdmi_clk_sw` and `vga_clk_sw` upstream's order: `clk_vid` on `inclk[1]`,
   `clkselect` 01 for it and 10 for `hdmi_clk_out`. It cannot be the order for all cores: a PLL output belongs on 2 or 3. First a Quartus 17 build
   of one of the two projects, to see the failure. The other way is that the DE10 project keeps upstream's `sys_top.v`. Not decided.
2. `make-ip.sh` could leave out `de25_pll_core.ip` when the project does not list it.

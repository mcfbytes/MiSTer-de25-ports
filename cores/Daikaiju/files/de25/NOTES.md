# Daikaiju no Gyakushu on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 23,052 ALMs, 284 M20K blocks. Games that started and showed the right picture: Daikaiju no Gyakushu. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `99808cb`, upstream's `cores/Daikaiju` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `Daikaiju_DE25`; the DE10 project is `Daikaiju.qsf`.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | everything: `clk_sys`, `hps_io`, `CLK_VIDEO`, `DDRAM_CLK` | 48 MHz | 48 MHz | 0 ppm |

One IOPLL on the board's 50 MHz (BF23), integer counters, never the trimmable V16. Dots 6 MHz, 400 x 250, **60.0 Hz**. The CPUs and sound
chips run on enables, unchanged. `jt12_div` has registers on the falling edge: a half-cycle path, 10.4 ns, the same as on the DE10.

## RAMs

| RAM | Upstream | Here |
|---|---|---|
| Two-port RAM with one clock (`jtframe_dual_ram`) | inferred | `de25/rtl/jtframe_dual_ram_a5.sv` over the framework's `a5_tdp` |
| Sound RAM, the renderer's tile caches | inferred | `de25/rtl/sdp_a5.sv`, M20K, the old byte on a read during a write |
| Graphics 1, low half | two shapes | one 32K x 16 |
| Copy of the scores' RAM (`video_memory.sv`) | a further reader | a RAM of its own, written with the first |
| Write queue of the turned picture | 64 deep, MLAB | 512 deep, M20K |

- About 220 M20K for the core, 280 of 358 with the framework (EST). **RAM is the scarce resource: look at 276007, 276009, 276012 and the M20K count
  in the first synthesis report.**
- The 6805's microcode (4096 x 39, 1,400 rows not zero) is read without a clock, so it becomes logic, as upstream. It is loaded by `$readmemb` with a
  path from the project's root; `files_de25.qip` gives the search path. **Quartus must not report the file missing**: without it the 6805 stands still.

## The turned picture's write queue

- Upstream's `ddram_write_fifo.sv` asserts a write only while `DDRAM_BUSY` is low. This board's DDR port makes its busy from the write, so that would be a
  combinational loop. Here the write waits for nothing and the word leaves the queue when busy is low.
  `daikaiju_top.sh F` puts upstream's form back and finds the loop.
- An overflow freezes the turned picture until a reset (upstream's fault flag, on the LED). Hence 512 words: about 40 us of dots at the highest rate.
- One dot takes 167 ns, 83 ns with a CRT effect; HQ2x is not in this core's menu. With 2 us of every 20 blocked, the queue held at most 25 words at 37 ns a word (the
  fast port) and, in single runs by hand, 46 at 86 ns; at 400 ns it overflows, as it must. `MISTER_DE25_DDRAM_LL` is set; the plain port (72 ns) would do as well.
- Nothing reads the DDR: `de25/sdc_messages.allow` accepts the two messages about read queues that do not exist, as in the Mad Planets port.
- **SDRAM: not used**, on the DE10 too. Pins at rest, `SDRAM_CKE` low.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD rows; downloads, 16 bits wide. Simulated at 7 only |
| `MISTER_DE25_DDRAM_LL` | above |
| `MISTER_FB` | the DE10's: the turned picture |

Not set: `MISTER_LW_EVT` (no host uses it), disk slots, `MISTER_DE25_DDRAM2`, `MISTER_DISABLE_ALSA` (it leaves out a feature to save room on the DE10).

The menu is upstream's: its CRT adjustments move the HDMI picture too. `Daikaiju.sdc` is dropped, it only derives clocks.

## The released MRA

Read beside the source, not run: `Daikaiju no Gyakushu.mra` fits unchanged.

| Index | Contents | Length |
|---|---|---|
| 0 | main CPU, three ROMs | 18000 (hex) |
| 1, 2 | sound CPU; 6805 | 8000; 800 |
| 3, 4 | graphics, four ROMs each | 20000 each |
| 5, 6, 7 | colour PROMs | 400 each |
| 8 | scores, loaded and saved | 176 bytes |
| 254 | DIP switches, default FC FF | 2 bytes |

The lengths are the core's; the MRA gives only names and CRCs. Eight buttons, as in the core's `J1`.

## The DE10 project

`tb/de25/daikaiju_de10_same.sh` shows that the DE10 text outside `sys/` is upstream's, token for token. **`Daikaiju` now builds with the framework's
`sys/`**, not upstream's Template copy, which has no feature of its own that I found. **Not run: a Quartus 17 build and a DE10 board check. Both are owed
before a DE10 release from this branch.**

## Size (EST)

16,000 to 22,000 ALMs of 46,800 and about 280 M20K of 358 with the framework, from the source's size; no fit to compare with.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Daikaiju_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` (vendor baseline in place) | passed |
| `tb/de25/static.sh` | passed |
| `tb/de25/daikaiju_de10_same.sh` | passed; `sys/` is not part of it |
| `tb/de25/daikaiju_top.sh`, and `F` | `de25_top` elaborates with the project's files and macros; no late, undriven or doubly driven net, no loop and no latch in the core; 6 planted faults found |
| `tb/de25/daikaiju_emu.sh` | passed: `emu` with the real `hps_io`, loaded at indexes 0 to 7 and 254 as Main does it, beside the DE10 text with upstream's video files: both Z80s, the 6805, the score logic, the picture at the scaler's input, the sound and the order of the DDR writes are the same on every clock. Two made-up ROM sets, three CPU speeds, both turns, upside down, CRT effects and adjustments; 16 pad buttons; pause; scores found, changed, saved, loaded and restored after a reset. The two controls fail, as they must |
| `tb/de25/daikaiju_emu.sh faults` | 6 planted faults, each seen: tile cache, graphics 1, scores, sound RAM, work RAM, write queue. The one in the restore of the scores is seen by the bench's own check, not by the signatures |
| A bench of each RAM alone, and one of the turned picture alone | **not made**: `daikaiju_emu.sh` runs them only inside the core |
| `de25_top` in simulation with this core | **not run**: it is elaborated only |
| Quartus Prime Pro, a board, a real game | **not run**. All ROM data were made up (`tb/de25/daikaiju_prog.py`) |

`daikaiju_emu.sh`'s DDR port answers a write in the same clock on the DE25 side, as `sys/de25/ddr_ll.sv` does; the DE10 side gets the same busy without it, because
upstream's queue cannot run with the other.

## Risks

1. M20K count and RAM inference, above.
2. The microcode file's path, above.
3. The 6805's microcode as logic is the likely longest path; upstream meets 48 MHz with it on the DE10.

## First board test

Title and attract mode; both players, coins, start; sound beside a DE10-Nano, level and pitch; "Orientation" in all four positions, each CRT effect; the CPU speeds;
Pause; make a score, save it from the menu, load the core again.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Read in the files' heads. Upstream's folder has no licence file.

| Part | Licence |
|---|---|
| `rtl/cpu_vendor/jtframe_*`, `rtl/mcu_vendor/*.v`, `rtl/mcu_vendor/6805_param.vh`, `rtl/sound_vendor/jt12`, `jt49` | GPL-3.0-or-later, Jose Tejada |
| `rtl/{audio_gain,line_buffer,live_byte_cache,palette_prom,sound_board,wide_rom,ym2203_timer_a}.sv` | GPL-3.0-or-later |
| `rtl/framework/*` | GPL, from MiSTer's own files (Sorgelig); screen rotate says version 2 or later |
| `Daikaiju.sv`, `rtl/{clock_enable_guard,clock_enables,ddram_write_fifo,dip_switches,hiscore,main_board,mcu_board,save_gate,video_geometry,video_memory,video_renderer,video_timing,z80_bus}.sv` | **none stated** |
| `rtl/cpu_vendor/T80s.v`, `rtl/mcu_vendor/6805.uc`, `rtl/mcu_vendor/6805.vh`, `rtl/sound_vendor/jt12/hdl/jt12.vhd` | **none stated** in the file; T80s is a converted copy of the T80 |
| `sys/` | GPL-2.0-or-later or later versions, by file; `sys/de25`, `de25/`, `tb/` GPL-3.0-or-later |
| `rtl/pll.v`, `rtl/pll/pll_0002.v` | Altera's tool wrote them. Not in the DE25 build |

## Framework requests

None.

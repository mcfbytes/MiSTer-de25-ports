# Suna8bit on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 25,864 ALMs, 239 M20K blocks. Games that started and showed the right picture: Hard Head, Hard Head 2, Brick Zone. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every
size figure is an estimate.

Base: upstream `bad827a`. Framework: Template_MiSTer at `5c409db`, copied unchanged in one commit (`sys/`, `de25/`, `docs/`, `tb/`).
Project: `Suna8bit_DE25`. DE10 revision: `Suna8bit`. Marks: READ (in the source), CALCULATED, SIMULATED, EST.

## Clocks

| Clock | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `clk_sys` | CPUs, video, sound, `hps_io` and **the SDRAM controller** | 24 MHz | 24 MHz | 0 ppm |
| `clk_video` | `CLK_VIDEO`, the scaler's side and `screen_rotate` | 48 MHz | 48 MHz | 0 ppm |
| `clk_sdram` | the SDRAM's clock pin | `clk_sys` turned over (20.83 ns) | 24 MHz at 14.0 ns | 0 ppm |

- One IOPLL from the board's 50 MHz at BF23, never the trimmable V16. `de25/core_mhz` holds the line; `pll-search.py` finds M 48, N 1,
  C 100/50/100, VCO 2400 MHz. The IP picks its own counters.
- The SDRAM controller runs at 24 MHz, not at 48. 48 MHz is the video clock only.
- `pll_locked` goes through two flops into `clk_sys` (`pll_lock_s`); the DE10 text uses it as it comes. The core starts two clocks later.

## SDRAM

The board's chip is an IS42VM16320G-6 at 1.8 V. The controller's own steps already meet it at 41.67 ns a clock:

| Limit | Chip | Controller |
|---|---|---|
| tRCD | 18 ns | 1 clock, 41.7 ns |
| tRP, tRAS, tRC | 18, 42, 60 ns | met with room, 3 clocks and more |
| tRFC | 80 ns | 3 clocks, 125 ns |
| Refresh, worst gap | 7.8 us | 7.25 us SIMULATED (6.67 us plus one transaction) |
| Start-up | 200 us, 8 refreshes | 4800 clocks = 200 us; upstream makes 2 refreshes, here 8 |
| CAS latency 2 | tCK 10 ns or more | 41.7 ns |

**The read sample is moved one clock earlier.** Upstream takes `SDRAM_DQ` three clocks after the READ. A chip with burst length 1 has stopped
driving by then, some 9 to 15 ns before (CALCULATED); the DE10's bus holds the last word long enough. This board's bus must not be trusted to. Here a register samples the pads on
every clock, and `dout` takes that register in the same state as before: the word is the one sampled 83.3 ns after the READ, and `ready` and `dout`
change on the same clock as on the DE10. No latency is gained or lost.

**Phase.** `tb/de25/suna8_sdram.sh` sweeps the SDRAM clock in whole nanoseconds against a strict model (tAC 8, tOH 1.8, setup 1.5, hold 1.0 ns). R is the way out and
back, 3.9 to 9.1 ns; that range comes from other ports' notes and is not a measurement of ours.

| R | Phases that pass (SIMULATED, every whole nanosecond from 0 to 31) |
|---|---|
| 3.9 ns | 2 to 29 ns |
| 9.1 ns | 2 to 24 ns |

14 ns is near the middle of the common window. The FPGA's own pad delays are not in the model. If a board needs another phase, change `de25/core_mhz` alone.

**No timing report covers this window.** No SDC of this build constrains the `SDRAM_*` pins, as on the DE10 and in the framework for this bus: Quartus does not check
`SDRAM_DQ` to `dq_in`, nor the commands, against the chip's clock. A fit that meets timing says nothing about the 14 ns. Only a phase trial on a board can.
`de25/de25_pins.tcl` asks for pad registers on these pins; the fit report shows whether `dq_in` and the outputs got them.

The download FIFO (128 x 33) was read without a clock, which no block RAM here can do. It is now an M20K read one clock ahead, with a way round for a
byte pushed into the place being read. It behaves alike on every clock (SIMULATED).

## RAMs

| RAM | Shape | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|---|
| Frame buffers | 2 x 57,344 x 10 | `ramstyle` | 64 |
| ROM shadows | 2 x 32K x 8 | `ramstyle` | 32 |
| Sprite RAM | 32K x 8, one write, two reads | two copies, one for each reader | 32 |
| Sprite snapshot | 32K x 8 | `ramstyle` | 16 |
| Work RAM, sound RAM | 16K x 8, 2K x 8 | the write port in its own block | 10 |
| Palette | 4 small ones | `ramstyle` | 6 |
| Hiscore tables | `dpram_hs`, two write ports | below | 6 |
| Download FIFO | 128 x 33 | above | 1 |

- `dpram_hs` has two write ports and gives the other port the old byte. Agilex 5 has no such block RAM. Here a write to the word the other port reads goes round the
  RAM, so that port reads the **new** byte where the DE10 reads the old one, for that one read. In the whole `hiscore` module this makes no difference: restore, capture and save run alike on every clock (SIMULATED).
- The sprite RAM already had its own way round for a write to the word being read, so both copies are free of undefined reads.
- The cache of `suna8_media_sdram` (7 clients, 4 ways, 64 bits) is registers on both boards.

## Rotation

Star Fighter and Brick Zone are vertical. `screen_rotate` is the framework's, wired as upstream has it, with the picture in DDR. `tb/de25/suna8_rotate.sh` runs it at this
core's rates (6 MHz pixel, 256 of 384 shown):

| Effect | Normal DDR port, 72 ns a write | `MISTER_DE25_DDRAM_LL`, 29 and 42 ns |
|---|---|---|
| none, doubled | nothing lost | nothing lost |
| HQ2x | **17,274 of 147,456 writes lost** | nothing lost |

So `MISTER_DE25_DDRAM_LL` is set. It costs about 1,500 ALMs and 8 M20K. The write times are the framework's figures, not measured with this core.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=5` | the mailbox, OSD rows, downloads. The core raises `ioctl_wait` at 64 of 128 entries |
| `MISTER_FB`, `MISTER_DE25_DDRAM_LL` | rotation |

`MISTER_LW_EVT` is not set: no host uses it.

## Other changes in the text, all under `MISTER_DE25`

- Names used above their declaration (`clk_sys`, `vga_de_raw`, `vertical_profile`, `plane_byte`, `ram_addr`, `op_result_hd`) are declared first. Quartus Prime Pro makes
  an undriven net of such a name.
- Nets without a driver are 0 in the text, as Quartus 17 builds them: `adpcma_flags` and `adpcmb_flag` of jt12, the wave select of jtopl.
- Unconnected inputs of `dpram_hs` are tied to 0.
- The "CRT" menu page is out, and `VGA_SCALER` and `VGA_DISABLE` are 0: this board has no analog video.
- `jt10.v` and `jt10_acc.v` are not in the file list. Nothing uses them, and their ADPCM modules are not in the repository.

ROM download (index 0), the game byte (index 1), DIP switches (254), hiscore entries (3) and scores (4) are upstream's text. The core has no pause option; it stops only while the hiscore module reads or writes the game's RAM.

`USER_OUT` carries the start lamps and coin counters on the DE10. It reaches no connector here.

## Open

- **jtopl's wave select** (`third_party/jtopl/jtopl_csr.v`). In this repository the line that stores the YM3812's wave form is commented out, so every voice is a sine on the DE10
  too. This port keeps that sound. Other copies of jtopl drive these bits, so it looks like an upstream slip; games that choose another wave would sound different with it repaired.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

| Part | Licence in the file |
|---|---|
| `Suna8bit.sv` and `rtl/` but the files below | **none**; the repository has no licence file of the core |
| `rtl/suna8_media_sdram.sv` | GPL 3 or later (Sorgelig; Suna8bit contributors) |
| `rtl/suna8_dial.sv` | "GNU GPL v2 terms", from Arcade-Tempest (Videodr0me). With no "or later" this does not combine with GPL 3 parts |
| `rtl/pll.v`, `rtl/pll/` | Altera's generated file; not in this build |
| `third_party/jt12`, `jt49`, `jtopl` | GPL 3 or later (Jotego) |
| `third_party/hiscore` | GPL 3 or later (Alan Steremberg, Jim Gregory) |
| `third_party/t80` | BSD style (Daniel Wallner and others) |
| `sys/`, `de25/`, `tb/` of the framework | GPL 3 or later (`COPYING.GPL3`); some older `sys/` files carry no text |

## Size (EST, no fit report exists)

| | Core | Whole image | Device |
|---|---|---|---|
| ALMs | 12,000 to 20,000 | 25,000 to 35,000 | 46,800 |
| M20K | about 170 | about 225 | 358 |
| DSP | under 15 | under 50 | 188 |

Read the first fit against this. Tens of thousands of ALMs more means that a RAM went into registers.

## Checks

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre Suna8bit_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | passed; it lists that `de25/baseline_hps.tcl` is not fetched here and that there is no fit report |
| `tb/de25/static.sh` | passed, 15,279 checks |
| `tb/de25/suna8_de10_same.sh` | passed, 54 checks: without the macro every changed file is upstream's, token for token |
| `tb/de25/suna8_top.sh` | passed: `de25_top` elaborates with this project's macros and file list; no name used early, no undriven or doubly driven net in the core. 8 controls seen |
| `tb/de25/suna8_sdram.sh 60000` | passed: strict chip, lockstep with the DE10 text, phase sweep, 7 planted faults seen |
| `tb/de25/suna8_ram.sh` | passed: hiscore RAM and module, sprite RAM; 3 planted faults seen |
| `tb/de25/suna8_rotate.sh` | passed: 7 rates, 3 planted faults seen |
| `tb/de25/suna8_emu.sh` (12 minutes) | passed: see below |

`suna8_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player at gap 5. It loads a made-up image of Super Ranger's size (0x2A8000)
and one of Brick Zone's (0x160000), then the game byte, the DIP switches, a hiscore entry and scores. It waits for the core's own check of the image, and
runs 1.2 million clocks: four frame starts, two of them after a full picture drawn by a small test program. It is built twice, with this board's macros and as the DE10 text. **The CPUs' buses, the SDRAM requests,
the picture and the sound were alike on every clock compared**, and the strict chip saw no fault. The turned picture made 57,344 writes a frame, one for each pixel. A
wrong word planted in the SDRAM stopped the start.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not run: Quartus, a board, real ROM data, gate-level timing, sending scores to the host through `hps_io` (only at the hiscore module), profiles 0, 2, 3 and 4 in the whole core.

## Risks and the first board test

1. The SDRAM phase, which no timing report checks (see "SDRAM"). In the fit report, look that `dq_in` and the SDRAM outputs sit in pad registers. On the board, run 14 ns, then builds at
   8 and 20 ns: all three should work if the window is as simulated.
2. The timing report, for the paths inside the chip: `clk_sys` to `clk_video` in `suna8_video_cdc`. The four-way cache lookup and the eight-byte CRC are the longest paths; they have 41.7 ns.
3. Load each of the six games. A read fault shows itself at once: the core checks the whole image after loading, and shows its own diagnostic picture instead of the game.
4. If that happens on a board, try the phases of item 1 before anything else.
5. Star Fighter and Brick Zone turned, with HQ2x: look for missing dots.
6. Sound of each game beside a DE10; DIP switches; a high score saved, the core loaded again.

## Framework requests

None.

## First Quartus build, 2026-12-29

- It stopped in the fitter's plan step: Internal Error, `u2b2_re_network_tracer.cpp` line 196, as in other ports whose SDRAM registers sit in the I/O
  cells with a synchronous clear. `ALLOW_SYNCH_CTRL_USAGE OFF` for the controller keeps the clear in logic in front of the register; the cycle is the same.
- `de25/sdc_messages.allow` accepts two messages: `screen_rotate` never reads, so the DDR port's two read queues do not exist in the netlist.

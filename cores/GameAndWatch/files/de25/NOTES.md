# Game & Watch on the DE25-Nano

Status: **ported, elaborated and simulated; built (6a929bc: 19,086 ALMs, setup slack +0.488 ns). Run on a board as `de25-gameandwatch-20261225`: starts, with controls.** What ran is under "Checks",
what did not under "Not covered". Every size and timing figure below is arithmetic from the source or an estimate, unless it says a bench measured it.

Upstream base: `482e2a1`. DE10 revision: `GameAndWatch`. DE25 revision: `GameAndWatch_DE25`. Framework: Template_MiSTer `de25-framework` at `dddef12`,
copied unchanged. The DE10 text is upstream's: every edit in a DE10 file is under `MISTER_DE25`.

## What is different from the DE10-Nano

| Feature | Here |
|---|---|
| Every chip (SM510, SM5a, SM511, SM512, SM530, the Tiger variants), HMC sound, MSM6373 voice, both video modes, two pads | kept |
| Direct Video and analog output, which the 360x240 mode was made for | the board has neither. Both modes work through the scaler; 360x240 stays the default. No menu entry is hidden |
| The CPU's `interface` of tasks | the same text as plain registers and tasks, written by a script ("sm510") |
| SDRAM controller | same states and read timing at the chip; read data taken in I/O registers, one clock later ("SDRAM") |
| Megafunctions (two PLLs, two kinds of `dcfifo`, `altsyncram`, `altddio_out`) | IOPLLs, FIFOs and RAMs in `de25/rtl/` |
| `RESET` | it does not restart the core's PLL: the link to the HPS runs on that clock. It is synchronised, as is the lock |
| The unused 32.768 MHz PLL output | not made |

## Clocks

| Clock | Use | DE10-Nano, as built | Here | Difference |
|---|---|---|---|---|
| `clk_sys` | the console, the source picture, SDRAM, `hps_io` | 98.3203125 MHz | 98.320292 MHz | -0.21 ppm |
| SDRAM clock | the pin | `clk_sys` inverted | `clk_sys`, 5085 ps late (half a period) | -0.21 ppm |
| `clk_video_54` = `CLK_VIDEO` | the output raster | 54 MHz | 54 MHz | 0 |

- `de25/core_up` = `304 5 71 62 1 27 27@5085ps`: `pll_up` makes 50 x 304 / 5 / 71 = 42.816901 MHz, the core's PLL x 62 / 27.
- One PLL from 50 MHz reaches only 98.333333 MHz (+132 ppm), so the cascade is used.
- `113 2 199 187 1 27` is closer (-0.07 ppm), but its second PLL would compare phases at 14.2 MHz in place of 42.8. CL2 has 1.7 % of spare period, so lower jitter was preferred.
- `de25/vid_mhz` = `54`, on its own IOPLL: 54 and 98.32 MHz do not share a VCO.
- Both PLLs take BF23's 50 MHz. The trimmable V16 input drives the HDMI pixel clock only.

**Do not "correct" `clk_sys` to 98.304 MHz.** Two things are tuned to 98.3203125:
- `video_timing.sv`: the source makes a pixel every 3 clocks, 5437.5 pixels a second more than the output's 32.768 MHz takes, and is paused on the FIFO's
  level. Here the lead is 5430.7. At 98.304 it is zero, and any slower clock drains the FIFO and blanks the picture.
- `hmc_ha1152.sv`: 8/2517 of the clock is 312.5 kHz.

The voice is not one of them: `msm6373_sample.sv` divides by 12288, which was written for 98.304 MHz, so it plays at 8001.3 Hz on both boards.

**Sites** are the MemTest release's, which has the same set of PLLs (`GameAndWatch_DE25.qsf`): `pll_up` N84, core N91 and `pll_audio` N0 at `IOPLL_X63_Y0`; video
`IOPLL_X106_Y2_N346`; `pll_pix` `IOPLL_X106_Y53_N346`; `pll_ddr` `IOPLL_X121_Y31_N846`.

## Memories

| RAM | Shape | M20K (estimate) | Form here |
|---|---|---|---|
| LCD mask | 49,920 x 40 | 98 | `mask_rom.sv`: `a5_spram_sz` and an output register. Two clocks, as `mask.sv` counts them |
| Voice bank | 65,536 x 8 | 32 | inferred; `ramstyle` "M20K" under the macro ("M10K" is Error 272006) |
| Program and melody ROM | 4096 x 8, 256 x 8 | 3 | upstream's inferred text |
| Line FIFOs, two | 1024 x 24 | 4 | `image_fifo.sv` |
| Packet FIFO | 1024 x 30 | 2 | `video_packet_fifo.sv`, on `a5_dpram_difclk` |
| **Core** | | **139** | |

No RAM has initial contents. The HMC effect store (128 x 8, read in the same clock) stays in MLABs. There are no saves and no use of the HPS memory, so the
board's longer DDR latency does not matter. `MISTER_DE25_DDRAM2` is not set.

**`image_fifo`.** Both clocks are `clk_sys` in this core, so it is one clock and a synchronous clear. Intel's model of the DE10's FIFO reads 0 after a clear, then the
word last read. Pixel x therefore shows word x-1 and the first pixel of a line is black. That is kept, exactly.

**`video_packet_fifo`.** Gray pointers through the framework's `lw_sync`. The RAM reads the next address, so `rdempty` falls together with a valid `q`, never before it. The
write side counts its own word at once and a read some clocks late, the read side the reverse, so neither can overrun. Upstream stops writing at 1000 words.

## SDRAM

One client: image words during a download, then full-page reads at CAS latency 2. The image is about 4 MB, in bank 0 of the first chip. The second is never selected.
`de25/rtl/sdram_burst.sv` replaces the vendored file. T = 10.171 ns. The limits are the chip's: ISSI IS42/45VM16320G, Rev. 0A (May 2024, marked
preliminary), the -6 column, which is the grade on this board. The sheet has full-page sequential read bursts and burst read with single write.

| Rule | DE10 text | Here | Data sheet |
|---|---|---|---|
| ACTIVE to READ (tRCD) | 2 T | 2 T = 20.3 ns | 18 |
| ACTIVE to WRITE | 2 T | 4 T = 40.7 ns | 18 |
| ACTIVE to a write's own precharge (tRAS) | 40.7 ns at most | 55.7 ns with tWR 15 ns | 42, 100 us at most |
| WRITE to ACTIVE (tWR + tRP) | 4 T | 5 T = 50.9 ns | 30 (tDAL), 33 as tWR + tRP |
| PRECHARGE to REFRESH, to ACTIVE (tRP) | 3 T, 4 T | the same, 30.5 and 40.7 ns | 18 |
| REFRESH to ACTIVE (tRFC) | 8 T | 8 T = 81.4 ns | 80 |
| ACTIVE to ACTIVE, write (tRC) | 6 T | 9 T = 91.5 ns | 60 |
| CL2 clock | 1 T | 10.17 ns | 10 |
| Refresh | 738 T | the same, 7.5 us; a read is cut for it | 7.8 us |
| Mode register to the next command (tMRD) | 3 T | 5 T | 2 clocks |
| Power-up | 101 us, CKE low for the first 50 | 305 us of NOPs with CKE high; PRECHARGE ALL, 8 refreshes, mode register | 100 us with CKE high, 2 refreshes |
| A command to a bank whose precharge is pending | cannot happen: accesses do not overlap | | |

The sheet also names an extended mode register (driver strength, self-refresh coverage) among the start-up steps. **It is not loaded**, as in the released NES
and SNES ports. A value would last until power is removed, so this core runs with what the chip powered up with, or what an earlier core wrote.

**The trap at a page's edge.** Upstream samples the pins in the reader's logic. An I/O register makes the data and `p0_data_available` one clock later, so the reader's
next request is also one clock later. It then no longer finds the controller busy, and upstream's rule "refresh before a request that finds me idle" would refresh at every
page's edge: 13 spare clocks a line in place of 38. The flag `burst_goes_on` marks a burst that ended at an edge or for a refresh; such a line goes on without one.
The refresh at the start of each line stays.

**The line budget** (`tb/de25/gnw_linebudget.py`; arithmetic, which `gnw_sdram.sh` confirms over all 720 lines at CL2 and the first 60 at CL3). The 720x720 mode reads 2160 words in a line of 2268 clocks. The worst line is number 9.

| | Spare clocks for the tightest pixel |
|---|---|
| DE10 text | 38 |
| Here | 41 (the one-clock line FIFO gives back more than the register costs) |
| Here at CL3 (`CAS_LATENCY(3)` in `rtl/gameandwatch.sv`), if CL2 fails on a board | 37, one fewer than the DE10 |

The edges behind it, E being the edge that takes a request in IDLE: ACTIVE after E, READ after E+2, word 0 in `dq_in` at E+5, in the reader at E+6 (DE10: E+5).
A burst that stops at X gives PRECHARGE after X and the next ACTIVE after X+4; with a refresh, REFRESH after X+3 and ACTIVE after X+11.
At the end of a line the reader takes two words too many (DE10: one). A pixel needs three, so none is written, and hblank clears the buffer.

**Phase.** With a round trip of 4 to 5.5 ns, tAC 8 ns and tOH 2.5 ns, the clean window by arithmetic is 3670 to 8340 ps at 4 ns and 2170 to 6840 ps at 5.5 ns, so 3700
to 6800 ps is clean at both; the bench's chip model agrees ("Checks"). The start is **5085 ps**: 1.4 ns above the one lower edge, 1.75 ns below the other upper one. The round trip is not measured; at 1.5 ns the lower edge would be
6170 ps and the start would fail. Sweep 2000 to 9000 ps on the board until a phase fails on each side, and put the middle in `de25/core_up`. The chip's hold time on
commands ends the range at about 9100 ps (T less 1 ns), less the skew. MemTest and PSX run at 101.6 MHz, CL2 and 180 degrees on this board, with another controller; that does not show where the edges are.

**All of this needs every SDRAM register in its I/O cell.** The pins have no timing constraint, and a register left in the fabric gives only a warning; the phase would
then change from fit to fit. `de25_pins.tcl` turns synchronous controls off for `*|SDRAM_*`; the project does it for this controller's `sdram_command` and `dq_*` too. Nothing checks
the result: see "After the first fit".

Also changed: `state`, the command and DQM have power-up values; a lost lock runs the whole start-up again; a burst's column comes from the queued address.

## sm510

`rtl/cpu/instructions.sv` is a SystemVerilog `interface` that holds the CPU's state and 77 tasks, called from `sm510.sv`. Upstream records two faults of Quartus 17 with it that gave no
error: nested tasks were dropped, and an initial value was ignored. What Quartus Prime Pro does with it is not known, and a dead instruction would not show in a build.

`de25/tools/flat_sm510.py` writes `de25/rtl/sm510_flat.sv` from the two DE10 files: the interface's names become `inst_*` in the module. Two other things change: an initial value on a
combinational variable goes, and the SM5a's digit count `w_length`, a task argument that is always 9 and the bound of two loops, becomes a constant. It stops if a port is not wired to the net of its own name, a local name hides another, or a name is missing. `--check` compares.
**After any change to the two DE10 files, run the script again.**

## Timing constraints

`rtl/video_transport.sdc` stops with an error at every name that is not Cyclone V's. `GameAndWatch_DE25.sdc` takes its place. The two core clocks are asynchronous groups, so every crossing has to be right by construction:

| Crossing | Protection |
|---|---|
| Packet FIFO, both pointers | Gray, `lw_sync`; 5 ns skew here, 8 ns net delay from `sys/lw_bridge.sdc` |
| `crt_mode`, `hold`, the overflow toggle to 54 MHz (`video_transport_54.sv`) | two flops |
| `new_vmode` to 54 MHz (`GameAndWatch.sv`) | toggle, two flops |
| `crt_source_tick` and `native_source_pause` to `clk_sys` (`video_timing.sv`) | two flops; the second is a decode of a slow state, sampled as a level |
| Resets of the bridge and the FIFO | set at once, released on their own clock (three and two flops) |
| `hps_io`'s picture measurements to `clk_sys` | slow words, read by the host; cut upstream as well |
| The shell's OSD and scaler settings to 54 MHz | the framework's clock groups |
| Core PLL's lock and `RESET` to `clk_sys` (`GameAndWatch.sv`) | two flops, false path to the first |
| Both PLLs' locks, ANDed, to `clk_sys` (`video_mode_control.sv`, `ready_meta`) | two flops, false path to the first; a late or short pulse only delays a mode change |

The core creates no clocks in its SDC. A pattern that finds nothing gives a critical warning: **accept none in the first build.**

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board's floor, as in every port |
| `MISTER_LW_PAD` | two digital pads |
| `MISTER_OCRAM`, `_OSD`, `_FIO` | the OSD, and the 4.46 MB package |
| `MISTER_OCRAM_FIO_GAP=5` | below |
| `MISTER_DE25_UP` | the cascade |
| `MISTER_LW_EVT` not set | no host program uses it |
| sector and mount tiers not set | no disks, no saves |
| `MISTER_FB`, `MISTER_DUAL_SDRAM`, the core's debug overlay and two diagnostics not set | the DE10 project has them commented out |

**The download.** The loader splits each 16-bit word into two bytes on the next two clocks and cannot stall for that, so words must be 4 or more clocks apart (`rom_loader.sv`: at 3 the second
byte's shift overwrites the new word). `GAP=5` gives at least 7 (`lw_link_seq`: strobe, five waits, next); `gnw_core.sh` loads cleanly at 4, 5 and 7 and fails at 3. Image words
raise `ioctl_wait` one clock after `ioctl_wr` (`gameandwatch.sv`); a gap of 5 allows two. A word takes about 10 clocks to write.
The loader also checks that the words of the 360x240 artwork come in order without a gap. If one is lost, the core quietly scales the 720x720 artwork: **that is the sign of a fault in this lane.**

## Size, estimated

| | DE10-Nano (upstream's figures, with its framework) | Here | Of |
|---|---|---|---|
| ALMs | 13,563 | 18,000 to 21,000 | 46,800: 38 to 45 % |
| Block RAM | 379 M10K | 185 to 200 M20K | 358: 52 to 56 % |
| DSP | 36 | about 40 | 188 |
| PLLs | 4 | 7 with the HPS memory's | 11 |

The framework's part is 11,700 to 13,200 ALMs and 46 to 61 M20K (measured in other ports). The DE10 build misses setup by 0.401 ns at 98.3 MHz. Aim for closed timing here: watch the
loader's address compare, `sd_rd_addr` and the wide multiplexers of `input_config`.

## Risks

1. The whole core runs in a bench with a made-up package, without the HPS link and without a game's program: see "Not covered".
2. SDRAM: the phase, and CL2 with 1.7 % of spare period. CL3 is the way out; it leaves 37 spare clocks a line, against the DE10's 38. The extended mode register is not loaded.
3. Closed timing at 98.3 MHz.
4. Quartus Prime Pro reading something in its own way. In the first synthesis report look for Warnings 16788, 16746 and 16749, for swept `sm510|inst_*` registers.
5. `hmc_ha1152.sv` seeds its noise register by an `initial` only; a zero there is silence for ever. `GameAndWatch_DE25.powerup.txt` must not list it, nor `sys_config`.

## Framework requests

- A two-clock FIFO in `de25/rtl/` with `rdusedw` and `wrusedw`. This core carries its own.
- `lint-a5.sh`: `dcfifo`, `dcfifo_mixed_widths` and `scfifo` among the refused names.

Of the framework's known open points these touch this core, and none stops a first build. It uses no `arcade_video`, `sd_card`, sector slot, second DDR bank or ADC.

| Point | Here |
|---|---|
| C2: nobody reads the SDC's critical warnings | read them by hand (below) |
| C5: nobody checks the SDRAM pins' I/O registers | read them by hand (below) |
| C8: `vsync_adjust=2` may tear for long, or for good | 720x720 is 32.768 MHz / (756 x 730) = 59.375 Hz: 1 % from a 60 Hz mode, far outside the trim of about 0.2 %, so it never locks on one |
| C9: 1080p follows nothing above 60.000 Hz | 360x240, the default, is 6.75 MHz / (429 x 262) = 60.054 Hz: a frame is dropped about every 18 s |

## Upstream's, for the record

Not reported anywhere. The first four are handled in the DE25 controller; the last is kept as it is.

- `sdram_burst.sv`: a write's precharge can start 40.7 ns after ACTIVE, against the file's own 48 ns.
- `sdram_burst.sv`: `reset` does not return the state machine to INIT, so a lost lock does not start the chip up again.
- `sdram_burst.sv`: a burst's column is loaded from the live address, not the queued one. Harmless, because the address holds.
- `sdram_burst.sv`: CKE is low for the first 50 us of the start-up; this board's chip asks for it high throughout.
- `rgb_controller.sv`: the artwork is one pixel to the right of the LCD mask, and the first pixel of a line is black (from the text; not looked at on hardware).

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration and its 8 planted faults, the whole core pixel by pixel in every arm, the CPU lockstep, the SDRAM controller, the FIFOs and the mask store (both also beside the vendor model), the text and static checks.

Run on the committed files, with Verilator 5.053, yosys with slang, GHDL and Icarus from one tool suite.

| Check | Result |
|---|---|
| `python3 de25/tools/port-check.py --pre GameAndWatch_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | PASS, 30 listed |
| `sh tb/de25/gnw_top.sh` | PASS: `de25_top` elaborates with the core's macros, 0 errors. The exceptions are below |
| `sh tb/de25/gnw_top_faults.sh` | PASSED: eight planted faults (undriven, doubly driven, truncated, implicit, used early, missing pin, port width, unknown module), each seen in its own words |
| `sh tb/de25/gnw_de10_same.sh` | PASSED, 22 checks, no allowed difference |
| `sh tb/de25/gnw_sm510.sh` | PASSED: 32 random programs of 400,000 clocks, `cpu_id` 0 to 7, 0 differences from the DE10's CPU; 253 to 256 opcodes met in each; a planted fault shows as a wrong accumulator. Once more with 4,000,000 clocks a program: 0 differences |
| `sh tb/de25/gnw_sdram.sh` | PASSED: a download and all 720 lines, 0 wrong pixels, 0 chip violations, 42 clocks from a pixel's write to its read at the tightest (41 spare); 240 lines of 360x240; 60 lines at CL3; five planted faults seen |
| `sh tb/de25/gnw_sdram.sh --table` | the phase window below |
| `sh tb/de25/gnw_fifo.sh altera_mf.v` | PASSED, five seeds (sixteen without Intel's model): the packet FIFO to full and empty through 60 clears a seed; the line FIFO equal to Intel's model of the DE10's |
| `sh tb/de25/gnw_mask.sh altera_mf.v` | PASSED: the mask store equal to Intel's model of the DE10's, two planted faults seen. The clock after the very first edge is not compared: the register has loaded a RAM that has not been clocked, and `mask.sv` waits |
| `sh tb/de25/gnw_core.sh` | PASSED: the whole core with a made-up package, words 4, 5 and 7 clocks apart, 0 wrong pixels; a spacing of 3, a lost word and faults in the SDRAM controller, the packet FIFO and the mask store are seen |

`altera_mf.v` is Intel's simulation library; it is not in this repository.

**The phase window in the bench** (steps of 500 ps from 2000 to 9000, and 5085). The chip model has the sheet's tAC and tOH; the round trip is a guess.

| Round trip | Phases that pass |
|---|---|
| 3000 ps | 5085 to 9000; 4500 fails |
| 4000 ps | 4000 to 8000 |
| 5000 ps | 3000 to 7000 |
| 5500 ps | 2500 to 6500 |

**What the elaboration found.** One fault of the port: `rtl/ram.sv` gave `segment_a`, `_b` and `_c` an initial value and drove them from `always_comb`, two drivers by the
language's rules. The initial value is gone under `MISTER_DE25`; nothing could read it. The rest are named exceptions in the script:

| Exception | Why it is harmless |
|---|---|
| `hps_io`'s unused pins, two outputs of the SDRAM controller, the second port of `ram_a5.sv` | open on purpose |
| Truncations: `hmc_wr_addr`, `mask_byte_offset` | an address less its region's start; the regions are 128 and 62,400 bytes, the results 7 and 16 bits |
| Latches and loops: `blink` and `temp` in `sm510`, `upper_addr` in `ram.sv` | temporaries, read only in the branch that has just set them |
| Two drivers: the arguments of `input_mux` in `input_config.sv` | a static function called from two blocks; each call sets them all first |

**What `gnw_core.sh` shows.** `emu` itself, with a stand-in for `hps_io`, the two PLLs and the chip, loads a package of the full size and every pixel it sends out is compared with the
package: the native 360x240 and the 720x720 artwork, the mask's runs at their exact places, both ways between the modes, an overflow of the packet FIFO and the recovery, an old package
over a running picture (the scaled artwork), the first package again, and `RESET`. Frames last exactly 899,184 clocks of 54 MHz in the one mode and 909,470 or 909,471 in the other.
It also confirms upstream's one-pixel shift of the artwork, last under "Upstream's, for the record".

**Not covered** by any bench: the framework's `hps_io` and OCRAM lane in front of this loader (the spacing of its words is from reading); real programs, so what the LCD lights is seen only
through the CPU's lockstep; the voice bank's inferred RAM (upstream's text); sound. These rest on reading.

## After the first fit, before the core is loaded on a board

1. **The SDRAM pins' I/O registers.** In the fit report's pin tables all 16 `SDRAM_DQ` rows must show an input, an output and an output enable register, and every
   `SDRAM_A`, `SDRAM_BA`, `SDRAM_DQMH`, `SDRAM_DQML`, `SDRAM_nRAS`, `SDRAM_nCAS` and `SDRAM_nWE` an output register. `SDRAM_CLK`, `SDRAM_CKE` and `SDRAM_nCS` are exempt. If one is missing, a phase sweep means nothing.
2. **The SDC's critical warnings**, in the final timing report: none may name `GameAndWatch_DE25.sdc` or a framework SDC.
3. `GameAndWatch_DE25.powerup.txt` and the synthesis warnings under "Risks", 4 and 5.

## Board test plan

First an SDRAM phase sweep with this controller (2000 to 9000 ps, until it fails on each side), then a build with the middle. Then, in both video modes and switching while the game runs:

| What | With |
|---|---|
| SM510 | Donkey Kong, Fire Attack |
| SM5a | Ball, Octopus |
| SM511, melody | Super Mario Bros., Climber |
| SM512 | Zelda, Black Jack |
| Tiger | Street Fighter II |
| SM530, HMC sound | Super Mario Bros. 3, Star Fox |
| Voice | Star Trek |
| Two pads | Donkey Kong 3 |
| Line budget | ten minutes of 720x720 without a black, torn or shifted line |
| Artwork and mask | `Inactive LCD Alpha` at 100 %, beside a DE10-Nano |
| Downloads | a second package over the first, 20 times; a package from before the 360x240 artwork |
| Lane | a current package in 360x240 must show the native artwork, not a scaled one |
| Output rate | `vsync_adjust` 0, 1 and 2 in both video modes: 360x240 (60.054 Hz) and 720x720 (59.375 Hz); tearing at 2 is C8 |
| Rate | a clock mode against a stopwatch for an hour |
| Reset | reset from the OSD and from the button while a game runs and while a package loads |

# IremM72 on the DE25-Nano: port notes

Status: **built, timing met (37,002 ALMs), and six games run on a DE25-Nano** at each rate they were tried at (see "On the board"). The source checks, the
elaboration of `de25_top`, the SDRAM, RAM and clock change benches and the whole core beside the DE10's text pass in simulation (see "Checks").

Base: `e54dee5`, upstream's `MiSTer-devel/Arcade-IremM72_MiSTer` at `e54dee5`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `IremM72_DE25`; the DE10 project is `Arcade-IremM72.qsf`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.

## Video Timing

The DE10 retunes the core's PLL while it runs (`rtl/pll_cfg`), so the whole machine runs faster; `rtl/kna70h015.sv` keeps its line counts and
`rtl/sound.sv` adjusts its enables. Agilex 5 cannot retune a core's PLL (`docs/DE25_PLL.md`), so `de25/rtl/pll.sv` holds three fixed ones and
selects all three clocks of a set at once. All four menu choices are kept.

| Option | Clocks | DE10, MHz | Here, MHz | Error |
|---|---|---|---|---|
| Normal (55 Hz), 50 Hz (more lines) | `de25/core_mhz` | 96 and 32 | 96 and 32 | 0 |
| 57 Hz | `de25/vid_mhz` | 99.450549 and 33.150183 | 99.456522 and 33.152174 | **+60 ppm** |
| 60 Hz | `de25/vid_alt_mhz` | 104.6875 and 34.895833 | the same | 0 |

The DE10's 57 Hz (50 x 181 / 91) needs a phase detector at 7 MHz, below what this device's IOPLL takes; the nearest it can make is taken. The
sound chip's rate at 57 Hz is the DE10's with the same +60 ppm. None of the three hangs on the trimmable V16.

A change, in order: `rate_hold` pauses the machine as the DE10's `reconfig_pause` does; the background's fetch and the CPU come to rest; the SDRAM
controller finishes and parks with NOP on its pins; the glitch-free selectors (`mm_clkmux`, the device's clock control block) move one level at a
time; the selected clocks are seen to run; the machine goes on. The SDRAM keeps its contents: a change takes at most 15.6 us, and a
refresh comes at least every 500 clocks (8192 of them in 42.7 ms of the 64 allowed). A wish for a rate whose PLL has not locked is not taken up.
SIMULATED: `tb/de25/irem_clksw.sh` (no short pulse, no gap while the SDRAM works, rate and phase after 60 changes, clocks started together and
apart, a late lock) and `tb/de25/irem_emu.sh rates` (five changes in the running machine at a slow DDR: frame length and sound pitch right at each,
the program's sum of its own ROM right, the SDRAM's limits kept).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | SDRAM controller, CPU memory requests, sprites (`CLK_96M`) | 96 MHz | 96 MHz | 0; the IOPLL report is owed |
| `outclk_1` | all other core logic and video (`CLK_32M`); CPU, pixel and sound rates are enables of it | 32 MHz | 32 MHz | 0 |
| `outclk_2` | the SDRAM's clock pin only, through `de25_sdram_clk` | (`altddio_out`, inverted) | 96 MHz, 7292 ps later | - |

The table is the normal set; "Video Timing" has the two others. All core clocks come from the board's 50 MHz at BF23, never from the trimmable
V16. The 32 and 96 MHz edges coincide in each set (one VCO). 
PLL sites (the qsf names them): `pll_core` X63_Y0_N91, `pll_57` X63_Y0_N84, both IO96B sites on `CLK_50M`; `pll_60` X106_Y2_N346, an HVIO site,
which locks only on `PLL_REFCLK`; `pll_ddr` X1_Y3_N346. The first fit had `pll_57` at X106_Y2_N346 and `pll_60` at X121_Y6_N846: two HVIO
PLLs with three outputs each into the selectors, for which there are not enough lines to the clock network (error 24403). Finished fits on this
board have each pair by itself: three outputs at X63_Y0_N91 beside three at X106_Y2_N346 (C64, NeoGeo), four beside four at X63_Y0_N84
(Atari7800). The three together have not been fitted yet.

## SDRAM

IS42VM16320G-6 at 1.8 V, CL3, bursts of 4, one clock of 10.42 ns. `rtl/sdram.sv` under `MISTER_DE25`: registers for DQ out, its enable
and DQ in; `de25_sdram_clk`; and four timing changes.

| Limit | ns | Clocks here | Time | Margin |
|---|---|---|---|---|
| tRCD | 18 | 2 | 20.8 | 2.8 |
| tRP (read, auto precharge to ACTIVE) | 18 | 2 | 20.8 | 2.8 |
| tRAS (read) | 42 | 6 | 62.5 | 20.5 |
| tRAS (write: WRITE is one clock later than on the DE10) | 42 | 5 | 52.1 | 10.1 |
| tDAL (write data to ACTIVE: tWR 15 as two clocks, then tRP) | 2 + 2 clocks | 4 | 41.7 | 0 clocks |
| tRC (read; write) | 60 | 8; 7 | 83.3; 72.9 | 23.3; 12.9 |
| tRFC (REFRESH to ACTIVE; the DE10's text gives 7 clocks, 72.9 ns) | 80 | 9 | 93.8 | 13.8 |

- **Writes** are only the ROM download (`writable` is 0 in every case of `rtl/pal.sv`), so the later WRITE changes nothing in play.
- The table is at 96 MHz. At 104.69 MHz (60 Hz), one clock of 9.55 ns: tRCD and tRP 19.1 ns (18), tRAS 47.8 (42), tRC 66.9 (60), tRFC 86.0
  (80), tDAL 4 clocks. The strict chip watches all of them at the three rates.
- **Start-up:** commands start 200 us after the clock (the PLL's lock, 100 us of running clock, then the controller's own wait), then PRECHARGE,
  8 refreshes, the mode register. The DE10's text gave fewer.
- **Refresh:** the DE10 text refreshes back to back whenever idle. Here an idle refresh starts only when 400 clocks have passed; the forced
  one at 500 is upstream's. So a request rarely meets a refresh, and when it does it waits up to 2 clocks longer than the longest DE10 wait.
  The second chip holds no data of this core (all addresses are below 64 MB).
- **Request to ready**, SIMULATED under random load on all three channels, in clocks at 96 MHz (mean, most; DE25 against DE10):
  channel 1 12.28, 18 against 13.02, 17; channel 2 15.16, 28 against 16.92, 27; channel 3 (CPU) 12.84, 56 against 15.93, 48. The
  bench writes on channel 3, which the game never does.

**Phase.** The clock pin is 7292 ps (252 degrees) behind the controller's clock; it was 5500 ps in this port's first text. Reading wants it early
(2T - phase >= tAC + clock out + data in), holding a command wants T - phase >= 1 ns plus the skew. What the pads take was read from the timing
reports of eleven finished ports on this board: clock out + data in 1.6 to 4.3 ns, the command pins up to 0.9 ns behind the clock pin, an estimated
1.4 ns ahead of it at most, and the pads' release about 3 ns ahead. So the word stays driven one clock longer than its WRITE (`dq_keep`), and the
phase is about T - 3 ns, T being 10.42 ns. SIMULATED on the strict chip, `tb/de25/irem_sdram.sh`:

| Clock out + data in | Pins behind the clock pin | Clock pin behind the pins | Phases that pass |
|---|---|---|---|
| 0.2 ns | 0.0 ns | 0.0 ns | 8 to 9 ns |
| 1.6 ns | 0.0 ns | 0.0 ns | 6.5 to 9 ns |
| 4.3 ns | 1.1 ns | 0.0 ns | 4 to 10 ns |
| 1.6 ns | 0.0 ns | 1.4 ns | 6.5 to 8 ns |
| 4.3 ns | 0.0 ns | 1.4 ns | 4 to 8 ns |

At the two other rates the clock pin is 7050 ps (57 Hz) and 6550 ps (60 Hz) behind; the phases that pass there:

| Clock out + data in | Pins behind the clock pin | Clock pin behind the pins | 57 Hz | 60 Hz |
|---|---|---|---|---|
| 0.2 ns | 0.0 ns | 0.0 ns | 7.5 to 9 ns | 7 to 8.5 ns |
| 1.6 ns | 0.0 ns | 0.0 ns | 6 to 9 ns | 5.5 to 8.5 ns |
| 4.3 ns | 1.1 ns | 0.0 ns | 3.5 to 10 ns | 3 to 9 ns |
| 1.6 ns | 0.0 ns | 1.4 ns | 6 to 7.5 ns | 5.5 to 7 ns |
| 4.3 ns | 0.0 ns | 1.4 ns | 3.5 to 7.5 ns | 3 to 7 ns |

The first row is only swept: no fit on this board was that fast. `IremM72_DE25.sdc` constrains the pins (0 to 0.5 ns of trace each way is an
estimate) with one clock more of hold for the output enable. The board trial of the final build is under "On the board".

**The first complete fit** (8a43768, phases 7292, 7050 and 6550 ps) missed the hold at the SDRAM's pins. The controller's clock and the clock pin's go
through selectors of their own, two levels for 57 and 60 Hz, so the timing analysis lets them drift apart by 1 to 2 ns more than in the ports with one
rate. The read data's hold and the pins' hold want the phase moved in opposite directions, and at 57 Hz the two sum to less than zero: no phase
alone would do. The pads' output delay (`OUTPUT_DELAY_CHAIN`) is no way out: the GPIO user guide (813934) does not list it for HVIO banks, and with
it the fitter ended in an internal error while packing the output registers (4f25b62).

So the address, commands and data leave from registers in the fabric (`de25/sdram_out.tcl`); the read data is still captured in the pads. In that
fit a word from a register in the pad needed 3.5 ns to the pin, the clock 4.5 ns from the fabric. Now both go the same kind of way: the words should
leave at least 1 ns later, and the fitter can add wire where the hold needs it, which it could not in the pad. The phases stay: they are what met the
read capture's setup and hold, and nothing but the phase can move those. Slack in ns:

| Rate | Pins' hold: that fit, now ESTIMATED | Pins' setup: that fit, now ESTIMATED | Read capture's setup, that fit | Read capture's hold, CALCULATED |
|---|---|---|---|---|
| 55, 50 Hz | -0.59, 0.4 or more | 4.27, 2.2 to 3.2 | 1.82 | 0.8 |
| 57 Hz | -0.93, 0.1 or more | 3.36, 1.3 to 2.3 | 1.19 | 0.5 |
| 60 Hz | -0.82, 0.2 or more | 2.59, 0.5 to 1.5 | 0.80 | 0.3 |

The estimates are for 0 (hold) and 0.5 to 1.5 ns (setup) of wire to the pad. The report shows no path for the read capture's hold, only that it is
met. It is worked out from this fit's clock skew, scaled to the fast model as in the finished fits of other ports, and from their register hold
(1.38 ns). `irem_sdram.sh` runs each rate at both ends of these delays, the pins up to 3.9 ns behind the clock pin.

**What the timing report covers.** `port-check.py --post`, rule (e), asks for output registers in the pads, because a pin without one changes its delay
from fit to fit. Here the constraints stand in for it, and `de25/sdram_io.allow` says so for each pin: **every new fit must pass this same check**.
The fit of 453474f, worst of the four corners, ns:

| Rate | Pins' setup | Pins' hold | Read capture's setup | Read capture's hold |
|---|---|---|---|---|
| 55, 50 Hz | 2.530 | 0.770 | 2.421 | 0.548 |
| 57 Hz | 1.870 | 0.242 | 1.540 | 0.349 |
| 60 Hz | 1.144 | 0.312 | 1.107 | 0.236 |

No port is unconstrained. The fit before (8bb4dd4) had no constraint on `SDRAM_nCS2` and 0.039 ns of hold at 57 Hz. The fitter alone is asked for
0.2 ns more hold at the pins. The setup report lists the DQ pads' turn-on (`dq_oe`) for some pins only (worst 1.230 ns at 60 Hz), so the pads turn on
a whole clock before their WRITE (`STATE_WR`; `irem_sdram.sh`, fault `on`), which the constraints do not count.

The image was fitted from 453474f; `sdram_io.allow` and these notes came after it and are not in the bitstream.

## A fault of upstream's, repaired here

`rtl/sprite.sv` can stop for good: when the SDRAM's data arrives in the very clock in which the line changes, the line-change branch wins, `sdr_wait`
stays set, and no sprite is read again until a reset. In `irem_emu.sh own` with an overloaded sprite table both boards' texts did this at 57 Hz. Under
`MISTER_DE25` that branch now takes the answer; the DE10 text is as upstream has it (`irem_emu.sh` puts the line into its copy). The fault `linehang` takes the line out and is seen.

## DDR

| Who | What | Deadline |
|---|---|---|
| `screen_rotate` (vertical games) | single writes through `ddr_mux` | native 15 kHz rate, one write a dot at most: 125 ns here; a write keeps the port 37 ns on this board (simulated with stalls of two clocks in `irem_emu.sh rates`: 1,572,864 writes, all pixels of 16 frames) |
| `rtl/savestates.sv` | stream to and from the slot at `0x3E000000`, core held | none; at 457 ns a read it only takes longer |

The ROM download goes to SDRAM and block RAM. No loader takes `ioctl_addr` at the end of a download as a length.

## RAMs

- `rtl/dpramv.sv`, `rtl/ram.sv`: the framework's `a5_tdp`. Agilex 5 has no true dual-port RAM on two clocks; every instance has one
  clock on both ports except the two sprite line buffers.
- Line buffers (`rtl/sprite.sv`): both ports on 96 MHz, the scan's read data taken into a 32 MHz register. SIMULATED equal to the DE10
  text at every 32 MHz clock over 154,379 pixels.
- `singleport_ram`, `m68k_ram`, `m68k_ram_dp`: no instance, left out.
- The work RAM (`dualport_ram_be`, 65,536 x 16) is one `a5_tdp` a byte. As one RAM of two-byte words that both ports write in part, Quartus Prime Pro
  made it of registers and stopped (round 12: 276007, 276003). It is the only byte-enabled dual-port RAM of this core.
- M20K count: not estimated.

## Other edits under `MISTER_DE25`

- Declarations moved ahead of their first use; ports assigned in `always` blocks declared `logic`; initial values moved out of blocks.
- `rtl/savestates.sv` imports `m72_pkg`: it used `SS_DDR_BASE` on an import carried over from an earlier file, which Quartus Prime Pro
  does not do (the save slots' address would have had no driver).
- Inputs upstream leaves open are tied off (`hiscore.sv`, `sample_rom.sv`, `pause`, `LED_USER`, `FB_FORCE_BLANK`).
- OSD: `SYS_LW_CAPS`; gone are the analog H and V position entries (held at 0) and DB15 SNAC (no user port; held off).
- `IremM72_DE25.sdc`: the DE10's V30 clock-enable multicycle, by instance names. **That the names match is not shown** (it warns if not).
- The PLL's lock, a register of the 50 MHz clock upstream, goes through two flops of the 96 MHz clock before it starts the controller.

## Macros

`MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` (the link), `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` (picture and V16 trim), `MISTER_OCRAM`,
`_OSD`, `_FIO`, `FIO_GAP=7` (downloads and OSD over OCRAM; gap 7 is the script's, the loader at gap 5 was not simulated),
`MISTER_DE25_DDRAM_LL` (the script's fast DDR port; its need here was not simulated), and the DE10's `MISTER_FB`, `SYNTHESIS`, `USE_AUTO_SS`.

## ROM indices (the `.mra` files in `releases/`)

| Index | What |
|---|---|
| 0 | one board byte, then regions of `{region byte, 3 length bytes, data}` |
| 3 | hiscore configuration |
| 4 | hiscore data (`nvram`, 113 bytes for R-Type) |
| 254 | DIP switches |

Index 0 regions in order (0 CPU, 1 sprites, 2 and 3 backgrounds, 4 MCU, 5 samples, 6 offsets, 8 sound), lengths in hex:

| Set | Regions |
|---|---|
| Air Duel, Dragon Breed | 0:80000 1:80000 2:80000 3:80000 4:1000 5:20000 |
| Gallop | 0:80000 1:80000 2:40000 3:40000 5:20000 6:7C |
| Hammerin' Harry | 0:80000 1:80000 2:80000 5:20000 8:10000 |
| Image Fight | 0:80000 1:80000 2:40000 3:40000 4:1000 5:20000 |
| Legend of Hero Tonma, Mr. HELI, Ninja Spirit | 0:80000 1:80000 2:40000 3:40000 4:1000 5:10000 |
| R-Type | 0:40000 1:60000 2:20000 3:20000 |
| R-Type II | 0:80000 1:80000 2:100000 5:20000 8:10000 |
| X Multiply | 0:80000 1:100000 2:80000 3:80000 4:1000 5:20000 |

The `_alternatives` sets were not listed here.

## Size (EST)

Not estimated: no DE10 fit report was at hand. The shell takes 11.7K to 13.2K of the 46,800 ALMs.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre IremM72_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed, 30 listed |
| `tb/de25/static.sh` | passed, 17919 checks |
| `tb/de25/iremm72_de10_same.sh` | passed, 335 checks |
| `md-import.py elab` | 0 findings |
| `md-import.py check`, "framework files equal 5c409db" | **FAIL by line endings only**: this repository's `.gitattributes` (`text=auto`) stores the framework's CRLF files as LF; with CR removed the files are equal |
| `tb/de25/irem_top.sh` | passed; `F`: 4 planted faults found. Its allow list is below |
| `tb/de25/irem_sdram.sh` | passed: strict chip at three rates and eight sets of pad delays, the DE10 text beside it, phase sweeps, 49 changes of rate with the controller parked, 11 planted faults |
| `tb/de25/irem_ram.sh` | passed, 6 planted faults seen; the work RAM also beside its two-byte form. The DE10 side of `ram.sv` is its simulation branch, not `altsyncram` |
| `tb/de25/irem_clksw.sh` | passed, 6 planted faults seen; each PLL has the reference that its site needs |
| `tb/de25/irem_emu.sh lock` | passed: at each of the four rates both texts alike on every `clk_sys` clock (CPU buses, sound, picture), 55 Hz with a savestate, 50 Hz with the picture turned |
| `tb/de25/irem_emu.sh own` | passed: the DE25 text on its own clocks shows the DE10 text's pictures at 55, 50, 57 and 60 Hz. With a sprite table that overloads the lines (not in this check) one 50 Hz frame differed: on 55 lines this board read more sprite blocks than the DE10, on none fewer |
| `tb/de25/irem_emu.sh rates` | passed: 55, 60, 57, 50, 60, 55 Hz, the change from 50 Hz in one of its extra lines, DDR reads of 44 clocks, the picture turned; and a savestate saved and loaded at that DDR |
| `tb/de25/irem_emu.sh faults` | `nopark`, `pitch`, `wrongpll`, `stuck` and `linehang` seen |
| Quartus Prime Pro 26.3 | built from 453474f, timing met |
| a board, real games | see "On the board" |

`tb/de25/irem_top.allow`, read but not proven in Quartus: `initial` blocks beside `always_ff` (nu8051, v30u_eu) as upstream; static task
arguments of the save-state interface and the loop index of `a5_tdp`, reported as two drivers by yosys; latches of a function in
`tv80_auto_ss.sv:221`; pins upstream leaves open; `Hq2x.mono` of the framework.

## On the board

2026-12-30, the image fitted from 453474f, 32 loads, each from the menu core. The pictures were looked at by eye, not compared with MAME or a DE10.

| Game | 55 Hz | 57 Hz | 60 Hz | 50 Hz |
|---|---|---|---|---|
| R-Type II (World) | right | right | right, 2 loads | right |
| X Multiply (Japan, M72 hardware) | right | right | right, 3 loads, one for 4 minutes | - |
| Image Fight (World) | right | right | right, 2 loads | - |
| Dragon Breed (Japan, M72 hardware) | right | right, 2 loads, one for 4.5 minutes | right, 2 loads | - |
| Hammerin' Harry (US, M84 hardware) | right | right | right, 3 loads | - |
| Ninja Spirit (Japan) | right | right | right, 2 loads | - |

- "Video Timing" changed in the menu while R-Type II ran: 50, 57, 60, 55, 50 Hz, the picture right after each change.
- R-Type II and Hammerin' Harry: coin, start and fire work. The directions were sent too, but the pictures do not prove that they worked.
- Both games have sound when a game is started (level seen, no clipping). Nobody has listened to it or compared its pitch.
- Not tried: R-Type, Mr. HELI, Gallop, Air Duel, Legend of Hero Tonma, the alternative sets, "Orientation", savestates, high scores, player 2.
- The whole-core comparison with the DE10's text (`irem_emu.sh`) was last run before 453474f changed when the pads turn on; the SDRAM bench ran after it.

## Risks

1. The SDRAM phases: good on one board, at room temperature. A wrong phase shows as garbage or a dead CPU.
2. Timing: the V30 multicycle must apply; the 96 MHz logic.
3. The emu bench runs a made-up board (R-Type's board number, a V30 and a Z80 program). The MCU, the M81 and M84 boards, a real `.mra` were not simulated; on the
   board Ninja Spirit (MCU) and Hammerin' Harry (M84) ran.
4. Next to try on a board: R-Type, Gallop, the picture turned, a state saved and loaded, high scores.

## Upstream's fault that this port does not have

At 50 Hz the raster has 28 lines more (056h to 071h). A pause ends when the raster is back at the line where it began. If the option goes from 50 Hz to
another rate while the pause began in one of those lines, that line never comes and the machine stands still (on the DE10 too, 28 changes in 312). Under
`MISTER_DE25` such a pause ends at line 072h, the first one of the other rates (`resume_v` in `rtl/m72.v`). A savestate made at such a line and
loaded at another rate goes the same way. The bench changes the rate at line 05Ch; the planted fault `stuck` puts upstream's text back.

## Upstream's own faults, kept as they are

- After a savestate is saved or loaded the turned picture is no longer written: `ddr_mux` stays with the savestate port, because `ddr_rotate.acquire` is a
  constant 0 (READ, `Arcade-IremM72.sv` and `rtl/ddram.sv`; the same on the DE10).
- `rtl/pll` table: `VIDEO_50HZ` loads the 55 Hz setting (the 50 Hz option differs by the line count only). Not judged a fault here.

## Licences

Counted by reading the headers of the 48 listed Verilog files and their 14 `.svh` includes. The repository has `LICENSE` (GPL 2) and
`COPYING.GPL3` (framework).

| Licence named in the file | Files |
|---|---|
| GPL-2.0-or-later | 17 |
| GPL-3.0-or-later | 9 |
| none | 36 |

The 36 with no licence text: all of `rtl/v30/` and `rtl/nu8051/` (two of them have a word "license" only in a code comment or a copyright
sign), `rtl/tv80_auto_ss.sv`, `rtl/jt51_auto_ss.sv` (`rtl/jt51/LICENSE` covers the originals), `rtl/joy_db15.sv`, `rtl/dpramv.sv`,
`rtl/sample_rom.sv`, `rtl/jtframe_frac_cen.v`. Reported, not judged.

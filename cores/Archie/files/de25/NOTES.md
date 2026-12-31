# Acorn Archimedes on the DE25-Nano: port notes

Status: ported, elaborated and simulated; **built (`.rbf` with SHA-256 9e9f8ec0…: 20,157 ALMs, timing met) and tried on a board** (2026-12-31): RISC OS starts; files copied to floppies in both drives and to the hard disk; writing to a read-only floppy image refused in drive 0, drive 1 and both, with the image unchanged. No program was started from the hard disk.
Main was a test build of the same code as v0.9.1; floppies need v0.9.1 or newer. After a change of an image's read-only setting another image must be mounted in between. "Checks run" below lists what passed.
The framework is the Template's `de25-framework` branch at 152b982, in one commit of its own. The base is upstream's f12623a, which is newer
than the last release: it has the native video clocks and Mode 23.

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file that only the DE25 build
lists. `tb/de25/archie_src.py` proves it byte for byte, with no simulator.

## Framework update, 2026-12-25

`sys/`, `sys/de25/`, `de25/` and the framework's benches are now `de25-framework` at `dddef12`, in one commit; where these notes name `152b982`, they tell the history.
`hps_io` has a new input there, `save_idle` (DE25 only). It stays open: the host reads "not known" (`docs/DE25.md`, SAVE_STAT). Nothing else of the core changed.
Run again on this framework, with the results the tables below give: `archie_elab.sh`, `archie_sdram.sh`, `archie_units.sh`, `archie_fdc.sh`, `archie_lock.sh`, `archie_src.py`, `port-check.py --pre` and `lint-a5.sh --strict --allow-missing`.

## The DE10-Nano build

The DE10 project is `Archie.qsf`, revision `Archie`. It sets no active macro, and its only SDC is `Archie.sdc`, from `files.qip`.

The framework commit replaces 19 files of upstream's `sys/` with a newer Template version plus the framework's guarded blocks. With every
framework macro off, a DE10 build from this branch still differs from upstream's in `yc_out.sv`, `ascal.vhd`, `sys_top.v`, `sys_analog.tcl`,
`mcp23009.sv`, `hps_io.sv`, `arcade_video.v`, `emu_ports.vh` and `sys.qip`; the other 10 change under the framework's macros only.
**Treat a DE10 release from this branch as a `sys` update and test it as one.**

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| core `outclk_0` | `clk_mem`: the SDRAM controller | 126 MHz | 126.000000 MHz | 0 ppm |
| core `outclk_1` | `clk_sys`: the machine | 42 MHz | 42.000000 MHz, edges on `clk_mem`'s | 0 ppm |
| core `outclk_2` | `SDRAM_CLK` only | 126 MHz, inverted | 126 MHz at 3968 ps, not inverted | 0 ppm |
| video, profile 0 | 8, 12, 16, 24 MHz modes | 48 MHz | 48.000000 MHz | 0 ppm |
| video, profile 1 | VGA modes, 25.175 MHz | 50.350 MHz | 50.350877 MHz | **+17.4 ppm** |
| video, profile 2 | 36 MHz modes | 72 MHz | 72.000000 MHz | 0 ppm |
| video, profile 3 | Mode 23, 1152 x 896 | 96 MHz | 96.000000 MHz | 0 ppm |

- Figures from `de25/tools/pll-search.py`; the lines are in `de25/core_mhz`, `vid_mhz`, `vid_alt_mhz` and `vid_alt2_mhz`. All references are the
  50 MHz board clock at BF23. No core clock takes the trimmable V16 input.
- **50.350877 MHz (x 287 / 5 / 57) is the only clock that is not exact.** One integer PLL comes no closer, and a cascade needs the core PLL's
  place. 17 ppm is inside a board crystal's own tolerance, and only the picture uses this clock: the machine, its timers and its sound run from
  42 MHz. The 60 Hz option counts it as 50,350,000, as upstream does.
- The DE10 changes one PLL's settings at run time. The framework has no such PLL yet, so there are three fixed PLLs and one glitch-free selector
  (`de25/rtl/video_clk.sv`). The video side is held in reset for 8192 `clk_sys` after a change, as upstream's settling time.
  On the DE10 the video PLL itself is in reset until the ROM is loaded; here it runs at 96 MHz meanwhile. The video logic is in reset in both.
- **Seam.** A framework PLL with several rates could replace the inside of `video_clk.sv` and save two PLLs. Its ports would stay.
- Eight PLLs with the shell's and the HPS memory's. `IOPLL_X63_Y0_N84` (72 MHz) has not been used to feed logic by an earlier port. If it does
  not fit: `IOPLL_X121_Y31_N846`. `pll_audio` stays at `X63_Y0_N0`: without `MISTER_DE25_DDRAM2` it runs from `CLK_50M`, on which a PLL at
  an HVIO site does not lock.

- **`IOPLL_X121_Y31_N846` is left empty.** It is beside the SDRAM pads (banks 6G and 6H), and a PLL there made the pads 0.08 to 0.28 ns later
  in other cores' fits. So 50.35 MHz comes from `X121_Y6_N846`, which is on `PLL_REFCLK` as an HVIO site must be. It shares one clock gate with
  `X106_Y2_N346`; the selector is the only gate behind the two. A selector fed from these two sites has not been fitted: if it finds no place,
  move 50.35 MHz to `X121_Y31_N846`, where a four-input selector has fitted (N64), and measure the SDRAM phase with that build.
- **An SDRAM phase tester must hold the same PLLs at the same sites**, or its window is not this core's.

### Constraints

`Archie_DE25.sdc` replaces `Archie.sdc`:

- core against video clocks: asynchronous, as upstream. The four video clocks: exclusive.
- `clk_sys` to `clk_mem`: two clocks, as upstream. Here it is true for every path: the controller reads the machine's signals only at the second
  `clk_mem` edge ("SDRAM"). The one path that is sampled earlier, from `wb_t`, is put back to one clock.
- `clk_mem` to `clk_sys` stays at one clock. Upstream's exceptions on `sd_refresh` and `reset` are dropped: those counters are fast enough.
- It writes a critical warning if a clock or a register is not found. **Search the first fit's messages for `Archie_DE25.sdc`.**

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link and its picture |
| `MISTER_LW_PAD` | the two joysticks, by the lightweight bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the OSD and the downloads, by the mailbox |

Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_LW_KBM` (the core has its own keyboard and mouse protocol on `EXT_BUS`),
`MISTER_OCRAM_SECTOR_SLOT` (the disks are written, and that lane is read only), `MISTER_FB` and `MISTER_DE25_DDRAM2` (the core uses no DDR),
`MISTER_DUAL_SDRAM` (it stops the build). `ALLOW_POWER_UP_DONT_CARE` is off: many registers need their power-up value.

## Transport

| Traffic | Carrier |
|---|---|
| RISC OS, 2 MB (index 1); CMOS contents and clock, 256 bytes (index 3) | OCRAM mailbox |
| OSD | OCRAM mailbox |
| Joysticks | lightweight bridge |
| Keyboard and mouse (`EXT_BUS` 0x04, 0x05), hard disks (0x61 to 0x63), CMOS change counter and upload | serial link, `rtl/hps_ext.v` |
| Two floppies, read and write | serial link |

- **Download.** `ioctl_wait | loader_stb` rises 1 clock after `ioctl_wr`; GAP 5 allows 2. A word takes about 3 to 8 clocks in the SDRAM.
- At the start of a download the core clears its 4 MB with the wait high, about 0.13 s. The mailbox's player has no timeout on the wait.
- **Upstream clears only every second word.** The controller acknowledges a write twice, because MEMC always asks for a burst (`mem_cti_o`), and
  the eraser counts both. The bench found it. Here the eraser counts one (`Archie.sv`); the DE10 text is unchanged. RISC OS clears its memory itself.
- **The last word.** The SDRAM goes back to the machine as soon as the download ends, as upstream. That is safe: the player leaves a word only
  after GAP clocks in a row with the wait low (`lw_link_seq`, `sys/lw_lane.sv`), the end command comes after that, and the serial link's
  acknowledge waits for the same signal (`sys/de25/sys_top_de25.sv`). `ioctl_addr` moves on at the end, when no write is open.

### Floppies

- **The block address and the drive number are held** from the request on (`sd_lba_req`, `sd_req_fdn`, `rtl/fdc/fdc1772.sv`). Upstream's address
  follows the side and drive inputs and the track and sector registers, and the CPU can write all of them while a request is open. Normal
  software does not, except after it has broken off a command (Force Interrupt). The controller itself does not move the address: it waits for the
  disk side to be idle before it steps the sector or reports the end, also in a multiple-sector write. So the hold is a safeguard that the shared
  slot rule asks for, not the fix of a known fault. A sector is two blocks: the second one takes the held address with bit 0 set.
- **Needs the framework (later):** a writable disk lane with more than one slot. The core's request side is ready for it: one 512-byte block at a
  time, address, count and direction stand from request to acknowledge. Until then the serial link carries the disks. A read of several
  sectors has about 7 ms (EST) for the next 1024 bytes; a slower host costs a turn of the disk, 200 ms.

## Memory plan

- **SDRAM**: 4 MB RAM and 2 MB ROM, as on the DE10. **DDR**: none. **Block RAM**: buffers and the CPU's cache (table below).

### SDRAM

`rtl/sdram.v`: CL3, reads are bursts of 8 with auto precharge, writes are two single words. One clock (T) is 7.94 ns.

| Figure | Controller | Chip needs |
|---|---|---|
| ACTIVE to READ or WRITE | 3T, 23.8 ns | tRCD 18 |
| ACTIVE to precharge | at least 6T, 47.6 ns | tRAS 42 |
| Precharge to the next command after a read | 3T, 23.8 ns | tRP 18 |
| Last WRITE to the next command | 5T, 39.7 ns | 30 |
| REFRESH to the next command | **11T, 87.3 ns**; upstream 8T, 63.5 ns | tRFC 80 |
| Refresh | at the latest every 7.74 us | 7.8 |

What differs from the DE10's text:

1. **tRFC.** Upstream's 63.5 ns breaks this chip's limit after one refresh in 2 to one in 10, by the traffic. `RFC_DELAY` is 10 here.
2. **Early refresh.** The longer refresh alone would make the mean access 0.1 to 0.4 % longer than the DE10's. So a refresh also starts behind a
   burst read if more than 480 clocks have passed and no request waits. That hides most of them.
3. **Request.** Upstream samples the machine's request one clock after `clk_sys`'s edge, although its SDC allows the path two. If one register
   sees a late edge and the other misses it, the request is lost and the machine stops. Here `ph2` marks the second clock, and request,
   address, data and byte enables are read only there. That is the clock in which upstream's text uses the request, so the schedule is the same.
4. **Start-up.** 203 us of NOP after the PLL's lock, PRECHARGE ALL, 8 refreshes, LOAD MODE. Upstream waits 0.25 us and sends no refresh. The command
   registers power up as NOP. `ram_ready` holds the machine in reset, and a loader's request before that is kept.
5. **An open row.** If a reset withdraws a request between ACTIVE and READ, upstream leaves the row open and opens another on top of it. Here
   PRECHARGE ALL follows.
6. **Pins.** Every pin register loads in each clock from a multiplexer, with no enable; DQM has its own two registers (upstream takes them from
   A12 and A11); `dq_oe` is separate; the clock pin is the PLL's third output through `de25_sdram_clk`, not `altddio_out`.

The RTL of both texts, two masters with the same 100,000 accesses (`archie_sdram.sh`, `speed`):

| Idle clocks between accesses | Upstream, mean and longest | This port |
|---|---|---|
| 0 | 7.016, 11 `clk_sys` | 6.999, 8 |
| 0 to 2 | 7.022, 11 | 7.006, 8 |
| 0 to 11 | 7.015, 11 | 6.998, 8 |

One access in six is followed by a longer pause. Without the early refresh the port is slower (7.030 against 7.017), and the check fails.

A Python transcription of both texts (not the RTL, not in the repository), 9 runs of 300,000 clocks each with random traffic on a strict chip model:

| Text | Mean access, `clk_sys` | Longest | tRFC broken | Data errors |
|---|---|---|---|---|
| Upstream | 6.36 to 6.47 | 11 | 32 to 192 times | 0 |
| This port, `RFC_DELAY` 7, no early refresh | the same commands and acks in every clock | | | 0 |
| This port, `RFC_DELAY` 10, no early refresh | 6.37 to 6.48 | 12 | 0 | 0 |
| **This port** | 6.34 to 6.46, below upstream's in all 9 runs | 8, in one run 12 | 0 | 0 |

With requests withdrawn at random, upstream's text opens an open bank about 130 times in 300,000 clocks, this one never.

**Phase: computed, not measured.** No earlier port has run this chip at 126 MHz. The word is captured 4T after READ leaves. Scaled from two other cores'
board results the window is about 0.4 to 5.4 ns. Start at 3968 ps (half a clock) and sweep 2480 to 5456 ps in steps of 496.
On the strict chip model the working phases are 2976 to 6448 ps with short pin delays (clock path 2.0 ns, input 1.0), 1488 to 5456 with middle ones
(3.3, 1.5) and 496 to 2976 with long ones (4.5, 2.5). The delays are assumed; if 3968 ps fails on the board, try 2976 next: it passes in all three.
**If no phase is clean there is no easy way out:** the next clock down that `clk_sys` divides is 84 MHz, and an access would be slower than the DE10's.

Kept as upstream: the first word of the cleared memory may be missed if a download starts in the middle of a machine's access. RISC OS clears it again.

### Page table

`rtl/memc_translator.v` has 128 comparators. Upstream picks the first hit with a chain of 128 multiplexers. Here it is a tree of 7 levels with the same
result: the lowest entry that hits, and 0 with none. The path from the CPU's address through this lookup to the SDRAM request
is one `clk_sys` clock and two of `clk_mem`. Look at it first if the fit fails timing.

### Block RAM

| Memory | Shape | M20K (EST) |
|---|---|---|
| Hard disk buffers | 2 x 4096 x 16, two ports | 8 |
| Hard disk ROM, `rtl/riscdevide_rom.hex` | 16384 x 8 | 7 to 8 |
| Floppy buffer | 1024 x 8 and 512 x 16 | 2 |
| CMOS | 256 x 8 and 128 x 16, with contents | 2 |
| CPU cache tags | 4 x 256 x 21 | 0, the same |
| CPU cache data | 4 x 256 x 128 in 16 byte lanes each | 0: the cache never works, see below |

- Pro infers no two-port RAM with two widths, so the floppy buffer and the CMOS are two byte lanes. `de25/rtl/fdc1772_dpram_a5.sv` is the text other
  ports use too.
- The ARM's cache is off for good in upstream's text: `in_cachable_mem` (`rtl/amber/memory_configuration.v`) returns 0. With its RAM outputs
  inverted the machine runs the same in every clock, so its RAMs should be swept in the fit, on both boards.
- **The CMOS contents matter:** without a `cmos.dat` they are the machine's settings. `de25/rtl/cmos_even.hex` and `cmos_odd.hex` are
  `rtl/cmos.mif` split; `archie_src.py` compares them. Check in the first synthesis report that both lanes have their file.
- A word one port writes while the other reads it is undefined (`no_rw_check`). The disk logic does not do that. In the CMOS, Main's
  clock update could meet a read of the same byte in the same clock; the software reads it again a moment later.

## Changes for Quartus Prime Pro

- 92 names were used above their declaration. Pro makes an undriven net of such a name, with a warning only. They are declared at the top of each
  module under the macro. `de25/tools/fwdref_scan.py` finds none now.
- Seven registers had their initial value inside an `always` block, where Pro applies it in every clock. The SDRAM's state counter, the loader's
  edge detector and the keyboard's flags would have stood still. They are at module scope.
- `ioc.v`'s timer values and `memc_translator.v`'s entries were read out of generate blocks by name. They are module-level nets now.
- `fdc1772.sv` had an `always` block without a sensitivity list, and ports with a width declared later. `a23_cache.v` used `log2` before its declaration.
- `memc.v` cleared four registers with `=` in a block that otherwise uses `<=`. Nothing reads them there, so the result is the same.
- `rtl/fdc/floppy.v` and `rtl/ide.v` carry the shared edits of other ports with the same original files. In `floppy.v` one blank line is on the other
  side of its `endif`, so that the DE10 text is upstream's to the byte.

## Size (EST, nothing was fitted)

| | Estimate | Of |
|---|---|---|
| ALM | core 8K to 11K, with the shell 20K to 24K | 46,800 |
| M20K | 70 to 100 | 358 |
| DSP | about 45 | 188 |

A first fit far below 19K ALMs means that something was swept away: read the reports on undriven nets first.

## Checks run

On this tree, with Icarus 12, Verilator 5, yosys-slang and GHDL 7:

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre Archie_DE25` | passed, 0 findings; also with the newer tools of the framework's fix branch |
| `sh de25/tools/lint-a5.sh --strict` with the real baseline | passed, 30 listed, none in the core |
| `sh tb/de25/static.sh` | passed, 12632 checks with the baseline there, 10712 without |
| `python3 -I tb/de25/archie_src.py` | passed, 21 checks: DE10 text, names, drivers, open inputs, file list, CMOS contents, SDRAM pin registers |
| `python3 -I tb/de25/archie_decl.py` | passed: 513 nets have the same width, sign and depth on both boards |
| `sh tb/de25/archie_elab.sh` | passed: `de25_top` with every macro; no undriven, implicit or doubly driven net, no loop, no latch. `archie_elab.allow` gives a reason for each open input and width; all but two are upstream's text. 8 planted faults reported |
| `sh tb/de25/archie_sdram.sh` | passed: lockstep with upstream's controller, a strict chip, downloads at GAP 5, 6 and 9, the mean access; 15 planted faults |
| `sh tb/de25/archie_units.sh` | passed: the page table against upstream's (40,000 lookups), the RAMs and the CMOS contents, every change of the video clock; 7 planted faults |
| `sh tb/de25/archie_fdc.sh` | passed: five sectors written and read back with a slow host, block number and drive stand still; 2 planted faults |
| `sh tb/de25/archie_mount.sh` | passed, DE25 and DE10 text: a disk announced by size (0x1D) and mount (0x1C) reads right in both drives; without either message the read ends with "record not found" and no block is asked for. Write protection of each drive by itself, through changes and ejects; the DE10's text fails there |
| `sh tb/de25/archie_lock.sh` | passed: `archimedes_top` whole, upstream's text and this one, the same bus, picture, sound and ports in every clock; 12 random ARM programs of 20 million clocks (half a second each), 5 planted faults |
| the framework's `manifest.sh`, `powerup.sh`, `f2h_ocram.sh`, `hdmi.sh` | passed in this tree |

`archie_lock.sh` runs a program of our own, not RISC OS. It leaves out `sd_lba`, which is held here by design, and issues no floppy command; `archie_fdc.sh` does.
The download bench clears 4 KB and loads 4 KB, not 4 MB and 2 MB. On a machine without the history, `ARCHIE_BASEDIR` names a directory with upstream's files.

## Owed

- The framework's `de10_same.sh` needs the Template's history, which this repository has not; `archie_src.py` does that work for the core's files.
- `sh tb/de25/all.sh quick`: the framework's other benches belong to the Template and were not repeated here.

After the first synthesis, read: the undriven and implicit net report, the power-up values, and the M20K list with its init files.

### After the first fit

- **The SDRAM pin registers, before any phase sweep counts.** The fitter only warns if one is not in its I/O cell, and its delay then changes from
  build to build. All 16 DQ pins need their input, output and output enable registers in the I/O cell; every address, BA, DQM, RAS, CAS and
  WE pin needs its output register (nCS and CKE are constant). `Archie_DE25.qsf` turns synchronous controls off for these registers by name,
  because the framework's line matches only `SDRAM_*`. If one is missing: read why first, and do not keep a phase measured with that build.
- The worst paths from `clk_sys` to `clk_mem`, and that the SDC gave no critical warning.

## Risks

1. **126 MHz on this board's SDRAM is unproven** ("Phase").
2. Not covered by a bench: `hps_ext.v` with Main's protocol, the CMOS clock, the hard disks with real transfers, and RISC OS itself.
3. A four-input clock selector on three PLLs, and a PLL at `X63_Y0_N84`, have not been fitted before. Way out: make the 48 MHz modes from 96 MHz with
   twice the divider, which leaves three clocks.
4. The page table lookup inside one 42 MHz clock and on to the SDRAM.
5. Main's Archimedes page, keyboard protocol, CMOS upload and hard disk service were not checked in this board's Main.
6. The floppies are on the serial link: slower than the DE10 if a block takes too long, not wrong.

## Framework requests

None is needed for the first build.

1. A PLL with several rates and a parking clock: rows 48, 50.350877, 72 and 96 MHz (`video_clk.sv` is the seam).
2. A writable disk lane with two slots, one 512-byte block at a time.
3. `make-ip.sh` should make `de25_clkmux4` without a third video PLL: 72 MHz could then come from another PLL's output.

Of the faults known in the framework at 152b982 none stops this core: it has no `arcade_video`, `screen_rotate`, `video_cleaner`, `sd_card`,
ADC or fabric DDR. Three rules concern it and are met here: the disk request holds its address (C15), the SDRAM pin registers can go into the I/O
cells (C5), and the DE10 project's SDC and macros are accounted for (C4).

## Upstream bugs (nothing was reported)

- `rtl/sdram.v`: `RFC_DELAY` gives 8 clocks where its comment asks for 9; the start-up has no refresh; the request race and the open row above.
- `rtl/fdc/fdc1772.sv`, a weakness rather than a bug: the block address and drive are not held during a request, so a CPU
  that writes the side, drive, track or sector meanwhile could move them. The controller's own reads and writes do not. Read in the source, not reproduced.
- `Archie.sv`: the eraser at the start of a download clears every second word only ("Transport"). Seen in simulation; fixed here.
- `rtl/memc.v`: an access that MEMC refuses (an unmapped page, or physical memory written in user mode) is never acknowledged: `mem_cyc_o` is
  gated with `err`, and `cpu_err` waits for the acknowledge. The ARM stands still instead of taking the abort. Seen in simulation for the write
  from user mode, the same on both texts. Kept.
- `Archie.sv`: `vratio[8]` is 1,200,000 and should be 12,000,000. It counts only until the first frame is measured, in the 60 Hz option. Kept.
- One `img_readonly` bit goes to a two-bit port, so the second drive is never write protected, and the first takes the state of the disk mounted last. Seen on the board (RISC OS reports a
  copy that never happened); fixed here: `rtl/fdc/fdc1772.sv` takes the bit at each drive's own mount pulse, as it takes "disk present", and an ejected disk clears it.

## Board test plan

1. **SDRAM phase first.** Build with the phases above in `de25/core_mhz`. A bad phase shows as no RISC OS desktop or a desktop with errors. Keep the
   middle of the good range, and repeat with the board warm.
2. RISC OS 3 starts to the desktop, ten times from power-on and ten times by a core reload.
3. Modes 12 and 15 (48 MHz), 27 and 28 (50.35 MHz), a 36 MHz mode, 23 (96 MHz), and changes between them in every order. Compare the
   line and frame rates in the OSD's video information with a DE10.
4. The 60 Hz option on and off; the audio clock option.
5. Sound in 8 channels, with a tracker module.
6. Memory and video together: a scrolling game (James Pond, Twinworld), Lander, a full-screen `!Paint` window dragged in mode 28.
7. Speed: a BASIC benchmark such as ClockSp, compared with a DE10. It must not be lower.
8. Floppies: read, copy a full disk between the two drives, compare; multiple-sector saves of a file over 100 KB.
9. Hard disks: `configure idefsdiscs 2`, both images, copy and compare a tree.
10. CMOS: change a setting, reload the core, look again. Delete `cmos.dat`: the default settings must come back. The clock is right.
11. Keyboard, mouse with three buttons, both joysticks. Warm and cold reset, the cold one in the middle of disk traffic.

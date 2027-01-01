# X68000 on the DE25-Nano: port notes

Status: ported, elaborated and simulated in parts, **built (0963e24: 41,005 ALMs, setup slack +0.168 ns), starts on a board**. "Checks" lists what
ran; "Owed" what did not.
The framework is the Template's `de25-framework` branch at dddef12 (first 152b982), in commits of its own. The base is upstream's 4ed1454.

The DE10-Nano text is upstream's: every change to a Verilog source is under `` `ifdef MISTER_DE25 `` or in a file that only the DE25 build
lists, and no VHDL file is changed (`tb/de25/x68k_de10_same.sh` proves it, with no simulator).

Marks: **traced** = read by hand in the source; **EST** = arithmetic or an estimate.

## Open questions for the owner

1. **Release blocker: text RAM reads that miss the cache** wait longer than on the DE10-Nano: about 290 to 318 ns from the DDR, against 172 (the framework's
   model). The bench has now counted the waits on simple patterns (see "Text RAM reads"): the prefetch does not arrive in time for the next raster.
   How often real programs meet it is not known. It is still open in the test release `de25-x68000-20261225`, which starts on a board.
2. **By this estimate the logic does not fit**: about 47,000 of 46,800 ALMs (EST, weak). All the savings listed under "Size" together give 96 to 97 %. Run
   synthesis alone first. Before any full fit, the owner must agree which of the framework's reductions go in.

## Clocks

| Clock | Use | DE10 MHz | DE25 MHz | Error, ppm |
|---|---|---|---|---|
| core `outclk_0` | `clk_ram`, `clk_vid`: SDRAM controller, video, both DDR ports | 80 | 80.000000 | 0 |
| core `outclk_1` | `clk_sys`: CPU, chips, disks, sound | 40 | 40.000000 | 0 |
| core `outclk_2` | `SDRAM_CLK` only | 80, inverted | 80.000000 at 7000 ps | 0 |
| core `outclk_3` | the reference of the video PLL, nothing else | | 123.076923 | |
| scan-out, 31 kHz | `CLK_VIDEO` | 69.551990 | 69.551282 | -10.2 |
| scan-out, 15 and 24 kHz | `CLK_VIDEO` | 38.863630 | 38.866397 | +71.2 |
| scan-out, 768 dots | `CLK_VIDEO` | 50.350000 | 50.349650 | -6.9 |
| scan-out, "60fps (31k)" | `CLK_VIDEO` | 75.248640 | 75.250000 | +18.1 |

- The machine's clocks are exact. Their reference is the 50 MHz board clock at BF23; none comes from the trimmable V16 input.
- The scan-out clock is asynchronous to the machine on both boards (two scanline RAMs and a snapshot join them), so these errors move only the
  picture's line rate. 71 ppm is 0.004 Hz at 60 Hz. The CPU and the raster interrupts do not see it: they count in `clk_vid`.
- **Four rates.** The DE10 retunes one fractional PLL when the CRTC's mode changes. This board's core PLLs are fixed. So
  `de25/rtl/x68k_video_clock_a5.sv` keeps upstream's module name, mode rules and handshake, and picks one of four running clocks:
  - 15/24 kHz and 768 dots: one PLL in cascade from the core's (`de25/vid_casc`, 123.076923 x 18 / 57 and / 44);
  - 31 kHz: `de25/vid_alt_mhz`; 60fps: `de25/vid_alt2_mhz`.
  The framework's text knows three rates and ties the selector's fourth input low. Here that input takes the cascaded PLL's second output. No
  framework file is changed for it, but nobody has built it yet.
- **A closer set exists**: core VCO 3120 (M312 N5) with output 3 at /269 (11.598513 MHz), then M191 N1: +40.2 and -37.9 ppm. It needs the core
  PLL's counters to be given, which `de25/core_mhz` cannot do (see "Framework requests").
- Read the counters of `pll_core` in the fit report: if the tool chose another VCO, output 3 is not 123.076923 MHz and two rates move.
- `pll_locked` was used as it came, asynchronous, all over `clk_sys`. Here it passes two flops first.

| PLL | Site |
|---|---|
| core; its cascaded video PLL | X63_Y0_N91; X63_Y0_N0 |
| 31 kHz; 60fps | X106_Y2_N346; X121_Y31_N846 |
| audio; `pll_ddr`; `pll_pix` | X121_Y6_N846; X1_Y3_N346; X106_Y53_N346 |
| the fabric memory's controller, by itself | X63_Y0_N84 |

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link and its picture |
| `MISTER_LW_PAD` | the pads, by the lightweight bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the OSD and the boot ROM, by the mailbox |
| `MISTER_DE25_DDRAM2`, `MISTER_DE25_DDRAM2_LL`, `MISTER_DE25_DDRAM2_FAST` (200 MHz) | the text video RAM alone on the fabric's own LPDDR4: the fastest DDR this board has |

This core's own, both off:

| Macro | What it gives back | Needs |
|---|---|---|
| `X68000_DE25_SERIAL` | the `UART115200,MIDI` entry, "MIDI Board" and its enable | a serial lane in the framework |
| `X68000_DE25_MT32` | `sys/mt32pi.sv` | a user port |

Not set: `MISTER_LW_EVT`; `MISTER_LW_KBM` (refused with `PS2DIV`, which this core uses in both directions); the sector and mount slots (all eight
disks can be written, the slots are read only); `MISTER_DUAL_SDRAM`.

The DE10 revision is `X68000`. It has no active macro.

## Transport

| Traffic | Carrier |
|---|---|
| `boot.rom` | OCRAM mailbox. `ioctl_wait` rises 1 clock after a word: gap 5 |
| OSD | OCRAM mailbox |
| Pads, analog stick | lightweight bridge |
| Floppies (slots 0, 1), SASI (2), SRAM (3), SxSI (4 to 7), keyboard, mouse, clock, options | serial link, as on the DE10 |

**If a disk slot ever moves to another lane**: `X68000.sv` picks the D88 or the XDF engine from `ioctl_index[7:6]` at the mount, the file type the host sends
first. A lane that mounts without it makes XDF, DIM and HDM images fail with no message.

The checks ran again on 2026-12-25 with the framework at `dddef12`. `hps_io`'s input `save_idle` (new in `dddef12`) stays open: it reads 0, "not known" to the host (docs/DE25.md).
`hps_io` now decodes mounts for eight slots, but Main's word has 8 bits: slot 7 always arrives read-only until Main sends the wide word (docs/DE25.md, site U).

**The framework audit's points that touch this core:**

| Point | Here |
|---|---|
| C15: the sector number, count and direction hold from request to acknowledge | no effect in this build: every slot is on the serial link. **Traced:** in each engine the number changes only after the acknowledge has fallen (`diskemu.vhd` 1172-1290 floppies, 2745-2865 SASI, 3064-3190 SxSI; `sramcont.vhd` 88-130; `diskemu_misterFDC.vhd` 654-830 XDF), and `emustate`, which selects it, leaves only on "done". The count is always 1. **It does not hold with an XDF, DIM or HDM floppy in**: `X68K_top.vhd:5187` switches to the other engine's number as soon as an SxSI request rises (upstream bug 9). Hold number, data and direction in a register before any slot leaves the serial link |
| C4: SDC files and macros of the DE10's `.qsf` | `X68000.sdc` is ported by hand; no active macro |
| C13: BUSY of the low-latency port | does not reach this core ("Text RAM reads") |
| C16: the shell is larger than the documents say | counted ("Size") |
| C2, C5, C6: constraint warnings, SDRAM pin registers, reached PLL rates | read all three by hand in this core's first fit |
| C24: `UART_CTS` and `UART_DSR` | not used by this core |

## Memory plan

| Memory | Where |
|---|---|
| Main RAM (12 MB), ROM, floppy buffers, upper half of the graphics RAM | SDRAM, as on the DE10 |
| Lower half of the graphics RAM (256 KB) | block RAM |
| Text video RAM (512 KB) | `DDRAM2` from address 0. The DE10 has it in the shared DDR at 0x30000000; the host never touches it |
| Shared DDR | nothing |

### SDRAM

`de25/rtl/SDRAMC_a5.vhd` is upstream's controller with the start-up wait and the data pins changed. The schedule is the same.

| Figure | Needs, ns | Controller, ns |
|---|---|---|
| Clock at CL2 | 10 | 12.5 |
| tRCD | 18 | 25 (read), 37.5 (write) |
| tRP | 18 | 37.5 |
| tRAS | 42 | 75 or more; there is no auto precharge |
| tRC | 60 | 112 or more |
| tRFC | 80 | 125 at start-up, 137 in play |
| tWR | 15 | 25 |
| Start-up wait | 200 us | 200 us (upstream: about 14.5) |

- The word is sampled three clocks after the READ command. With the clock at 7000 ps the data is there from 32.5 to 39.5 ns and the sample is at 37.5
  (EST, with the return delay other cores' board results fit). That is 5 ns after the data starts and 2 ns before it ends.
- **7000 ps is the shared table's start value, not the middle.** Moving the clock moves the data window with it: by these figures the middle is near 8500 ps
  and the limits are about 5000 and 11500 (command hold). The 5 ns of board delay in them is inferred. Sweep 5500, 7000, 8500, 10000 and 11000 ps so that both
  edges are found, then set the middle.
- **Full-page bursts and BURST STOP**: no finished port uses them on this chip. Check the data sheet, then the tester.

### Text RAM reads

`de25/rtl/tvram_ddr_a5.sv` replaces `rtl/memory/tvram_ddr.sv`. The order of service, the video fills (64 words), the raster copy and the
writes are upstream's. New is a cache of 512 words of 64 bits for the CPU's reads.

| 4-word random read, first word | ns (the framework's model) |
|---|---|
| DE10 | 172 |
| `DDRAM2` | 412 |
| `DDRAM2`, `_LL` | 365 |
| `DDRAM2`, `_LL`, `_FAST` at 200 MHz (used here) | 290, or 318 with the pessimistic refresh |

- One 64-bit word is one word position in all four planes. A line is four positions; a raster is 64 words.
- After a read or a mask write, two reads go ahead of the CPU: **the same column one raster down** (a character is drawn downwards) and the next line. They are
  issued only when nothing else asks. One already sent can delay a video fill by its own four words.
- A CPU write and a mask write update the cache; a raster copy drops its destination's words. A read that arrives while its line is on the way waits for it.
- **A hit is not faster than the DE10**: its acknowledge is held to about 190 ns after the request (`READ_EDGES`), a mask write's to about 225 ns.
- **A miss is slower**, by about 120 to 150 ns. Which programs notice, and how often, a board must tell. This is open question 1.
- **Measured** in `x68k_tvram.sh`, 1000 reads a pattern, from request to acknowledge, with a memory that answers after 14, 23 (290 ns) and 33 clocks:

  | Mean wait, ns | 14 | 23 | 33 |
  |---|---|---|---|
  | next word | 199 | 199 | 199 |
  | one raster down | 199 | 277 | 402 |
  | random | 250 | 354 | 479 |
  | glyphs | 212 | 258 | 340 |
  | glyphs with mask writes | 256 | 283 | 367 |

  At 23 clocks 994 of 1000 reads "one raster down" wait longer than 250 ns: the bench's CPU asks again before the prefetched words are there, so this
  prefetch shortens the wait but does not hide the miss. A CPU that leaves more time between its reads gains more.
- **If misses matter**, first look at raster copies: each one drops 32 cache words, so the first reads after a scroll miss. A copy of all four planes could
  write its words into the cache instead (`cpy_buffer` has them). A copy of some planes, the usual one in the console, also needs the old word merged.
- Another way would be a copy of the text RAM in SDRAM for the CPU. It would wait behind graphics fetches of about 6.6 us, which never delay a text read on the
  DE10, so it was not taken.
- Raster copy (EST): 12 to 13 us for eight lines, against 11; a 31 kHz line is 31.7 us.
- The core is held in reset until the memory answers (about 1.2 s after a load). If the memory never starts, the CPU never runs.
- The framework's known fault C13 (BUSY of the low-latency port) does not reach this module: it drops RD at the first clock without BUSY and takes
  words on their valid alone; its longest read is 64 words, aligned.

### Block RAM

Agilex 5 has no true dual port on two clocks. Upstream has about twenty such RAMs, all between 40 and 80 MHz, and these two clocks rise together. So
`de25/rtl/x68k_ram_a5.sv` runs the RAM at 80 MHz: the 40 MHz port's address and write count only at the edge that is also a 40 MHz edge, and in between
its last address is read again. `x68k_half_phase` tells the two edges apart. `x68k_ram_a5.vhd` has the entities of upstream's `altsyncram` files.

| Difference | Why it is safe (traced) |
|---|---|
| The 80 MHz port writes a word in the middle of a 40 MHz period while the 40 MHz port holds that address: the 40 MHz output is **undefined** until the next 40 MHz edge. Upstream's keeps the old word, which is well defined | by its readers, one by one, below |
| Graphics RAM: a write of one nibble lands 12.5 ns later (read, merge, write) | the fast clear is the only user of nibble writes against a moving display, and it stays ahead of it by 75 ns or more at the same rate |

The 40 MHz readers of a RAM that the 80 MHz port writes (traced):

| RAM | Why the undefined half period is not used |
|---|---|
| Read cache (`BRcacheh/l`) | acknowledged only after two samples of the 40 MHz clock, 25 ns apart (`memcont` gets no `sys_ce`), that both show the word's "written" bit, which is set together with the word (`cacheext`). The word has been read again by then, and a refill clears the bits first. A mask write looks one sample earlier: it relies on the address standing before the strobes, as on the 68000's bus. Upstream needs the same. `x68k_lock.sh cache` runs both side by side |
| `fecbuf` | written only while `fec_busy` is high. `trackbusy` stays high until that has fallen (`diskemu.vhd:2374-2431`), and every use of `trackrddat` waits for it |
| `FEcache0/1` | **not excluded, but harmless.** `FDemu.vhd` uses one word in about 16 us, at one `sys_ce` edge. The block being filled is the next one, except just after a step or a change of side or drive. A sample in the very 12.5 ns of its word's write (about 1 in 1,000 such changes) may give any value; upstream gives the byte of the track before, also a wrong byte, at the same moment |
| Write cache (`BWcache`), pattern RAM, graphics RAM | the 40 MHz output is open, or the 80 MHz port never writes |

The 40 MHz port reads its word again at the middle edge, and timing analysis assumes that its output does not move then (25 ns to the 40 MHz registers). Upstream
assumes the same of the M10K for its 50 ns CPU paths. No data sheet statement was found for the M20K: see "Risks".

| Memory | M20K (EST) |
|---|---|
| Graphics RAM, 4 byte lanes of 64K | 128 |
| Pattern RAM, background RAM | 24 |
| Caches of `cachecont` (16 read blocks packed in two RAMs), its write and fill caches | 26 |
| Palettes, sprite registers, text palette | 10 |
| Disk buffers, SRAM, driver ROM, key tables | 21 |
| Line buffers, scanline RAMs, line doubler | 10 |
| Sound chips, `fx68k`, video mixer | 25 |
| Text RAM cache | 2 |
| **Core** | **246** |

The first synthesis report must show every one as M20K or MLAB, and no image (`.mif`, `.mem`) as missing.

### VHDL copies

VHDL has no `ifdef`. So nine files are copied to `de25/rtl/<name>_a5.vhd` with edits. `tb/de25/x68k_vhdl.py` holds each edit and makes the copy
again from upstream's text; without `--write` it only compares. After an upstream change, run it with `--write`.

| Copy | Edits |
|---|---|
| `X68K_top` | ports of the Verilog modules take named signals; three clock-and-enable conditions nested; an internal tri-state removed |
| `SDRAMC` | start-up wait, `dq_o` and `dq_oe` |
| `cachecont` | read cache packed; the disk cache's four byte RAMs merged into two of 16 bits; `awidth-3downto 6` gets its missing space (illegal VHDL) |
| `cacheext` | upstream sampled the 40 MHz clock as data; `x68k_half_phase` gives the same tick |
| `grpal`, `sprregs` | byte-enabled two-clock RAMs as simple dual ports |
| `seekcont` | `when others` |
| `FDCs` | second, equal driver of `usel` removed; `bitwidth` has the range of the port it feeds (upstream's is twice as wide, its values are not) |
| `fdc_calclba` | upper bits of the sector number tied to 0 (undriven upstream) |

## Files

`de25/files_de25.qip` is `files.qip` with its sub-files, flat, less 29 files that nothing instantiates:

- `rtl/LIB`: `HEX2SEG`, `HEX2SEGn`, `PARITYG`, `clkdiv`, `datlatch`, `delayon`, `deltasigmadac`, `digifilters`, `iir`, `unchchata`
- video and memory: `CRTCX68TXT`, `VLINEBUF`, `VTIMING`, `VTIMINGX68`, `cereg`, `fontrom`, `nvmeml`, `nvmemu`, `nvram`, `synccont`, `textscrv`,
  `video_timing_800x600_pkg`, `wrreg`
- others: `crctest`, `dskchk`, `dskchk2d`, `jt51_noise_lfsr`, `pcmclk`, `txframe`

## Timing constraints

`X68000_DE25.sdc` has `X68000.sdc` and `rtl/FX68K/fx68k.sdc` with this board's names (`de25/sdc_disposition`). A pattern that matches nothing prints a critical
warning: **read the log for them after every fit**.

| Upstream's line | Here |
|---|---|
| Clock groups | the framework's, and the four scan-out clocks asynchronous to the core and exclusive of each other |
| 80 to 40 MHz and back, 2 periods | kept, except the phase toggle and the text RAM (below) |
| DMA, CPU: 2 periods | kept. To the 40 MHz ports of the rebuilt RAMs they are 4 periods of 80 MHz, the same 50 ns: those ports are now clocked at 80 MHz, and "2" would have meant 25 ns |
| `contval`: false path | kept |
| `VLBUF` port B: false path | dropped: upstream's entity is not in the build |
| Sprite background RAM: 2 periods | not applied: one period is safe without proving that its address holds. If only this path fails, bring upstream's line back |
| Video address to `cachecont`: 2 periods | kept |
| `srclk`: false path | gone with the register |
| `em3802` interpolator: 4 periods | kept; no warning when synthesis removed the chip |
| `fx68k`: four pairs, 2 periods | kept |

**Tighter than upstream**: the text RAM's state machine looks at its request, and raises its acknowledge, at any 80 MHz edge, while upstream gives both paths two
periods. A request that settles late could be read wrong. Here both directions have one period. If they fail, sample the request with
`x68k_half_phase` before giving the time back.

Also tighter: from a rebuilt RAM to the CPU 37.5 ns (upstream 50), counted from the middle edge; and in `cachecont` a new path of one 80 MHz period, from
`braddr` through 16 comparators and `bcreadno` to the read cache's address. If that one fails, register `bcreadno`'s choice; do not relax it, as a write uses it too.

## Other changes to the text

- `X68000.sv`: 23 names declared before their use; five initial values moved out of `always` blocks (`init_reset_n` would have held the core in reset for ever).
- `X68000.sv`, `X68K_top`: `ram_ce`, `fd_ce`, `CPUS` and `native_video` are tied to the entity's own defaults, which a Verilog instance that leaves them open does not
  get for certain; `pSndPCMR` is spelled as in the entity (upstream: `pSNDPCMR`).
- `rtl/FX68K/fx68k.sv`: the fix shared with the other 68000 cores (`Irc`, a register driven by a port).
- `rtl/VIDEO/x68k_video_cdc.sv`: `ramstyle` M20K.

## What this board does not have

- **MIDI over the UART**: the framework has no serial lane yet. The YM3802 board, its wires and its menu text are in place behind `X68000_DE25_SERIAL`. Without the macro
  the option is hidden and its bit is forced off, as a saved configuration can still set it.
- **MT32-pi**: no user port. Its menu page is hidden and its bits have no effect.
- Analog video and S/PDIF.

## Size

Estimates. No fit report of the DE10 build was at hand.

| | Estimate | Device | |
|---|---|---|---|
| ALMs | 47,000 (weak, several thousand either way) | 46,800 | **100 %** |
| M20K | 336: core 246, shell 61, `DDRAM2` 29 | 358 | 94 % |
| DSP | under 60 | 188 | |
| PLLs | 7, and the memory controllers' | 11 | |

The ALM figure compares the size of the release's `.rbf` with the SNES core's, whose DE25 fit is known; the shell with `DDRAM2` takes 14,467 in the N64 core. **Get the
count from synthesis alone before any fit.** Ways to save that lose no feature:

- `CONF_STR_BRAM(1)` on `hps_io`: 200 to 400 ALMs for 2 M20K (EST).
- The framework's own reductions (its audit lists 1,200 to 1,550 ALMs).
- The text RAM on the shared DDR: gives back 29 M20K and some logic, but a miss then costs about 100 ns more. It makes open question 1 worse.

Taking out an OPM chip or a floppy engine is not a way: rule one is that nothing is lost.

## Checks

GHDL 7, Icarus 12, Verilator 5, yosys with slang. Each planted fault must fail with a real mismatch.

| Check | Result |
|---|---|
| `port-check.py --pre X68000_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | PASS, 30 listed: none in the core; no fit report yet |
| `tb/de25/static.sh` | PASS, 12632 checks, with the vendor baseline |
| `tb/de25/x68k_de10_same.sh` | PASSED, 51 checks |
| `tb/de25/x68k_vhdl.py` | PASSED, 9 copies; the SRAM's default words equal `sramdefault.hex` |
| `tb/de25/x68k_elab.sh` | PASS: `de25_top` with this core's macros. No net without a driver, with two, or implicit; no loop. Upstream's narrow connections are listed one by one with reasons in `x68k_elab_check.py` |
| `tb/de25/x68k_elab.sh F` | PASS, 8 planted faults found, each with its own message |
| `tb/de25/x68k_ram.sh` | PASSED, 200000 clocks, 2 seeds; 4 faults seen |
| `tb/de25/x68k_sdram.sh` | PASSED, 20000 accesses at 5500, 7000 (2 seeds), 8500, 10000 and 11000 ps: 0 failures, 0 violations of the chip's times; 5 faults seen |
| `tb/de25/x68k_tvram.sh` | PASSED, 20000 accesses at 3 latencies; 5 faults seen |
| `tb/de25/x68k_lock.sh regs 200000 4` | PASSED: palette and sprite registers beside upstream's, 2.5 million compares, 0 differences; 4 faults seen |
| `tb/de25/x68k_lock.sh cache 1000000 4` | PASSED: `memcont` with its caches beside upstream's on one SDRAM, 26.8 million compares, 0 differences; 6 faults seen |
| `tb/de25/x68k_clk.sh` | PASSED: the scan-out selector beside upstream's module, 2000 modes with lost locks, 3 seeds; 5 faults seen |
| Quartus synthesis, fit, timing; any board | Quartus and the board: see the status at the top; anything else named here: not run |

What the benches do not show: the chip model takes the data sheet's times and an assumed board delay; the PLLs and the clock selector are models; the
text RAM's timing is a latency, not Altera's controller.

## Owed

- The text RAM's waits beside upstream's module on a DE10 latency model, with bus traces of real programs, for open question 1.
- A CPU write to a displayed text line: the line is fetched again in the middle of its scan; a late fetch shows wrong dots with no other sign.
- The whole machine booting on both texts, side by side.
- Synthesis alone, for the ALM count (open question 2).

## Risks

1. **Logic**, then **text RAM misses**: the two open questions.
2. **A rebuilt RAM that differs** fails silently: wrong sprites, colours or disk data. The benches found no difference; timing on the chip is still open.
3. **Four rates on one selector** may be refused by the IP generator or the fitter. Then the framework must solve it; no rate may be dropped.
4. **The phase toggle** (`x68k_ph_tg`) must be timed at one 80 MHz period. If its constraint does not match, RAMs fail at random while timing is reported as met.
5. **SDRAM**: phase, full-page burst and burst stop are unproven here.
6. **M20K at 94 %** leaves about 22. One RAM that is not inferred ends the fit.
7. **A second read of the same M20K word** at the middle edge is taken not to disturb the output. If RAM data fails at random with timing met, time
   `*|half_ram|*` to the 40 MHz clock at one 80 MHz period (`-start -setup 1`, `-hold 0`) and see which paths are left.
8. 80 MHz paths that upstream relaxed (text RAM requests, sprite RAM addresses) may fail timing.

## Framework requests

1. A serial lane (UART), for MIDI.
2. Disk lanes that take writes and several blocks: this core has eight writable slots.
3. Counters for the core PLL beside `vid_casc` (`core_up` has them), and a check that its spare output is what the cascade expects.
4. The fourth input of `de25_clkmux4` as a documented case.
5. A keyboard and mouse lane that works with `PS2DIV`.
6. `sys/mt32pi.sv`: initial values inside `always` blocks, and names used before their declaration there, in `hq2x.sv` and in `gamma_corr.sv`.
7. The start-up fix for the fabric memory: this core cannot run without it.

## Upstream bugs found (nobody was contacted)

All by reading, none seen on a board. Only 2, 4, 6, 7, 10 and 12 are changed here, for this board.

1. `rtl/diskemu/diskemu.vhd:1174-1181`: when a read moves to the other drive while a sector is unsaved, that sector is written with `img_unit`, the new drive; the write
   path uses `cur_unit`. It may save to the wrong floppy image. **Check it before making any claim.** The same on both boards.
2. `rtl/memory/SDRAMC.vhd`: the start-up wait is about 14.5 us; chips ask for 100 to 200.
3. `X68000.sv`: `pSndL` goes to `aud_r` and `pSndR` to `aud_l`. It looks swapped; the intent is unknown.
4. `X68000.sv`: `pll_locked` is used asynchronously.
5. `X68000.sv`: `aud_*` is sampled on `CLK_AUDIO` with no synchroniser.
6. `rtl/diskemu_xdf/fdc_calclba.vhd`: `lba(31 downto 12)` is never driven. `rtl/memory/cacheext.vhd` samples a clock as data.
7. `X68000.sdc` gives the text RAM's request and acknowledge two 80 MHz periods, but the state machine uses every edge.
8. `files.qip` lists `ktble0_m.cmp` and `ktbln_m.cmp`, which are not in the tree.
9. **SxSI together with an XDF, DIM or HDM floppy.** `X68000.sv` gives the machine no acknowledge for slots 4 to 7 in that mode (`mist_ack`, upper four bits 0), so an SxSI
   request never ends. While it is up, `rtl/X68K_top.vhd:5187-5188` puts its sector number and data in place of the floppy's: **a floppy write could go to the wrong
   sector of the image.** The same on both boards. Not changed here: passing the acknowledge on is not enough, as the two engines share one number and one data
   bus and need an arbiter. Check it on a DE10-Nano, with copies of the images, before making any claim.
10. `rtl/FDC/FDCs.vhd`: `usel` has two drivers, both equal. `cachecont.vhd`: `3downto` without a space. Quartus Standard accepts both.
11. `rtl/diskemu_xdf/diskemu_misterFDC.vhd:618`: the reset clears `mist_wr` for the first floppy only (`bit_fd0 downto bit_fd0`; the line above has both). A reset during a write
   of the second drive leaves its request up. The same on both boards.
12. `X68000.sv`: `pSNDPCMR` is not the entity's spelling (`pSndPCMR`), and four inputs are left open.

## Board test plan

1. An SDRAM tester with this controller at the five phases, hot and cold; then the measured middle in `de25/core_mhz`.
2. Human68k from a floppy and from a hard disk; an hour of it. All 12 MB in a memory test.
3. D88, XDF, DIM and HDM images in both drives; write, eject, load again. SASI and SxSI: boot and write. SRAM: save and load.
   Use copies, above all for SxSI with an XDF floppy in (upstream bug 9).
4. 15, 24 and 31 kHz modes and 768 dots; a program that changes between them; "60fps (31k)"; "Native" and the line doubler. Measure each rate at the HDMI output.
5. Text: scrolling in the console, a raster-copy game, a text editor; beside a DE10-Nano with a timer program that reads the text RAM in rows, in columns and at random.
6. Graphics: a game that uses the fast clear; sprites and backgrounds at the edges; palette changes in the middle of a screen.
7. Normal and Turbo. Both OPM chips, ADPCM, the four stereo settings: listen for left and right.
8. Every pad type, CyberStick, keyboard layouts, mouse.
9. A configuration saved on a DE10-Nano with "MIDI Board" on: the option must stay off.
10. Ten power-ons in a row: the core must start each time (the fabric memory).

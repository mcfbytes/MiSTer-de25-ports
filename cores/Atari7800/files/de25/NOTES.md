# Atari 7800 and 2600 on the DE25-Nano

First Quartus build (2026-12-25, text of 0aaf17a): 39,801 ALMs (85 %), 296 M20K, 80 DSP. Timing met: worst setup
+0.284 ns on `hdmi_tx_clk`, worst hold 0.000 ns. Core clocks: +0.492 ns at 71.6 MHz (NTSC), +0.821 ns at 70.9 MHz (PAL).

The framework is now Template_MiSTer `de25-framework-next` 206dc07 plus the `OSD_STATUS` commit. The text below was written
before that import and this build: its sizes are estimates, and what it says 152b982 lacks or gets wrong is from before the import.

Status: **ported and built. Run on a board as `de25-atari7800-20261225`: starts, with sound and controls.** Every size and timing figure
below is an estimate or a simulation, and says which.

Upstream base: `7bd1fde`. Framework: Template_MiSTer `de25-framework-ddr` at `152b982`, copied unchanged in one commit.
The revision is `Atari7800_DE25`. One image serves the 7800 and the 2600, as on the DE10-Nano: an "Atari 2600" menu entry loads this core.
The DE10 text is upstream's: `tb/de25/atari7800_de10_same.sh` compares the preprocessed token streams.

## What is different from the DE10-Nano

| Feature | Here |
|---|---|
| Every mapper, sound chip and controller, both regions | kept |
| User port (SNAC), its two list entries and its options | out: the board has no user port. The OSD lines are hidden on this board only |
| Tape through the ADC | as upstream, through the framework's `ltc2308` ("Tape input"). Tape images from a file stay |
| NTSC and PAL clocks | two fixed PLLs and a selector, in place of one PLL that is rewritten |
| ROM of the 2600's ARM mappers | a 128 KB store in block RAM, and behind it the image in SDRAM in place of the DDR copy (below) |
| SDRAM refresh | guaranteed (below) |
| Noise for "Clear Memory: Random" and the 2600's floating bus | a clocked 31-bit LFSR, 8 steps a clock, in place of a ring of `lcell` buffers |
| `clk_tia` | not made: nothing is clocked by it |

The two user-port entries were the last of their lists and the hidden options keep their status bits, so saved settings do not shift.

## Clocks

| Clock | Use | NTSC wanted | NTSC here | ppm | PAL wanted | PAL here | ppm |
|---|---|---|---|---|---|---|---|
| `clk_sys` | the console, `hps_io` | 14.318182 | 14.318182 | 0.000 | 14.187580 | 14.187500 | -5.6 |
| `clk_vid`, 4x | SDRAM, `CLK_VIDEO` | 57.272727 | 57.272727 | 0.000 | 56.750320 | 56.750000 | -5.6 |
| `clk_arm`, 5x | ARM, DDR | 71.590909 | 71.590909 | 0.000 | 70.937900 | 70.937500 | -5.6 |
| SDRAM clock | the pin | as `clk_vid`, 13000 ps late | | 0.000 | | | -5.6 |

- NTSC: `de25/core_mhz`, 50 MHz x 63 = 3150 MHz, divided by 220, 55 and 44. That is 315/22 MHz exactly.
- PAL: `de25/vid_mhz`, 50 MHz x 227 / 4 = 2837.5 MHz, divided by 200, 50 and 40.
- Each family has one VCO, so 1:4:5 is exact and the edges line up. The crossings between the three clocks are timed, not synchronised, as upstream has them.
- Both PLLs take BF23's 50 MHz. The trimmable V16 input drives the HDMI pixel clock only.
- **A closer PAL, if the owner wants it:** the project's one cascade, `core_up` = `267 5 71 83 1 220 55 44`, gives +0.002 ppm. It needs another place for
  the NTSC PLL. -5.6 ppm is one frame in an hour, well inside the DE10 oscillator's own +/-50 ppm.

**Change of region** (`de25/rtl/pll.sv`). The region comes from the OSD, from the A78 header in the middle of the download, or from the 2600's frame-length
detector after a game has started, so the SDRAM and the ARM's ROM must survive it. The sequence, on `CLK_50M`: hold the core in reset and the download in
`ioctl_wait`; wait at least 2.5 us and until the SDRAM is idle; move the select; wait until all four outputs are seen running; hold 2.5 us more; let go.
`locked` does not fall, so nothing is loaded or started up again. DDR needs no draining: its clock only pauses, and the port is synchronous to it.
`tb/de25/a78_clksw.sh` runs 41 changes at each of five phases between the PLLs.

**Sites.** `pll_audio` N0, NTSC N91, PAL N84, all at `IOPLL_X63_Y0`; `pll_ddr` X121 and `pll_pix` X106 as in the other cores.
**Not shown yet:** four selectors (three have fitted, in another core) and four outputs at N84. A build of the clocks alone should come first.
If four selectors do not route: make the SDRAM clock from the selected `clk_vid` through the `de25_sdram_clk` pin register, inverted, which gives half a period
(8730 ps) and then needs the read data taken on the other edge.

## Memories

**On-chip.** `rtl/cache_ram.v` and `rtl/dpram.vhd` are replaced by `de25/rtl/cache_ram_a5.sv` (same modules and ports, inferred). An M20K has one clock in true
dual-port mode, and three RAMs here had two (`cart_ram_tdp`, and the pointer and increment tables of `arm_mapper_tables`). They now run on `clk_arm` alone.
Upstream already keeps the ARM off the one edge in five that the two clocks share. So the console's request is registered on the fourth `clk_arm` edge of
its `clk_sys` period, the RAM takes it on the shared edge, and the answer is there for the same `clk_sys` edge as on the DE10. `tb/de25/a78_ram.sh` compares
them edge by edge with the DE10 text.

The CDF jump table was 32K x 1, which would cost 16 M20K (none is deeper than 2K). It is 2K x 16 here; the same bench compares every entry.
The ARM's cache tags are MLAB, because they are read in the same cycle. Initial contents come from the `.hex` files, by paths from the project folder:
**check them in the first synthesis report** (BIOS stub, palettes, `ar`, `ooo`, `mem4`, `minnie_wave`, `bupchip`).

**HPS DDR** holds a copy of the ARM mappers' image, for digital samples, and the BupChip's assets. The core writes it itself; Main does not touch it. Reads take about 457 ns
against 172 on the DE10-Nano.

| User | Tolerates it? |
|---|---|
| ARM ROM | no: the 6507 waits for the ARM. It is read from block RAM and SDRAM: "The ARM's ROM" |
| Digital samples (one read per 8 bytes at 20 kHz) | yes: 400 us between reads |
| BupChip assets | yes: 85 ms of sound is buffered ahead. By reasoning; not simulated |

`MISTER_DE25_DDRAM2` is not set: nothing needs it, and its controller takes the PAL PLL's site.

## The ARM's ROM

DPC+, BUS, CDF, CDFJ and CDFJ+ cartridges run ARM code while the 6507 is stopped and the TIA draws. A call that takes longer here than on the DE10-Nano is a loss of
accuracy: a game near its budget would roll, and games read the ARM's timer. With the DE10 text, every miss of the two 2 KB caches would cost about 285 ns more.

Three things replace it:

- **The store**, `de25/rtl/arm_rom_store.sv`: 128 KB of the ROM in block RAM, 96 KB of it in the part of the cartridge RAM no ARM mapper can reach and 32 KB in
  a RAM of its own. It fills in 2.4 ms once the ROM is loaded, during the reset the console is held in anyway, and again after a mapper reset. A whole line comes from
  it in about 11 `clk_arm`. For larger ROMs it is a cache with one tag per 32-byte line.
- **The SDRAM** for what the store does not hold. It has the same image, and it has nothing else to do during a call (below). A line is 16 half words at 57 MHz, so all of it takes
  longer than the DE10-Nano's 21 `clk_arm`; the word the ARM waits for comes first, after 14 to 16.
- **An answer from the first word on.** `rtl/arm_mapper_memory.sv` lets the ARM go on while the rest of the line comes in, a word each 2.5 `clk_arm`. Code runs on at 2 `clk_arm` a
  word at most, so it does not catch up with the DE10-Nano's whole line. The next miss is sent for while the line before it is still coming.

| From the miss, in `clk_arm` (13.97 ns) | DE10-Nano, DDR | Here, store | Here, SDRAM |
|---|---|---|---|
| the word asked for | 21 | 2 to 10 | 14 to 16 |
| the whole line | 21 | 11 | 32 to 34 |
| line after line, nothing but misses | 22 | 12 | 21 to 22 |

**The order of the words.** First the word asked for, then +1, +2, -1, +3, -2, +4, -3: a table is read either way, code mostly forwards. A loop down a table wants the same words of each line, so
the second and third word the ARM read of the last data line come second and third of the next one. Without that, a loop over records that reads a word and then the one that comes last
took 1.05 times as long as on the DE10-Nano the first time through; with it, 0.80.

**Is the SDRAM idle during a call?** Checked in the RTL and by simulation. `arm_call_stall` takes RDY from the 6507, on a read; MARIA is off in 2600 mode and the TIA reads no cartridge. The first
read after the call's write still goes out. After the first phase 2 of the stall the address stands, and `rom_read` with it, until the call ends (`cart_quiet`). `tb/de25/a78_console.sh` runs the real console
through 382 made-up calls with lines read as fast as they come: no new address in that stretch, and no clock with another byte than
upstream's controller gives. The lines do not rely on it: they have banks of their own, and the console's commands always go first.

**Alternatives, by count.** The first word on this board, from the request: SDRAM about 13 `clk_arm`; the fabric LPDDR4 with the low-latency port 290 to 318 ns, 21 to 23, plus about 1,900 ALMs and 29 M20K and a new
site for the PAL PLL; HPS DDR 33. The free M20K (64) hold 160 KB more, not 512, and would fill the chip. Lines read ahead do not help a miss nobody can foresee.
The SDRAM at twice `clk_arm` (143 MHz) would also bring the whole line in time. It needs a new PLL output and a new capture window; it is the way on if a title ever shows a longer call.

`tb/de25/a78_arm_rom.sh`: the same bus traffic through both memory systems, the DE10-Nano's DDR at 172 ns, without and with a stall of 3 us in one read of 64. Eight kinds in turn: code with loops, tables and RAM work;
straight on; pointers and the word before; scattered pieces of code; nothing but misses; records of three words in any order; a word and the one that comes last; two words at a changing distance.
"48 KB in use" changes the 48 KB every 8 calls.

| Image, traffic | Calls | Time, all calls | Longest ratio of a call | Longer calls | The same, stalls on both |
|---|---|---|---|---|---|
| 32, 64, 128 KB | 16 each | 0.60 to 0.62 of the DE10 time | 0.739 | 0 | 0.54 to 0.56, 0.709, 0 |
| 256 KB, all of it at random, 2 seeds | 64 | 0.81 | 0.894 | 0 | 0.74, 0.855, 0 |
| 256 KB, 48 KB in use, 2 seeds | 96 | 0.76 to 0.78 | 0.987 | 0 | 0.70 to 0.71, 0.926, 0 |
| 512 KB, all of it at random, 2 seeds | 64 | 0.86 | 0.928 | 0 | 0.79, 0.913, 0 |
| 512 KB, 48 KB in use, 2 seeds | 96 | 0.76 to 0.83 | 0.994 | 0 | 0.70 to 0.76, 0.946, 0 |

The traffic of the first version of this store, which had the HPS DDR behind it, before and after (the bench now gives a load the ARM's own clock after it, on both sides):

| Image, traffic | Longest ratio before | Longer calls before | Longest ratio now | Longer calls now |
|---|---|---|---|---|
| 256 KB, 48 KB in use | 1.178 | 10 of 32 | 0.903 | 0 of 32 |
| 512 KB, 48 KB in use | 1.178 | 13 of 32 | 0.910 | 0 of 32 |
| 512 KB, all of it at random | 1.210 | 20 of 20 | 0.883 | 0 of 20 |
| 256 KB, 48 KB in use, stalls on both | 1.157 | 3 of 32 | 0.895 | 0 of 32 |
| 512 KB, 48 KB in use, stalls on both | 1.157 | 8 of 32 | 0.895 | 0 of 32 |
| 512 KB at random, stalls on both | 1.157 | 16 of 20 | 0.872 | 0 of 20 |

`tb/de25/a78_arm_cpu.sh`: the core's own ARM and call controller running made-up Thumb programs, 60 to 150 pieces of code scattered over the image. "First" is a program not run before. Every result is the DE10 text's.

| Programs, 5 seeds of 12 for each size | 256 KB: first, again | 512 KB: first, again | 512 KB, stalls on both | Longer calls |
|---|---|---|---|---|
| records, three words in any order | 0.837, 0.808 | 0.905, 0.869 | 0.869, 0.832 | 0 of 720 |
| LDMIA of four words | 0.783, 0.788 | 0.858, 0.861 | 0.842, 0.825 | 0 of 720 |
| a word, then the one before | 0.800, 0.802 | 0.868, 0.873 | 0.833, 0.828 | 0 of 720 |
| loops over tables | 0.829, 0.808 | 0.872, 0.841 | 0.855, 0.823 | 0 of 720 |
| hardly anything but jumps | 0.768, 0.772 | 0.844, 0.843 | 0.806, 0.813 | 0 of 720 |
| a word, then the farthest | 0.866, 0.777 | 0.960, 0.861 | 0.927, 0.819 | 0 of 720 |
| all mixed | 0.787, 0.783 | 0.837, 0.832 | 0.792, 0.779 | 0 of 720 |
| loops down records, two words | 0.773, 0.772 | 0.806, 0.805 | 0.742, 0.740 | 0 of 720 |
| loops down records, a word and the farthest | 0.775, 0.767 | 0.811, 0.802 | 0.747, 0.742 | 0 of 720 |

The figures are the longest ratio of a call. 180 more runs with other seeds, compared for data only, had no wrong word.

- **No call is longer than on the DE10-Nano, at any image size, in any of this traffic.** The copies the mappers make by DMA are not longer either:
  0.63 at most for the 2 to 5 KB at the start, 0.77 for DPC+'s copies during play, which `mapper_dpcplus.sv` limits to the first 32 KB of the image. The bench also makes copies of 1 to 64 bytes from anywhere in
  a large image, which no mapper does: 7 of 192 took one `clk_sys` (0.07 us) longer. They are printed, not judged.
- **What that does not prove.** It is traffic, not a bound. The end of a line comes up to 12 `clk_arm` later than on the DE10-Nano, and the first word 5 to 7 earlier: a call made of nothing but first visits, each
  wanting a word that comes late and that the last line did not foretell, could lose. The nearest to it here, two words at a changing distance in the shortest loop, is among the kinds above, whose longest ratio is 0.994. A change of 1 % in such a call would make it longer.
  The traffic is made up; no recorded traffic of a real title was at hand.
- Most calls are 10 to 40 % shorter than on the DE10-Nano. The real cartridge has no such misses, so this is nearer to it, but it is a difference.

## SDRAM

One 8-bit channel at 57.27 / 56.75 MHz, CAS latency 2, single accesses with auto precharge. An access of the console takes the same clocks as in `rtl/sdram.sv`.
Limits are the slowest figures seen for this family of 1.8 V parts; check them against the exact part's sheet.

| Rule | Here (T = 17.46 ns) | Limit used |
|---|---|---|
| tRCD | 2 T = 34.9 ns | 18 ns |
| tRAS, then tRP, before the next ACTIVE | 7 T = 122 ns from ACTIVE to ACTIVE | 48 + 18 ns |
| tRC | 122 ns | 66 ns |
| tRRD | 17.5 ns, the console's ACTIVE beside one of the ARM's | 15 ns |
| tRFC | 122 ns | 80 ns |
| tWR, then tRP | 5 T = 87 ns | 15 + 18 ns |
| CL 2 cycle | 17.46 ns | 10 ns |
| a command to a bank whose precharge is pending | the console's accesses do not overlap; the ARM's banks count it, 3 T from the last READ | 1 T + 18 ns |
| start-up | 200 us, PRECHARGE ALL, 8 refreshes, mode register 0x220 | 200 us, 2 refreshes |
| refresh | one is due 6.3 us after the last, and gets a slot within 0.9 us in a running game | 7.8 us on average |

**The ARM's lines.** A byte of the first megabyte is written three times: where upstream has it, and in banks 2 and 3 with 1 KB of the image to a row. A line comes from the copy the last one did not come from, so
its row opens while the last one is read. The console's commands keep their clocks; the ARM's go round them. The last READ of a line closes its row. No image uses banks 2 and 3 itself below 16 MB; one that did would
overwrite the copies, which only ARM images need. The request and each word cross between `clk_arm` and `clk_vid` as a toggle, in edges of one VCO that are at least 3.5 ns apart; what goes with it stands longer.

**Refresh.** Upstream refreshes only when the same 16-bit word is read twice running, and never at start-up. A 7800 game running from RAM, or a 2600 kernel whose instructions
sit at odd addresses, can go without for long. Here a refresh that is due goes where no request can come:

- 7800: a MARIA clock that carries no cartridge read (`cart_ref_slot`).
- 2600: one `clk_sys` after each phase 2 of the 6507. The byte read is there by then, and the next request comes at least 2 `clk_sys` later. The phases go on while
  WSYNC or an ARM call holds the 6507. The Supercharger mapper has no slot: it reads by itself every 4 `clk_sys`, mostly the same word, which is a refresh.
- While the 6507 waits for the ARM: whenever one is due, between two lines. No new line begins before it. With an ARM mapper, a word read twice is no refresh unless one is due.
- In a reset: every other `clk_sys`. In a download: any time, also while the host pauses; a byte that arrives during the refresh is kept and written after it.
- None while the clocks change (at most 7.7 us).

Nothing the console asks for ever waits for one; both benches below compare the byte with upstream's controller on every clock.

| Stretch (`a78_sdram.sh`, NTSC) | Refreshes | With the ARM's lines all the time | Needed | Upstream's controller | Longest gap, with lines |
|---|---|---|---|---|---|
| download, the host stopped for 1 ms | 158 | none run | 128 | 0 | 6.3 us |
| 7800 program in RAM, 2.8 ms | 511 | 393 | 358 | 156 | 7.4 us |
| 2600, `STA WSYNC` loop at an odd address, 47 lines | 471 | 448 | 383 | 48 | 8.0 us |
| 2600, 1000 pairs of `LDA zp`, `STA zp` at odd addresses | 375 | 337 | 322 | 0 | 7.8 us |
| 2600, the 6507 held for 3 ms | 450 | 458 | 386 | 0 | 6.8 us |

`tb/de25/a78_console.sh` runs the real console (`rtl/top.sv`) on small programs, with the slots it makes itself:

| Program, 60 ms of it | Refreshes | Needed | Upstream's controller | Longest gap, upstream's |
|---|---|---|---|---|
| 2600: the two kernels above and RSYNC at moving places | 11455 | 7509 | 4828 | 7.0 us, 59.5 us |
| the same with ARM calls and their lines | 8749 | 7509 | 4276 | 8.0 us, 193.6 us |
| 7800: display DMA from the ROM, then a loop in RAM | 146776 | 7509 | 141243 | 6.4 us, 35.6 ms |
| 2600, Supercharger mapper | 210000 | 7509 | 210000 | 0.3 us, 0.3 us |

It also pauses the console 200 times. No read met a refresh of ours, and no clock gave another byte than upstream's controller.

**Margin in the console's schedule.** Upstream's own derivation (`Atari7800.sdc`) leaves 5 `clk_vid` periods from the data's capture to its use, for the 2600 and for
MARIA. The port adds no clock before that point. The word goes to the core straight from the pins' register for one clock, so the later register costs nothing.

**Capture phase.** Data is taken 3 clocks after the READ command leaves, so the SDRAM clock must be late enough: phase + round trip >= T - tOH. The simulated window
(`tb/de25/a78_sdram.sh --table`; `-` is a failure; columns 7000 8000 9000 10000 10500 11000 12000 13000 14000 15000 15500 16000 17000 ps):

```
T=17460 round trip 0 ps: - - - - - - - - - 15000 15500 16000 17000
T=17460 round trip 3000 ps: - - - - - - 12000 13000 14000 15000 15500 16000 17000
T=17460 round trip 5000 ps: - - - 10000 10500 11000 12000 13000 14000 15000 15500 16000 17000
T=17460 round trip 6500 ps: - - 9000 10000 10500 11000 12000 13000 14000 15000 15500 16000 17000
T=17460 round trip 8000 ps: 7000 8000 9000 10000 10500 11000 12000 13000 14000 15000 15500 16000 17000
T=17460 round trip 10000 ps: 7000 8000 9000 10000 10500 11000 12000 13000 14000 15000 15500 16000 -
T=17621 round trip 0 ps: - - - - - - - - - - 15500 16000 17000
T=17621 round trip 3000 ps: - - - - - - - 13000 14000 15000 15500 16000 17000
T=17621 round trip 5000 ps: - - - - 10500 11000 12000 13000 14000 15000 15500 16000 17000
T=17621 round trip 6500 ps: - - 9000 10000 10500 11000 12000 13000 14000 15000 15500 16000 17000
T=17621 round trip 8000 ps: - 8000 9000 10000 10500 11000 12000 13000 14000 15000 15500 16000 17000
T=17621 round trip 10000 ps: 7000 8000 9000 10000 10500 11000 12000 13000 14000 15000 15500 16000 17000
```

Upstream's 180 degrees (8730 ps) is at or past the edge for the round trips this board has shown. Both regions start at **13000 ps**. On the board, sweep 10500 to 15500 in each region;
the phase is the `@13000ps` in `de25/core_mhz` and `de25/vid_mhz`.

## Timing constraints

`Atari7800_DE25.sdc` carries over both of upstream's files (`Atari7800.sdc` and `rtl/arm7tdmi/arm7tdmi.sdc`, which it sources), for both clock families, and reports any pattern that finds nothing.

- From upstream: SDRAM to `clk_sys` setup 2 / hold 1; the cartridge selection to `clk_arm` is a false path.
- New: NTSC and PAL are logically exclusive. The one-clock RAMs' request registers have 4 of 5 `clk_arm` periods, and their answers 4 of 5. The bypassed SDRAM word has a
  maximum delay, because it leaves one clock later than `last_data` would. First flops of synchronisers are false paths.
- New: the ARM's lines. The words and the address have two clocks of the receiving side; the toggles `ln_req` and `ln_tog` have the nearest edges, 3.5 ns, register to register. Look at both in the first fit.
- Upstream's `clk_arm` misses timing by 2.5 ns on the DE10-Nano (its own comment). It is the clock to watch in the first fit here too.

## Transport

| Data | Path |
|---|---|
| Cartridge, BIOS, palette | `MISTER_OCRAM_FIO`. `GAP=5`: one byte each 5 `clk_sys`, 20 `clk_vid`; an SDRAM write is done in 8, and 17 with a refresh before it |
| Save file (32 KB: high scores, SaveKey, FA2) | the serial link; it is small and moves when the OSD opens |
| Pads, paddles, mouse | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD`; the status bits go back over the serial link (`MISTER_LW_EVT` is not set: no host serves it) |
| Keyboard | the serial link |

`ioctl_wait` is a `clk_vid` register, up within one `clk_sys` of `ioctl_wr`, as `GAP=5` asks.
The reason for each macro is beside it in `Atari7800_DE25.qsf`.

## Tape input

Upstream's text: `ltc2308_tape` and its OSD line. The framework's `sys/ltc2308.sv` reads this board's ADC, a TLA2518, with the same ports and the same
millivolts ([docs/DE25-ADC.md](../docs/DE25-ADC.md): what to connect to J5). It passed its bench and has not run on a board.

## The DE10-Nano revision

`Atari7800.qsf`, revision `Atari7800`. It sets no active `MISTER_` macro (all are commented out). It lists no SDC itself; `files.qip` lists `Atari7800.sdc`, which sources
`rtl/arm7tdmi/arm7tdmi.sdc`. Both are carried over ("Timing constraints").

## The framework's known faults, and this core

From the framework review of 2026-12-24. Fixed there, not here.

| Item | This core |
|---|---|
| C22, P3: the ADC | done: "Tape input" |
| C5: nothing checks that the SDRAM pins got their I/O-cell registers | **applies**: the capture phase counts on them. In the first fit report every `SDRAM_DQ` pin must show input, output and enable registers, and every address and command pin an output register. `DQML`/`DQMH` are the same registers as `A[11]`/`A[12]`, so they need copies |
| C6: a PLL output that misses its frequency is only a message | applies to any core: compare the IP's "actual" figures with "Clocks" |
| C4: the DE10 `.qsf` is not compared | nothing lost: see above |
| C20: clock groups made before the core's clocks | `Atari7800_DE25.sdc` creates no clock; it makes one group of its own, NTSC against PAL |
| S1: `MISTER_LW_EVT` | removed |
| C26: a stopped `clk_sys` and the mailbox | a change of region stops `clk_sys` for at most 7.7 us; not simulated with the mailbox, so watch it in the region test |
| C23: the LEDs are inverted | applies, cosmetic |
| C15: LBA held from request to ack | held: it moves only after the ack has fallen; the save uses the serial link anyway |
| C7, C14 (`arcade_video`, `screen_rotate`, `video_cleaner`), C21 (`sd_card`), C13, C25, C28 (`DDRAM2`) | not used |

## Quartus Prime Pro

About 116 nets were used before their declaration, some of them 64 bits wide inside port connections (the BupChip's DDR port). Quartus Prime Pro makes those 1-bit nets
without an error. All are declared first now; `de25/tools/fwdref_scan.py` lists what is left (two loop variables, which are not faults).
**Accept no Warning 16788, 16746 or 16749 in the first build.** Also changed: procedural assignments to nets, `reg`s driven by a port, a register that has both an `initial` block and an `always_ff`,
`altsyncram`, `altddio_out`, `altera_pll`, `lcell`, `M10K`, initial values inside `always` blocks and an `inout reg`. `tb/de25/a78_elab.sh` elaborates all of `de25_top` and fails on any undriven, multiply driven or implicit net, latch or loop in the core.

## Size, estimated

There is no fit report of the DE10 build to compare with: only upstream's comment that it is "at 85% ALMs" of 41,910 before the BupChip.

| | Estimate | Of |
|---|---|---|
| ALMs | 38,000 (34,000 to 42,000) | 46,800: 81 % |
| M20K | about 294 | 358: 82 % |
| DSP | 60 to 90 | 188 |
| IOPLL | 5 | 11 |

From: the shell and framework of the NES image on this board (13,150 ALMs, 61 M20K), about 25,000 ALMs for this core, and a count of the listed RAMs. The ROM store is 17 of the M20K. Reading its lines from the SDRAM added about 150 ALMs and no
M20K: counted with Yosys, 6-input tables 5,266 to 5,253 and registers 2,013 to 1,802 in the memory system, 199 to 369 and 161 to 438 in the controller.
If it does not fit, nothing may be dropped: lower the framework's cost first.

## Risks

1. Four glitch-free selectors and a four-output PLL at N84 have not been fitted. A build of the clocks alone settles it.
2. CDFJ+ images of 256 and 512 KB: no longer call in any simulated traffic, no real title tried ("The ARM's ROM"). The toggles between `clk_arm` and `clk_vid` are new timing paths of 3.5 ns.
3. `clk_arm` timing.
4. The SDRAM phase.
5. Quartus Prime Pro reading something in a way the simulators do not: read the first synthesis report for undriven nets, ignored initial values and RAM contents.

## Framework requests

- A supported second core PLL with four outputs, and the clock selector without `ENABLE`, from `make-ip.sh`. This core carries its own `de25/ip_core/a78_clkmux.ip`.
- `sys/de25/ram_a5.vhd` defines `spram`, a name cores use for their own modules (this one does, in `rtl/bram.v`). A prefix would avoid the clash.

## Upstream's, for the record

Not reported anywhere. The first two matter here and are handled under `MISTER_DE25`; the rest is as on the DE10-Nano.

- `UART_RTS`, `UART_TXD` and `UART_DTR` are assigned twice in `Atari7800.sv`.
- `rtl/sdram.sv` does not guarantee refresh and does none at start-up ("SDRAM").
- The README says ARM mappers and the BupChip are not there. They are.
- `arm_mapper_controller.sv`, `CTRL_WRITE_STATE`: an `else` without `begin` ... `end` lets the index step once more. Harmless.
- A pause that lands while a call is being set up can lose the ARM's start state: `arm_mapper_controller.sv` does not stop with the CPU. Seen in `tb/de25/a78_arm_cpu_tb.sv` with the DE10 text, when the pause
  could fall anywhere; the same on both boards, not changed. A pause while the ARM runs is harmless.
- The 2600 ARM mappers' audio divider uses the NTSC rate in PAL too, 0.9 % slow.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Atari7800_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed; without `--allow-missing` its one error is the baseline project that `fetch-baseline.sh` downloads on the build machine |
| `tb/de25/static.sh` | passed, 12632 checks with `de25/baseline_hps.tcl` in place, 10712 without |
| `tb/de25/atari7800_de10_same.sh` | passed, 77 checks, nothing allowed |
| `tb/de25/a78_elab.sh` (Verilator, `de25_top`, the qsf's macros) | passed; two undriven nets of upstream's allowed, with reasons |
| `tb/de25/a78_sdram.sh` | passed in both regions, with and without the ARM's lines, 0 rule violations, 13 planted faults caught |
| `tb/de25/a78_console.sh` (Verilator, the real console) | passed for 2600, 7800, Supercharger and 2600 with ARM calls, 2 planted faults caught |
| `tb/de25/a78_clksw.sh` | passed at 5 phases, 41 changes each, 3 planted faults caught |
| `tb/de25/a78_ram.sh` | passed, 3 planted faults caught |
| `tb/de25/a78_arm_rom.sh` | passed, every image size judged, 8 planted faults caught |
| `tb/de25/a78_arm_cpu.sh` (Verilator, the real ARM) | passed, 256 and 512 KB, 2 planted faults caught |
| `de25/tools/fwdref_scan.py` | 2 left, both loop variables |

Not run: a Quartus compile of any kind, the BupChip's buffer level in simulation, a console simulation with an ARM program or the BupChip, anything on a board.

## Board test plan

Before the core: a build of the clocks alone. Then an SDRAM tester with this controller, phase swept in both regions.

| What | With |
|---|---|
| 7800 NTSC, basic | Ms. Pac-Man, Asteroids, Galaga; 59.92 frames a second at the HDMI output |
| 7800 PAL | a PAL title by header, then the region forced from the OSD while it runs: it must reset once and start |
| POKEY, YM2151 | Ballblazer, Commando; a homebrew with YM2151 |
| Composite filter | Tower Toppler |
| BupChip and Souper mapper | Rikki & Vikki: ten minutes of music without a gap |
| Refresh | a 7800 game that runs from RAM or a long title screen, and a 2600 game, ten minutes each, both regions; a cartridge loaded from a slow network share |
| High scores and SaveKey | save, power off, load |
| 2600 basic | Pitfall!, Pitfall II (DPC), a Supercharger image, a tape image from a file |
| 2600 PAL on Auto | the region must move once and the game must go on from its start |
| 2600 ARM, 32 KB | a DPC+ title, Draconian (it budgets a frame against the ARM's timer), a CDFJ title |
| 2600 ARM, 256 and 512 KB | the largest CDFJ+ titles at hand: any roll or jump of the picture that a DE10-Nano beside it does not show |
| Controllers | light gun, paddles, trackball, keypad, mouse, keyboard |
| Changes of region under load | switch the region 50 times in the OSD; load NTSC and PAL images in turn 20 times |

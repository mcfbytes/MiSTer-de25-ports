# CD-i on the DE25-Nano: port notes

Status: ported and built. On a board the player shell runs; a disc stayed black in the first build, see "The order FIFO" under "MPEG decoder memory"; the fix is **not yet run on a board**. The whole design elaborates and the benches of the new parts pass (see "Checks").
The framework is the Template's
`de25-framework` branch at dddef12, in commits of its own. The base is upstream's 5f4cc9e.

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file only the DE25
build lists (`tb/de25/cdi_de10_same.py`). The DE10 revision is `CDi.qsf`: one SDC (`CDi.sdc`, ported) and no active macro.

Words used below: MEASURED is a tool's output, READ is from the source, EST is an estimate with no tool behind it.

## Clocks

| Output | Use | DE10 asks | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: the console, `CLK_VIDEO` | 30.000000 MHz | 30.000000 MHz | 0 ppm |
| `outclk_1` | `clk_audio` | 6.615384 MHz | 6.6153846 MHz | +0.09 ppm |
| `outclk_2` | `clk_mpeg`: video decoder, its memory port | 86.000000 MHz | 86.000000 MHz | 0 ppm |
| `outclk_3` | `SDRAM_CLK` | `clk_sys` inverted at the pin | 30 MHz at 16667 ps (180 degrees) | 0 ppm |

- `de25/core_mhz` holds the line; `de25/tools/pll-search.py` gives 50 MHz x 258 / 5 = 2580 MHz, divided by 86, 390, 30 and 86
  (MEASURED). The phase detector is at its 10 MHz minimum, so check the IP's own report of the four frequencies first.
- The reference is the 50 MHz board clock at BF23. No core clock takes the trimmable V16 input; only the HDMI pixel clock does.
- PAL and NTSC are settings of the video counters on the same 30 MHz: no clock switch and no reconfiguration.
- `clk_audio` is 58 ppm above the ideal 6.615 MHz, on the DE10 too. Kept.
- Upstream's comments beside the PLL (22.2264 and 90 MHz) are out of date; the table above is what its PLL makes.
- PLLs: 4 (`pll_ddr`, `pll_pix`, `pll_audio`, the core's) and the LPDDR4 controller's, at the sites the PSX port uses.

## SDRAM

`rtl/sdram.sv`, 30 MHz, CL2, burst of 4 for reads, single writes, one chip, one bank in use. At 33 ns a clock tRCD, tRP and CL
need one, one and two clocks and have them. `mcd212.sv` holds the CPU back by counting clocks after each access
(`cpu_starve_*`), so **no clock may be added to an access**, and none is: `busy`, `burstdata_valid` and `dout` should be the DE10
text's on every clock (READ; `cdi_sdram.sh` compares them).

A read: request taken at clock 0, ACTIVE at the pins from 1, READ from 2, the data is caught at 4 with the clock at 180 degrees.

What differs under `MISTER_DE25`:

1. **Pins.** Registers for DQ out, its enable and DQ in; `de25_sdram_clk` replaces `altddio_out`.
2. **AUTO REFRESH goes out one clock later**, in `STATE_CONT`. A CPU read is a burst of 4 with auto precharge for the chip. Upstream
   can send the refresh 4 clocks after the READ; the bank is idle after 5. Now it is 5. The next ACTIVE still comes 4 clocks
   (133 ns) or more after the refresh (tRFC: 80 ns).
3. **Start-up.** `locked` passes two flops, then 8192 clocks (273 us) with no command at all, then PRECHARGE, nine AUTO REFRESHes
   and LOAD MODE. Upstream starts with the first clock and sends no refresh there. The core is in reset meanwhile, and a ROM word
   that comes early waits (`ioctl_wait`).
4. The state constants have a size, because they stand in concatenations.

Refresh rate: 8 or 9 a line of 64 us, by upstream's schedule. A line with 8 is 8.0 us apart, against 7.81 in the data sheet. Same
on the DE10; not changed, because the slots belong to the video chip's schedule.

A ROM download writes each word twice (the latch falls after the second). Harmless, the same data; not changed.

## Memory

| What | Where |
|---|---|
| ROMs, main RAM, MPEG RAM | SDRAM, as on the DE10 |
| MPEG pictures (byte address 0x30000000 on) | `DDRAM2`, the LPDDR4 on the FPGA side, with `MISTER_DE25_DDRAM2_LL` |
| HPS DDR (`DDRAM`) | not used by the core; the shell's scaler has it |
| The rest | block RAM, below |

The host never reads the pictures, so they can move as a whole.

### MPEG decoder memory

Three small CPUs (`macroblock_worker`) build the pictures and one circuit (`frameplayer`) shows them. A worker stands still while a
row of 3 words comes from the DDR. The worst macroblock (two predictions, all six blocks with residuals) has about 150 such
rows (READ). At 25 pictures a second a worker has 303 us for a macroblock.

| | One row, about | Waiting in the worst macroblock |
|---|---|---|
| DE10, upstream's cache | 230 ns | 35 us |
| `DDRAM2_LL`, upstream's cache | 400 ns or more | 60 us or more |
| `DDRAM2_LL`, this port | only about 30 rows wait in full | **about 12 us, plus about 4 us for the write rule below (EST)** |

Two new modules, listed by the DE25 build only:

- **`de25/rtl/cdi_row_cache.sv`**: upstream's 8 entries of 3 words, plus: the CPU goes on as soon as its own word is there, and the
  next picture row is read before it is asked for. A block walks down the picture one line a row, and a B picture walks two at a
  time, so the step is taken from the last three new rows.
  A row of the picture being built is read to the end of its 32-byte line only (1 or 2 words; the third is never used there).
- **`de25/rtl/cdi_ddr_mux.sv`**: upstream's mux gives the port to one user until its last word is back. This one sends a command each
  clock and sorts the words back by order (`ddr_ll` answers every read, in order). The player keeps the first place.

**The order FIFO of the mux must stay in registers.** `ord` was a plain array read without a clock. Quartus made it an M20K, whose read address
is a register inside the block. It moved `ord_r` into that register (warnings 276020 and 20223 of the first build) and, with `addressstall_b`,
loads it only when an entry is done. Its power-up value is "not guaranteed", and nothing resets it. If it is not 0, the first words go
to the wrong user, the count of the wrong entry never fits, and the decoder waits for ever: no MPEG picture, while everything else runs. `cdi_rows.sh`
runs that form (right from address 0, fails from address 5) and refuses a mux whose `ord` may become a RAM. No simulation of the
text alone can show it. After a build, warning 20223 must not name `ddrmux`.

Why a row read ahead is never stale (READ, `sw/mpeg_video/main2.c`, `pl_mpeg.h`): each command is one block, the firmware clears the
cache at the start of every command, source pictures are not the one being built, and each pixel of the destination is read before
it is written. The write of a word goes out before any read that was asked for after it.

**The write rule of `ddr_ll`** (READ, `sys/de25/ddr_ll.sv`). A read of one 32-byte line waits for the answer of a write to that line. A read
of two lines waits for every write in its 4 KiB block, and one that leaves its block for all writes. The port takes further commands
after a few clocks, but answers in order, so everybody's reads wait behind it. The three workers build neighbouring macroblocks, which
share a block, and a row of 3 words from word 2 or 3 of a line takes two lines. Upstream's row length would so make about half of the
destination rows (up to 80 of the 150) wait for the neighbours' writes. What the cache does about it:

- A row up to 255 words after this command's last write is a destination row and stops at its line's end. A wrong guess costs one more
  miss, never a wrong word.
- What is left: the first destination row of a block, before its first write (at most 9 a macroblock, about half of them in two
  lines); two neighbours in the same line at the same time (words 0-1 and 2-3); source rows and player bursts that leave a 4 KiB
  block (under 1 % of the rows, about one burst in ten).
- One such wait is a write's round trip. No document gives a figure; with 400 ns, as for a read, and all 9 first rows waiting it is about
  4 us a macroblock, and the shared lines come on top, uncounted. `cdi_rows.sh` prints how many reads waited and what the cut buys.

**Simulated** (`cdi_fmv.sh`: the whole decoder with its firmware, `ddr_ll`'s own RTL at a 100 MHz port, a memory that answers a read
after 250 ns and a write after 150 ns; the DE10 text beside it on upstream's DDR model, 15 clocks a read). Test pictures of 352x288, B pictures included:

| Stream | DE10 | DE25 | DE25, memory 1.5 times slower | Pictures |
|---|---|---|---|---|
| 1.15 Mbit/s, 36 pictures | 66.2 million clocks | 61.6 | 62.3 | all the same, by a checksum of every pixel |
| 2.5 Mbit/s, 36 pictures | 111.8 | 105.8 | 106.7 | all the same |
| Longest fetch of a display line (5,504 clocks allowed) | 200 | 245 | 299 | |

So the DE25 text is a little faster than the DE10's, and a slower memory costs it little. Not covered: the memory controller's refresh and
real write answer, and real film material.

`clk_mpeg` stays at 86 MHz. 99.23 or 107.5 MHz are possible from the same VCO family and would give more than the memory costs,
but a decoder faster than the DE10's is the owner's decision, not needed by the numbers above.

Latency levers, off: `MISTER_DE25_DDRAM2_FAST` (needs `de25/ddr_fast_mhz` with the line 200) and `MISTER_DE25_DDRAM2_AP`. Pull them if
a board shows fewer decoded pictures waiting than a DE10-Nano.

`ddr_ll` keeps BUSY high while it delivers a long read (framework item C13). This core takes words by their valid flag, never by
BUSY, so nothing is lost; a worker's command may wait behind a whole player burst (25 to 67 words), as it does on the DE10.

### Block RAM

`de25/rtl/cdi_ram_a5.sv` has the core's RAM modules under their own names. M20K has no two-port RAM that gives old data, and
Quartus Prime Pro builds a two-port RAM with byte enables from registers.

| RAM | Shape | Form | M20K (EST) |
|---|---|---|---|
| CD sector cache | 32K x 16 | upstream's text | 32 |
| Video stream FIFO | 64K x 8 in, 16K x 32 out, two clocks | 4 byte lanes | 32 |
| Audio, decoder and 3 worker firmware RAMs | 4250, 2750, 3 x 725 words of 32 | two copies, both written by port 1; port 2 never writes | 42 |
| Decoder and worker shared RAMs | 3 x 2K x 32 | 4 byte lanes, two ports, old data by forwarding | 12 |
| Display picture and palette | 16,810 x 10 | ROM, upstream's text | 9 |
| CDIC RAM, NVRAM, colour table | 8K x 16, 8K x 8, 256 x 24 | two ports, old data by forwarding | 14 |
| Audio stream FIFO | 8K x 8 in, 2K x 32 out | 4 byte lanes, old data | 4 |
| Slave MCU, line buffers, small FIFOs, CPU registers | | | about 30 |

- The shared RAM's old data matters: one CPU polls a flag while the other writes it.
- `$readmemh` paths start at the project directory (`rtl/vmpeg/fmv/firmware.mem`), as in the Minimig port. **Look for them in the first
  synthesis report**: an empty firmware RAM means no MPEG and no error message.

## Links

| Traffic | Carrier here |
|---|---|
| ROM files (index 0, 1, 2) | OCRAM mailbox (`MISTER_OCRAM_FIO`) |
| CD sectors (slot 0): 2,568 bytes, 2,352 and 216 of subcode | OCRAM mailbox, `SECTOR_SLOT` 0, `FRAME` 642, `GAP` 2, `BLKSZ` 6; the serial link if the host does not bind it |
| NVRAM (slot 1): one block of 8 KB | serial link: more than the mount lane takes |
| Pads, sticks, mouse | lightweight bridge (`MISTER_LW_PAD`) |
| OSD | OCRAM mailbox (`MISTER_OCRAM_OSD`) |
| Clock, status, info | serial link |
| UART console, 115200 baud | the shell's serial lane, `/dev/ttyS1` (`MISTER_DE25_UART`, `docs/DE25-UART.md`); the kernel's and Main's part is not merged yet |

- **`ioctl_wait`** is tied to 0 upstream. A ROM word can wait about 12 clocks for a refresh and a write, and the mailbox sends one every 6.
  It now rises with the word and falls after the write.
- **A seek under a standing request.** `hps_cd_sector_cache.sv` changes its LBA at once, even while it asks for a sector. The serial
  host reads the LBA when it serves. The mailbox sent a request once, with its LBA; a changed one was never served and the
  CD hung. Since dddef12 it sends the new one too, but a core must still hold it. The LBA now stands still from the request to the end of its ack. The old sector arrives and is thrown away by
  `empty_fifo_latch`, as on the DE10. (Framework item C15. The NVRAM's LBA is always 0.)
- **Resets while a CD reads.** A core reset in the clock a sector word arrived could stop every host-to-core ring (framework item C12). Fixed since dddef12; this
  core gives `cditop_reset` to the sector slot, so step 5 of the board test plan still tries it.
- **The pace of the CD cache** (READ): it gives the CDIC one word every 256 clocks and loses a turn when a host word arrives. A sector
  has 278 turns to spare; filling the whole cache costs at most about 251. Do not make the frame or the cache larger without this sum.

Macros not set: `MISTER_LW_EVT` and `MISTER_LW_OSD` (no host uses them here), the mount slots (NVRAM block too large).
`SYNTHESIS` is set because `VexiiRiscv.v` keeps `$finish` checks under its absence; nothing else reads it.

## SDC

`CDi.sdc` has 34 false paths with Quartus 17 names, which match nothing in Pro. All clocks come from one VCO, so a crossing would then
be timed at 0.4 ns. The crossings were read one by one: each is a synchroniser, a gray counter, or a value held behind a
synchronised flag. `CDi_DE25.sdc` bounds them by clock pair (11.6 ns with `clk_mpeg`, 33.3 ns with `clk_audio`, no hold) instead of
cutting them. A pair of clocks that is not found is a critical warning.

`for_display_valid` crosses into `clk_sys` through one flop, as on the DE10.

## Quartus Prime Pro

- **Shared types.** Pro reads each file alone, so a struct from an included file is a new type in every file and does not fit the port of
  another one; three files used types they never included. `de25/rtl/cdi_types.sv` declares them once, in a package, with the interfaces;
  the four include files import it under the macro. `tb/de25/cdi_types_same.py` keeps the copy equal to upstream's text.
- Nets that upstream never drives are now driven with 0, which they are on the DE10: the CPUs' `rsp_payload_error`, `timer1`, `timer2`,
  the timer control bits, `done_out` of `cdic` and `vmpeg`, unused bits of the start code decoder. A build fails on such a net (16788).
- `dual_ad7528.sv`: the multiplier's inputs held their value in states that do not exist (a latch); they are 0 there now.
- `ica_dca_ctrl.sv` wrote a name string with `$sformat` in clocked logic; it is out. `mpeg_demuxer.sv`'s `string` parameter has no type.
  `delta_yuv_decoder.sv` takes its interface through the `sink` modport.
- 131 names in 15 files were used above their declaration; under the macro the declaration stands first.
- Outputs without a type that an always block assigns now have one (`cditop`, `scc68070`, `delta_yuv_decoder`, `mpeg_timestamp_fifo`,
  `mpeg_video`).
- `$finish` in clocked logic is out in `mpeg_audio.sv` and `mpeg_video.sv`.
- About 65 variables are driven by a submodule's output. This is legal SystemVerilog, and the NES core's `apu.sv`, which has been
  built, does the same. If error 13458 appears, it is one of these.
- VHDL: every `case` has `others`, no unequal widths found in `6805.vhd`. The TG68K here is not the Minimig's; do not swap it.
- `TG68K.vhd` and `ddr_mux3.sv` are not listed: nothing instantiates them.

## What this board does not have

- **SNAC and the infrared remote (RC5)**: no user port. `snac_mode` is 0 and the menu line is not there.
- Analog and direct video. The other options are upstream's.

## Size

DE10-Nano (upstream's `doc/statistics.md`): 26,070 ALMs, 2,728,736 memory bits, 93 DSP, framework included. Below: EST, no tool behind it.

| | Estimate | Device | |
|---|---|---|---|
| ALMs | 31,000 to 34,000 (shell with `DDRAM2` 14,500) | 46,800 | 66 to 73 % |
| M20K | 255 to 270 | 358 | 71 to 75 % |
| DSP | about 95 | 188 | 51 % |
| PLLs | 4 and the memory controller's | | |

Lever: `MISTER_DISABLE_ADAPTIVE` (the shell reads no other that is still off; `MISTER_DISABLE_ALSA` does nothing here). It should not be needed.

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration with the UART on and its planted faults, the whole MPEG decoder on two streams of 36 pictures (`de10 de25 slow`) and its two planted faults on 6 pictures (`de10 ahead early`; the good arms want more than 1,000 lines, which 6 pictures of that stream do not give), the row cache, RAM forms, SDRAM controller and CD sectors, the text and static checks.

| Check | Result |
|---|---|
| `de25/tools/port-check.py --pre CDi_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | PASS, 30 listed (no vendor baseline and no fit report here) |
| `tb/de25/static.sh` | PASS, 10,712 checks |
| `tb/de25/cdi_de10_same.py` | PASS: 26 files under 63 macro sets equal upstream's text |
| Framework files against dddef12 | the same, byte for byte, but for the files a core owns |
| `tb/de25/cdi_top.sh` | PASS: `de25_top` with this project's macros and files. Verilator, slang file by file, yosys on `emu` with the VHDL: no undriven, implicit or doubly driven net, no latch. 35 open inputs and widths of upstream's `CDi.sv` and 20 names of framework files are allowed one by one |
| `tb/de25/cdi_top_faults.sh` | PASS: 5 planted faults, each seen for its own reason |
| `tb/de25/cdi_types_same.py` | PASS, 1085 tokens |
| `tb/de25/cdi_sdram.sh` | PASS: 2 x 20,000 commands, 30,321 words read, 11,305 of them written before; no violation, the DE10 text's clocks; 4 planted faults seen. The DE10 text breaks tRP before a refresh about 1,400 times a run |
| `tb/de25/cdi_ram.sh` | PASS: 200,000 clocks, also with X on a read of the word being written; 4 planted faults seen |
| `tb/de25/cdi_rows.sh` | PASS at read latencies 15, 35, 70 and write answers 35, 70; 3 planted faults seen; `ord` as a block RAM fails, and the mux before the fix fails the check. Waiting at 35: 46,000 clocks a worker, without the row ahead 235,000, without the cut 79,000 |
| `tb/de25/cdi_sector.sh` | PASS: 40 seeks, 13 under a request; upstream's live LBA hangs where a moved LBA is not sent again, as expected |
| `tb/de25/cdi_fmv.sh STREAM` | PASS: two streams of 36 pictures each, arms `de10 de25 slow`; two planted faults seen (6 pictures). Figures under "MPEG decoder memory" |
| Quartus synthesis, fit, timing | First build: done, timing met |
| Board | Player shell PASS; a disc with MPEG pictures stayed black (first build) |

`cdi_de10_same.py` is the DE10 check for the core's own files; it has its own small preprocessor. The framework's `tb/static.sh`,
`tb/offstate.sh` and `tb/de25/de10_same.sh` cannot pass here: they need `Template.sv`, the Template's history (d6324f2, fcdd6ff), or a base
that already has the lightweight bridge. They belong to the Template at dddef12, whose `sys/` this tree has unchanged.

`cdi_rows.sh` models `ddr_ll` by its order rules (`tb/de25/cdi_ll_rule.sv`); `cdi_fmv.sh` uses its RTL. The stream for `cdi_fmv.sh` is not in the
repository; its header has the `ffmpeg` line that makes one.

## Owed

- `sh de25/tools/lint-a5.sh --strict` without `--allow-missing`, after `de25/tools/fetch-baseline.sh` (needs a download).
- The whole machine (upstream's `sim2`) ran with the DE25 text at 2cc8823, the CD-i's own ROMs and a disc with MPEG pictures, on a simple DDR model:
  its trace is upstream's line for line up to the first MPEG picture, and the pictures follow. With `ord` as a block RAM that starts at address 5 it
  shows no picture, the screen keeps one grey, and the disc is read from the same place again and again. The bench is not in the repository (it
  needs the ROMs). Not in it: the pins, the host's link and the block RAMs as Quartus builds them.

## Risks

1. **MPEG decode speed.** Simulated a little faster than the DE10; the memory's answer times there are assumptions. Sign: dropped pictures,
   "buffer underflow" events, late sound. Answer: the two latency macros, then `clk_mpeg`.
2. **The new row cache and mux** gave the DE10's pictures in simulation on test pictures only. Sign: blocks from a wrong place in moving pictures.
3. **The host must send 642-word sector frames for this core.** If it does not bind the slot, the CD stays on the serial link and works.
4. **Quartus Prime Pro on this style** (interfaces, arrays of interfaces, structs as ports): unknown until the first synthesis.
5. **`clk_mpeg` at 86 MHz** through the soft CPUs and the 8-way compare of the cache: the path to watch in the first timing report.
6. **`ddr_ll`** is young; see framework item C13.
7. **Framework item C12** (fixed in dddef12). Sign if not: after a reset during CD reading the menu, the CD and downloads all stop.

## Framework requests

- A mount lane for one block of 8 KB (NVRAM).

## Upstream bugs found (nobody was contacted)

1. `rtl/sdram.sv`: AUTO REFRESH can come 4 clocks after a READ of 4 words with auto precharge; the bank is idle after 5.
2. `rtl/sdram.sv`, `CDi.sv`: the start-up does not wait for the PLL, and sends no refresh before LOAD MODE.
3. `CDi.sv`: `ioctl_wait` is 0, so a fast host can lose ROM words; `ioctl_wr_overflow` only records it.
4. `CDi.sv`: the comments beside the PLL name frequencies it does not make.
5. `CDi.sdc`: some paths name registers that no longer exist (`desync2_q`, `fifo_y`, `decoder_tempref`, `last_decoded_timestamp`).
6. `rtl/vmpeg/fma/mpeg_audio.sv`, line 460: tests `xa_fifo_out[0].write` twice; the second was probably meant to be `[1]`. Harmless while
   both channels move together.
7. `dual_ad7528.sv`: the audio mixer's `case` has no default for a 32-bit state: latches.

## Board test plan

In this order; each step needs the one before it. A DE10-Nano beside it is the reference.

1. Boot ROM and system shell, PAL and NTSC, with and without the DVC. Reset from the menu ten times, power cycle ten times.
2. Pad, analog stick, mouse; the change from one to the other; two players.
3. NVRAM: change a setting, open the menu, load the core again, still there. "NvRAM live update".
4. CDDA: an audio CD, track change, seek. "The Apprentice": the title theme (words given to the CDIC too fast).
5. ADPCM and loading: "Tetris", then an hour of any adventure game. Seeks while loading, quick exits to the shell: the CD must
   never hang (the held LBA). Then Reset in the menu 200 times while a disc loads, and change the disc while it reads: menu and CD must
   still work (C12).
6. Interlaced pictures and high resolution: watch HDMI sync.
7. DVC: a Video CD from end to end, PAL and NTSC; sound and picture together after 30 minutes.
8. DVC titles upstream names as hard: "The Lost Ride", "Uncover featuring Tatjana", "Christmas Crisis" (528-pixel pictures), "The Addams
   Family" with pause and resume (it can fail its pause on real hardware too).
9. Decode speed: the busiest scenes of 7 and 8 beside the DE10. Count dropped pictures.
10. Take the USB drive with the CD image out and put it back while a CD plays: the cache should bridge a short gap.

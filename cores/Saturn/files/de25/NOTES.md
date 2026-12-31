<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# The Saturn core on the DE25-Nano

Upstream `964714a`, framework Template_MiSTer ce70f9a with the module's clock, pins and timing of e3e053a (now in `de25-framework`). **State of 2026-12-30: `Saturn_DE25` meets
timing (seed 3, +0.028 ns) and runs on a board: BIOS, CD player, a set of Virtua Fighter 2; sound, speed and saves not checked. `Saturn_DS_DE25`
meets timing (seed 1, 42,669 ALMs, 307 M20K; setup 0.32 ns at the module's data pins) and runs there too ("On the board"). Older remarks below are from before that.** Marks used here:
[S] simulated by a bench of this repository, [C] calculated, [E] estimated, [M] measured elsewhere and quoted.

## In short

- Two revisions. `Saturn_DE25` is for every board; its yardstick is upstream's released single-SDRAM build (`Saturn.qsf`;
  here without its `LIGHT_SATURN`). `Saturn_DS_DE25` is an option for a board with MiSTer's SDRAM module on JP2; its yardstick is
  `Saturn_DS.qsf`, and no access of the machine is slower than there [S] ("The dual-SDRAM revision"). Up to that section all
  is about the first.
- VDP2's video RAM and the sound RAM are in the on-board SDRAM, inside upstream's dot schedule. Everything else that a
  DE10 single build keeps in the HPS's DDR3 is in the fabric-side LPDDR4, except the CD sector ring, which Main writes.
- That LPDDR4 answers later than a DE10's DDR3: a 32-byte read takes 232 ns to its last word, against 172 ns [M]. A
  larger work RAM cache and fetching ahead more than make up for it on every stream and loop measured here. **A single
  access to a random address is still 4 to 31 % slower than on a DE10** ("Accuracy" below). That is the open decision.
- Both revisions fit with nearly every LAB in use ("Figures"); of three seeds of the single one, one met timing [M].
- **The ST-V core, which upstream also releases, is not ported yet** ("ST-V" below). Whether it is wanted before the
  Saturn core has proved that it fits is the owner's decision.

## Clocks

The machine needs four rates and changes between them while a game runs (the SMPC's CKCHG commands, and the region).
The DE10 rewrites one fractional PLL. Here each rate has its own fixed IOPLL, all from the board's fixed 50 MHz
oscillator. No core clock comes from the trimmable input V16; only `pll_pix` (HDMI) does.

| Rate | `clk_sys` / `clk_ram`, MHz | Error against upstream's setting | PLL | Site |
|---|---|---|---|---|
| PAL 352 | 56.875 / 113.75 | 0 | `de25_pll_core` (`core_mhz`) | X63_Y0_N91 |
| PAL 320 | 53.375 / 106.75 | 0 | `de25_pll_vid` (`vid_casc`, cascaded from the first) | X63_Y0_N0 |
| NTSC 320 | 53.75 / 107.5 | **+33.5 ppm** | `de25_pll_vid_alt` | X106_Y2_N346 |
| NTSC 352 | 57.272727 / 114.545455 | -1.3 ppm | `de25_pll_vid_alt2` | X121_Y31_N846 |

- NTSC 320 is fast by 0.12 s an hour. The one cascade a project may have is spent on PAL 320, which would be 180 ppm
  off without it. Sound pitch, the SMPC and the CD rates do not take the error: their fractional enables get the made
  frequency (`in_clk` in `Saturn.sv`).
- The SDRAM's clock is an output of its own at 6,000 ps, except at NTSC 352: X121_Y31 has routes for two outputs, so
  its SDRAM clock is the inverted `clk_ram` (4,365 ps). The fastest rate is given that site because half a period
  costs it the least read hold ("Memory" below).
- `de25/rtl/pll.sv` switches: memory requests stop at one fixed point of a dot, bursts finish, `clk_sys` and then
  `clk_ram` stop low, the selectors move, the clocks start again in the reverse order. Nothing is reset, and no state
  is lost. On a DE10 the machine runs on a wandering clock while its PLL relocks; here it stands still for about 8 us
  [S], while the SMPC's CKCHG sequence holds the video and sound chips in reset (25 ms in the bench,
  whose SMPC runs four times too fast).
- The enables' generator leaves out one `clk_sys` when the rate changes, so no sound enable comes early.
- The framework's `de25_clkmux4` has no off state, so it is listed for the lint's rule (U) but not used;
  `sat_clkmux4.sv` gates each input on its own falling edge.

## Memory

| Memory | Size | DE10 single | Here |
|---|---|---|---|
| VDP2 VRAM | 512 KB | SDRAM | on-board SDRAM, chip 0 |
| Sound RAM | 512 KB | SDRAM | on-board SDRAM, chip 1 |
| Work RAM-H | 1 MB | HPS DDR3, 4 lines of 32 bytes, first 4 KB in M10K | fabric LPDDR4, 16 KB 4-way cache, one line ahead, first 4 KB in M20K |
| Work RAM-L, BIOS, backup RAM | 1.6 MB | HPS DDR3, one line | fabric LPDDR4, two lines, the second fetched ahead |
| VDP1 VRAM | 512 KB | HPS DDR3, one burst buffer | fabric LPDDR4, two, the next sprite line fetched ahead |
| VDP1 framebuffers | 2 x 256 KB | M10K, the right edge in DDR3 | M20K, the right edge in the fabric LPDDR4 |
| CD block RAM, cartridge | 512 KB, to 64 MB | HPS DDR3, one line | fabric LPDDR4, two lines |
| CD sector ring | 16 KB | HPS DDR3 | HPS LPDDR4 at 0x31000000, where Main writes it |

**The SDRAM controller** (`de25/rtl/sdram1_a5.sv`). Upstream's `rtl/sdram1.sv` breaks three limits of the board's 1.8 V
chips [S]: tRP 1 clock (8.7 ns of 18) for a read then a write in one bank, tRRD 1 clock (8.7 of 12), tRFC 6 clocks (52
of 80). VDP2 puts its addresses out at one dot and takes the words two dots later, so there is room: each of its four
reads has a bank of its own and a burst of two, sound has the second chip, and refresh is a read of a used row in a dot
nobody wants. Every word is ready at the dot upstream's gives it.

**The SDRAM's read window.** The round trip (SDRAM_CLK out, the board, DQ in) must be over T - phase - tOH, so that
the first word still holds, and under 2T - phase - tAC. From the chip's limits alone, tOH 2.5 and tAC 5.5 ns [C]:

| Rate | Phase, ps | Round trip over | and under |
|---|---|---|---|
| PAL 352 | 6,000 | 0.3 ns | 6.1 ns |
| PAL 320 | 6,000 | 0.9 | 7.2 |
| NTSC 320 | 6,000 | 0.8 | 7.1 |
| **NTSC 352** | 4,365 (inverted) | **1.9** | 7.6 |

The bench passes at 1.9, 2.2, 3.5 and 5.4 ns [S]. The one comparable fit, Minimig's at 107 MHz, has about 2.1 ns before
the board's traces, with the I/O cell's hold in it [C]. So **NTSC 352 has about 0.3 ns in the worst case**, the others over
1 ns. Real parts hold longer than 2.5 ns, as the clean board sweeps of other cores show. If the first fit's
`report_datasheet` or the sweep says otherwise, about 0.7 ns of input delay on `SDRAM_DQ` is the next step: it takes that
much from the upper limits, which have it to spare. No phase sweep of this core on a board exists.

**The DDR clients** (`de25/rtl/ddram_a5.sv`, `sat_ramh_cache.sv`) keep upstream's ports and addresses. The port is the
framework's low-latency one; commands take effect in order, which is what keeps the clients coherent.

## Files

`de25/files_de25.qip` is `files.qip` flattened. Replaced: `rtl/bram.vhd` and `rtl/mlab.vhd` by `de25/rtl/ram_a5.vhd`;
the Cyclone V RAMs inside the other files by `de25/rtl/sat_ram_a5.sv`; `rtl/sdram1.sv` and `rtl/ddram.sv` by
`de25/rtl/sdram1_a5.sv` and `ddram_a5.sv`; the PLL and `pll_cfg` by `de25/rtl/pll.sv`; both SDC files by
`Saturn_DE25.sdc`. `files_ds_de25.qip`, the
dual revision's, has `ddram_ds_a5.sv` in the place of `ddram_a5.sv`, and `sdram2_a5.sv`. Left out, because only the ST-V or upstream's dual build uses them: `rtl/Saturn/STV/`,
`rtl/Saturn/SMPC_HLE.sv`, `rtl/ADSP*`, `rtl/jtframe_resync.v`, `rtl/sdram2.sv`. `rtl/FX68K` is on the qsf's
`SEARCH_PATH`: `fx68k.sv` names its two microcode files without a directory, and Quartus Prime Pro would build both
ROMs empty with no error.

## Block RAM

33 RAM and FIFO sites went from Cyclone V blocks to `sat_syncram`, `sat_dpram` and `sat_scfifo`, which keep the original
parameters. ROMs and RAMs with a start file stay Altera's `altera_syncram`; the rest is inferred. RAMs of up to 32
words and 20 bits go to MLAB. A true dual-port RAM with byte enables is one memory a byte, since Quartus infers no other.

## Design

**`sdram1_a5.sv`.** A dot is 16 `clk_ram`; slot 0 is VDP2's DOT_CE_R, VDP2 puts its addresses out at 8 and takes the words
at slot 0 two dots later. Every row is closed by auto precharge; bursts of two, CAS latency 3, data 4 and 5 clocks on.

| Dot | ACTIVE at | READ or WRITE at |
|---|---|---|
| reads A0 A1 B0 B1 | 10 12 14 16 | read 13 15 17 19 |
| a write, and the other side's reads | 10 (written), 12 14 | write 15 16 17 18, read 19 21 |
| sound, on chip 1 | 22 | read 25 or write 27 |

Slots over 15 are in the next dot. A sound word that comes before the machine asks again waits, so that a stopped
`clk_sys` loses none.

**`ddram_a5.sv`.** Byte offsets in DDRAM2 are upstream's from 0x30000000: 0x0000000 BIOS, backup RAM and RAM-L, 0x0300000
RAM-H, 0x0400000 VDP1 VRAM, 0x0480000 the rest of VDP1's framebuffers, 0x0800000 CD block RAM, 0x4000000 cartridge. The
CD sector ring is in DDRAM at 0x31000000. Upstream serves one request at a time; here up to eight are on their way.

**`sat_ramh_cache.sv`.** A request rises on a `clk_sys` edge T0. Busy must be right before T0 + 2 `clk_ram`, and so must a
hit's data; the later beats of a burst look at no wait, so each 16-byte half is whole before its first word is shown.

## Accuracy

One operation in ns, upstream's block and this one under the same traffic (`tb/de25/sat_ddr.sh`) [S]. "Model" is the
framework's `ddr_ll` before a model of the memory controller; the model reads 4 % slow against the board (241 ns where
232 were measured). "Fixed" is a memory at exactly the measured mean. The truth should lie between them. The DE10's
column is a memory at its measured mean, 172 ns to the last of four words.

| Traffic | DE10 single | DE25, model | DE25, fixed |
|---|---|---|---|
| RAM-H, a stream of 16-byte bursts | 387.1 | 299.6 | 299.6 |
| RAM-H, a stream of longwords | 92.4 | 70.5 | 70.5 |
| RAM-H, a loop over 8 KB / 32 KB, bursts | 316.5 / 316.5 | 237.8 / 228.9 | 237.4 / 228.9 |
| RAM-H, a copy | 162.7 | 140.7 | 140.7 |
| RAM-H, three streams in turn | 92.8 | 91.8 | 80.8 |
| RAM-H in a mix with every other client | 284.4 | 238.8 | 218.0 |
| **RAM-H, bursts at random** | 404.0 | **458.2 (+13 %)** | **444.9 (+10 %)** |
| RAM-L, CD RAM, cartridge, a stream of words | 64.4 | 52.9 | 52.9 |
| **RAM-L, words at random** | 238.9 | **314.1 (+31 %)** | **299.7 (+25 %)** |
| VDP1, sprite lines of 16 / 64 pixels, 16 colours | 422.0 / 1082.1 | 266.2 / 898.0 | 265.0 / 897.9 |
| VDP1, sprite lines of 64 pixels, 256 colours / RGB | 1960.9 / 3719.5 | 1743.3 / 3432.3 | 1743.1 / 3432.1 |
| **VDP1, a command table not next in line** | 1029.8 | **1073.4 (+4 %)** | **1062.2 (+3 %)** |

So the board is quicker wherever an access follows another, and later by one memory latency's difference (60 to 75 ns;
about 40 for a table) where none does. The bus controller applies the console's own timing first, so a hit is never
faster than a console. No fixed latency is promised by either DDR, and no trace of a real game's accesses exists to
weigh the three slower rows. **If "never less accurate" is read access by access, those rows are a blocker; read as the
speed of a program, they are not expected to matter.** The way out is the dual-SDRAM revision below, for those who have
the module.

## Macros (`Saturn_DE25.qsf`)

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW` | the board and its link to Main |
| `MISTER_LW_PAD` | the pads without the serial link's delay |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=5` | menu, BIOS and cartridge loads in bulk; the gap gives `ioctl_wait` its time |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; the trim of the HDMI clock alone (route A) |
| `MISTER_DE25_DDRAM2`, `_LL`, `_FAST`, `_AP` | the fabric LPDDR4 at the lowest latency the framework has |
| `MISTER_DISABLE_ADAPTIVE`, `MISTER_DISABLE_ALSA` | `Saturn.qsf`'s own |
| `MISTER_DISABLE_YC`, `MISTER_DISABLE_VGA_SCALER` | the board has no analog output |

Not set: `LIGHT_SATURN`, which `Saturn.qsf` sets. All it does is mask bit 2 of VDP2's TVMD, so that the 31 kHz "exclusive monitor" modes
cannot be chosen, and it saves 44 ALUTs. The dual build has the modes with the same VRAM controller, so this one has them too; `MISTER_DUAL_SDRAM` (`Saturn_DS_DE25.qsf` has it), `MISTER_DE25_DDRAM2_SELF_HOLD` (the default shell holds the core until the
LPDDR4 has calibrated, and a load waits through `ioctl_wait`), the sector lane (backup RAM saves are small),
`ALLOW_POWER_UP_DONT_CARE` (`Saturn.qsf` sets it ON; here it is OFF). "Pad 1 SNAC" is compiled out and hidden: there
is no user port. The DE10 revision this follows is `Saturn.qsf`: two of its three macros are above, and its two SDC files, from
`files.qip`, are in `Saturn_DE25.sdc`.

## The dual-SDRAM revision (`Saturn_DS_DE25`)

**An option, for a board with MiSTer's 3.3 V SDRAM module on the GPIO 1 header (JP2) and `SW[3]` up**; `Saturn_DE25` stays the
build for every board. It follows `Saturn_DS.qsf`: no `LIGHT_SATURN`, console timing on work RAM-H (`RAMH_SLOW` 0, the SCU's
burst rules), no "Timing" line. **Fits, meets timing and runs on a board ("On the board").** Build: `de25/tools/build.sh Saturn_DS_DE25`.

The first synthesis (Quartus Prime Pro 26.3, 2026-12-24) estimated **51,102 ALMs, 109 % of 46,800**, 65,933 registers, 3.95 Mbit of block
memory, 64 DSP blocks (51 after merging) and 8 IOPLLs. "Making it smaller" has what became of it. ALUTs, of 77,876: the machine 51,181 (SH-2s 9,059 and
8,971, VDP2 9,721, SH-1 5,026, SCSP 4,406, VDP1 4,361, SCU 4,060, 68000 3,182), the shell about 19,000.

| Memory | Upstream's dual build | Here |
|---|---|---|
| VDP2 VRAM, sound RAM | SDRAM | on-board SDRAM, as in the single revision |
| Work RAM-H | second SDRAM | the module, banks 0 and 1: upstream's timing clock for clock |
| Work RAM-L, BIOS, backup RAM, CD block RAM, cartridge, VDP1 VRAM, the framebuffers' edge | HPS DDR3 | the module, banks 2 and 3 |
| CD sector ring | HPS DDR3 | HPS LPDDR4: Main writes it there |

So the fabric LPDDR4, its port, the 16 KB work RAM cache and all fetching ahead are gone, and every memory the CPUs and VDP1
use has a latency that is known. Only chip 1 of the module is used (16 MB), so any size of module will do.

**`sdram2_a5.sv`.** Upstream's `rtl/sdram2.sv` leaves most command and data slots free. t is `clk_ram` since the request, which
always comes at the first of the two clocks of a `clk_sys`:

| | Commands |
|---|---|
| RAM-H read | ACTIVE 0, READ 3 5 7 9, as upstream; the line ahead of a burst has its ACTIVE one clock later (tRP), which nobody sees |
| RAM-H write | waits 8 clocks in registers, then ACTIVE 8, WRITE 11 12, which closes the row. Upstream has 0, 3 4. Its wait is upstream's |
| RAM-H read 8 clocks after a write | ACTIVE 0 as any read. The write goes after it, and its bytes replace the chip's in the line read |
| The console's refresh | its pulses come in pairs, 8 clocks apart, and nobody asks before 8 more. ACTIVE 2, PRECHARGE 7 after the first of a pair, of the next of 1024 rows; left out while a write waits or a bank is not ready. Without pulses the controller refreshes by itself ("Refresh") |
| Banks 2 and 3 | ACTIVE at even clocks, READ at odd ones, WRITE anywhere free. So their data never meets RAM-H's, and RAM-H never waits |

- The registers alone choose a clock's command. Of the machine's signals only the read acts in its own clock, as the last selector before the
  pins' registers: whether it may is a register too (`hr_k`), since nothing starts in a second clock. A choice it overrules is made again.
- `SDRAM2_DQ`'s output enable is the registers' choice alone. If a read overrules a WRITE of banks 2 or 3, its word is on the lines for that
  clock, without a command. No read data can be there then: a WRITE is chosen only when no READ was given for five clocks.
- Each line read is compared with the waiting write, the lines ahead of a burst too. So a burst need not wait for the write.
- Banks 2 and 3 take turns every 16 bytes. A client gets a line of 32 bytes as two reads, the longword asked for first.
- They are refreshed by ACTIVE and PRECHARGE, a pair of rows every 1024 clocks: all 6144 in 59 ms at the slowest rate.
- A flipped sprite reads its line from the end. Once VDP1 does that, the rest of the burst comes from the end down.
- Why a write waits: see "Requests 8 clocks apart" below.

**Requests 8 clocks apart.** The SH-2's bus controller takes the next request at the end of a write, 8 `clk_ram` after its start, or after
two more cycles, at 16, if a flag says that both are in one bank (`SDRAM_INSERT_NOP`, `BSC.sv`). For the CPU's DMA controller the flag is assigned
with `<=` and tested in the same clock, so the test sees the request before. After a read, a write and a read in one bank, the second read
therefore comes at 8. Up to 84e94e7 `sdram2_a5.sv` kept a write's row open and took 12 as the least. At 8 it sent ACTIVE to the open bank,
PRECHARGE one clock later, and four READs to a closed bank: nobody drove the bus, and the line got what was left on it. `sat_core_mix.py` shows
it (684 chip errors in its first 80 ms), and so does `sat_ddr_tb.sv` since `h_tight`.
Upstream manages 8: its write is ACTIVE 0, WRITE 3 4 and closes its row itself, four clocks before the next ACTIVE, the least there can be. Here
a write's ACTIVE comes at 1 at the earliest, so it cannot be over by 8. Hence the read goes first, at upstream's clock, and the write after it.
A read 9 to 15 clocks after a write into RAM-H would have to wait longer than upstream's. `BSC.sv` cannot ask then, and `sat_core.sh` fails if any master does.
If one did, `stall` ("Refresh") would hold it.

**Refresh.** A row is refreshed by opening and closing it, so only the rows in use count. All must come round in 64 ms:

| Memory | Rows | By whom | Longest round, by design |
|---|---|---|---|
| VDP2 VRAM, on-board SDRAM, both revisions | 64 in each of 4 banks | `sdram1_a5.sv`'s timer, in a dot VDP2 leaves free. In every line VDP2's own refresh slot is 5 dots without a fetch or a CPU write; one in 5 lines is enough | 20 ms |
| Sound RAM, on-board SDRAM, both | 64 in each of 4 banks | the same; the SCSP starts at most 5.6 million accesses a second in at least 6.7 million places | 20 ms |
| Module, banks 2 and 3 | 6144 in each | `sdram2_a5.sv`'s timer; before every client once four are owed | 59 ms |
| Module, banks 0 and 1, work RAM-H | 512 in each | the console's pulses, and `sdram2_a5.sv`'s timer when they stay out | 59 ms |

In a reset and during a load nobody asks, and the timers go on. At a change of the rate the clocks stop for about 10 us, and what is owed stays owed.
The console's pulses alone are no guarantee: the SH-2 sends none while the SCU has the bus or its DMA controller locks it, the SCU sends a pair every 256
longwords, however long they take, and nobody sends any in a reset. So 4096 clocks after the last refresh of work RAM-H the controller puts one behind
the next read, where nobody can ask for 10 clocks, and after 6144 into any free place. Only the last kind can make a read wait, 8 clocks at most, and only
after 55 us without a pulse or a read. The SH-2 does not look at `WAIT_N` in this area (`AREA_TIMIMG`): `stall`, a register, holds its bus
controller in `TRCAS` until the data of a read that began late is due. Counter and decision are registers a clock ahead, out of the paths of "Figures".
In VDP2's modes for a 31 kHz monitor (`HRES[2]`) its slot does not come: upstream's `H_CNT` counts in twos there and misses the slot's odd start. What a
frame leaves owed, 55 rows of the 64 the counter holds, then comes in the vertical blank, where VDP2 fetches nothing: 37 ms at most, unless the CPUs
or a DMA write to the same side in every dot of the blank. Read from the code, not simulated.

**The module's clock** is `clk_ram` inverted at every rate by a DDR register in its pin (`de25_sdram2_clk`), and costs no PLL
output and no selector. The measured window (`max(2.0, T-7.0)` to `min(T-0.3, 2T-8.1)` ns, clean at half a period
from 80 to 167 MHz) [M] [C]:

| Rate | Period | Phase | Window |
|---|---|---|---|
| NTSC 352 | 8.73 ns | 4.37 | 2.0 to 8.4 |
| PAL 352 | 8.79 | 4.40 | 2.0 to 8.5 |
| NTSC 320 | 9.30 | 4.65 | 2.3 to 9.0 |
| PAL 320 | 9.37 | 4.68 | 2.4 to 9.1 |

With every register in its pin and the input delay of `de25/de25_sdram2_pins.tcl`, the fits met these limits at all four rates [M].
`Saturn_DS_DE25.sdc` times the pins at each rate against the module's limits. **A fit that misses timing on `SDRAM2_*` must not be loaded.**

**Without a module.** `SW[3]` down: every pin is released and `LED[7]` blinks. In both cases, and with the switch up and nothing on
JP2, a test after the initialisation (16 words, every data line both ways) fails, the machine stays in reset, uploads are taken so that Main
does not hang, and Main shows "No SDRAM module on JP2 ..." every nine seconds. Turning the switch off while a game runs
stops the machine until the core is loaded again, since the memory's contents are gone.

The note says what the test read (`why` of `sdram2`, kept from the first failure on). Only chip 1 is tested, because only chip 1 is used:

| Note | Test |
|---|---|
| "No SDRAM module on JP2 ..." | not one 0 in DQ[14:0]: nobody drives the lines (pull-ups, or the charge of the last word written, `7FFF`), or the switch was turned off |
| "JP2 SDRAM: DQ0-7 wrong", "DQ8-15 wrong" | something answers, and the errors are in one byte: its lines, or its mask, A11 or A12 |
| "JP2 SDRAM: DQ0-15 wrong" | something answers, errors in both bytes: the clock, a command or an address line |
| "JP2 SDRAM: test did not end" | the initialisation or the test hangs |

**On the board, 2026-12-30.** Revision d257a3d, seed 3, all timing met, module on JP2, switch up: "No SDRAM module on JP2", twice [M]. A memory
test core with its own clock output passed on the same module and header, both chips, 27 times without an error [M]. Cause: the DDR cell that makes
`SDRAM2_CLK` had its two halves swapped, so the module had `clk_ram` itself, not its inverse. Commands then change
0.6 ns after the module's edge in the fit's slow model [M], where the chip wants them held for 0.8, and the data comes half a period late:
4.4 ns past the intended phase, outside the window above. Nothing showed it. The SDC states the inversion, and the benches had `~clk` in place of
the cell. Now the cell is wired as `docs/DE25.md` has it, the benches run a model of it, and `sat_ds.sh`'s `clock_0deg` plants the old wiring:
the strict chip reports it at the first commands. With the repair (4be3b0a and 84e94e7) the module answers and Virtua Fighter 2 starts [M],
but its hi-res pictures had wrong words, others at each load [M]; "Requests 8 clocks apart" is a fault of that text which fits them.
With its repair and "Refresh" (d2fd02f, seed 1), the same board and module, three starts, seven minutes in all [M]: no note; Virtua Fighter 2, Panzer Dragoon II Zwei and
The Legend of Oasis start and run their introductions and demos. Virtua Fighter 2's logo and title, at the start and again two minutes on, are the single
revision's in every pixel; before, 64 to 143,000 of them differed. The lines through its moving fighters are the two fields of an interlaced picture: in one
scene that both runs caught, 130 dots in a thousand with either revision. Not checked: sound, speed, controls, saves, a change of region, an hour's play, other modules.

### Accuracy, four ways

One operation in ns, `clk_ram` 113.75 MHz [S]. DE10 columns: upstream's own blocks, its DDR3 at the measured mean. "DE25 single" is
the memory with one fixed latency, its good case (the model's figures are in "Accuracy"). The yardstick for the last column is the second. In the mix every client
asks at once; the mixes of the single and the dual columns differ, so compare them in pairs.

| Traffic | DE10 single | DE10 dual | DE25 single | DE25 dual |
|---|---|---|---|---|
| RAM-H, a stream of 16-byte bursts | 386.8 | 369.3 | 300.2 | 369.3 |
| **RAM-H, bursts at random** | 404.4 | 298.9 | 453.8 | 298.9 |
| RAM-H in a mix with every other client | 289.3 | 950.6 | 220.0 | 950.6 |
| RAM-L, a stream of words | 64.2 | 64.2 | 53.1 | 59.3 |
| **RAM-L, words at random** | 238.2 | 238.2 | 298.2 | 175.6 |
| RAM-L, writes at random, no pause | 52.8 | 52.8 | 52.8 | 54.2 |
| CD RAM, words at random | 238.4 | 238.1 | 299.5 | 175.0 |
| cartridge, words at random | 238.4 | 238.4 | 299.3 | 187.4 |
| VDP1, sprite line of 16 pixels, 16 colours | 422.0 | 422.0 | 265.9 | 351.7 |
| VDP1, sprite line of 64 pixels, 16 colours | 1081.9 | 1083.5 | 898.9 | 985.2 |
| VDP1, 64 pixels, 256 colours | 1963.1 | 1963.1 | 1745.0 | 1828.7 |
| VDP1, 64 pixels, RGB, flipped | 3719.4 | 3718.7 | 3434.9 | 3675.1 |
| VDP1, 320 pixels, RGB | 17788.7 | 17788.0 | 17150.7 | 17021.3 |
| VDP1, 64 pixels, 16 colours, RAM-H busy | 1128.7 | 1082.6 | 898.9 | 985.4 |
| **VDP1, a command table not next in line** | 1030.6 | 1030.2 | 1062.1 | 932.0 |
| Framebuffer edge, words at random | 239.0 | 237.8 | 298.9 | 176.2 |

- RAM-H is the same by construction: the bench runs upstream's controller beside this one, and the two waits are compared on
  every clock, under every other client's traffic. The first two columns differ since the dual build has the console's timing.
- **No row of the dual revision is slower than on a DE10 dual build, but one: words written to random RAM-L addresses with no pause,
  54.2 against 52.8 ns.** The machine cannot ask that fast: the bus controller and the A-bus put more clocks between two writes.
- These are means over a refresh. A read of banks 2 and 3 can meet one and wait about 16 clocks more (0.15 us), 1.5 % of the time. DDR3 does the same.

### Size

Counted the same way for both: the single revision's estimate ("Size") with its own blocks in place of upstream's, both from one
Yosys run (0.75 ALM a 6-input table, 10 ALMs a 20-bit MLAB) [E].

| | Single | Dual |
|---|---|---|
| The machine without its DDR clients, shell without `DDRAM2` | 41,900 to 45,200 | the same |
| DDR clients, RAM-H cache; or `ddram_ds_a5.sv` and `sdram2_a5.sv` | 2,270 | 2,360 |
| `DDRAM2` port (1,930 measured for the plain one; `_LL` up to 900 more) | 1,930 to 2,800 | 0 |
| Second bus in the shell | 0 | about 100 |
| **ALMs of 46,800** | **46,100 to 50,300 (98 to 107 %)** | **44,400 to 47,700 (95 to 102 %)** |
| **M20K of 358** | **about 355** | **about 342** |

So it saves about 1,700 to 2,600 ALMs, all of it the LPDDR4 port, and 13 M20K. That is a better chance to fit, not a promise.
`LIGHT_SATURN` is no lever: it saves 44 ALUTs (measured). "Making it smaller" has the figures since.

### Checks

`tb/de25/sat_ds.sh` (everything above, two round trips, the clock switch, resets, the refresh of every row, the switch, the notes, 25 planted
faults, one of them the whole file of 84e94e7, which needs the git history), `SAT_REV=Saturn_DS_DE25` before `sat_core.sh` and `saturn_elab.sh`, `DE25_PROJECT=Saturn_DS_DE25` before `lint-a5.sh`,
`port-check.py --pre Saturn_DS_DE25`, the same `sat_core.sh` with `SAT_MIX=1`, 2 and so on for the random traffic,
`SAT_RF=1` besides for a refresh of work RAM-H forced every 64 clocks or so (`SAT_RF=2`, the same without `stall`, must fail), and `tb/de25/sdram2.sh` in the Template.

### Not proven

1. That no other game shows a fault: three games ran, for two to three minutes each.
2. Only the module's first chip is used. A memory test found it clean at 6 mA and the second one not.
3. `sat_core_mix.py` is random traffic of both CPUs, their DMA controller and the SCU, not a game's. The chip's rules, each word a CPU or the SCU
   takes from work RAM and each word VDP2 takes are checked in it: at 8a7dc5d seeds 1 to 6, with the shorter paths of "Figures" seeds 1, 2 and 7, both clock rates,
   24 rounds each, no error [S]. The refresh of work RAM-H took 15 to 18 ms for its 1024 rows there; 64 are allowed.
   With the refresh of "Refresh", seeds 1, 2 and 8: no error; the longest gap 6161 clocks; 630 to 990 refreshes a run had to come, and at most 2 of
   some 450,000 reads waited for one. The first text of it let those 2 take wrong data (seed 1): `stall` is the repair. Forced all the time (`SAT_RF=1`,
   seed 3), 9292 reads waited, none was wrong [S]. The age of every row in use of the on-board SDRAM was 19.6 ms at most, of the module's banks 2 and 3 58.6 ms.
4. No run holds the machine in reset for long, or stops all pulses for longer than these programs do.

### Board test

Power the board off and on after an image with the wrong clock: the module's chip 2 can stay faulty until then. First the 16-word
test alone: no note on the screen with the module and the switch up, the note without. Then "Board test plan" as for the
single revision, side by side with a DE10 dual build; watch RAM-H-heavy games over a rate change.

## Transfers with Main

What each transfer takes today, read in stock Main's Saturn support, and what a faster tier would give. ALMs are the framework's figures for the tier,
[E] unless marked; the link's word is about 2.8 us on this board [C].

| Transfer | Today | A faster way | Gain |
|---|---|---|---|
| BIOS (512 KB), cartridge ROM | `MISTER_OCRAM_FIO`, on; 110 to 150 ALMs | `_FIO_RING=13`: M20K-free, but its ring is the sector and disk lanes' | a second or less a load. Left at the default, so that a save lane stays possible |
| CD sectors and CD audio | Main writes each 2,352-byte sector into the HPS LPDDR4 itself (four places at `0x31000000`), then a 2-byte download (index 8) as the bell | an OCRAM lane | none: see below |
| Boot header, mount notice | downloads of 256 bytes and less (indexes 12 and 4) | none needed | none |
| Drive commands and status | the link, six words each way, once in 6.6 to 16.7 ms | LW or OCRAM events; no Main serves either for this | none that a game sees: about 35 us of 6.6 ms |
| Table of contents | stays in Main, which answers the drive's commands from it | - | - |
| Internal backup RAM, 64 KB | `sd_*` slot 1 on the link: 128 blocks, about 92 ms [C] | `MISTER_OCRAM_SECTOR_SLOT`, or the disk lane | a few ms |
| Cartridge backup RAM, to 1.1 MB | the same slot: about 1.5 s [C] | the same | to about 0.1 s |
| Save states | the core has none | - | - |
| Menu rows | `MISTER_OCRAM_OSD`, on; 60 to 80 ALMs | - | - |
| Pads | `MISTER_LW_PAD`, on; 150 to 185 ALMs, one M20K | - | - |
| Mouse, keyboard, clock setting, menu settings | the link | `LW_EVT`, 104 to 183 ALMs; no Main uses it | none now |

Measured in the last fit: the mailbox's master 246 ALMs, its receiver 282, its bridge 62, the link 312, the LW window 141 and one M20K.

**A CD lane is not worth asking for.** Double speed is 150 sectors a second, 353 KB/s, and a sector is due every 6.7 ms. Main's own store into the
LPDDR4 needs a small part of that, the ring holds four sectors (27 ms), and the CD block reads a sector out at its own pace. The bell costs
some tens of microseconds. An OCRAM lane would carry the same bytes no sooner, through a smaller buffer.

**The disk lane** (`MISTER_OCRAM_DISK`, a local branch of the framework; no released Main serves it) is for block slots, so here only for saves. It would
need: slot 1 bound to it, Main's support for that, `ddram_ds_a5.sv`'s backup client to follow `sd_buff_dout` at the lane's pace, `FIO_RING`
left at its default, and 550 ALMs with two slots (700 with all). For 1.4 s on a cartridge save that is a poor trade while the LABs are full.
`MISTER_OCRAM_SECTOR_SLOT` does the same for less, should the owner want it. No fallback has been taken out.

## ST-V: not ported, a plan

Upstream releases a second image from `STV.qsf` (`STV_BUILD`, `LIGHT_SATURN`). It is an open item and the owner's decision,
not a limit of the board or of the framework: this core drives the HPS's `DDRAM` port itself and can read any address there.
What an `STV_DE25` revision needs:

1. Memory. Main writes the BIOS straight to 0x30000000 of the HPS's DDR. Copy it into the fabric LPDDR4 once, before the
   machine leaves reset, by a small state machine beside the CD ring's client; reading it in place would cost 387 ns or more
   an access [M]. Find out first from the MRA files which other regions (cartridge 0x34000000, EEPROM 0x32000000, RAX ROM
   0x36000000) arrive the same way. The CD ring and CD RAM clients go away.
2. Two more clients in `ddram_a5.sv`, EEPROM and RAX, and their cases in `sat_ddr.sh`.
3. `rtl/Saturn/STV/`, `rtl/Saturn/SMPC_HLE.sv` and `rtl/ADSP*` through the Quartus Prime Pro sweep, their RAMs converted;
   the declarations that moved in `Saturn.sv` checked under `STV_BUILD`.
4. A second qsf, qip and disposition, the ST-V save (index 4), and every check with `STV_BUILD` on.

Do it after the first Saturn build: it has the same clocks, memories and size question.

## The framework's known faults (audit of 2026-12-24)

| Item | Here |
|---|---|
| C13, `ddr_ll` holds BUSY during a long read | Does not hit this port. `ddram_a5.sv` takes data on `DDRAM2_DOUT_READY` alone and looks at BUSY for commands only. The audit read upstream's `rtl/ddram.sv`, which this build does not use. |
| C15, LBA must hold from request to acknowledge | Checked: backup RAM's `sd_lba` and direction change only after the acknowledge has fallen, and the slot is on the serial link. |
| C28, `de25_ddram_split` hides words after a reset | Does not apply: the split is not used. |
| C12, a reset at the wrong moment stops the OCRAM feeder | Applies to BIOS and cartridge loads (`MISTER_OCRAM_FIO`). Needs the framework's fix. |
| C25, `ddr_ll` may refuse a write after 16 later reads | Could apply (`_LL`); needs the memory to refuse writes for two round trips. Needs the framework's fix. |
| C26, more than 16 host words while `clk_sys` stands | `clk_sys` stands for about 8 us at a rate change. The link's queue holds 16 words and drops the next. Read `PAIR_STAT` (its overflow bit) after a session that changes rates. |
| P1, a glitch on `clk_sys` spoils a link word | The selector starts and stops each clock while it is low (`sat_clksw.sh`: no short pulse, planted faults seen). |
| C20, clocks made by a core's SDC | None: `Saturn_DE25.sdc` only groups the IOPLLs' clocks. |
| C1, C2, C5, C19, the build script | They concern the first build: read the timing verdict, the SDC messages, the SDRAM pins' I/O registers and Warning 16754 by hand until they are fixed. |
| C4, `port-check` does not read the DE10 qsf | Done by hand, "Macros" above. |
| C8 to C11, C23, C32, picture, LEDs, palette | Common to every core; no part of this port. |
| C7, C14, C21, C22, C24 | Not used: no `arcade_video`, `screen_rotate`, `sd_card`, ADC or UART. |

## Size

From a DE10 single-SDRAM fit that also held a 431-ALM test shim (41,550 of 41,910 ALMs, 547 M10K, 60 DSP [M]) and the
DE25/DE10 ratios of the PSX, N64 and Minimig ports (0.94 to 1.00) [E]:

| | Estimate | Chip |
|---|---|---|
| ALMs | 45,500 to 48,800 | 46,800 |
| M20K | about 355 | 358 |
| DSP | 60 | 188 |
| IOPLL | shell 3, LPDDR4 1, core 4 | 11 |

M20K: framebuffers 176, SH-1 ROM 32, shell and LPDDR4 port 82, sound 23, work RAM cache and its 4 KB about 12, other
clients about 8, SH-2 caches 8, SCU 5, 68000 3, VDP2 4, others 7.

**Read the ALM row as the good case.** SNES came out at a ratio of 1.18, and at that ratio this core does not fit at
all. Four things are not in the figure, and each adds: the work RAM cache, the clients' ahead-fetching, the four-rate
switch, and what `ddr_ll` costs over the plain port. So the first Quartus run is a synthesis and fit probe. The levers,
in order: `MISTER_DISABLE_DOWNSCALE`, `MISTER_DOWNSCALE_NN` (both commented in the qsf), `CONF_STR` in block RAM, a
smaller work RAM cache. None removes a feature of the machine. `clk_ram` missed timing on the DE10 too: -0.735 ns in
the single build, -1.145 ns in the dual one [M].

## Making it smaller

The first fit of `Saturn_DS_DE25` needed 53,768 of 46,800 ALMs. Each change here is under `MISTER_DE25` and keeps every output on
every clock.

### Memories that Quartus had made of registers

`sat_dpram` declared its array inside a generate loop. Quartus Prime Pro takes no RAM from such a place
(`VERILOG_ALLOW_RAM_INFERRED_IN_GENERATE_LOOP` is off). It found some of them again later, without their
`no_rw_check`, and made the others of registers (warnings 24257 and 24136, no error). That was the tags, valid bits and LRU of
both SH-2 caches, the register files of all three SH CPUs, the SCSP's two stacks and the SMPC's memories. The array is now in a module
of its own, `sat_a5_mlab`.

| | |
|---|---|
| Read | asynchronous, as before |
| Read of the word being written | the old word until the clock edge, the new one after it, as in the original's MLAB. For Quartus the module names `altdpram` with the original's `CONSTRAINED_DONT_CARE`: a RAM inferred with `no_rw_check` works the same but the timing analyser has no path from its write to a read in the next clock (seen in a small project; `MLAB_ADD_TIMING_CONSTRAINTS_FOR_MIXED_PORT_FEED_THROUGH_MODE_SETTING_DONT_CARE` does not add it in 26.3) |
| At power-up | all 0, as the Cyclone V MLAB is; the RAM bench checks the simulation form, for the chip it is Quartus's documented default |
| 64 words | two of 32 and a selector (the original's was the same inside `altdpram`) |
| `sdram2_a5`'s `h_buf` | two of 8 words by 16 bits, a write enable each |

### Logic

"Proven" is an equivalence proof of the old text against the new one, from any reachable state, all inputs free unless a
row says otherwise; planted faults in the new text were found each time.

| Where | Change | Shown by |
|---|---|---|
| `SH7604/CACHE.sv` | valid and dirty bits, five memories with one use, are "valid and not dirty". It was one register array `TAG_VALID`, and is now four bits beside the LRU's six in its two MLABs, each word cleared by the LRU's dirty bit: 256 fewer registers and about 465 fewer ALUTs a CPU [E, Yosys] | proven against the register form, every line and both LRU copies; planted faults found |
| `sdram2_a5.sv` | Up to 84e94e7, and gone with the row compare: nCAS no longer waits for the row compare: a request only cancels an ACTIVE or a PRECHARGE, whose nCAS is 1 as a NOP's | proven; a planted fault found; `sat_ds.sh` |
| `BSC.sv`, `sdram2_a5.sv` | the late half ("Figures"). The row compare that came with it is gone again: no write's row stays open | `BSC.sv`: proven, every register and output, with `RST_N` at 1; three planted faults break the proof. `sat_ds.sh`: the word put together is upstream's `dout` at the edge the bypass serves |
| `sat_ram_a5.sv` | the SCSP's small tables are in M20K, as upstream has them in M10K. They were in MLABs, which are LABs: about 21 LABs for 20 M20K [E] | the same RTL; `sat_ram.sh` |
| `SH7604/DIVU.sv` | the remainder moves left past a divisor that stands still: a 34-bit subtractor for a 65-bit one, 130 fewer registers, the same 39 steps | proven step by step, `EN` at 1 and `CE_R`, `CE_F` in turn, as this core drives them |
| `SH7604/MULT.sv` | the 33-bit accumulator's sum is read from the 64-bit one, whose low half is the same addition | proven |
| `VDP2.sv`, VRAM addresses | the nine fetches that go to all four banks share one selector and each bank keeps its own for the other six; the layers' counters have one incrementer each, not one a bank; two coefficient-table adders, not four | proven, register by register |
| `VDP2.sv`, priority | the sort of the six layers moves 3-bit layer numbers, and three selectors at the end take the 40-bit dots | proven, register by register |

One change is not for size: `SCU.sv` read `DMA_BUF[DMA_BUF_RPOS+1]` and so on, whose 32-bit index passes the end of eight entries. Quartus Prime Pro made such
an index wrong in another core. The index now has three bits, which is what the DE10's build does.

### Figures

`Saturn_DS_DE25`, Quartus 26.3, `OPTIMIZATION_MODE "AGGRESSIVE AREA"` and `OPTIMIZATION_TECHNIQUE AREA` (both revisions' qsf set them). [M] but the last column:

| | ALUTs | Registers | ALMs, the synthesis's estimate | ALMs, fitted |
|---|---|---|---|---|
| Before | 76,635 | 63,440 | 50,709 | 52,027, 5,242 LABs: failed |
| Memories, cache bits, divider, accumulator | 69,100 | 48,387 | 39,469 | not run |
| and VDP2 | 68,710 | 48,391 | 39,469 | not run; 43,000 to 44,500 [E] |

**Do not plan with 39,469.** Synthesis gives it for both netlists, although they are 390 ALUTs apart, and 39,525 for one 44 ALUTs smaller; both
repeat from an empty database. The [E] figure is the failed fit less the ALMs its changed parts had there; the fit's own ALMs
for each size of table give about 43,000.

The fit at revision a34904a, seed 3 [M]: **44,039 ALMs (94 %), 4,664 of 4,680 LABs, 287 M20K, 51 DSP, 8 IOPLLs.** The module's and the on-board SDRAM's pins met their limits
at every rate and corner. One failure: `clk_ram` at NTSC 352, -0.043 ns, from the SH-2's bus release to `sdram2|p_cmd[1]`, the nCAS bit above. Nine other
seeds of the same text missed by 0.12 to 0.66 ns (43,794 to 44,242 ALMs), always on one of two paths, each one `clk_ram` long:

| Path | Why it is long | Now |
|---|---|---|
| the module's data register `d0` to the SH-2s' `DAT_BUF` and `VEC_BUF`, and the SCU | the register is in the I/O cell and needs 4 ns to reach the logic; upstream's bypass gives the first longword's low half in the clock it arrives | `sdram2` hands that half over through a flop of `clk_sys` (`late`, `late_q`), and `BSC.sv` puts it into `DAT_BUF` after the edge: whoever reads `DAT_BUF` sees the same value in the same clock |
| the SH-2s' and the SCU's address and bus grant to the command register | bus selectors, then a ten-bit row compare, then the command | no compare any more: a write waits and opens its row itself ("Requests 8 clocks apart") |

At 8a7dc5d two seeds missed: 1 by 0.032 ns, from the SH-2's refresh counter to `sdram2|dq_oe`, and nothing else; 2 by 0.556 ns, from the SCU's
`CBUS_BURST` to `dq_oe` and `p_a` [M]. Both signals chose the command in the clock they came in. Now neither does, nor does a write's: the refresh
starts two clocks later from a register, the burst is not asked about, and the read has 2 to 4 levels to the pins' registers in place of 4 to 6 [Yosys, `sdram2` alone].
Apart from paths into the command registers, the least setup slack reported (ten paths a clock) in those two fits and the three of 84e94e7 was 0.32 ns, from the pins `SDRAM2_DQ` to `d0` [M].

`VEC_BUF`, the SCU and the open bus get the word without the late half. None of them takes a word at that edge: a vector fetch is no RAM-H cycle, and the
other two wait for `busy`, which is still 1. `sat_core.sh` fails if one ever does.

Five constraints of `Saturn_DE25.sdc` were not applied there. All five are false paths, so timing was judged with more paths, not fewer:

| Constraint | What became of the register | Now |
|---|---|---|
| to `sdram1\|q_s[0]`, `sdram2\|q_s[0]` | merged with `ddram\|q_s[0]`, whose constraint was applied (synthesis report) | the three memories' `q_s` are kept apart (`preserve, dont_merge`), so each line reaches its own |
| from `joystick_2`, `_3`, `_4` | removed: `Saturn.sv` reads pads 0 and 1 only | the three names are out of the list |

The module's own limits are in `de25/de25_sdram2.sdc` and were applied: at each of the four rates 16 paths from its data pins and 54 to its pins were timed.

Revision d257a3d, with the rows above done: seeds 1 to 5 all met timing; seed 3 has 43,171 ALMs (92 %), 307 M20K [M].

Levers left, each on the last row: `MISTER_DISABLE_DOWNSCALE` 451 ALUTs (the scaler can no longer shrink a picture larger than the output);
`CONF_STR_BRAM(1)` on `hps_io` 258 ALUTs for 3 M20K; `LIGHT_SATURN` 44.

## What Quartus Prime Pro refused

The DE10's Quartus builds these; Pro stops in elaboration, at one site of a module at a time. All are changed under the macro
and clock for clock the same.

| Error | Where | Change |
|---|---|---|
| 13361, a variable with `=` and `<=` in one block, read after both | VDP2 `RPxLCSD_PIPE`, `RPxKLCE_PIPE`, `BG_PIPE`, `RBG_PIPE`: stage 0 has `=`, and stage 1 takes the new value in the same clock | stage 1 takes it from the source, or from a variable of its own (`BG_NEW`, `RBG_NEW`); a plain `<=` on stage 0 alone would make stage 1 a dot late |
| 13361, `=` after `<=` | VDP2 `REGS.HCNT` and `REGS.VCNT`, SCSP `OP2.PHASE` | `<=`: no later statement of the block reads them, and other blocks read the register |
| 13224, an assignment above the asynchronous reset's test | SCSP `LEVEL` | assigned in the clocked branch, the only place that reads it |
| 25542, a register named `NULL` | VDP1's FIFO | `Q_NULL` |

35 more variables of the core have both kinds, in SH7034, SH7604, SCU, DCC and SCSP. Pro takes them (nothing reads them after
both), so they are upstream's text.

Proven the same: with every register matched by name, ABC finds each next value and each output of VDP2 and of SCSP to be the same
function in the old and the new text, and finds a difference with any of eight planted faults (a stage one clock late, a
register not written). The old text there has its `=` fields under names of their own, since yosys refuses the mix too; RAMs are black boxes whose every input counts, and `ENV_STEP`'s
`<=` in an `always_comb` is read as `=` on both sides. VDP1's change is a name only.

Verilator 5.053 does not simulate such a variable right: the `<=` writes back the whole array, so stage 0's `=` was lost.
The whole-core bench ran with VDP2 in that state until this change.

## Checks

Before the build, from the repository's root (Icarus Verilog, GHDL, slang, Verilator; no Quartus):

| Check | What it shows |
|---|---|
| `de25/tools/port-check.py --pre Saturn_DE25`, `de25/tools/lint-a5.sh --strict`, `tb/de25/static.sh` | the framework's own (`tb/static.sh` and `tb/offstate.sh` read the Template's own `Template.sv`) |
| `tb/de25/saturn_de10_same.sh` | without `MISTER_DE25` every core file is upstream's token stream, under every macro set, synthesis directives in comments included |
| `tb/de25/saturn_elab.sh` | `de25_top` with the whole core and the qsf's macros elaborates in a strict front end; an unknown module, port or implicit net fails |
| `tb/de25/sat_clksw.sh` | the rate switch: no short pulse, `clk_ram` and `clk_sys` in step, planted faults seen |
| `tb/de25/sat_ram.sh ALTERA_MF_V` | the RAM forms against Altera's model of the originals (`altera_mf.v` is not in this repository) |
| `tb/de25/sat_sdram.sh` | the SDRAM controller on a strict chip model over 20 rate changes; upstream's data and dots |
| `tb/de25/sat_ddr.sh` | the DDR clients against a reference, and the times above; the memory model against the board's measured means |
| `tb/de25/sat_core.sh` | the whole core on models of the board: the SMPC's own firmware starts it and changes its clock twice, and a small SH-2 program, with two SCU DMAs, writes and reads back work RAM-H and -L, VDP1's, VDP2's and the sound RAM at NTSC 320 and at NTSC 352. The SMPC runs at four times its clock there, to save time. No picture, sound, CD or 68000 program is judged |

## Risks

1. It may not fit, or not at speed. Nothing here says it does.
2. The three slower rows of "Accuracy".
3. No real program has run on this port: the whole-core bench touches the memories and the clocks, not the picture, the
   sound, the CD or a game's timing.
4. The SDRAM's capture phase at four rates is a calculation, and NTSC 352 has about 0.3 ns of worst-case read hold. The
   other cores' boards ran clean at 6,000 ps.
5. The PLL sites and the three selectors have not been through ipgen or a fit.
6. The RAM and declaration work is wide (33 RAM sites). An empty ROM or a RAM made of registers shows only in the
   synthesis RAM report: read it after the first build, the `SEARCH_PATH` line notwithstanding (`cdb105m.mif`,
   `smpc.mif`, `microrom.mem`, `nanorom.mem`).

## Framework requests

1. Four core rates as a supported set (tables, sites, selectors with an off state), or a core PLL that can be rewritten.
2. A DDR-cell form of `de25_sdram_clk`, or a third output at X121_Y31, so every rate has the same SDRAM phase
   (NTSC 352 has the inverted clock today).
3. `MISTER_DUAL_SDRAM` on the GPIO module: done, a flag of the common framework (Template's docs/DE25.md, "How to turn it on").
4. `lint-a5.sh`'s rule (U) should accept a third rate without `de25_clkmux4`.

## Upstream findings (not sent)

1. `rtl/sdram1.sv`: tRP of one clock on a read then a write in the same bank, tRRD of one, tRFC of 52 ns: out of
   specification for the usual modules too. In a dot that writes bank B while it reads A, `dout_b` loads the undriven bus.
2. `rtl/SH/SH7604/WDT.sv`: `translate_onn` twice for `translate_on`: the text after it is simulation-only to a strict
   reader. Corrected under the macro.
3. `rtl/Saturn/Saturn.sv` connects `.IVECF_N` twice on one instance. Dropped under the macro.
4. `Saturn.sv`, ST-V's download select: a 4-bit slice is compared with `6'b000000`. Harmless.
5. `rtl/Saturn/SCSP/SCSP.sv`: the simulation forms of two RAMs size themselves with `1**addr_width`, one word.
6. `rtl/ddram.sv`: VDP1's burst length ignores where in its 64 bits the first word lies, so a burst off a 4-word
   boundary can end early; and the work RAM-L line is not dropped when a save or a BIOS is loaded under it. Both are
   right in `de25/rtl/ddram_a5.sv`.
7. `rtl/SH/core/SH_pkg.sv`: static functions shared by three CPUs; made `automatic` under the macro.
8. `rtl/Saturn/VDP2/VDP2.sv`, NBG3's 16-colour cells: `NCNT[3][0] == 2'b11` compares one bit with 3 and is never true, so that
   branch, the only write of `NBG_CDP[7]`, is never taken. NBG2's line there reads `NCNT[2][1:0]`. Left as it is.

## Board test plan

1. The first build's reports: ALMs, RAM blocks, the RAM report's ROM files, `clk_ram` slack at each rate, PLL sites.
2. BIOS to the CD player and back; set the clock; a cold start and a menu reset, ten times each.
3. The rate switch: a game that changes between 320 and 352 dots; region Europe and back to USA. Picture and sound go
   on.
4. SDRAM: `report_datasheet`'s pad delays first; then a sweep of the `clk_sdr` phase at each rate, NTSC 352 first, with
   VDP2-heavy scenes; watch for sparkles.
5. Timing against a DE10 single build, side by side: Digital Dance Mix, Dracula X, Puyo Puyo Tsuu, Shining Force III.
   VDP1 load: Virtua Fighter 2 (352 x 448), Sonic R, Burning Rangers. RAM-H load: Panzer Dragoon Saga, Grandia.
6. Cartridges: a 1 MB and a 4 MB game (X-Men vs. Street Fighter, Marvel Super Heroes vs. Street Fighter); a ROM
   cartridge.
7. CD: audio tracks, video (a Sega FMV title), long loads. Backup RAM: save, reload, load a save while the game runs.
8. Pads: digital, 3D pad with analog triggers, mouse, light gun, two players.
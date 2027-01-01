<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Neo Geo on the DE25-Nano: notes for the port

First Quartus build (2026-12-25, text of f226816): 24,155 ALMs (52 %), 244 M20K, 40 DSP. Timing met: worst setup
+0.495 ns on `hdmi_tx_clk`, worst hold 0.000 ns. Core clocks: +2.882 ns at 96.00 MHz (MVS), +3.008 ns at 96.67 MHz (AES).

The framework is now Template_MiSTer `de25-framework-next` 206dc07 plus the `OSD_STATUS` commit. The text below was written
before that import and this build: its sizes are estimates, and what it says 152b982 lacks or gets wrong is from before the import.

Status: **ported, checked in simulation and built. Run on a board as `de25-neogeo-20261225`: starts, with sound; controls not tried.**
Framework fix C7 (see "Framework fixes this core needs") was needed first. Every size below is an estimate and every statement
about the board is a plan. Upstream base: ffaab14. DE10 revision ported: `NeoGeo.qsf` (one SDRAM). Framework: Template_MiSTer
`de25-framework` 152b982, unchanged. Everything of the port sits under `` `ifdef MISTER_DE25 `` or in new files; the DE10
text is upstream's token for token (`tb/de25/neogeo_de10_same.sh`).

No feature, chip or mode was dropped. A game that loads on a DE10 with one 128 MB module has the same place in memory here.

## Clocks

`CLK_96M` runs the memories, `CLK_48M` everything else (`clk_sys`, `CLK_VIDEO`; the CPUs, the LSPC and the YM2610 have enables of
it). The DE10 retunes one fractional PLL when the system type changes. Here both rates always run and one is selected.

| System | Wanted (upstream's PLL words) | Made | Error | From |
|---|---|---|---|---|
| AES, CD | 96.671316 / 48.335658 MHz | 96.671318 / 48.335659 | +0.016 ppm | `de25/core_up`: 50 x 50 / 173 = 14.450867; x 194 / 29 and / 58 |
| MVS | 96.000000 / 48.000000 MHz | the same | 0 | `de25/vid_mhz`: one IOPLL |
| SDRAM clock, each | the same rate | the same, +5000 ps | - | third output of each PLL |

All from BF23, none from V16 (which may be trimmed). PLLs: pix, ddr, audio, up, core, vid and the HPS memory's: 7 of 11.
PLL sites are in the qsf: `pll_audio` at `IOPLL_X63_Y0_N0`, `pll_up` at `N84`, `pll_core` at `N91`, `pll_vid` at `IOPLL_X106_Y2_N346`. Minimig, which
fitted with three selectors, has `pll_up` at `N0` and `pll_audio` at `IOPLL_X121_Y6_N846`. **`pll_audio` must not go there in this core**: without
the fabric LPDDR4 its reference starts only at the release, and an HVIO PLL does not lock on it (`lint-a5.sh` rule P of the framework's next version refuses it).
This combination has never been fitted. If the fitter finds no clock gate (Error 175001), first swap `pll_up` and `pll_audio` between `N0` and `N84`, then move `pll_vid` to
`IOPLL_X121_Y31_N846` (beside the SDRAM pads: read their timing again). The exact 2:1 of the two core clocks matters: the core crosses between them without synchronisers. `CD_MCLK` stays 48335658.

`NeoGeo_DE25.sdc` carries both DE10 SDCs: the false path from `cfg`, the Z80's two-cycle paths, the fx68k's multicycles (by its instance
name, because entity names in filters match nothing in Prime Pro). It adds the two clock families as exclusive groups.

### The clock switch

`de25/rtl/pll.sv`, three glitch-free selectors (`de25/ip_core/ng_clkmux.ip`). The menu can change AES to MVS and reset **with the game still
in SDRAM**, so nothing may be lost: `quiesce` stops both memory controllers; when the SDRAM reports every bank closed (`parked`)
and the DDR client owes nothing (`idle`), the selectors move; both clocks are seen running; `quiesce` falls. `locked` does not move,
so the SDRAM is not initialised again. The host's words wait on `ioctl_wait` meanwhile: Main sets the CD bit in the middle of a load.
Bench: `neogeo_clksw.sh`. The measured pause is in "Checks".

## Memory

| Data | Place | Same as the DE10 |
|---|---|---|
| system ROM, SFIX, S1, P1, P2, C ROM; the CD's work RAM, sprites and fix | SDRAM, upstream's map | yes |
| **M1** (Z80 program) of a cartridge | **SDRAM 0x0100000**, 512 KB, the CD's work RAM, free on cartridges | no: DDR on the DE10 |
| V ROM (ADPCM), CD PCM RAM | HPS DDR 0x30000000, 0x31000000 | yes |
| load staging | HPS DDR 0x38000000 up, 128 MB | yes |
| work RAM, backup RAM, VRAM, palette, memory card, LO ROM, line buffers | M20K | yes |

The largest game is 9 MB of P and 64 MB of C with 3 MB of fixed areas: 76 of 128 MB. The two soldered chips are one 128 MB module to
the core, as a DE10's. `sdr_pri_128_64` is tied to 128 MB: upstream skips copies above the size the host reports. A second SDRAM
module (`NeoGeo_DualSDR`) loads no game that one 128 MB module does not. The fabric LPDDR4 is not used (1,930 ALMs saved).

### SDRAM

`de25/rtl/sdram_a5.sv` keeps upstream's cycle: 7 clocks, the word on the same clock. Upstream breaks three times of this chip's data
sheet (see "Upstream findings"). What is different:

- A read whose first word is all that is used (68000, fix) and a write close their bank with an early PRECHARGE instead of auto
  precharge. That gives tRP its two clocks without a longer cycle. `sdram_mux` tells which (`SDRAM_ONE`).
- After a four-word read (sprites, M1) an ACTIVE to the same bank waits one clock; after a refresh, 8 clocks (chip 0) or 9 (chip 1).
- Start-up: 209 us without a command (the chip asks for 200), then PRECHARGE all, 8 refreshes and the mode register for each chip, 8 clocks apart.
- The data registers have no clock enable, so they fit the I/O cells.
- `quiesce`/`parked` for the clock switch.

CL2 at 96.67 MHz (10.34 ns) is inside the chip's 10 ns. The phase of 5000 ps is a start value near what the PSX port uses at 101.6
MHz. By the chip's times and a round trip of about 5 ns (inferred from other ports, not measured) the good range is about 2.8 to 7.7 ns, and 5.0 is near its middle.
**It must be swept on a board at both rates**. Refresh stays upstream's: only in vertical blank, 5,050 to 5,760 rows in 64 ms
(counted in `neogeo_sys.sh` over whole frames, the same in upstream's text) against the sheet's 8,192. A full pass takes about 91 to 104 ms, and up to 15 ms pass
without a refresh. The bench prints the count, so a change of the mux that loses refreshes is seen.

### M1

The Z80 reads its program from HPS DDR on the DE10: 172 ns, just inside its window without a wait. Here DDR takes 457 ns, and every jump or
table read would cost one or two waits of 250 ns; block RAM is too small (512 KB is 256 M20K). So M1 is in SDRAM, and `de25/rtl/m1_rom.sv` reads it early:

- The line of 8 bytes is asked for in the Z80's **first T state**, half a T state before RD. That needs the T state from the T80: `t80pa_a5.vhd` is
  upstream's `T80pa.vhd` with one output more (`neogeo_vhdl.sh`). Without it the refresh address, still out in the last T state of a long opcode fetch
  (`RET cc`, `INC rr`), started a read that made the next opcode late. The bench with random Z80 code found that.
- Such a read may start on one clock in eight, the third after the 68000's AS can fall, so it never delays the 68000, sprites or fix.
- `WAIT` stays as the safety net: late data stretches the cycle, it is never wrong data.
- The copy from DDR runs on Main's index 10 word for index 9, which has no copy flag. Main does not change.
- A download with an index the core does not know goes to 0x0180000. Upstream sends it to 0x0100000 so that no ROM is hit; here M1 is there.

A small difference in this board's favour: on the DE10 an M1 read behind an ADPCM read in the shared DDR state machine costs a wait now and then. Here it does not.

### ADPCM

A late byte stops the whole YM2610 (upstream's `adpcm_en`), which stretches sound. `de25/rtl/ddram_a5.sv` has two 8-byte lines for each ADPCM-A
channel and for ADPCM-B, and reads the next line ahead. Only the first byte after a key-on or jump meets the DDR latency. The window is 1.3 us (ADPCM-A)
and 16 us (B), so the usual 457 ns is in time and only a rare long wait behind the scaler could stop it (in the whole-core
bench: none at 1.15 us, one for each of six key-ons when every read takes 3.4 us). A board image with `MISTER_LW_WORDS=2` (commented out in
the qsf) counts the stops (role DB01) and their clocks (DB02). If they are not 0: `MISTER_DE25_DDRAM_LL` first, then V ROM in SDRAM (108 of 128 MB).

The client takes data on `DOUT_READY` whatever `BUSY` is, so audit item C13 cannot touch it.

**CD only:** the 68000's own reads of the PCM RAM wait for DDR, as on the DE10, and DDR is slower here: about 0.3 us more for the first byte of each 8,
none for the others. Only a BIOS upload check reads that memory. Upstream stops the
YM2610 during each such read, on every board; here the stop is longer by the same time (seed 301: 810 random reads, 24 clocks of 48 MHz each, 0.5 us, against 2 clocks on a memory without delay).

### Block RAM

`de25/rtl/dpram_a5.sv` has upstream's names and ports. Every `dpram` has one clock on both ports, so all are single-clock true dual-port M20K. Zero at power-up, own
writes read back as new data. Upstream promises nothing when one port reads what the other writes; Quartus may pick either word here too.

## The 68000 data bus

`M68K_DATA` and `PBUS[23:16]` are tri-state buses inside the DE10's FPGA, with about 30 drivers. Prime Pro would choose the result
when nobody drives. Under the macro every driver has an output that is 0 when it is off, and one OR joins them.

- **No driver** (open bus): 0. Quartus 17 is said to turn such a bus into selectors that also give 0. Nothing here proves it (confidence about 75 %).
- **`FIXD`** has one driver, off while a CD program has the fix RAM mapped for upload (`CD_USE_FIX`). The SDRAM then reads no fix data, so the choice is between
  no fix layer (0, this board) and the last byte read, repeated over the screen. Upstream's text says "off", and 0 follows the rule of the other drivers.
  Quartus 17 may instead drop the enable of a net with one driver (its warning 13049); then a DE10 shows the repeated byte. **Open**: see below.
- **`COM_DOUT`** (link MCU) is a net of the same kind that feeds the bus. Were its enable dropped, bit 11 of every read would follow the MCU's toggle and
  Riding Hero could not run on a DE10. So the enable is probably kept there, which speaks against the "dropped" reading in general but does not prove it for `FIXD`.
- **Two drivers:** none found, neither by reading the enables nor in simulation.

**Owed at the build step:** compile a small project under Quartus 17 with upstream's lines for the bus without a driver, for `FIXD` and for `COM_DOUT`, and read its
netlist. If `FIXD` keeps its data without the enable there, drop `CD_USE_FIX` from the DE25 line and from upstream's in the bench.

## CD

Main sends sectors and CD audio as downloads (index 2 and 4). The OCRAM player gives a strobe every 5 clocks; upstream stretches each strobe
to 16, so words would merge. Under the macro the strobe is one clock. `neogeo_cdsec.sh` covers 4 to 7 clocks and a slow link.

## Quartus Prime Pro

- 190 uses of a name above its declaration, in 17 files: the declaration is moved up under the macro (`de25/tools/fwdref_scan.py` finds
  them, `fwdref_fix.py` moves them; none left).
- Initial values inside `always` blocks moved to the module; procedural assignments to nets made `reg`.
- A `reg` that only a port drives (Error 13458): `SLOW_VRAM_DATA_IN` in `neogeo.sv` and `Irc` in `fx68k.sv`, as in the Minimig port. A scan of every
  instance in the build, by name and by position, found no other in the core's files.
- `ALLOW_POWER_UP_DONT_CARE` is OFF here and ON in the DE10 project, so registers start at 0 or their value.
- `VERILOG_CONSTANT_LOOP_LIMIT` is raised for the loops that zero the RAMs.

## Files

`de25/files_de25.qip` is `files.qip` and its ten `.qip` files as one list. Not listed: `rtl/pll.*`, `rtl/mem/{dpram.v,ddram.sv,sdram.sv,sdram2.sdc}`
(replaced), `rtl/cpu/T80/T80pa.vhd` (replaced), `rtl/io/pcm.v` (unused upstream too).

## Macros

`NeoGeo.qsf` sets no active macro. `NeoGeo_DE25.qsf`:

| Macro | Why |
|---|---|
| `MISTER_LW`, `_PAD` | the link; pads |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=5` | the OSD, and the download ring for CD sectors, CD audio and the LO ROM |
| `MISTER_DE25_VIDEO`, `_SI5332` | HDMI, audio, DDR; the trim of the output's pixel clock only |
| `MISTER_DE25_UP` | the cascaded AES clock |

Not set: `MISTER_LW_KBM` (provisional; the first builds of all cores keep mouse and keyboard on the serial link), `MISTER_LW_EVT` (no host uses it), `MISTER_DE25_DDRAM2*`, `MISTER_FB`. Saves (72 KB) stay on the serial link; `bk_lba` and the direction hold
from request to acknowledge (audit item C15).

## Not possible on this board

Analog video and a second SDRAM module: no pins. The core uses no user port and no ADC. No menu line depends on any of these, so nothing is hidden.

## Size (estimate; no fit report of the DE10 build exists here)

| | Estimate | Chip | From |
|---|---|---|---|
| ALMs | 28,000 to 33,000 (60 to 71 %) | 46,800 | core 16,000 to 20,000, a guess from similar cores, good to 25 %; shell 11,700 to 13,200 from finished fits |
| M20K | about 220 (61 %) | 358 | core about 170, from the RAM shapes; shell 50 |
| DSP | under 50 | 188 | core under 20; shell 29 |
| PLLs | 7 | 11 | counted |

A total under 22,000 ALMs would mean that logic was swept away: check the warnings then.

## Checks

All in simulation or by script on 2026-12-24; `tb/de25/neogeo_all.sh` runs the lot. **Not run: Quartus, a board, a real game.**

| Check | Result |
|---|---|
| `port-check.py --pre NeoGeo_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` | **1 error**, `sys/video_cleaner.sv:93`: framework fix C7. None in the core's files |
| `fwdref_scan.py` on the core's 122 Verilog files | 0 names used above their declaration (upstream's text: 188 to 190). Five more are in shared `sys/` files, unchanged from the framework |
| `static.sh` | passed, 12,632 checks |
| `neogeo_de10_same.sh` | passed, 102 checks, nothing allowlisted |
| `neogeo_vhdl.sh` | passed: the T80pa copy is upstream's plus three lines |
| `neogeo_top.sh`: `de25_top` with this qsf's macros and files | passed: Verilator 0 errors, no implicit net; slang 0 errors, no name used before its declaration |
| the same `emu` in yosys (`proc; check`), once, by hand | no net without a driver or with two (one of each, planted, was reported); its two "logic loops" are a temporary in `fx68kAlu.sv`, the released Minimig port's file |
| on a scratch copy with the framework's next version (79c7bea) laid over it: `port-check.py --pre`, `lint-a5.sh --strict`, `neogeo_top.sh` | passed: 0 findings, 0 errors, PASS. Not a merge: its version of the other benches was not run here |
| `neogeo_sys.sh`: the whole core with the real CPUs, LSPC and YM2610, against upstream's text on memory without delay | passed: 33 runs of 6 frames, 220,000 to 420,000 trace lines each, **all identical** to upstream's text as Verilator reads it, with DDR at 17, 44 (this board's), 60 and 110 clocks (326 for one run without ADPCM). No added wait, no data-bus overlap, no late ADPCM byte (301 apart, see "ADPCM"); 7 planted faults caught |
| `neogeo_sdram.sh`: controller and mux on two strict chips, all 128 MB, CD writes, DMA, copies, parking | passed: 0 rule breaks, all data right (94,000 CPU reads, 30,000 sprite lines, 29,000 fix words, 22,000 M1 lines, 52,000 CD writes); 6 planted faults caught |
| `neogeo_ddram.sh` at 172, 457 and 3,400 ns | passed: only a first byte waits, others at most 3 clocks (ADPCM-B up to 291); 3 planted faults caught |
| `neogeo_clksw.sh`: the clock switch at four phases of the PLLs | passed: 24 switches each under traffic, no short pulse, nothing lost, at most 11.3 us; 3 planted faults caught |
| `neogeo_cdsec.sh`: CD and audio sectors, a strobe every 4 to 7 and 24 clocks | passed; upstream's 16-clock strobe fails, as it should |
| `neogeo_ram.sh`: RAM forms against the DE10's on a model of `altsyncram` | passed, 1.2 million outputs; 1 planted fault caught |

When each ran: the whole-core runs and all faults on the present core text. A counter of the YM2610's stopped clocks was added to the bench after that; seeds 1, 220, 301 and 501 ran again with it.

`neogeo_sys.sh` compares every bus cycle of both CPUs with its clock, every pixel and every audio sample. The programs are made
up from a seed: random reads, writes, jumps, bank switches and sound. From seed 101 on the Z80 runs random bytes; 7 is an MVS;
201 on are CD systems that upload and use DMA; 212 and 213 also show the fix layer during an upload; 220 and 221 play ADPCM-A from the CD's PCM RAM; 301 works on the PCM RAM in DDR and is compared without the clock
numbers; 401 to 413 are cartridges with each SMA type, PVC, CMC 1 and 2, extra RAM, PRO-CT0, the link MCU, both wait settings, MS5P banks and the ADPCM option; 501 (MVS) and 502 load a save file of 144 blocks,
change the backup RAM and the memory card, and save it again, every block compared. Six
phases of the Z80's clock to the 68000's are covered. The upstream side breaks the data sheet's times over 70,000 times a run;
this side never does. Limits:

- no real game or BIOS;
- Verilator's reading of the tri-state nets, not Quartus 17's ("The 68000 data bus");
- no CD sectors, CD audio or drive commands in the whole core (the sector path has its own bench), and a CD's PCM RAM is filled by the bench, not by the 68000, when it plays;
- mouse, spinner, keyboard, second pad and the UniBios paths are tied off; one pad pattern is constant;
- the AES to MVS clock switch is tested in `neogeo_clksw.sh` only: the whole core has one clock pair from the bench;
- `hps_io` and the framework's lanes are stand-ins.

## Risks, in order of weight

1. **SDRAM phase** at 96.0 and 96.67 MHz: not measured. Signs: a game that starts with broken tiles, or not at all.
2. **Open bus** (above): a few games read it. Signs: one title fails that runs on a DE10.
3. **Timing** of the mux's one-clock decisions at 96.67 MHz (10.34 ns) and of the fx68k at 48 MHz: never compiled.
4. **ADPCM stops** under scaler load: counter ready, not read.
5. **The clock switch** relies on the selector's IP being glitch-free, as in the Minimig port.
6. Refresh at about two thirds of the data sheet's rate, as on every DE10. A warm chip loses data first: run the 60 minute test on a warm board.
7. The fitter may find no clock gate for a selector ("Clocks" has the fallbacks).
8. The fix layer during CD uploads ("The 68000 data bus").

## Framework fixes this core needs

- **C7** (`sys/video_cleaner.sv`): `s_fix` declares its counters with initial values inside `always`, which Prime Pro applies on every clock.
  `lint-a5.sh --strict` stops on it, rightly. **No build before the framework has it.** No private copy is listed. With the framework's next version laid over
  a copy of this tree the check passes ("Checks").
- C1 to C6 and C17 to C19 (build script) help this core as any other; `de25/de10_revision` is there for the new `port-check.py`. C20: `NeoGeo_DE25.sdc` creates no clocks. C12 touches the CD's sector traffic.

## Framework requests

None beyond the audit's list. For ports that took `fwdref_scan.py` from the Minimig port: it read `//**` as the start of a block comment and skipped the
code after it. This copy is fixed; slang (`neogeo_top.sh`) found ten names it had missed.

## For the host program

- Report 128 MB for this board, or Main warns "Not enough memory" on large games (the core itself does not need it).
- **Order of a CD sector and its status.** On the DE10 one link carries both. Here a sector goes through the mailbox, and the ready bits (0x34) and the
  drive's status (0x35) through the serial link; nothing in the FPGA orders them. After writing a sector Main must see `C_IDX[1]` pass the sector's last frame
  before it reads a ready bit or sends 0x35. Otherwise it can read "ready" from before the sector and send one too many, which the core drops.
- Keep everything of its own out of core addresses 0x30000000 to 0x3FFFFFFF while this core runs: V ROMs and staging are there.

## Upstream findings (not sent)

1. `rtl/mem/sdram.sv`: after a read the next ACTIVE of the same bank comes one clock after auto precharge starts (10.3 ns, the chip needs 18);
   after a refresh 6 or 7 clocks (62 to 72 ns, needs 80); a write holds its row 41.4 ns (needs 42).
2. `rtl/mem/sdram_mux.sv`, last branch: `REQ_RFSH & RFSH_REQ` needs a new and an old request together, so at most every second slot refreshes. `|` looks like the
   intent, but then some 68000 reads in vertical blank gain a wait.
3. `rtl/mem/ddram.sv` ignores `DDRAM_DOUT_READY` while `DDRAM_BUSY` is high. Harmless if the port never does both.
4. `neogeo.sv` holds each `ioctl_wr` for 16 clocks for the CD; a faster host would lose words.

## Board test plan

1. **SDRAM phase first**, both system types: a P ROM checksum (UniBios "ROM check" on a 64 MB class game) while the picture scrolls; move the phase in 500 ps
   steps by rebuilding, take the middle of the good range.
2. UniBios in AES and MVS mode; change System Type with "Reset & apply" ten times with a game loaded: the game must start each time.
3. Sizes (the classes of `releases/romsets.xml`): Metal Slug (32 MB), Ragnagard (64 MB), The King of Fighters '98 and Metal Slug 5 (96 MB), The King of Fighters '98 Anniversary Edition (128 MB).
4. Chips: The King of Fighters '99 (SMA), Garou (SMA and CMC), The King of Fighters 2003 (PVC and CMC), Matrimelee (CMC), Metal Slug 5 Plus (its own bank chip), Riding Hero (link MCU).
5. Sound against a DE10, same game, same scene, recorded: Metal Slug's music, Last Resort (much ADPCM), Blazing Star. Read the stop counters with a 1080p output and a filter on.
6. NTSC and PAL region of the BIOS; 60 minutes of a demo loop on a warm board; pads, a mouse or spinner game (The Irritating Maze, Pop 'n Bounce).
7. Saves: memory card in AES and MVS, backup RAM, power off and on.
8. CD: Metal Slug CD, The King of Fighters '96 CD, with audio tracks; both BIOS types (CD and CDZ), all read speeds. Listen to the sampled effects and voices
   (ADPCM from the PCM RAM), and compare the text on the loading screens with a DE10's.

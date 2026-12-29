# Jaguar on the DE25-Nano: port notes

**Status, 2026-12-29: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano (starts, sound, controls).** Size: 38,541 / 46,800 ( 82 % ) ALMs, 187 / 358 ( 52 % )
M20K blocks. The framework is Template_MiSTer 424dffe.
Everything below was written before the first build. Where it says "not built", "not run on a board" or "152b982", it describes that time.

Before the first build, 2026-12-24: Status: ported, **not built, not run on a board**. No Quartus run of any kind has been made on this branch. The framework
is the Template's `de25-framework` branch at 152b982, in one commit of its own. The base is upstream's f6c847f.

The core's own DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file only the
DE25 build lists (`tb/de25/jag_de10_same.sh` proves it). `sys/` is not: the framework brings the Template's stock text at d6324f2, newer than this
core's last `sys/` update (May 2026), so a DE10 build of this branch also gets that Template's Y/C encoder and I/O board changes. The DE10 revision that counts is `Jaguar` (`Jaguar.qsf`, two SDRAM
modules), not `Jaguar_Single`: upstream says that some games glitch, slow down or crash with one module.
Its one active macro is `MISTER_DUAL_SDRAM`; its one SDC file is `Jaguar.sdc`.

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`, `clk_ram`, `CLK_VIDEO`: everything | 106.363636 MHz | 106.363636 MHz | +0.003 ppm (rounding in the request; the ratio is exact) |
| `outclk_1` | `SDRAM_CLK` | the same clock inverted at the pin (180 degrees) | the same clock 4006 ps later (153 degrees; "Margins") | same |

- 50 MHz x 234 / 5 = 2340 MHz, divided by 22 (`de25/tools/pll-search.py`; the IP may choose other counters with the same
  result). `de25/core_mhz` holds the line. Integer mode, no reconfiguration.
- The reference is the 50 MHz board clock at BF23, as in the shipped ports. No core clock takes the trimmable V16 input.
- The Jaguar's 26.59 MHz is a clock enable, one clock in four, and NTSC and PAL are a status bit. No mode touches a PLL.
- The DE10's 26.6 and 53.2 MHz outputs have no user with `FAST_CLOCK` on, so they are not made.
- PLLs: 4 of 11 (`pll_ddr`, `pll_pix`, `pll_audio`, the core's).

**`FAST_CLOCK`.** `Jaguar.sv` defines it, and 22 other files choose the edge of 40-odd clocked latches with it. Quartus 17 reads all files
as one compilation unit, so the define reaches them. Quartus Prime Pro reads each file alone. It is therefore a project macro here.
Without it the core would build and be wrong, with no message. No other macro crosses files.

## SDRAM

This board has one SDRAM chip, and the DE10's accurate build uses two modules, 32 bits from each. `de25/rtl/jag_sdram.sv` gets the
same timing from one chip:

| | Two modules | One module, upstream | Here |
|---|---|---|---|
| Last word of a read visible after edge | 5 | 5, or 7 outside the FastRAM, with a wait state | 6 |
| Latest edge on which Tom takes it | 7 | | 7 |
| First READ after a row opens, edge | 6 | 8 | 6 |

1. **All 64 bits in one row of one bank.** This chip has 10 column bits: A[9:0] is the phrase and the word in it. One ACTIVE, not two.
2. **The last word goes to the core from the pin register** (`dq_reg`), one clock before it is in the output register.
3. **Writes start one clock earlier.** The request is `startcas0 & tlw & startwe & ~ras_n` (`dram_go_wr`, from `jaguar.v`), with the byte enables
   before they are gated. The DE10 form waits for the falling edge of CAS. `startwe` is what Tom loads into its own write enable (`wet0`) on the
   clock on which CAS falls, so both forms see the same writes. The bus's RW line will not do: it can be back at read while a write still ends, and an
   earlier version of this port lost a word that way about once in 6,600 writes.
4. `ram_rdy` is always 1. There is no FastRAM (it hides the wait state of the single build), so its two menu lines are not there.

The bench (`tb/de25/jag_core.sh`) runs the whole console twice, upstream's text with two modules and this text with one chip.
See "Checks".

What else differs from upstream's controller:

- `SDRAM_DQ` is an output and an enable register, both loaded on every clock, and a free-running input register.
- `state` was initialised inside an always block. Quartus Prime Pro would reload it on every clock, and the start-up would never end.
- Start-up as in the data sheet: 203 us of NOP, PRECHARGE ALL, eight REFRESHes 94 ns apart, LOAD MODE. Upstream waits about 150 us and sends two, 75 ns apart (tRFC is 80).
- ch2 (cartridge, BIOSes, loader) has an explicit PRECHARGE five clocks after ACTIVE. Upstream's auto precharge starts 37.6 ns after
  ACTIVE, and the data sheet does not say that the chip waits for tRAS (42 ns). Two ch2 accesses are at least 7 clocks apart
  (tRC 60 ns; upstream allows 6). The read latency is unchanged.
- The refresh on a stopped console keeps 9 clocks (upstream 7), and closes an open row first.
- `init` runs the start-up list again. It comes from a lost PLL lock, or from status bit 15, which no line of the menu sets. The menu's Reset (bit 0) leaves the controller
  running, as upstream.
- Three guards hold back a command that would break tRAS, tWR or the data bus. In play they never act: the benches count that.

### Margins

| Rule | Chip needs | Here | Spare |
|---|---|---|---|
| **tCK at CL2** | **10 ns** | **9.40 ns** | **-0.6 ns, 6 % outside the data sheet** |
| tRCD | 18 | 18.8 | 0.8 |
| tRP | 18 | 18.8 | 0.8 |
| tRAS | 42 | 47.0 | 5.0 |
| tRC | 60 | 65.8 | 5.8 |
| tWR | 15 | 18.8 | 3.8 |
| tRFC | 80 | 84.6 | 4.6 |

- **CL2 at 106.36 MHz is the main electrical doubt of this port.** The DE10's modules are rated the same and are run the same way.
  On this board the PSX core runs CL2 at 9.84 ns without an error. This core is 4 % faster, and nobody has measured it.
- **Read window, tight.** With x ns from the chip's pins and back, and the chip's worst figures, the pin register is right for phases between 6.9 - x and 10.8 - x ns. The
  board gives hints for x: MemTest is clean at 135 degrees of 85.9 MHz, which asks for x of 4.8 or more, and N64's early edge asks for less than about 5.5. So the window here
  is about 2.1 to 5.3 ns, and 180 degrees (4701 ps) would be only 0.6 ns from its late edge. **4006 ps** is near the middle: about 1.3 to 2.0 ns on the late side, 1.9 to 2.6 on the early one.
  It also leaves the data the 14.8 ns from `SDRAM_CLK` to capture that PSX has. This is a calculation: the first board session must sweep the
  phase (second value in `de25/core_mhz`) and record both edges.
- Refresh in play is the console's own, about one in 14.5 us, on both boards. That is 8192 rows in 119 ms, where the sheet asks for 64 ms.
  The DE10 build does the same. The rows of the cartridge depend on it.
- **If CL2 fails:** the SDRAM at 159.545 MHz (3/2 of the core), CL3, which is inside the sheet (6.27 ns against 6). By counting, the last word is there before edge 5. The exact clock needs a
  cascade (`de25/core_up` = `54 1 11 13 1 30 20 20@3134ps`), and the controller a 3:2 crossing. Not written, not simulated. One PLL gives -136 ppm at best: do not use that.

## DDR

**Not used by the core**, so `MISTER_DE25_DDRAM2` is not set. Upstream's text has a "legacy" DDR path (`Jaguar.sv`): it writes the
BIOS words to an address taken from the audio bus, not from the loader, and reads without looking at `DDRAM_DOUT_READY`. Its data
reaches the core only with "Force CD Enabled" and no disc, where it means nothing. Here the port is idle and that read gives 0.
The LPDDR4 cannot serve the console's DRAM: a read takes about 230 ns at best and the budget is about 56.

## Block RAM

Upstream uses `altsyncram`, in modes Agilex 5 does not have. `de25/rtl/jag_ram_a5.sv` has modules with the same names and ports, so
no user of them changed. `tb/de25/jag_ram.sh` holds each beside upstream's text on Quartus 17's own simulation model.

| RAM | Shape | Form | M20K (EST) |
|---|---|---|---|
| MemoryTrack | 32K x 32 by bytes, two ports | four `dpram` of `jag_ram_a5.sv`, 32K x 8 each | 64 |
| CD ring | 4 x 2K x 16 | two ports, one clock | 8 |
| Cartridge save | 8K x 16 | same | 8 |
| GPU and DSP RAM | 3 x 1K x 32 | one port, registered output | 6 |
| 68000 microcode | 64 x 272, 256 x 272 | inferred ROM | 14 |
| Line buffers, palette | 4 x 512 x 16, 2 x 256 x 16 | one port with bypass | 6 |
| GameDrive | 4K x 8, 2 x 2K x 8, 1K x 8, 512 x 16 | one or two ports | 6 |
| GPU and DSP registers | 2 x 64 x 32, two ports that both read and write | two banks, two copies each | 8 |
| ROMs (sine, colours, GPU and DSP microcode), CD tables, EEPROM | | ROM or one port | 13 |

- **Registers** (`_rd64x32`): two write ports and old data on a read of the word that the other port writes. Each port writes its own bank, a table
  says which bank is newer, and a write lands one clock late and is forwarded meanwhile. If both ports write one word, port B wins, as in upstream.
- **ROMs** (`jag_roms_a5.sv`): upstream fills them in `initial` blocks with non-blocking assignments, about 1,890 lines, which Quartus Prime Pro may
  not take. `tb/de25/jag_roms.py` writes the DE25 copy from upstream's files, and `--check` compares the two.
- The two GameDrive ROMs load from upstream's `.hex` files, which hold the same words as the `.mif` files (compared in the bench).
- First synthesis: check in the RAM report that the 68000's two microcode ROMs, the GameDrive ROMs and the five ROMs above are not empty.

## Edits to the core's sources

- **A net used above its declaration** becomes an undriven one-bit net in Quartus Prime Pro. 155 declarations are moved up, in `Jaguar.sv`,
  `butch.v`, `butch_i2s.v`, `cd_stream.sv`, `jaguar.v`, `j_jmisc.v` and `vid.v`.
- `butch.v`: non-blocking assignments in three `initial` blocks are blocking.
- `abus.v`, `pc.v`: `ma` and `pc` were assigned twice from the same register; one is left. `abus.v`: `wire fcl[0]` is an array of size 0; it is one bit.
- `cd_stream.sv`, `gamedrive.v`: five RAM ports had open inputs, which VHDL gave a default of 0. They are tied to 0.
- `68k.v`: `M10K` is `M20K`. `cheatcodes.sv`: 32 codes, as in the build with two modules (the single build has 16).
- `Jaguar.sv`: `cart_mask` had blocking and non-blocking assignments in one block; they are non-blocking here, with the same values.
- `cd_stream.sv`: the reset wins over a new sector request ("Host links").
- Left as they are: three inputs nobody connects (`turbo` of `_mem`, `hidrd` and `hidwr` of the DSP's gateway). They read as 0 on both boards.
- `Jaguar.sv`: `hps_io` gets `CONF_STR_BRAM(1)`, the menu text in block RAM ("Size").
- `Jaguar.sv`: `old_vsync` at module scope; the chip ID, the DDR path, the PLL, the SDRAM and the block slots as described here.

## Host links

| Traffic | Carrier here |
|---|---|
| Cartridge, three BIOSes, cheats | OCRAM mailbox, ring 1 (`MISTER_OCRAM_FIO`) |
| CD image (slot 1, read only) | OCRAM sector ring, 512-byte blocks |
| GameDrive SD card (slot 4), MemoryTrack (slot 2) | OCRAM mount rings |
| Cartridge save (slot 0, 2 KB), CD EEPROM (slot 3, 128 bytes) | serial link |
| Pads and sticks, five players | lightweight bridge (`MISTER_LW_PAD`) |
| Keyboard, mouse, spinners | serial link |
| OSD | OCRAM mailbox (`MISTER_OCRAM_OSD`) |

- **`MISTER_OCRAM_FIO_GAP` is 6.** `ioctl_wait` rises two clocks after `ioctl_wr`, and the lane looks at it GAP - 3 = 3 clocks after a word. The
  controller holds one request, so a wait seen too late would lose a word. The bench loads both files at this rate and compares the chip with them.
- LBA, block count and direction do not move between a request and its answer on any slot (read in `cd_stream.sv`, `save_slot.sv` and `gamedrive.v`; the
  console bench counts it for the disc). A disc change drops the request and sets the LBA to 0 on the same clock. In upstream's text a new request could still win on that
  one clock and then stay up when the next mount moves the LBA. Under `MISTER_DE25` the reset wins (`cd_stream.sv`, end of the main block).
- `MISTER_LW_EVT` and `MISTER_LW_OSD` are not set: the host does not serve them on this board.

## What this board does not have

- **JagLink** (user port): input idle. **GameDrive UART**: idle. Second SDRAM: see above.
- **Chip ID.** `altchip_id` is a Cyclone V part. The ID only seeds the serial number of the emulated GameDrive cart. A constant takes its place, so the serial
  is valid but the same on every board (framework request 2).
- Analog video. "FastRAM1" and "FastRAM2" are not in the menu: they have nothing to do here. The rest of the menu is upstream's.

## Timing (SDC)

`Jaguar.sdc` has one false path (the Numstick option bit) and no multicycle. `Jaguar_DE25.sdc` has the same, and one more to the first of
two flops after the PLL's `locked`. So every path is timed at 9.40 ns, though most netlist registers load one clock in four.
If the fit does not close, a multicycle on registers that load on `ce_26_6_p0` is legal, but each group must be proven: registers on `tlw` and on the other phases must stay out.

First fit (2026-12-28, balanced mode): -2.27 ns, 738 endpoints, 554 of them in the CD unit (`butch.v`), whose command decoder worked from the data bus in one
clock. Two changes: `Jaguar_DE25.qsf` has the DE10 project's high performance mode, and Butch takes its write data from a register (`jaguar.v`, `b_din_q`).
A write's data is on the bus at least one clock before its strobe, so Butch sees the same command on the same clock: `JAG_CDCMD=1 JAG_STEPS=cd tb/de25/jag_core.sh`
compares both consoles with CD commands, and counts late data (0). Taking the strobe one clock late as well was tried and is wrong: playback started four clocks off.

New paths to watch: `dq_reg` through one mux to Tom's data latch (`ch1_dout[47:32]`), and `dram_go_wr` with its byte enables into the SDRAM pin registers.

## Size

**It is not proven that the design fits, and it may be too large.** No fit report of the DE10 build was found, and no Quartus has read this one.

| | Estimate | Device | |
|---|---|---|---|
| ALMs | not known; up to 46,800 to 53,700 by the DE10's size, about 51,900 by yosys | 46,800 | may exceed 100 % |
| M20K | 210: console 133, shell 61, video mixer 14, menu text 2 | 358 | 59 % |
| DSP | under 40 | 188 | |
| PLLs | 4 | 11 | |

- **By the DE10's size.** The DE10 build fits 41,910 ALMs, of which its framework takes about 7,300, so `emu` is at most 34,600 there. Three finished ports needed 0.98 to 1.18
  times the DE10's ALMs. With a shell of 12,900 (SNES measured 12,906; the range is 11,700 to 13,200, always without `emu`) that gives 46,800 to 53,700. It is a ceiling: the DE10 build may be smaller than its device.
- **By yosys.** The `jaguar` module maps to 52,000 LUTs of up to 6 inputs and 10,200 registers; all of `emu` to 68,900 LUTs (9,600 with 6 inputs, 8,500 with 5, the rest smaller),
  14,300 registers and 7 multipliers. At two small LUTs an ALM that is about 39,000 ALMs for `emu`, and 51,900 with the shell. Quartus usually packs and
  optimises better than that; how much better is not known.
- **So the first Quartus run is synthesis and fit only**, to get the real number before any work on timing.
- **Levers**, in this order; none costs the console or the picture anything:
  1. `CONF_STR_BRAM(1)`: already set (200 to 400 ALMs, estimated, for 2 M20K).
  2. The framework's own reductions (its audit's S2, S3 and S5 to S8): 1,200 to 1,550 ALMs together, estimated.
  3. `MISTER_DISABLE_VGA_SCALER`: the board has no analog output.
  4. `MISTER_DISABLE_SPI_PAD`: about 85, but an older host then has no pads.
- `MISTER_DISABLE_ADAPTIVE` is not a lever: it takes away adaptive scanlines, which the DE10 build has. If the levers are not enough, the port is blocked; nothing of the console may go.

## Risks, worst first

1. CL2 at 106.36 MHz on this chip, with a narrow read window ("SDRAM").
2. ALMs: the design may not fit ("Size"). And 9.40 ns through netlist logic without multicycles.
3. Combinational loops, a small risk: yosys, on the whole `emu` bit by bit, finds one, through Jerry's NAND tree test output, and the test pin's constant 0 cuts it.
   None is left after optimisation. (Simulators warn of many more, which are vectors used bit by bit.) Read the loop list of the first synthesis all the same.
4. Many netlist registers count on their initial value: read `<rev>.powerup.txt`.
5. The CD, GameDrive and MemoryTrack slots were not simulated on the real mailbox. The console bench feeds the disc at the slot mux (`lw_blk_mux`); the two
   mount slots were only elaborated. GameDrive's writes into the cartridge were not simulated either.

## Board test plan

1. **Memory first.** A bitstream with this controller's timing (CL2, 106.363636 MHz) and patterns of reads after writes, at SDRAM phases from about 2000 to 7000 ps in
   steps of 500, 4006 first, on more than one board. The DE25 build of MemTest at this clock with `MEMTEST_CL` 2 answers the first question (does CL2 hold at 9.40 ns);
   its own traffic is not this core's, so a tester around `jag_sdram.sv` is better if CL2 is marginal. Record both edges, then set `de25/core_mhz` to the middle. If there is no clean window, stop here ("SDRAM", the 159.5 MHz plan).
   (Before any of this, the first build itself: synthesis and fit only, for the ALM count.)
2. First boot, in this order: the synthesis report (implicit nets, loops, ROM contents, `powerup.txt`), then OSD, clocks, picture.
3. BIOS boot, versions K and M: the cube, the sound, the colours (colour ROMs), then "no cartridge".
4. Cartridges that upstream says need two modules or a FastRAM setting: Attack of the Mutant Penguins first. Then Alien vs Predator, Doom, Tempest 2000, Rayman, Iron Soldier 2, Skyhammer.
   Play each for ten minutes beside a DE10-Nano with two modules, if there is one.
5. CD: Highlander, Hover Strike: Unconquered Lands, Vid Grid, Myst, an audio CD in the light synthesizer. Listen for gaps, change the disc while it reads.
6. Saves: a cartridge EEPROM, the CD EEPROM, MemoryTrack. Power off, load again.
7. GameDrive: an image with file access, read and write. Then swap the MemoryTrack save and the GameDrive image for others **during a transfer**, several times, and compare
   all the files on the card with copies made before (framework fault C29).
8. NTSC and PAL, Team Tap with four pads, spinner, mouse, keyboard, 32 cheat codes, the soft reset from the menu in play.
9. Two hours of one game's attract mode, to look for a rare SDRAM error.

## Checks

All on the text of this commit, 2026-12-24. No Quartus and no board.

| Check | Result |
|---|---|
| `port-check.py --pre Jaguar_DE25`, this tree | **fails, 1 finding**: line 17 of upstream's `files.qip` ("Framework requests", 1) |
| The same with the framework fix's `de25/tools/` (6d23df1), in a scratch copy | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | PASS, 30 listed, all in the framework's files or about files a build makes (the pin report, the fit report) |
| `tb/de25/static.sh`, `tb/de25/parity.sh` | PASS, 12,632 checks; PASS |
| `jag_de10_same.sh` | PASS: 67 checks, no allowlisted difference |
| `jag_top.sh` (`de25_top` with this project's files and macros: Verilator, slang) | PASS: 0 errors, no implicit net |
| `jag_sdram.sh` (controller, strict chip model, 4006 ps, 4.8 ns of board delay) | PASS: 0 violations in 1,000,000 clocks with 58 resets, start-up as in the sheet; 12 planted faults seen |
| the same, phase in 500 ps steps from 1500 | pass from 3000 to 6500 ps with 4.0 ns of board delay, 2500 to 6000 with 4.8, 2500 to 5000 with 5.5 |
| `jag_ram.sh` (RAMs and ROMs beside upstream's on Quartus 17's model) | PASS: 14 RAM and ROM forms, 60,000 clocks each, 0 differences; 2 planted faults caught |
| `jag_core.sh`, seeds 1 and 2, five DRAM and ROM speeds, 6,000,000 clocks | PASS: 265,128 and 265,271 trace lines and the 2 MB of DRAM equal to the build with two modules; 31,960 and 32,054 writes, none lost; 0 violations, no command held back; 3 planted faults seen (seed 1) |
| `jag_core.sh`, seeds 11, 12 and 13, three speeds, 5,000,000 clocks | PASS: 221,161, 221,046 and 220,709 lines equal; 26,627, 26,638 and 26,684 writes, none lost. With the earlier write request (`old_rw`, seed 11) the bench reports its 4 lost writes |
| `jag_core.sh`, seed 3, one speed (MEMCON1 0x1865), 12,000,000 clocks | PASS: 539,703 lines equal; 61,077 writes, none lost |
| `jag_core.sh`, a disc mounted twice, over the serial link's side and the mailbox's side of the slot mux | PASS: 54 sectors and 34 TOC words equal, LBA never moved, no write lost |
| `jag_core.sh`, both files at 6 clocks a word | PASS: no word of 16,384 wrong |

- **How writes are checked.** The trace holds upstream's write signal in both runs, which the DE25 controller does not use. So the DE25 run also compares, on every clock, the
  early request with that signal, its column, bytes and data with upstream's, and three clocks later the four words in the chip. Traces and the DRAM at the end
  are not enough: they are equal even with the 4 lost writes of `old_rw`.
- The program is home-made (`jag_prog.py`): 68000, GPU and DSP loops on DRAM and cartridge, random blits, one bitmap. No BIOS and no game was run.
- Not run: a simulation of the mailbox with this core behind it, GameDrive, MemoryTrack and save traffic, and `tb/static.sh` (it reads `Template.sv`; not for a core).

## Framework requests

1. **`de25/tools/qfiles.py` refuses line 17 of upstream's `files.qip`** (`[file join $::quartus(quartus_rootpath) .. ip altera altchip_id ...]`), so in this tree
   `port-check.py --pre` fails with that one finding and `build.sh` stops before Quartus. **The framework has the fix** (branch `de25-fix-tools`, 6d23df1); this port waits for the
   framework release that holds it. That version also asks for `de25/de10_revision` and `de25/macro_disposition`, which are here. With its `de25/tools/` in a scratch copy of this tree: 0 findings.
2. A chip ID for Agilex 5, or a unique number from the host.
3. Framework faults that touch this core, being fixed centrally: C12 (a reset during a sector word stops the mailbox's host-to-core rings; the CD slot uses them)
   and C15 (a moved LBA; this core does not move it, see "Host links"), and **C29** (a mount slot can play an old frame after a remount, which is wrong data).
   C29 matters here: MemoryTrack (slot 2) and GameDrive (slot 4) use both mount rings, and MemoryTrack's RAM, filled on the mount, is later written back to the file. It needs
   the host to wait until ring 0 is empty before it binds the slot again (board test 7). C7, C13, C14, C21, C22 and C30 do not touch it: it uses none of those files,
   no DDR and no tape input. Its SDC creates no clock (C20). The DE10 project has no SDC but `Jaguar.sdc` and no active macro but `MISTER_DUAL_SDRAM` (C4).

## Upstream notes (nothing was sent)

- The one-bank layout, the pin-register forward and the early write would give a DE10 with a single module of 64 or 128 MB the timing of two.
- The legacy DDR path uses the audio address for the BIOS (`boot_addr[19:3] = audbus_out[19:3]`). `debug_rom` has no reader. `ma` and `pc` are assigned twice.
- `sdram_dual.sv`: tRFC at start-up is 8 clocks (75 ns) and 7 in self refresh (66 ns); back to back ch2 accesses can be 6 clocks apart (tRC 56 ns).
- `cd_stream.sv`: on the one clock of a disc change a new sector request can win over the reset and stay up ("Host links"; fixed under the macro).

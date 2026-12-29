# The GBA core on the DE25-Nano

**Status, 2026-12-29: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano (starts, sound, controls).** Size: 40,749 / 46,800 ( 87 % ) ALMs, 293 / 358 ( 82 % )
M20K blocks. The framework is Template_MiSTer 424dffe. The two-player build (GBA2P) is not ported.
Everything below was written before the first build. Where it says "not built", "not run on a board" or "152b982", it describes that time.

Before the first build, 2026-12-24: State: **ported, never built in Quartus Prime Pro, never run on a board.** Upstream `MiSTer-devel/GBA_MiSTer` master
93790a0; framework Template_MiSTer 152b982. DE10 revision: `GBA` (`GBA.qsf`). "Simulated" and "checked" below mean run
on a PC; "read" means found in the source; "estimate" means nobody has measured it.

This port covers upstream's `master` only. The two-player build is a separate upstream branch, `GBA2P`, with two
`gba_top` consoles in one chip. **It is not ported**: by the numbers in "Size" two consoles need about 55,000 ALMs, or 38,000
to 40,000 without their 2x units, and the shell 11,700 or more on top; the chip has 46,800.

## Decisions

| Question | Choice | Why |
|---|---|---|
| Register bus | copies of 21 VHDL files with an AND-OR bus | upstream's is an internal tri-state bus; no DE25 port has one and nobody knows what Quartus Prime Pro makes of it. See "The VHDL copies" |
| Where the cartridge is | always in SDRAM, 64 MB cartridges too | DDR3 reads take 2.7 times as long here. See "Memory plan" |
| `Storage` option | hidden on this board | the board always has 128 MB of SDRAM; DDR3 storage would be slower than on the DE10 |
| Clocks | one PLL, +33.5 ppm | exact ratios, no cascade. See "Clocks" |
| `MISTER_DE25_DDRAM2` | not set | nothing in the core waits for DDR in real time once the cartridge is in SDRAM |
| `VHDL_INPUT_VERSION` | `VHDL_2008` | see "Quartus Prime Pro" |

Hidden or without effect on this board: `Storage` (above); analog and direct video, the user port, a second SDRAM and
composite video do not exist here. The core uses none of the user port, UART or ADC. Every other OSD option is there.

## Clocks

`de25/core_mhz` is `100.666667 50.333333 100.666667@4967ps`: M 151, N 3, C 25/50/25 from 50 MHz (VCO 2516.67 MHz).

| Clock | Wanted (MHz) | Reached | Error | Use |
|---|---|---|---|---|
| `clk_sys` | 100.663296 (6 x 16.777216) | 100.666667 | +33.5 ppm | core, SDRAM controller, `DDRAM_CLK` |
| `CLK_VIDEO` | 50.331648 | 50.333333 | +33.5 ppm | video; exactly half, edges aligned |
| `SDRAM_CLK` | `clk_sys` inverted | 100.666667 at 180 degrees (4967 ps) | +33.5 ppm | the chips |

- 33.5 ppm is 3 seconds in a day, and both ratios are exact. PSX's PAL (+32) and N64's PAL (-27) are of the same size.
  The frame rate is 59.7295 Hz where the DE10's is 59.7275 Hz.
- If the exact rate is wanted: a cascade, `de25/core_up` `141 5 79 141 1 25 50 25@4967ps`, is off by 0.05 ppm. It needs
  `MISTER_DE25_UP`, `de25_pll_up.ip`, `pll_up` at `IOPLL_X63_Y0_N84` and no `core_mhz`. It costs a PLL and some clock uncertainty.
- No core clock comes from V16. Only the HDMI pixel clock does (route A).
- `clk_sys` and `CLK_VIDEO` cross both ways without synchronisers, as on the DE10. They must stay outputs of one PLL and
  must never be cut from each other in an SDC.
- The PLL's `locked` reaches the SDRAM controller through two flip-flops (`sdram_init_sr`).
- No register-made clocks and no clocks of the core's own SDC.

## SDRAM

`rtl/sdram.sv`: 100.67 MHz (9.934 ns), CL2, burst reads of 4, single writes. The board's chips are two
IS42VM16320G-6. Upstream's schedule breaks three of their limits; the copy under `MISTER_DE25` keeps them all.

| Limit (-6 grade) | Upstream | Here |
|---|---|---|
| tRCD 18 ns, tRAS 42, tRRD 12 | kept (tRCD 2 clocks) | kept |
| last WRITE to ACTIVE, tWR + tRP 33 ns | 29.8 ns | 39.7 ns: a write ends one clock later |
| tRC 60 ns | 59.6 ns after a write | 69.5 ns |
| REFRESH with every bank closed | up to 13 ns early | one clock of wait before it |
| tRFC 80 ns | 59.6 and 69.5 ns | 89.4 ns or more: three more clocks |
| start-up refreshes 80 ns apart | 79.5 ns | 109 ns |
| a command to a bank with its precharge pending | none | none |

- CL2 at 9.934 ns is 0.7 % faster than the part's 10 ns. PSX runs CL2 at 9.84 ns on this board without an error.
- **Phase.** 180 degrees, upstream's, is clean on the board for PSX at 101.6 MHz. It is a starting point: sweep it with a
  tester that wraps this controller, as for NES, SNES and N64.
- **Data for the core.** The controller costs 0.3 clocks more on average (request to ready 10.6, 9.6 and 5.6 clocks for a cartridge read, a bus
  read and a bus write under a full load, simulated) and up to 5 more around a refresh. The console may run 100 of its cycles (600 clocks) ahead,
  so only a lasting shortage makes it late, and it counts the cycles it is late (`CyclesMissing`).

  `tb/de25/gba_speed.sh` runs the whole console on eleven kinds of access, with upstream's schedule, with this one, and with a
  control that is 3 clocks longer a read and 5 a write.
  - **At normal speed** the console is never later than with upstream's schedule: both 2 cycles late at power-on, none after that. The
    control: 1,406 cycles late in EWRAM-to-EWRAM DMA by halfwords, nowhere else. So that DMA is the tightest case, and the
    controller must not get slower than it is.
  - **In fast-forward** nothing absorbs the longer waits: 0.25 % slower over the whole run, 0.3 to 0.6 % in the phases that lean
    on EWRAM, 0 to 0.2 % in the others. CPU Turbo, tested without the speed lock too: the same figures. The waits are the chips' limits, so they stay.
- `SDRAM_DQ` is a pair of registers (data, enable) in place of `inout reg`; `altddio_out` is `de25_sdram_clk`.

## Memory plan

| What | Where | Does latency matter? |
|---|---|---|
| cartridge, up to 64 MB | SDRAM | yes: real time |
| EWRAM 256 KB, SRAM, flash, EEPROM | SDRAM | yes: real time |
| cartridge as Main writes it (`300C0000`), then copied to SDRAM | HPS DDR | no: before the start. About 2 s for 32 MB (estimate) |
| savestates (`3E000000`), rewind (`3A000000`; upstream `38000000`, see "Upstream bugs") | HPS DDR | no: the console sleeps meanwhile, and its writes are 16 clocks (159 ns) or more apart (simulated), where one takes 72 ns |
| 2x picture, three buffers (`38000000`) | HPS DDR, write only | throughput only |

- **64 MB cartridges.** Upstream keeps them in DDR3 (`last_addr[26]`) and gives no reason in the commit (28fd2a4). They
  need 64 MB + 768 KB, which only a 128 MB module has, and this board always has one. All address widths on the way
  are enough (read), and `gba_sdram.sh` tests both sides of the 64 MB line, where the second chip begins (simulated).
- **2x picture.** Upstream writes 480 single words a line. A write takes 72 ns here against 16.5 on the DE10, so in
  fast-forward lines would be lost that the DE10 keeps. `de25/rtl/gba_fbw.sv` gathers them into 60 bursts of 8.
- **`rtl/ddram.sv` takes read data only while `DDRAM_BUSY` is low.** That is safe with the port used here: its reads are 1 or
  2 words, and busy means a full command queue. Do not add `MISTER_DE25_DDRAM_LL` without a look at this.
- **Saves** use the serial link (512-byte blocks, 257 at most: 256 of data and one for the clock; a load always reads 257). The block number and direction hold from request to acknowledge.

## Block RAM

M20K, estimate; the chip has 358.

| Memory | M20K |
|---|---|
| BIOS 4096x32 | 8 |
| video RAM 16384x32 and 8192x32 | 48 |
| IWRAM 4 x 8192x8 | 16 |
| smooth-frame store 38400x15, output frame 38400x18 | 76 |
| cartridge cache 1024x64 and tags | 5 |
| line buffers | 16 |
| OAM and palettes, 40 small RAMs | 40 |
| savestate registers, sound, cheats, gamma, save buffer | 12 to 20 |
| video mixer | 15 |
| shell | 50 |
| **Sum** | **about 285 to 295** |

- `SyncRamDual` and `SyncRamDualNotPow2` are one process with two write ports, old data and read enables, a form Agilex 5 has
  no block for. No instance writes on both ports, so each becomes one simple dual-port RAM a reading port
  (`de25/rtl/gba_ram_a5.vhd`). An assertion in simulation fails if both ports ever write.
- `SyncRamDualByteEnable` (`altsyncram`) becomes four byte lanes (`gba_ram_a5.sv`), port A read and write, port B read. With one
  write port Quartus Prime Pro would build two copies, 48 M20K more, so port B has a write that never happens.
  **After the first fit, look at the RAM summary:** the video RAM must be "True Dual Port", 48 M20K.
- If blocks run short: the 40 OAM and palette RAMs are 128 or 256 bytes each and fit in MLABs.

## The VHDL copies

VHDL has no `ifdef`, so `de25/rtl/vhdl/gen.py` writes copies of 24 files into `de25/rtl/vhdl/`. Every edit states how
often it must match; `gen.py --check` proves that the committed copies are what it writes.

**The bus.** `proc_bus_gb_type` was an `inout` record that about 270 registers drove with `'Z'` when not addressed. Now it
only carries the request, and each register returns a record of its own (`proc_bus_ret_type`), joined by OR.

- **A word with at least one readable register** reads 0 in the bits that no register drives. Upstream's own simulation path
  (`gba_memorymux.vhd`, `is_simu`) and its `accuracy` branch do the same.
- **A word with no readable register is the open bus** (the state `READ_UNREADABLE`: the last value read). Upstream does that only
  for its write-only registers and a list of reserved addresses. The words that nobody answers are 0x110-0x11C, 0x12C,
  0x138, 0x13C, 0x144-0x14C, 0x15C, 0x160-0x1FC, 0x20C-0x2FC and 0x304-0x3FC (a script read every register). On a GBA they are the open bus
  as well (GBATEK, "GBA Unpredictable Things"), and in the `accuracy` branch too.
- `done` had three values on upstream's bus: `'1'` present, `'0'` write-only, `'Z'` nobody. Upstream tests `/= '0'`, which a simulator reads
  as "present" for `'Z'`. Here `done` is 1 when any part of the word can be read. 0x070 has no register at bit 0 and is readable,
  so `done` does not ask for bit 0 as upstream's does (the `accuracy` branch adds a dummy register there instead).
- **Known risk: what the DE10 returns there has not been measured.** Quartus 17 decides what an undriven `done` and an undriven
  data bit become. Both rules above are the console's, so a difference would be the DE10's error, but it would be a difference: in
  the unmapped words, and in the unused bits of the readable ones. mgba-suite's I/O read test on both boards settles it.
- For the comparison upstream's text is read as its own simulation path reads it, an undriven bit as 0, and an address that
  nobody answers as the open bus (`gen.py --upstream`), so the bench does not test these two choices. The savestate
  machine's path reads it as 1: 11 words of a state differ there, only in bits that no register takes.

**Exact forms.** Four expressions rely on a value being cut to its low bits: a picture address that is negative beside
the picture and never used, `ypos_mosaic` (reaches 228, port range 159) and the palette addresses (range 0 to 128 for 128
words). They are written so that every tool gives the same low bits.

## Quartus Prime Pro

| Trap | Here |
|---|---|
| nets used before their declaration | about 90 in `GBA.sv`: declared once at the top under the macro |
| `std_logic` generic from Verilog | `turbosound` gets `3`, the position of `'1'` |
| initial values inside `always` | `sdram.sv`, `savestate_ui.sv`, `GBA.sv` (`old_load` and two more): moved out |
| `wire` driven from an `always` | `r_out`, `g_out`, `b_out`, `px_addr` |
| `altsyncram`, `altddio_out`, `altera_pll` | `a5_tdp` (sector buffer) and the RAMs above, `de25_sdram_clk`, `de25/rtl/pll.sv` |
| VHDL library of a qip | named on each file: `mem` for the RAMs and the FIFO, `work` for the rest |
| `VHDL_INPUT_VERSION` | upstream sets none. Its text needs a rule newer than VHDL-93 (a `buffer` signal on an `out` port) and a field name that VHDL-2008 reserves (`default`). The copies rename the field, so VHDL-2008 works, as in the PSX and N64 cores |
| negative values into `NATURAL` | every `to_unsigned` and mixed comparison read; the two that can be negative are the exact forms above |
| literals outside an integer's range, unequal widths in `and`/`or`, `case` without `others` | none: scripts for the first and the last, and GHDL's synthesis of the whole console for the widths |
| unconnected inputs of `gba_top` (debug bus) | tied to 0 |

## Macros

The qsf gives the reason beside each. `GBA.qsf` has one active macro, `MISTER_FB`, and it is set here too. Its SDC files are
the framework's; `GBA.sdc`, in no list, only derives the PLL clocks. Not set: `MISTER_LW_EVT` (no host uses it).
Lanes: pads over LW; OSD rows and downloads (BIOS, cheats) over the OCRAM mailbox; saves, status and rumble over the link.

## Size

Estimate, from a synthesis of each block with open tools for Cyclone V (LUTs packed optimistically). There is no fit
report of upstream's to compare with.

| | ALMs | M20K | DSP |
|---|---|---|---|
| console (`gba_top`) | 27,500 | 215 to 225 | 73 |
| bus return, `GBA.sv`, SDRAM and DDR controllers, mixer | 2,500 to 4,000 | 15 to 20 | |
| shell with the mailbox and `MISTER_FB` | 11,700 to 13,200 | 50 | 29 |
| **Sum** | **41,700 to 44,700 of 46,800 (89 to 96 %)** | **285 to 295 of 358** | **about 102 of 188** |

PLLs: 4 of 11 (`pll_ddr`, `pll_pix`, `pll_audio`, the core's).

**The first build is a measurement, not a release candidate.** No finished port shows that this combination closes. The nearest is SNES:
45,540 ALMs (97 %) and +0.421 ns at 85.9 MHz, so its worst path is about 11.2 ns long; this console has 9.93 ns. Run synthesis
alone first and read the ALMs, then the fit's worst paths. Prepared, off, in the qsf:

- **Timing: `GBA_BUS_REG`**, a register after the register bus's OR. A register read takes one more clock and returns the value of the
  same clock as before. Simulated: no loss at normal speed; in fast-forward 12 % slower where code or DMA does nothing but
  read registers, no change elsewhere. Use it only if the fit needs it.
- **Area: two shell levers** that lose no feature. The next one, `MISTER_DISABLE_ADAPTIVE`, loses a scaler option.
- **There is no area lever in the console.** The 40 small OAM and palette RAMs are in M20K already, so they cost no
  ALMs; moving them to MLABs would add some. The large parts are the picture unit (15,300, of it two 2x sprite units of 2,400
  and two colour units of 1,600), the CPU (5,200) and the DMA (1,900), all estimates. Sharing one of them over time is a redesign
  and is not worth starting before a fit shows the need.

## Risks

1. **Timing at 100.7 MHz in a nearly full chip**: the most likely failure of the first build. The CPU, the memory mux and the
   register bus's OR are the likely slow paths. Only the last has a lever ready (`GBA_BUS_REG`, see "Size").
2. **ALMs**: see "Size". The estimate has no fit behind it.
3. The video RAM may still be built as two copies (see "Block RAM"): 48 M20K more, which still fits.
4. The SDRAM phase has not been swept with this controller.
5. `MISTER_FB` for a core's own picture has run on the board only in the PSX core.
6. Register reads that may differ from the DE10's: unmapped words and unused bits. See "The VHDL copies".
7. Main must translate the DDR addresses it writes (`300C0000`) and reads (`3E000000`) as `docs/DE25.md` says.

## Framework

Requests: none that block the build.

- "Needs framework fix" C7, C14, C21, C22, C15: none touch this core (no `arcade_video`, `screen_rotate`, `video_cleaner`,
  `sd_card`, tape input or sector slot).
- C13 (`DDRAM2_LL` busy during long reads): not used here; `rtl/ddram.sv` is a client that takes data only while busy is low.
- C4 (`port-check` reads only `files.qip`): the DE10 qsf was read by hand, see "Macros".
- Wish: `tb/de25/top.sh` cannot elaborate a core with a VHDL console. Every such port writes its own `*_elab.sh`.

## Upstream bugs

1. **Rewind and the 2x picture share memory** (`GBA.sv`, `gba_top.vhd`). `Softmap_Rewind_ADDR` is 33554432 dwords, byte
   `0x8000000` of the core's DDR, which is `0x38000000`: 64 slots of 512 KB. The 2x frame buffers are at `0x38000000` too, three, 4 MB
   apart, each 160 x 4096 bytes. With both options on, the picture overwrites slots 0, 1, 8, 9, 16 and 17, headers included, so
   those rewind steps do nothing, and each new state in them flashes in the picture. Both boards. **Fixed here under `MISTER_DE25`**: the rewind slots are
   at `0x3A000000` to `0x3BFFFFFF`, which nothing else uses. No rewind state outlives a session, so no saved data moves.
2. The SDRAM schedule above is also outside the limits of the 3.3 V chips on DE10 modules at 100 MHz (tWR + tRP, tRFC).
3. `SDRAM_DQ` and `ch1_rq <= ch1_rq | ch1_req` twice in `sdram.sv`: harmless.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre GBA_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` | passed with `--allow-missing`: Altera's baseline is not in the tree until `fetch-baseline.sh` runs |
| `tb/de25/static.sh` | passed, 10,712 checks |
| `tb/de25/gba_de10_same.sh` | passed: the four edited files give upstream's tokens without the macro, every other DE10 file is upstream's byte for byte |
| `gen.py --check` | passed, 24 files, no tri-state left |
| `tb/de25/gba_elab.sh` (`DE25_TB_IMAGE=de25-tb-iv:local`, Icarus 12; Icarus 14's development builds refuse `hps_io.sv`) | passed: `de25_top` with the qsf's macros, and with the levers; no implicit net |
| `tb/de25/gba_netlist.sh` (GHDL) | passed: the whole console, no latch and no loop reported |
| `tb/de25/gba_sdram.sh` | passed: two loads of 60,000 requests over all 128 MB, no violation, no wrong word; five planted faults caught |
| `tb/de25/gba_ddram.sh` | passed: 12,480 words of the 2x picture beside savestate and cartridge traffic, in 1,560 bursts |
| `tb/de25/gba_core.sh` | passed: upstream's console and this one give equal traces (every request, pixel, sample and savestate word, clock by clock). Part 0: all I/O registers, three patterns, read in 32, 16 and 8 bits. Part 1: memories, seven picture settings, sound, timers, DMA, 503 interrupts, with and without the 2x units. Part 2: a savestate saved and loaded. Parts 0 and 1 again with `GBA_BUS_REG`: the same lines in the same order, only later; its savestates are not tested |
| `tb/de25/gba_speed.sh` | passed: at normal speed never later than with upstream's schedule, with the lever too; the slow control is caught; fast-forward and CPU Turbo under 1 % slower. See "SDRAM" |
| the framework's other benches | not run: `sys/` and `sys/de25/` are 152b982's files, unchanged |
| Quartus Prime Pro | not run |
| Board | not run |

## Board test plan

Compare with a DE10-Nano beside it where that is possible.

1. **SDRAM phase**: a tester around this controller at 4967 ps, then sweep; 20 minutes clean at the chosen phase.
2. **Start**: the built-in open BIOS, then a real `boot.rom`. A 4 MB, a 16 MB and a 32 MB game (Metroid Fusion, Mario Kart: Super
   Circuit, Mother 3). OSD, reset, a second game after the first, a warm reboot.
3. **Speed**: `CyclesMissing` is not on a port of `GBA.sv`; use a game with a timer against a stopwatch for 10 minutes, and
   sound without crackle in Golden Sun and Doom II.
4. **64 MB**: a 64 MB GBA Video cartridge (Shrek and Shark Tale, 2 in 1), all of it, with seeking.
5. **Saves**: SRAM (Metroid Zero Mission), flash 64 KB (Golden Sun), flash 128 KB (Pokemon Emerald, with its clock), EEPROM 512 B
   and 8 KB (Super Mario Advance, Zelda: The Minish Cap). Save, power off, load. Autosave with the OSD.
6. **Special hardware**: tilt (Yoshi Topsy-Turvy), gyro and rumble (WarioWare: Twisted!), solar (Boktai), rumble (Drill Dozer).
7. **Picture**: Mario Kart and F-Zero in 2x mode, at 1x and in fast-forward; the blend and 30 Hz modes; sprite limit; shader colours; the
   scandoubler options do nothing harmful.
8. **States**: save and load in all four slots, over a reset and from the SD card; rewind for a minute, then again with the
   2x picture on (the step back must not skip, the picture must not flash); cheats on and off.
9. **Accuracy**: `sim/tests/armwrestler.gba`, the AGS test cartridge and mgba-suite; every result equal to the DE10's.
   **Pass or fail: mgba-suite's I/O read test on both boards**, because of the undriven bits and unmapped words ("The VHDL copies").
10. **An hour** of one game, then a look at the shell's status words (PLL locks, `DDR_STAT`).

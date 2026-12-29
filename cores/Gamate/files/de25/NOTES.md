# Gamate on the DE25-Nano

**Status, 2026-12-29: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano (starts, sound, controls).** Size: 15,108 / 46,800 ( 32 % ) ALMs, 88 / 358 ( 25 % )
M20K blocks. The framework is Template_MiSTer 424dffe.
Everything below was written before the first build. Where it says "not built", "not run on a board" or "152b982", it describes that time.

Before the first build, 2026-12-24: Status: **ported, not built, not run on a board.** No Quartus compile of this revision exists. `de25_top` elaborates with this core, and the SDRAM controller passes
its bench against a strict chip model ("Checks"). The console as a whole has not been simulated, and sizes are estimates.

Upstream base: `8966eaa`. Framework: Template_MiSTer `de25-framework-ddr` at `152b982`, copied unchanged in one commit. The revision is `Gamate_DE25`.

## What is different from the DE10-Nano

| Item | Here |
|---|---|
| Every feature, OSD option and game | kept. The core uses nothing this board lacks, so nothing is hidden |
| `vsync_adjust=2` at standard 1080p | **does not follow the console's 60.81 Hz**, where the DE10-Nano can: a limit of the framework's video output ("Frame rate") |
| Clocks | the same frequencies, 0 ppm by the counters |
| Drop shadows | right on all 160 columns. Upstream's line buffer has 150 entries, so its last 10 columns read an undefined value ("Upstream's") |
| SDRAM | a guaranteed refresh and a full start-up; the data reaches the console on the same clock |
| `files.qip` (a DE10 project file) | one path has the letter case of the file it names ("The DE10-Nano build") |

With `MISTER_DE25` undefined the core's own HDL is upstream's token for token: `tb/de25/gamate_de10_same.sh`. `sys/` is not, see below.

### The DE10-Nano build

The DE10 project is `Gamate.qsf`, revision `Gamate`. It sets no macro. Its one SDC, `Gamate.sdc`, comes through `files.qip` and has only the two `derive_*` lines (`de25/sdc_disposition`).

- **`files.qip`, an exception to "the DE10 text stays upstream's" that the owner has to accept:** `rtl/T65/T65.qip` is now `rtl/t65/t65.qip`. With upstream's path
  `port-check.py --pre` fails ("does not exist"), and `build.sh` stops on that. A Windows build of the DE10 project reads the same file as before.
- The framework commit replaces upstream's `sys/` with a newer one. With every framework macro off these still differ (read from the diff, not built): `yc_out.sv` (encoder rewritten),
  `ascal.vhd`, `sys_top.v`, `sys_analog.tcl`, `mcp23009.sv`, `hps_io.sv`, `arcade_video.v`, `emu_ports.vh`, `sys.qip`. **Treat a DE10 release from this branch as a `sys` update and test it as one.**

### Frame rate

A frame is 72,901 pixels of 4.433 MHz (`rtl/lcd.sv`, `dot_count`): **60.808 Hz**. COMPUTED:

| Mode at 60.808 Hz | Pixel clock | Limit 148.5 MHz (`de25_pll_seq.sv`, `FMAX_KHZ`) |
|---|---|---|
| 1080p, standard 2200 x 1125 | 150.50 MHz | **refused** |
| 1080p, 2170 x 1125 (front porch 58, not 88) | 148.45 MHz | fits; the display must accept it |
| 720p, standard 1650 x 750 | 75.25 MHz | fits |

A refused request leaves the output near 60.00 Hz. That is 13,500 ppm away and the V16 trim reaches about 2,000, so the loop never locks: tearing with `vsync_adjust=2`, and one frame
in 75 (every 1.24 s) dropped. With `vsync_adjust=0` the DE10-Nano drops the same frames.

## Clocks

| Clock | Use | Wanted (MHz) | Reached | ppm |
|---|---|---|---|---|
| `clk_ram` | SDRAM controller | 35.464000 | 35.464000 | 0 |
| `clk_sys` = `clk_vid` | console, `hps_io`, `CLK_VIDEO` | 17.732000 | 17.732000 | 0 |
| `clk_ram_ph` | the SDRAM's clock pin | as `clk_ram`, 9500 ps late | 9517 ps, the nearest step of 70.5 ps | 0 |

- `de25/core_up`: 50 MHz x 31 / 125 = 12.4 MHz (`pll_up`), x 143 = 1773.2 MHz, / 50, / 100 and / 50 with the phase. Both PLLs hang on BF23; nothing follows the trimmable V16 input.
- One VCO, so the 2:1 ratio is exact and the edges line up. Paths between `clk_sys` and `clk_ram` are timed (28.2 ns), not synchronised, as upstream has them. Do not cut them.
- There is one rate: no PAL switch, no `pll_cfg`, no reconfiguration. The console's rates are clock enables: pixel 4.433 MHz, CPU 2.2165 MHz, sound 1.108 MHz.
- **Without the cascade**, `de25/core_mhz` = `35.465116 17.732558 35.465116@9500ps` gives +31.5 ppm from one PLL. It also needs `refclk` = `CLK_50M`, no `permit_cal`,
  and the two `pll_up` lines and `MISTER_DE25_UP` out of the qsf. The oscillator itself may be 50 ppm off, so nobody would see it; the cascade is used because it is free here.
- Sites: `pll_audio` N0, `pll_up` N84 and the core's `pll` N91, all at `IOPLL_X63_Y0`, as MemTest; `pll_ddr` at `X121_Y6_N846`, as NES.

## SDRAM

It holds the cartridge only, at most 512 KB in bank 0. `de25/rtl/gamate_sdram.sv` is channel 0 of `rtl/sdram.sv`; the other two channels were never connected.

**One read, against the console.** T = 28.2 ns. Edge 0 is the `clk_sys` edge that ends `phi1`: the CPU's address moves and `rom_read` rises (`gamate_top.sv:83,92`). A CPU cycle is 16 T.

| Edge | Upstream | Here |
|---|---|---|
| 1 | request taken | same (`gamate_sdram.sv:127`) |
| 2 | ACTIVE leaves | same |
| 3 | READ leaves | - |
| 4 | - | READ leaves (`:224`) |
| 6 | data taken from the pins, 3 T after READ | data taken, **2 T** after READ (`:199`) |
| 7 | `ch0_dout` changes | same (`:150`) |
| 8 | `open_bus` takes it, at `phi2` (`gamate_top.sv:142`): the first use | same |
| 8-13 | idle | a refresh, only if one is due (`:141`) |
| 16 | the CPU takes it, at `phi1` | same |
| 17 | the next request | same; the controller has been idle since 14 |

- **Margin: 1 T before `open_bus`, 9 T before the CPU, 3 T between a forced refresh and the next request.** `open_bus` is what unmapped reads and `$5A00` return, so the first use is real.
  No clock may be added to a read. NES's answer to its own SDRAM fault (one clock more in the slot) would miss `open_bus` here.
- A read of the 16-bit word just read is answered from a register and its slot is a refresh, as upstream.

**Command timing.** Needs are the slowest figures the project uses for this family of 1.8 V parts; check them against the IS42VM16320G sheet.

| Rule | Here | Need |
|---|---|---|
| tRCD | 2 T = 56 ns | 18 ns |
| ACTIVE to the automatic precharge (tRAS) | 3 T = 85 ns | 48 ns |
| ACTIVE to a refresh or an ACTIVE (tRC) | 6 T = 169 ns | 66 ns |
| READ to a refresh (precharge, tRP) | 4 T = 113 ns, 1 T of it before the precharge | 18 ns after it |
| WRITE to a refresh (tWR + tRP) | 4 T = 113 ns | 33 ns |
| refresh to refresh or ACTIVE (tRFC) | 7 T = 197 ns | 80 ns |
| CL2 cycle | 28.2 ns | 10 ns |
| tRRD, a command to a bank whose precharge is pending | cannot happen: one bank, and accesses do not overlap | |
| start-up | 200 us, PRECHARGE ALL, 8 refreshes, mode register 0x220 | 200 us, 2 refreshes |
| refresh | due 248 clocks after the last; longest gap SIMULATED: 7.39 us running, 7.73 us in a download | 7.8 us on average |

**Refresh.** Upstream refreshes only when the CPU reads the same word twice running, never in a download and never at start-up. Ordinary code does that often enough, but it is
no guarantee. Here a refresh that is due follows the access that has just ended, where nothing can ask. In a download the reads stop; then a refresh may start at any time, because
a write that comes during one waits in a latch (`wr_pend`) with `ch0_busy` up.

**Capture phase P** (the chip's clock after `clk_ram`). COMPUTED, not measured. "Loop" is the clock's way out plus the data's way back, 4 to 5.5 ns, INFERRED from the board windows of N64 and MemTest with tOH taken as 2.5 ns.

- Too late when P + loop + tAC (8 ns) + setup passes 28.2 ns: P above about 14 to 15.5 ns.
- Too early when the command is not yet at the chip: P below about 3 ns.
- So **9500 ps** (121 degrees) has about 5 ns on each side. Sweep 3000 to 16000 on the board.
- Upstream's schedule takes the data 3 T after READ and would need P above about 20 to 22 ns. The DE10's 180 degrees (14.1 ns) is not carried over for that reason.
- SIMULATED (`gamate_sdram.sh --table`, clock and commands with the same pin delay, so the early limit does not show): every phase from 1000 ps passes up to 15000 at a loop of
  5 ns, 12500 at 6.5 ns, 11000 at 8 ns. 9500 passes at every loop from 0 to 8 ns. It stays.
- If the board disagrees: `STATE_CONT = 3'd2` in `gamate_sdram.sv` with 24200 ps is upstream's schedule at a phase that suits it. The console sees no difference.

**Downloads.** `ioctl_wait` = `cart_busy & rom_download` (`Gamate.sv:180`). `ch0_busy` is up one `clk_ram` after `ioctl_wr`, so within the same `clk_sys`; `GAP=5` allows two. It is also up
until the start-up has ended, so a download that comes early waits.

## On-chip

| RAM | Shape | M20K (estimate) |
|---|---|---|
| flicker blend | 32K x 2 | 16 |
| video RAM, two planes | 8K x 8 each | 8 |
| BIOS | 4K x 8 | 2 |
| work RAM | 1K x 8 | 1 |

`de25/rtl/gamate_ram.sv` has `spram` and `dpram` with this core's generics over the framework's M20K forms. All run on `clk_sys`, with no init file, byte enable or live clock enable.
Where a read meets a write on the same address, Agilex 5's answer is undefined and the DE10's is not always the same. Traced, and never used:

- **Work RAM** is written at `phi2` (`gamate_top.sv`, `work_ram`). `read_bus` is `cpu_dout` during a write, and the next read has 4 `clk_sys` before its first use.
- **BIOS** is written in its own download only.
- **Video RAM**: port A returns its own new data, as on the DE10. A write can disturb the drawing port for one clock; the pixel is taken 4 clocks later (`lcd.sv`, `ce`). Upstream left that case undefined too.
- **Flicker blend** writes `addr - 1` and reads `addr`.

DDR: none. `MISTER_DE25_DDRAM2` is not set, and the HPS memory's latency does not concern this core.

## Links to the host

| Data | Path |
|---|---|
| Cartridge, `boot1.rom`, BIOS (`boot0.rom`), palette | `MISTER_OCRAM_FIO`, `GAP=5` |
| Pad | `MISTER_LW_PAD` |
| OSD rows | `MISTER_OCRAM_OSD` |
| Status, core to host | the serial link. `MISTER_LW_EVT` is not set: no host reads it, and it costs 125 to 183 ALMs |

There are no saves, savestates, disks or cheats. The reason for each macro is beside it in `Gamate_DE25.qsf`.
**Main v0.7.8 or later** is needed when both `boot0.rom` and `boot1.rom` are on the card: older ones drop the first (seen with N64), and without its BIOS the console shows nothing.

## Quartus Prime Pro

| Changed under `MISTER_DE25` | Why |
|---|---|
| `sys_ce`, `status`, `dout`, `ymreg` declared before their first use | an implicit or undriven net otherwise, with no error. `sys_ce` is the CPU's clock enable |
| `read_bus` (`gamate_top.sv`) and `last_pixel` (`Gamate.sv`) are `logic` | nets assigned in an `always_comb` and an `always_ff` (Error 13386) |
| the `'Z` line for the `SDRAM_*` ports is out | the controller drives them too |
| `SEL`, `IOA_in`, `IOB_in` of the sound chip, `BCD_en` of the CPU connected | the same values the DE10 build has by default |
| `altddio_out`, `altsyncram`, `altera_pll`, `inout reg`, initial values in `always` blocks | gone with the new controller, RAMs and PLL |

`rtl/lcd.sv` and T65 are used as they are. T65 differs from NES's, which runs on this board, by what NES added: savestates (and the reset that goes with them) and the 2A03's decimal switch.
`rtl/audio.sv` and `rtl/dma.sv` are not in upstream's file list and are not in this one.

## Size, estimated

No DE10 fit report is in the repository.

| | Estimate | Of |
|---|---|---|
| ALMs | 17,000 (15,000 to 19,000) | 46,800: 37 % |
| M20K | about 96, of which 27 are the core's | 358: 27 % |
| DSP | 41 to 45 | 188 |
| IOPLL | 5 | 11 |

From NES's fit on this board: shell and framework about 13,150 ALMs, `hps_io` and the video modules about 2,560, T65 at most 630; the rest of the console about 1,000.

## Risks

1. The SDRAM phase and the schedule of "SDRAM" are a hand trace. The bench agrees with the schedule; the phase still needs a board sweep.
2. The controller's bench has the chip's figures from this file, not from the data sheet, and no skew between the clock pin and the command pins.
3. Quartus Prime Pro may read something in a way the scans here do not see. In the first synthesis accept no Warning 16788, 16746 or 16749 in the core, and look for `T65` (350 ALMs or more)
   and `YM2149` in the hierarchy table: a swept CPU would move the total by a few percent only.
4. Jitter of a cascaded PLL with a 12.4 MHz reference: the shortest path in the core has 28 ns, so it should not matter.

5. The whole console has not been simulated: the claims under "On-chip" that no read depends on a write in the same clock are traced by hand.

## Framework faults that touch this core

Audit numbers; all are being fixed in the framework, not here.

| Item | Here |
|---|---|
| C9: no 1080p pixel clock above 148.5 MHz | "Frame rate" |
| C8: `vsync_adjust=2` goes to one frame buffer before it is in phase | tears for some seconds in a mode that fits, and for good in one that does not |
| C10: a refused mode still changes the timing words | a host that sends the refused 1080p mode as it is can make the screen go dark |
| C11, C23: the HDMI chip ignores HDR and picture settings; the LEDs are inverted | as in every core |

No use of `arcade_video`, `screen_rotate`, `video_cleaner` (C7, C14), a sector slot (C12, C15), DDR (C13), an own SDC clock (C20), `sd_card` (C21) or the ADC (C22).

## Framework requests

- `port-check.py`: a DE10 file list whose path differs from the file only in letter case should be a warning. Upstream cores are built on Windows, and today the port has to edit `files.qip`.
- `lint-a5.sh`: report a net assigned in an `always` block (Error 13386). It passed `last_pixel`.

- `ram_a5.sv`, `a5_tdp`: two always blocks share the loop variable `i`. No hardware, but driver checks report it; a variable in each loop would end that.
- `ram_a5.vhd`'s `dpram` has the megafunction's port names. Many small cores have a `dpram` with `addr_width`, `data_width` and one `clock`; a form with those would save each of them a wrapper.
- A forward-reference scan in the framework's own tools: `lint-a5.sh --strict` did not see `sys_ce`. This port carries `de25/tools/fwdref_scan.py`, from the Atari 7800 port.

## Upstream's, for the record

Not reported anywhere.

- **`Gamate.sv`: `shadow_buffer` has 150 entries, the screen's height, for a line of 160 pixels.** The last 10 columns are never stored. `[159:0]` under `MISTER_DE25`.
- `files.qip`: `rtl/YM2149.sv` and `rtl/T65/T65.qip` do not match the files' letter case, so the DE10 project does not resolve on Linux. Only the second is changed here.
- `Gamate.sv` drives every `SDRAM_*` port with `'Z` and from the controller.
- `rtl/sdram.sv` refreshes on repeated reads only, and not at start-up.
- `rtl/ym2149.sv`: register 15 ANDs with `IOA_in` where `IOB_in` is meant. Both are 0 here; left alone.

## Checks

Run and passing (2026-12-24):

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre Gamate_DE25` | 0 findings |
| `de25/tools/lint-a5.sh --strict` with a fetched baseline | pass; nothing listed in the core |
| `tb/de25/static.sh` | 0 failures |
| `tb/de25/gamate_de10_same.sh` | the base's text; 0 failures |
| a scan for nets with a procedural assignment, over the core's Verilog with `MISTER_DE25` on (a script outside the repository) | none left; it finds `last_pixel` in the text before the fix |
| `python3 -I de25/tools/fwdref_scan.py Gamate.sv rtl/gamate_top.sv rtl/ym2149.sv rtl/lcd.sv de25/rtl/*.sv` | 0; it finds all 7 in upstream's text |

Run in simulators and passing (2026-12-24; `verilator` 5, `ghdl`, and `yosys` with slang on `PATH`; Icarus 12 in a container named by `DE25_TB_IMAGE`):

| Command | Result |
|---|---|
| `tb/de25/gamate_elab.sh` | `de25_top` elaborates with this core's 11 macros, 0 errors. In the core no undriven, implicit, late-declared, conflicting or cut net, no latch and no loop. 3 planted faults seen. `gamate_elab.allow` lists each exception: `hps_io` inputs the core leaves open, as upstream does, and framework text |
| `tb/de25/gamate_sdram.sh` | 88,192 reads, 0 wrong, 0 late for `open_bus`; 0 broken chip rules; longest refresh gap 7.73 us in a download, 7.39 us running; 8 planted faults caught |
| `tb/de25/gamate_sdram.sh --table` | the phase window ("Capture phase P"); about 5 minutes |

The first run changed the elaboration script only, not the core: GHDL's netlist is read as Verilog-2005, `altera_syncram` has a stand-in, an open output is no finding, and slang and yosys
were added because Verilator reports neither a net used above its declaration nor one driven by two assigns.

### Owed before the first build

`de25/tools/fetch-baseline.sh && de25/tools/lint-a5.sh --strict` in this tree: the lint above ran with a copy of another core's fetched baseline (the same pinned commit).

The framework's own `tb/de25/top.sh` and `tb/de25/de10_same.sh` cannot run here: one reads `Template.sv`, the other a Template commit this repository does not hold.
Run them in the Template at `152b982`; `sys/` is the same.

Also not run: a simulation of the whole console, any Quartus compile, anything on a board.

## Board test plan

First an SDRAM tester with this controller at 35.464 MHz, one read each 16 clocks, phase swept from 3000 to 16000 ps.

| What | With |
|---|---|
| Start | `boot0.rom` alone: the BIOS logo, with both known BIOS versions |
| Copy protection | any game: the BIOS reads `$6000` eight times before it starts the cartridge |
| Small and banked games | a 16 or 32 KB game, a larger banked one, and a four-in-one cartridge |
| Start-up game | `boot1.rom` with `boot0.rom` |
| Retention | leave one game on its title screen for ten minutes, then play |
| Loading | 20 cartridges in turn from the OSD |
| Sound | music and noise in stereo against a DE10-Nano |
| Picture | Flickerblend on and off; Drop Shadows on and off, looking at the last 10 columns; a `.gbp` palette; every "Scandoubler Fx" and "Scale" setting |
| Frame rate | the host reports 60.81 Hz |
| `vsync_adjust=2`, a mode that fits | 720p, then 1080p with a horizontal total of 2170 or less: it locks. Some seconds of tearing first are C8, not the core |
| `vsync_adjust=2`, standard 1080p | expected until C9 is fixed: 150.5 MHz is refused and it does not lock. Record what the screen shows; not a fault of the core |
| `vsync_adjust=0`, standard 1080p | a steady picture without tearing; one dropped frame about every 1.2 s |

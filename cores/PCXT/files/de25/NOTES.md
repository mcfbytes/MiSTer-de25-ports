# PCXT on the DE25-Nano: port notes

Status: ported, elaborated and simulated, **built (`.rbf` with SHA-256 0bcc2cd5…: 31,279 ALMs, timing met), DOS and the disks tried on a board**. The benches and proofs are under "Checks". The framework is
the Template's `de25-framework` branch at 6ac7cdb, in commits of its own, and one
addition the Template does not have yet: `MISTER_OCRAM_IDE`. This branch, `de25-disk-ring`, sends the disks' data over ring 1 of the OCRAM mailbox and
guards the disk controller against an old answer ([DISK-LANE.md](DISK-LANE.md)): **simulated, built, and tried on a board over both paths** (results there). The base is upstream's bd02ffa.

The build is upstream's one released profile, `profiles/mister_pcxt_full.tcl` (DE10 revision `PCXT`): PCXT, Tandy 1000 and
PCjr, with CGA, Hercules and EGA. Its 18 macros are in `PCXT_DE25.qsf` one by one, because `config.tcl` sets Cyclone V options.

The DE10-Nano text of the core is upstream's (`sys/` is the framework's): every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file only the DE25
build lists (`tb/de25/pcxt_de10_same.py` proves it).


## Clocks

| PLL, output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `pll_vid` 0 | `clk_100`: CPU core and bus unit | 100 MHz | 100 MHz | 0 ppm |
| `pll_vid` 1 | `clk_chipset`: chipset, peripherals, `hps_io` | 50 MHz | 50 MHz | 0 |
| `pll_core` 0 | `clk_28_636`: CGA, EGA | 28.636364 | 28.636364 | 0 |
| `pll_core` 1 | `clk_57_272`: HGC, mixers, `CLK_VIDEO`, `DDRAM_CLK` | 57.272727 | 57.272727 | 0 |
| `pll_core` 2 | `clk_114_544`: SDRAM, video fetch | 114.545455 | 114.545455 | 0 |
| `pll_core` 3 | the SDRAM chip's clock | 114.545455 at 4365 ps | 114.545455 at 6001 ps | 0 |

- `de25/core_mhz` and `de25/vid_mhz` hold the lines; 50 MHz x 252 / 5 = 2520 MHz, divided by 88, 44, 22, 22. One PLL cannot make both
  groups: their common multiple is 6300 MHz.
- Both PLLs take the board's 50 MHz clock. No core clock comes from the trimmable V16 input. Nothing is reconfigured; there is
  no PAL/NTSC switch. CPU speeds, PIT, sound and serial rates are clock enables, as upstream.
- Sites: `pll_core` `IOPLL_X63_Y0_N91`, `pll_vid` `IOPLL_X63_Y0_N84` (docs/DE25_PLL.md, 1.1, and 2.4's MemTest build, which has a PLL there), `pll_audio`
  `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`. N84 is free only without `MISTER_DE25_DDRAM2`.
  This set of five sites together has no recorded fit: read the sites and the HPS IO hash in the first fit report.
- **The DE10 cascades `pll_system` from `clk_chipset`** so that the two groups start with one phase. Here they are side by side on one input,
  with whole-number ratios: the pattern between them repeats and cannot drift, but its starting point may differ from one start to the next. The
  crossings do not depend on it. 8088 MPH is the test (board plan, 6).
- `clk_video_out_ps` (57.27 MHz, half a period late, for the DE10's video pins) is `clk_57_272`: the framework has its own pixel path.
- `clk_14_318` was a register used as a clock by the splash and three OSD notices. It is an enable on `clk_28_636`, at the same edges.
- Both locks pass two flops before the reset logic.

## Memory plan

- **SDRAM** (32 MB of the board's chip): main memory, ROMs, EGA, CGA and HGC memory, EMS.
- **HPS DDR**: only the framebuffer of the "350-line CRT" option (off by default). A line needs about 12 bursts of 32 words in 63.6 us and the DDR
  answers in about 0.5 us, so it does not need the second DDR and `MISTER_DE25_DDRAM2` is not set.
- **Block RAM**: microcode, fonts, boot picture, credits, scan doublers, disk buffers.

### SDRAM controller

T = 8.730 ns, CL 3, single words, four banks overlapped. Read from `platform/mister/sdram_ctrl.sv` and the chip's sheet (IS42VM16320G-6):

| Rule | Chip | DE10 text | DE25 text |
|---|---|---|---|
| tRCD, tRP | 18, 18 ns | 26.2, 26.2 | same |
| tRC | 60 | 61.1 (`T_RC` 7, line 95) | same |
| tRRD | 12 | 17.5 | same |
| tWR | 15 | 17.5 | same |
| tRAS, reads of 2 and 4, writes | 42 | 43.7 or more | same |
| **tRAS, read of one word** | 42 | **34.9** | 43.7 |
| **tRFC** | 80 | **69.8** (start-up 78.6) | 87.3 (start-up 96.0) |
| refresh | 8192 in 64 ms | 7.8 us each, 8 can wait | same average |
| start-up | 200 us, precharge, 8 refreshes, mode | same | same |

What differs under `MISTER_DE25`:

1. **`T_RFC` is 10.** `bank_wait` is 4 bits, so it holds 9. Start-up counts `T_RFC` down and adds one clock.
2. **A one-word read sends its column twice**, the auto-precharge with the second (`op_cmds`, line 192). ACTIVE at 0, READ at 3 without A10, READ
   at 4 with A10; the precharge acts at 5 T = 43.7 ns. This is the command pattern of a two-word read, which upstream already sends, with the same column
   twice. The first word comes at the same clock. The second is not marked for capture (`qv`, `qt`, `ql` are set for `i < op_n` only). The
   bank is busy for 8 clocks as before (`bank_busy(0,1)` = `bank_busy(0,2)`). It takes one more column slot, so another bank's command can wait
   one clock.
3. **When an optional refresh may start** (`ref_window`, `rtl/mem/sdram_arbiter.sv` line 174 on). Upstream starts one whenever the SDRAM is idle, so a CPU read
   can land behind it, and would now wait two clocks more. At 7.16 MHz a read has 13.97 chipset clocks from its early start to the READY decision.
   The worst case behind a refresh was about 12 and would be about 13, close enough to the limit to doubt. So a refresh starts in the 16 clocks after a CPU
   read is taken. It then ends at most about 37 clocks after that, and the next CPU request comes 48 (9.54 MHz) or 64 (7.16 MHz) clocks or
   more after the last. If four refreshes are owed it starts at any idle moment; at eight it is forced, as upstream.
   **Simulated** with the whole CPU (`pcxt_sdram.sh phases`: three programs, ten phases between the two clocks): at 4.77 and 7.16 MHz every bus
   cycle is as long as on the DE10. At 9.54 MHz the DE10 text itself waits now and then behind a refresh: 494 of about 113,000 bus cycles,
   here 493, at other instants. The whole machine with CGA and Hercules takes the same time to the 5 us of the bench at 4.77 and 7.16 MHz.
4. **One output-enable register for each data pin**, so that each can sit in its I/O cell. `de25_sdram_clk` replaces `altddio_out`.

READY is a closed loop: late data costs a wait state, never a wrong byte. At "Max" speed the CPU asks every 10 to 20 clocks, so its wait states may differ
slightly from the DE10's. That speed imitates no machine.

**Phase.** 6001 ps is where the Minimig port runs this frequency, CL and capture clock on boards. It was not measured with this controller. The computed window is 1.2 to 7.0 ns,
from an inferred 5 ns round trip on the board: 6001 leaves 1.0 ns above and 4.8 below, and the centre is 4.1 ns. So the sweep is the first board test.

**Which reset starts the chip's power-up sequence again.** It takes about 1.5 ms without a refresh. The controller follows `reset_sdram_wire` (`PCXT.sv` line 955): the framework's `RESET` or a lost PLL lock.

| What the user does | Signal | Machine | Memory chip |
|---|---|---|---|
| "Reset & apply settings", Main's `core.reset` | `status[0]`, line 924 | reset | refresh goes on |
| the board's reset button, through Main | `buttons[1]`, line 924 | reset | refresh goes on |
| a disk put in, a ROM or BIOS file loaded | none of them | held only while its BIOS is missing | refresh goes on |
| another core, a reboot | GPO bits 31:30, `reset_req` (`sys/de25/sys_top_de25.sv` lines 1311 to 1316) | ends | starts again after the new configuration |

If Main holds `RESET` without a new configuration, the gap does no harm: the same `reset_sdram` clears the "BIOS loaded" flags (`rom_presence_latch`, lines 1824 to 1851), so the machine
stands still until Main has sent the BIOS files again, and that is after the chip's start-up. Nothing that was in the memory before is run.

### Block RAM

| RAM | Shape | Here | M20K (EST) |
|---|---|---|---|
| Microcode | 4K x 32 and 4K x 8 | upstream's text | 8 to 10 |
| Boot picture | 32K x 8, two readers | `"M20K"` | 16, or 32 if copied |
| Fonts | 2 x 4K x 8 | upstream's | 4 |
| IDE buffers | 2 x 4K x 16, both ports write | `dpram` in `de25/rtl/pcxt_ram_a5.sv` over the framework's `a5_tdp` | 8 |
| Floppy FIFO | 1K x 8, read without a clock upstream | `de25/rtl/simple_fifo_a5.v`: read one clock early, with a bypass | 1 |
| Scan doublers, framebuffer lines and queue | up to 2K x 18, 512 x 64 | `"M20K"` | 20 |
| Credits | 8K x 10, 1K x 8 | `jtframe_dual_ram` with one clock: every user built here ties `clk0` and `clk1`, and none writes port 1. `JTFRAME_AVATARS` (not set) would, so it stops the build | 5 |

- `simple_fifo_a5.v` is for ao486, Tandy1000, PCXT-EGA and PCjr too: their `simple_fifo.v` is the same file.
- The `.mem` and `.hex` files are found through `SEARCH_PATH`. Check them in the first synthesis report: without the microcode the CPU does nothing.

## What Quartus Prime Pro would have built wrong

All fixed under the macro. The first four are silent.

- **The menu string.** `cond ? "a" : "longer"` pads the short text with zero bytes, 37 of 2,935 here, five of them at the start, and Main stops reading at the
  first zero. The four places choose their text directly. `tb/de25/pcxt_confstr.py` evaluates the string and finds none.
- **307 uses before the declaration** in 12 files (disk controllers, Sound Blaster DSP, CRTCs, clock chip, `PCXT.sv`). The declarations are moved up;
  `de25/tools/fwdref_scan.py` finds 0 now. **It does not look into macros**: slang found one more, `PS2Tr_STM` in `` `TXIDLE `` of `MSMouseWrapper.v`. As a
  1-bit net without a driver it would have made the serial mouse deaf to the PS/2 mouse.
- **Five accumulators with an initial value inside `always`** (`Peripherals.sv`, `rtc.v`). They would restart on every clock: no FM, Tandy or C/MS
  sound, no clock chip, and the first write to the Tandy sound chip would hang the CPU. They are at module scope.
- **Open inputs**: the framebuffer arbiter's test port (it could start a transfer), `io_channel_check`, `nCLKEN` of the CRTCs, two undriven nets of the 8237. All tied to 0.
- The EMS map's asynchronous branch tested `reset || !ENABLE_EMS`, a condition that is no edge of the block: `reset` alone now, the rest synchronous.
- Undriven bits tied to 0: the 8255's `port_c_in[7:4]`, `system_signals[15:14,10]` of the CPU. `compr`, called from two blocks, is `automatic`.
- The EMS map took `=` and `<=` in one clocked block (`Peripherals.sv`); it is `<=` throughout. No statement of the block reads it.
- `gamma_bus` and `SD_*` with two drivers; nets written in processes; `"M10K"`; `altsyncram`; packages included three times each (listed once here).
- Five files of `vendor/pc_common` have copies in `de25/rtl/*_a5`, because that directory is pinned by hash. `scripts/check_pc_common.sh` still passes.

## Constraints

`PCXT_DE25.sdc` replaces `SYSTEM.sdc`. Kept: the false paths between the machine's clocks and the video clocks, the registers latched only in reset, and the first
flops of the synchronisers. **Upstream's `set_max_delay` bounds have no effect**: they lie under its own clock-to-clock false paths, which win. Here they are
`set_data_delay` 10 ns, which holds beside a false path. New: the same bound on the words `sdram_xbridge` holds while its toggle crosses.

Left out: the second SD card's pins (no card); the SDRAM pin delays (the phase is found on the board, as for Minimig); the clock made of
`clk_14_318` (gone); the lines about `CLOCK_VIDEO_OUT_PS` (the same clock now); the HDMI and framework registers (the shell has its own SDC); single static
levels, which the clock-level false path covers.

A register name that matches nothing gives a critical warning from `PCXT_DE25.sdc`: read the first timing report for them.

## Host links

| Traffic | Carrier here |
|---|---|
| OSD | OCRAM mailbox (`MISTER_OCRAM_OSD`) |
| Pads, sticks | lightweight bridge (`MISTER_LW_PAD`) |
| Keyboard, mouse | serial link. The core takes PS/2 bytes (`PS2DIV`, `PS2WE`), which `MISTER_LW_KBM` refuses |
| BIOS files and cartridges (64 KB at most) | serial link |
| Floppy and hard disks, towards the core (0x61) | OCRAM ring 1 with a Main that knows C_CAPS bit 14, else the serial link ([DISK-LANE.md](DISK-LANE.md)) |
| Reads from them and the poll (0x62, 0x63), clock chip | serial link. Reading the floppy FIFO with 0x62 removes the data, so 0x62 must stay there |

The guest waits for its disks by polling, so the link's speed changes loading time only. `MISTER_LW_EVT` and `MISTER_LW_OSD` are not set: the host
does not serve them on this board.

## What this board does not have

- COM2 and the MPU-401 are there: they reach Linux as `/dev/ttyS1` through the framework's serial lane (`MISTER_DE25_UART`, docs/DE25-UART.md), switched on 2026-12-25, not tried on a board. It needs the kernel's part, which is not merged.
- **MT32-pi** and the "USER I/O" option: no user port. The menu lines are hidden and the option is held off.
- **The second SD card**: no slot. `KFMMC` is not in the build, its menu line is hidden, and the IDE controller is told it is not used.
- Analog video. The "350-line CRT" and composite options stay and show through HDMI.

## Size

Upstream publishes no fit figures and no DE10 fit report was found. These are bounds and estimates, confirmed by no tool.

| | Estimate | Device | |
|---|---|---|---|
| ALMs | 43,600 to 45,100 at most; the core alone is under 32,000, because it fits the DE10 | 46,800 | 93 to 96 % at most |
| M20K | under 150: core under 100, shell about 50 | 358 | 42 % |
| DSP | under 30 | 188 | 16 % |
| PLLs | 5 | 11 | |

It counts the shell at 11,700 to 13,200 (audit C16). The bound leaves out two savings: no `KFMMC` (its 4,096-bit shift register) and no MT32-pi. Levers if it is tight, in order: `MISTER_DISABLE_ADAPTIVE`,
`MISTER_DISABLE_SPI_PAD` (both commented in the qsf), then the framework's own size work. `CONF_STR_BRAM(1)` is already used.
No feature of the core is a lever. Before the first DE25 build, get the ALM count from a DE10 fit report of bd02ffa; if the estimate then
stays above 90 %, set the levers first, because timing at that density depends on the seed.

## Checks

Run on 2026-12-24 with Verilator 5.053, Icarus 12, GHDL 7 and yosys 0.69 with slang, on this text.

| Check | Result |
|---|---|
| `tb/de25/pcxt_elab.sh` | PASSED: `de25_top` with the qsf's 27 macros, 230 files; 178 allowed hits (64 are one loop variable), 0 others, 6 planted faults caught |
| `tb/de25/pcxt_equiv.sh` | PASSED: 18 changed modules proven equal to the DE10's by yosys (disk controllers, CRTCs, Sound Blaster DSP, CPU, 8237, 8259, mouse, clock chip, ...), two more differ in a RAM style or a declaration's place only; 1 planted fault found |
| `tb/de25/pcxt_disk.sh` | the whole machine with its disks, every case once: link and ring 1, a reset of the machine and ten of the drive in a read, the five races of [DISK-LANE.md](DISK-LANE.md): right, images too; the guard removed and a lost word caught. With the three rules of [DISK-LANE.md](DISK-LANE.md) in `ide.v`: every arm passed, `gap` (the old answer between a second command's registers and the command) among them |
| `tb/de25/ide_late.sh` | `ide.v` clock by clock: commands, register writes and resets of a program that does not wait, over the host's poll and answer, and 1500 random programs; every sector of the disk compared | passed, 38,190 cases; the DE10's text and eight planted faults fail |
| `tb/de25/simple_fifo.sh` | PASSED: 1,000,000 clocks, 3 planted faults caught |
| `tb/de25/pcxt_sdram.sh` | PASSED, every bench by name: 36 of upstream's benches on both texts, no error of the strict chip model |
| `tb/de25/pcxt_sdram.sh phases`, `faults` | PASSED: see "SDRAM controller", 3; 4 planted faults caught by their own message |
| `tb/de25/pcxt_upstream.sh` | PASSED, set by set: 64 of upstream's benches outside `rtl/mem` with both texts; the floppy controller equal to the DE10's for 126,253 clocks |
| `run.sh` (LW bridge), arm by arm | A, B, D, P, Q PASSED; C passed at all 16 clock pairs. V fails: Verilator 5.053 warns PROCASSINIT on framework text; no other message |
| `lp4b.sh S L D G`, `ddr_ll.sh T`, `pclk.sh`, `si5332.sh`, `hdmi.sh`, `same16754.sh`, `f2h_ocram.sh`, `parity.sh`, `run_ddr.sh` | PASS. `ascal_ddr.sh` needs a container the simulation machines lack, and `ddr_lat.sh` a file that is not in this tree: not run |
| `port-check.py --pre PCXT_DE25` | PASSED, 0 findings |
| the same with the tools of `de25-fix-tools` (627cba3), in a scratch copy | passed, 0 findings |
| `lint-a5.sh --strict` with the vendor's baseline | PASS, 29 listed |
| `static.sh`, `manifest.sh`, `powerup.sh`, `pcxt_confstr.py`, `check_pc_common.sh` | PASS, 10712 checks; PASS; PASS; no zero byte; 67 files match |
| `tb/de25/pcxt_de10_same.py` | PASSED, 46 files |
| Synthesis, fit, timing or board | Quartus and the board: see the status at the top; anything else named here: not run |

What the benches needed, changed in the scripts' copies and not in upstream's files: Verilator 5.053 follows IEEE 1800 (6.21) and sets a variable
declared with a value inside a clocked block once, so 26 declarations in the benches of `rtl/mem` get the word `automatic`; `rom_loader_tb`
gives the loader one more clock before its first word; `sys_video_tb` releases the CPU at one time in both texts, because the chip's longer start-up would shift
the CGA's phase. The fonts were random bytes in these runs (the character ROMs were not sent to the simulation machines); no bench reads their contents.

### Owed before the first build

1. The framework import with request 1; then `python3 -I de25/tools/port-check.py --pre PCXT_DE25` must give 0 findings.
2. Nothing else is known. Not simulated: `PCXT.sv` itself (menu, video mixer, gamma, 350-line framebuffer on the HPS DDR).

**Not for this tree:** `tb/de25/all.sh` cannot pass here. It runs `top.sh`, which needs `Template.sv`, `rtl/lfsr.v` and `rtl/mycore.v`, and
`de10_same.sh` and `de10_same_faults.sh`, which need the Template's history. Run it in the Template at dddef12, whose framework files are the
same bytes. `tb/offstate.sh` needs that history too. This core's own counterparts are `pcxt_elab.sh` and `pcxt_de10_same.py`.


## Risks

1. `PCXT.sv` and `Peripherals.sv` are elaborated, but the whole `emu` has not run in a simulator (the machine around the CPU, CGA, HGC and SDRAM has).
2. **Fit**, up to 96 % by the bound. Get the DE10 figure if someone has it. Levers above.
3. **Timing of the CPU at 100 MHz** and of the arbiter at 114.5 MHz. Upstream's builds have 0.1 to 0.35 ns to spare and depend on the seed. `ref_wanted` adds two
   levels of logic to the arbiter's choice; it can be registered.
4. **Wait states** at 9.54 MHz and Max fall at other instants than on the DE10. Strobes with waits over ten phases at 9.54 MHz, DE10 and DE25: 8086
   program 159 and 224, 8088 program 273 and 226, 8088 MPH check 62 and 43. The totals agree by chance; CPU clocks differ by 0.1 % at most.
5. **The SDRAM phase** with this controller.
6. **The two PLLs' start** against each other, "Clocks".

## Framework requests

1. **`de25/tools/qfiles.py`: accept `[file join $::quartus(qip_path) .. .. a b ]`**, several words after the variable. It stops `port-check.py`, and with it
   `build.sh`, on upstream's `rtl/video/video.qip`. This blocks the first build. Fixed in the framework at 9c67d31: import `de25/tools/` whole (`build.sh`
   and `sta-verdict.sh` belong together). `de25/de10_revision`, which those tools require, is already here; the framework at dddef12 reads it.
2. Done in dddef12: the serial lane to Linux for `UART_*`.
3. A keyboard and mouse lane for cores with `PS2DIV` and `PS2WE`.
4. The shell should hold `UART_CTS` and `UART_DSR` at 1 when nothing is connected. This port does it itself (audit C24).

## Framework faults that touch this core (audit of 2026-12-24)

They are fixed centrally; nothing here patches the framework. Check this list when the import is refreshed.

| Fault | Here |
|---|---|
| C24: `UART_CTS` and `UART_DSR` read as asserted | fixed in dddef12; the core reads the lane's lines. `PCXT_DE25_NO_UART` (not set) still holds them idle |
| C4: the DE10 qsf's SDC files and macros are not compared | `SYSTEM.sdc` and the 18 macros are there; the tools of 9c67d31 confirm it |
| C5: nothing checks the SDRAM pins' I/O registers | read the 16 `SDRAM_DQ` rows of the fit report |
| C1, C2, C17, C18: `build.sh` can end well after a timing miss, an SDC line not applied, a wrong HPS IO hash, or with an old image | until the import is refreshed, read `sta.rpt`, `PCXT_DE25.sdc`'s critical warnings and the hash by hand |
| C6: a PLL value the IP cannot make is replaced | compare both PLLs' counters and rates with "Clocks" after ipgen |
| C19: a lost initial value (16754) in a core file is only listed | the list must be empty |
| C16: the shell is larger than documented | counted in "Size" |
| C9: 1080p at standard totals cannot follow a core above 60.000 Hz | EGA's 350-line modes: 16.257 MHz over 744 x 364 is 60.03 Hz (computed), a frame lost in about 30 s. CGA is 59.92 |
| C8, C10, C11, C23, C26, C27: low-lag mode, refused modes, picture settings, LEDs, mailbox | as for every core; board plan, 8 |

Not touched: C3 and C20 (no clock made in the core), C7, C14 and C21 (no `arcade_video`, `video_cleaner`, `screen_rotate` or `sd_card`), 
C12, C15, C29 and C30 (no sector or mount slot), C13, C25 and C28 (no second DDR port), C22 (no tape input), C32 (no 8-bit framebuffer).

## Upstream bugs found (nobody was contacted)

1. `PCXT.sv`: `gamma_bus` is driven by the core and by `hps_io`, and the mixer reads bits nobody drives, so gamma cannot work. It is repaired here:
   **gamma now has an effect on this board when it is on.**
2. `PCXT.sv`: `SD_SCK`, `SD_MOSI`, `SD_CS` driven twice; `uart2_*` nets without a driver; `ega_ddr_arbiter`'s `at_*` inputs open.
3. `PCXT.sv`: menu texts chosen with `?:` contain zero bytes by the standard's rule. Quartus 17 evidently sizes them otherwise.
4. `sdram_ctrl.sv`: a one-word read precharges 34.9 ns after ACTIVE, and tRFC is 69.8 ns. Both are short for some chips.
5. `SYSTEM.sdc`: its `set_max_delay` bounds have no effect, see "Constraints".

## Board test plan

In this order; each step needs the one before it.

1. An SDRAM tester at 114.5 MHz, phases 3000 to 7000 ps in steps of 500, cold and warm. Put the middle of the window in `de25/core_mhz`.
2. PCXT with CGA: POST, memory count, DOS from a floppy image, then from a hard disk image. Copy files both ways and compare them.
3. The same start as a Tandy 1000 and as a PCjr (with a cartridge). Then Hercules and EGA: text, graphics, 350 lines, the "350-line CRT" option.
4. Speed: Landmark, CheckIt or TOPBENCH at 4.77, 7.16, 9.54 MHz and Max against a DE10-Nano. The first two must be equal, the third within about 0.1 %.
5. Sound: OPL2 (AdLib test, Monkey Island), Sound Blaster DMA (Wolfenstein 3D's 8088 build, a mod player), C/MS (Silpheed), Tandy sound (King's
   Quest on a Tandy 1000), speaker.
6. 8088 MPH and Area 5150 on CGA at 4.77 MHz: all effects, ten cold starts. Any difference between starts points at the two PLLs.
7. Mouse on COM1, joysticks, keyboard with fast repeat, Ctrl-Alt-Del, clock chip, EMS and UMB (a memory test).
8. OSD: every line, save the settings, start again. Gamma on and off. Screen shot. `vsync_adjust` 0, 1, 2.
9. Four hours of a demo loop, warm.
10. When the serial lane exists: COM2 to Linux at 115200, MPU-401 to a USB MIDI device.

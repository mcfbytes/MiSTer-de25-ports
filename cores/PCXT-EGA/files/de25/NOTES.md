# PCXT-EGA on the DE25-Nano: port notes

Status: ported, elaborated and simulated in parts, **built (`.rbf` with SHA-256 c21a9f50…: 30,614 ALMs, timing met), DOS and the disks tried on a board**. What ran is under "Checks", what is open under
"Owed before the first build". The framework is the Template's
`de25-framework` branch at 6ac7cdb, in commits of its own, and one
addition the Template does not have yet: `MISTER_OCRAM_IDE`. This branch, `de25-disk-ring`, sends the disks' data over ring 1 of the OCRAM mailbox and
guards the disk controller against an old answer ([DISK-LANE.md](DISK-LANE.md)): **simulated, built, and tried on a board over both paths** (results there). The base is upstream's c6b4dc8.

All of the core is in the build: 8088 and 8086, EGA, mode 13h, unchained 256 colours and planar 16 colours, all sound cards, EMS, UMB. Its seven
macros are `config.tcl`'s, named one by one in `PCXT-EGA_DE25.qsf`, because `config.tcl` belongs to the DE10 project.

The DE10-Nano text of the core is upstream's (`sys/` is the framework's): every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file
only the DE25 build lists (`tb/de25/pcxtega_de10_same.py` proves it).

Many files here are byte for byte those of the PCXT and ao486 cores. Their DE25 texts are used unchanged: the disk controllers, clock chip,
Sound Blaster DSP, mouse, 8237, 8259, `hps_ext.v`, `simple_fifo_a5.v`, `pcxt_ram_a5.sv` and the frame buffer files.

## Clocks

| PLL, output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `pll_core` 0 | `clk_100`: CPU core and bus unit; here also the video memories | 100 MHz | 100 MHz | 0 ppm |
| `pll_core` 1 | `clk_chipset`: chipset, peripherals, SDRAM controller, `hps_io` | 50 MHz | 50 MHz | 0 |
| `pll_core` 2 | the SDRAM chip's clock | 50 MHz at 0 ps | 50 MHz at 16016 ps | 0 |
| `pll_vid` 0 | `clk_57_272`: mixer, `CLK_VIDEO`, `DDRAM_CLK` | 57.272727 | 57.272727 | 0 |
| `pll_vid` 1 | `clk_28_636`: the EGA, and mode 13h at the TV rate | 28.636364 | 28.636364 | 0 |
| `pll_vid` 2 | `clk_25_2`: the VGA modes at their native 70 Hz | 25.2 | 25.2 | 0 |

- `de25/core_mhz`: 50 MHz x 64 = 3200 MHz, divided by 32, 64, 64. `de25/vid_mhz`: 50 MHz x 63 = 3150 MHz, divided by 55, 110, 125. Check
  both PLLs' counters and rates against this table after ipgen (audit C6).
- Both PLLs take the board's 50 MHz clock. No core clock comes from the trimmable V16 input. Nothing is reconfigured, and there is no PAL/NTSC
  switch. CPU speeds, PIT, sound, serial rates and the EGA's 16.257 MHz dots are clock enables, as upstream.
- **The three video clocks come from one PLL, as on the DE10**: the EGA's dot enable passes from 28.636 to 57.27 MHz through one register on purpose.
- **`clk_card_video` switches between 28.636 and 25.2 MHz while the machine runs** (`rtl/video/vga_video_clock_mux.v`). The DE10 uses a
  `cyclonev_clkselect`; here it is `de25/ip_core/mm_clkmux.ip`, the Minimig, C64 and MegaCD ports' selector: glitch-free, low between
  the two, no enable port. The framework's own `de25_clkmux` is not used: its enable port broke placements in Minimig.
- Sites: `pll_core` `IOPLL_X63_Y0_N91`, `pll_vid` `IOPLL_X63_Y0_N84`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`: PCXT's set. N84 is
  free only without `MISTER_DE25_DDRAM2`. No fit of this set, nor of three outputs from N84, is recorded. **Fallback:** 57.27 and 28.636 at N84, and 25.2 from
  a PLL of its own at `IOPLL_X106_Y2_N346` on `PLL_REFCLK` and `PLL_REFRST`, with the same selector.
- `clk_video_out_ps` (57.27 MHz, a quarter period late, for the DE10's video pins) is `clk_57_272`: the framework has its own pixel path.
- `clk_14_318` was a register used as a clock by the splash and three OSD notices. It is an enable on `clk_28_636`, at the same edges.
- Both locks pass two flops before the reset logic.

## Memory plan

- **SDRAM** (4 MB of the board's chip are addressed): main memory, ROMs, EMS, UMB. Not video.
- **Block RAM**: the four EGA planes, the 64 KB mode 13h framebuffer, microcode, boot picture, line buffers, disk buffers.
- **HPS DDR**: only the frame buffer of the "350-line CRT" option (off by default). A line needs about 12 bursts of 32 words in 63.6 us and the DDR
  answers in about 0.5 us, so it does not need the second DDR: `MISTER_DE25_DDRAM2` is not set.

### Video memory

Upstream's five 64 KB memories have two ports on two unrelated clocks: the CPU's on `clk_chipset`, the raster's on `clk_card_video`. **Agilex 5 has no such
RAM** (Quartus error 22556). Two copies of each would need 320 M20K, which do not fit beside the rest. So each is one `a5_tdp` with both ports on `clk_100`:
160 M20K in all.

**The CPU's port is exact.** `clk_100` has an edge at every edge of `clk_chipset` and one between them. What the DE10's RAM takes at a chipset edge is registered at
that edge and used at the next `clk_100` edge; its data is there before the next chipset edge. The latches, `cpu_ready` and the byte the CPU reads come
in the DE10's clock. Only the RAM's own contents change 10 ns later. The path from a RAM to the first register has 10 ns instead of 20, and the
multiplexer over the RAM's 32 blocks is in it. Nothing else may be:

- **Planes**: the byte for the CPU (`cpu_data_out`) is formed behind the latches instead of in front of a register of its own.
- **Mode 13h framebuffer**: its byte does not go through `Peripherals.sv`'s long selection for `data_bus_out`. It has a register of its own, `data_bus_out_vga`,
  loaded at the same edge and 0 for every other source, and `Chipset.sv` ORs the two. Same byte, same clock. The price is one OR behind the registers of the bus.

**Port B can write, but never does.** With `wren_b` tied to 0 an array has one writer and two readers, and Quartus may build that as two copies: 320 M20K, which
do not fit. It did so for the SNES port's sprite memory, and did not for its `BRR_BUF`, which has the same shape. So `wren_b` comes from a register that is always 0 and
that `preserve` keeps (`pb_we`). Memories with a write on both ports came out as one RAM in the NES and SNES ports. For these five that is still to be seen: "Risks", 2.

**The raster's port goes through `de25/rtl/vram_read_cross.sv`**, new logic. A read writes its address into one of two slots and flips a toggle. The toggle passes
two flops on `clk_100`, the still slot goes into the RAM's address register, and the data into a holding register of its own. The worst arrival is 50 ns after the
request; two clocks of 28.636 MHz are 69.8 ns. A slot is written again two reads later at the earliest, 69.8 ns on, and is read within 30 ns.
No unsynchronised signal reaches the RAM.

- **EGA planes**: upstream's RAM answers after one clock and holds the data; the valid flag, with which the EGA and text logic takes it, comes after two. The crossing
  has the data there by then, so every EGA and text mode has its data in the DE10's clock.
- **Private VGA rasters** (mode 13h, unchained 256, planar 16): these ask for a byte in every clock and take it one clock later, which no crossing can do. They
  follow a fixed raster, so they ask two clocks early (`ahead_*` in `vga_mode13_timing.v`) and take the byte in the DE10's clock. Selection within a word,
  blanking, palette and sync stay with the present position.

What is not the same as on the DE10, all of it in the private VGA rasters or below one clock:

1. A change of start address, pan, line compare or line repeat reaches these rasters' addresses two video clocks (70 to 80 ns) later in the picture. Software changes
   them in blanking or at a line's end.
2. The first two clocks after such a raster is switched on show old data. This is at most one source pixel at the top left, in the first frame only.
3. A byte the CPU writes in the same instant the raster reads it is undefined on both boards.

### SDRAM

`KFSDRAM.sv`: T = 20 ns, CL 2, one bank, precharge after each access. Rules of the chip (IS42VM16320G-6) against the text:

| Rule | Chip | Here |
|---|---|---|
| tRCD, tRP | 18, 18 ns | 20, 20 |
| tRAS | 42 | 80 (write), 120 (read) |
| tRC | 60 | 100 or more |
| tRFC | 80 | 100 |
| tWR | 15 | 60 |
| start-up | 200 us, precharge, **8 refreshes**, mode | DE10 text: 2 refreshes. DE25 text: 8 |
| refresh | 8192 in 64 ms | while the CPU runs, in the first idle bus state 2 us after the last; forced after 400 clocks |

- **A stated exception:** when the bus is idle for good, the forced refresh gives 8192 in 66 ms, 3 % over the sheet. It is kept, because another number would move the
  clock at which a refresh can hold READY, and so the guest's timing. The strict value is `sdram_force_refresh` 380.
- **Do not add a clock of latency here.** At the three slower speeds the CPU's cycle trusts that the access ends in time; READY does not wait for it.
- `RAM.sv`'s DQM pins came from logic and were 1 only in `WAIT`. They are held at 0. **That is safe in this core only**: here a write that has been accepted stays in
  `RAM_WRITE_1` and `RAM_WRITE_2` until it is done, so only a dropped read reaches `WAIT`. In PCjr and Tandy1000 a write can end there too, and DQM = 1 stops it.
- **The DE25 text of `KFSDRAM.sv` is PCjr's** (its commit 8f81d08, also in Tandy1000). Only upstream's own refresh condition in `IDLE` differs, by one pair of brackets.
  It has one output-enable register for each data pin (`sdram_dq_io_n`), and a flag (`refresh_sent`) in place of reading CS, RAS, CAS and WE back, in the same
  clock. The command registers then feed pins only and can sit in the I/O cells.
- **DQ 15 to 8** are written as constant 0 and never read, so Quartus removes their data registers and keeps the output enables. `de25/sdram_io.allow` says so to the
  framework's check after the fit.
- `CHIPSET`'s `sdram_clock` input takes `clk_chipset`, not the pin's clock as upstream: that one is shifted here.

**Phase.** 16016 ps is computed, not measured, from the N64 port's board result with the same capture clock: a READ's data is stable at the pins' registers from about 50 to
64 ns after its command left, and is taken at 60. Expected clean range 13500 to 18500 ps. Sweep 12000 to 19000 on the board. If the window is too narrow, take the data on the
falling edge first and then in the present register: same latency, a centre near 10000 ps.

**Which reset starts the chip's power-up sequence again:** only the framework's `RESET` or a lost PLL lock (`reset_sdram_wire`, `PCXT-EGA.sv` line 631). The menu's reset (`status[0]`) and the button (`buttons[1]`) reset the
machine alone (line 618), and a disk or ROM file neither. After `RESET` the "BIOS loaded" flags are clear too (lines 845 to 872), so the machine stands still until Main has sent the BIOS files again.

### Other block RAM

| RAM | Shape | Here | M20K (EST) |
|---|---|---|---|
| Video memory | 5 x 64K x 8 | above | 160 |
| Microcode | 4K x 32 and 4K x 8 | upstream's text | 8 to 10 |
| Boot picture | 32K x 8 | `"M20K"` | 16 |
| IDE buffers | 2 x 4K x 16, both ports write | `dpram` in `de25/rtl/pcxt_ram_a5.sv` over the framework's `a5_tdp` | 8 |
| Floppy FIFO | 1K x 8, read without a clock upstream | `de25/rtl/simple_fifo_a5.v`: read one clock early, with a bypass | 1 |
| 350-line frame FIFO and lines, scan doubler | up to 2K x 18, 512 x 64 | `"M20K"` | 8 |
| Credits | 8K x 10, 1K x 8 | `jtframe_dual_ram` with one clock (both its clocks are tied here; `JTFRAME_AVATARS`, not set, stops the build) | 5 |

The `.mem`, `.hex` and `.bin` files, and the 82xx chips' headers, are found through `SEARCH_PATH`. Check them in the first synthesis report: without the microcode the CPU does nothing.

## What Quartus Prime Pro would have built wrong

All fixed under the macro. The first five are silent.

- **278 uses before the declaration** in 11 files, among them the SDRAM's clock, `reset` and `processor_ready`. The declarations are moved up; `de25/tools/fwdref_scan.py`
  finds 0 in the core's files now.
- **Five accumulators with an initial value inside `always`** (`Peripherals.sv`, `rtc.v`). They would restart on every clock: no FM or C/MS sound, no clock
  chip, and the first write to the Tandy sound chip would hang the CPU. They are at module scope.
- **A macro from another file.** `jtopl_csr.v` writes the two waveform bits only under `JTOPL2`, which `jtopl2.v` defines in its own text. Quartus 17 carries it over to
  the files after it; Pro reads each file alone, so every FM voice would have been a sine. The bits now depend on the register's width. It is the only such macro in the core.
- **A use inside a macro**: `` `TXIDLE `` in `MSMouseWrapper.v` reads `PS2Tr_STM` above its declaration: a dead serial mouse. `fwdref_scan.py` does not see it, slang does.
- **Bits without a driver**, now 0 as Quartus 17 makes them: `port_c_in[7:4]`, `system_signals[15:14]` and `[10]` in `mcl86_eu_core.sv`. `compr` (called from two blocks) is automatic.
- `gamma_bus` and `SD_*` with two drivers; `io_channel_check` and the CRTC's `nCLKEN` open; the EMS map written with `=` and `<=` in one block; `VIDEO_ARX` and
  `VIDEO_ARY` written in a process; `reg`s driven by ports; `"M10K"`; `altsyncram`; packages included three times each (listed once here).
- The menu string has no `?:` that shortens a text (Main would stop at the zero bytes): `tb/de25/pcxtega_confstr.py` evaluates it.

## Macros

| Set | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link to Main, its video, the pixel clock's trim (`pll_pix` only) |
| `MISTER_LW_PAD` | joysticks on the fast link |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the OSD through the mailbox |
| `MISTER_OCRAM_FIO`, `_FIO_GAP=4`, `_UIO`, `_FIO_SELS=13`, `_IDE` | ring 1 for what goes to the IDE and floppy controllers, and for menu and picture messages. Mask 13 has no file select, so BIOS files stay on the link |
| `MISTER_DE25_UART` | COM2 and the MPU-401 to Linux, `/dev/ttyS1` (docs/DE25-UART.md) |
| the seven `ENABLE_*` | `config.tcl`'s |

| Not set | Reason |
|---|---|
| `MISTER_LW_KBM` | refuses a core with `PS2DIV`; the core takes PS/2 bytes |
| `MISTER_LW_EVT`, `MISTER_LW_OSD` | the host does not serve them on this board |
| the OCRAM sector tier and captures | reading the floppy FIFO with 0x62 removes its data, so that command must stay on the serial link |
| `MISTER_DE25_DDRAM2`, `MISTER_DUAL_SDRAM` | no use |

## Host links

| Traffic | Carrier here |
|---|---|
| OSD | OCRAM mailbox |
| Pads, sticks | lightweight bridge |
| Keyboard, mouse, status, BIOS files | serial link |
| Floppy and hard disks, towards the core (0x61) | OCRAM ring 1 with a Main that knows C_CAPS bit 14, else the serial link ([DISK-LANE.md](DISK-LANE.md)) |
| Reads from them and the poll (0x62, 0x63), clock chip | serial link. Reading the floppy FIFO with 0x62 removes the data, so 0x62 must stay there |

The guest waits for its disks by polling, so the link's speed changes loading time only. Main must know the core by the name `PCXT-EGA`, as on the DE10.

## What this board does not have

- COM2 and the MPU-401 are there: they reach Linux as `/dev/ttyS1` through the framework's serial lane, switched on 2026-12-25, not tried on a board. It needs the kernel's part, which is not merged.
- **MT32-pi** and the "USER I/O" option: no user port. The menu lines are gone and the option is held off, whatever a saved setting says.
- **The second SD card**: no slot. `KFMMC` is not in the build, its menu line is gone, and the IDE controller is told it is not used.
- Analog video. The "350-line CRT" option stays and shows through HDMI.

## Constraints

`PCXT-EGA_DE25.sdc` replaces `SYSTEM.sdc`. Kept: the false paths between the machine's clocks and the video clocks, the 17.5 ns bound from 25.2 to 57.27 MHz, and the first
flops of the synchronisers. 28.636 to 57.27 MHz is timed. **Most of upstream's `set_max_delay` bounds have no effect**: they lie under its own clock-to-clock false paths, which win.
Here they are `set_data_delay`, which holds beside a false path.

New: 28.636 and 25.2 MHz are exclusive after the selector; the card's settings on their way to the memory (`*_sync1`); and the bounds `vram_read_cross.sv` rests on: 5 ns for the
toggle, 10 ns for the address, 12 ns for the data. With those, `tb/de25/vram_cross_model.py` finds 2.3 ns to spare.

Left out: SDIO, `pll_hdmi_adj`, the HDMI and framework registers (the shell has its own SDC); the SDRAM pin delays (the phase is found on the board); the clock made of
`clk_14_318` (gone); the lines about `CLOCK_VIDEO_OUT_PS` (the same clock now).

A register name that matches nothing gives a critical warning from `PCXT-EGA_DE25.sdc`: read the first timing report for them.

## Size

Upstream publishes no fit figures and no DE10 fit report was found. These are bounds and estimates, confirmed by no tool.

| | Estimate | Device | |
|---|---|---|---|
| ALMs | 28,000 to 37,000; 43,600 to 45,100 at most, because the core fits the DE10 | 46,800 | 60 to 79 %; 93 to 96 % at most |
| M20K | 265 to 285: video memory 160, the rest of the core about 50, mixer about 10, shell 50 to 61 | 358 | 74 to 80 % |
| DSP | about 40 | 188 | 21 % |
| PLLs | 5 | | |

It counts the shell at 11,700 to 13,200 ALMs (audit C16). Levers if it is tight, in order: `MISTER_DISABLE_ADAPTIVE`, `MISTER_DISABLE_SPI_PAD` (both commented in the qsf), then the framework's own
size work. No feature of the core is a lever. `CONF_STR_BRAM(1)` is already used.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre PCXT-EGA_DE25` | passed, 0 findings |
| the same with the framework's tools of 9c67d31, in a scratch copy | passed, 0 findings; all 7 DE10 macros set, `SYSTEM.sdc` ported |
| `lint-a5.sh --strict --allow-missing` | PASS, 29 listed. The vendor baseline was not fetched |
| `tb/de25/static.sh` | PASS, 10712 checks; 12632 with `de25/baseline` in place |
| `tb/de25/manifest.sh` (no baseline outputs), `tb/de25/powerup.sh` | PASS |
| `tb/de25/pcxtega_de10_same.py` | PASSED |
| `tb/de25/pcxtega_confstr.py` | PASSED, 1730 bytes, 0 zero; with `--serial` 1752 bytes, 0 zero |
| `de25/tools/fwdref_scan.py` on the core's files | 0 forward references; 4 in the framework's `sys/gamma_corr.sv`, `hq2x.sv`, `scandoubler.v` |
| `tb/de25/vram_cross_model.py`: event times of the crossing in Python, not the Verilog | PASSED, 89,122 reads, both rates, 400 phases each |
| the same with `de25/baseline` in place, `--strict` alone; and with the tools of `de25-fix-tools` 627cba3 in a scratch copy | PASS; `port-check` 0 findings |
| `tb/de25/pcxtega_elab.sh`: `de25_top` with the qsf's macros and lists in Verilator, `emu` in slang (each file alone) and in yosys, driver by driver | PASSED; 7 planted faults caught; each allowance names file, message and reason |
| `tb/de25/pcxtega_equiv.sh`: changed files against their DE10 text, proven by yosys | PASSED: 8237, 8259, mouse, floppy, IDE, `hps_ext`, SB DSP, `UM6845R`, frame buffer capture and readout, splash, monochrome, CPU core, OPL2, credits, scan doubler, five clock enables, clock chip, and `Peripherals.sv` with its modules as black boxes; 4 planted faults caught |
| `tb/de25/pcxtega_disk.sh` | the whole machine with its disks, every case once: link and ring 1, a reset of the machine and ten of the drive in a read, the five races of [DISK-LANE.md](DISK-LANE.md): right, images too; the guard removed and a lost word caught. With the three rules of [DISK-LANE.md](DISK-LANE.md) in `ide.v`: every arm passed, `gap` (the old answer between a second command's registers and the command) among them |
| `tb/de25/ide_late.sh` | `ide.v` clock by clock: commands, register writes and resets of a program that does not wait, over the host's poll and answer, and 1500 random programs; every sector of the disk compared | passed, 38,190 cases; the DE10's text and eight planted faults fail |
| `tb/de25/pcxtega_vram.sh`: the video card in lockstep with upstream's text, clock for clock | PASSED in 8 arms: three phases at each rate, and each rate with the video clock changing between the two more than 2000 times while the picture runs; 141 million video clocks, 0 differences. Five EGA and text modes, mode 13h, unchained 256 and planar 16 colours, scrolled, split and panned; 48,000 CPU accesses an arm under random register settings. Six planted faults caught |
| `tb/de25/pcxtega_sdram.sh` | PASSED at 16016, 13500 and 18500 ps (80,000 accesses each, no timing rule broken, 8 start-up refreshes, longest gap 8.08 us); 6000 and 23000 ps fail as they must; 6 planted faults caught; upstream's two SDRAM benches pass |
| `tb/de25/pcxtega_upstream.sh`: upstream's own benches on both texts | PASSED: chipset 17, 8088 and 8086 7, sound 8, EGA 29; the planted fault is caught. Left out: `vga_framebuffer_tb`, `vga_planar16_renderer_tb` and `vga_unchained256_renderer_tb`, which look at pins this port changes on purpose; the lockstep has the same modes, split screens and panning |
| `tb/de25/simple_fifo.sh` | PASSED: 1,000,000 clocks, 0 mismatches; 3 planted faults caught |
| `hdmi.sh`, `f2h_ocram.sh`, `parity.sh`, `same16754.sh` | PASS here |
| `run.sh`, `run_ddr.sh`, `lp4b.sh S L D G`, `ddr_ll.sh T`, `pclk.sh`, `si5332.sh` | not repeated here: they test only framework files, which are byte for byte those of the PCXT port, where they passed; `run.sh`'s arm V failed there on a Verilator 5.053 style warning (PROCASSINIT) in framework text |
| Synthesis, fit, timing, board | see the status at the top |
| `emu` as a whole | **not run** |

### Owed before the first build

Nothing that a simulator or a lint can show, except this: `emu` as a whole has been elaborated, not simulated (menu, mixer, gamma, the 350-line frame buffer on the HPS DDR).

`pcxtega_vram.sh` takes a list of its arms, `pcxtega_upstream.sh` one of its sets, and `DE25_TB_BASEDIR` a directory with upstream's text for a machine without this repository's history. An arm of
the video bench runs 10 to 35 minutes. `tb/de25/all.sh`, `top.sh` and the framework's `de10_same.sh` need the Template's own files or history and cannot pass here; this core's counterparts are
`pcxtega_elab.sh` and `pcxtega_de10_same.py`.

In the first build, before anything else: ipgen's two PLLs and the selector; **after synthesis, and before any time goes into a fit, the five video memories as
one RAM of 32 M20K each** (`mem_rtl_0` alone, no `mem_rtl_1`); no 16754, 16788 or 16746 in a core file. In the first timing report: the paths at 100 to 50 MHz from the five
RAMs to `latch_plane*` and `data_bus_out_vga`.

## Risks

1. **The video memory crossing** is right in simulation, where nets have no delay. On the chip it rests on the bounds under "Constraints". Sign on a board: wrong or shifted columns.
   If it cannot meet timing, a second copy of the framebuffer alone (32 M20K more) serves packed mode 13h without a crossing; the planes still need it.
2. **The five video memories may be built twice** (320 M20K, about 425 to 445 in all, against 358): the core could not fit. `pb_we` is there to prevent it and is not
   proven. Synthesis shows it. If it fails, a memory with a real multiplexed write on port B, or a quad-port form as in the SNES port's `BRR_BUF`, is the next step.
3. **`emu` as a whole has not been simulated.** 39 core files changed, some by a tool.
4. **Clocks**: three outputs from the PLL at N84 and a selector have no recorded fit together. The fallback is above.
5. **Timing** of the CPU and the video memories at 100 MHz with 160 M20K spread over the device, and of 28.636 to 57.27 MHz across the selector, which delays one side only.
6. **Fit**, if the DE10 build is nearly full. Get its fit report first if someone has one.
7. **The SDRAM phase** with this controller.

## Framework requests

1. Done in dddef12: the serial lane to Linux for `UART_*`.
2. The shell should hold `UART_CTS` and `UART_DSR` at 1 when nothing is connected (audit C24). This port does it itself.
3. A keyboard and mouse lane for cores with `PS2DIV` and `PS2WE`.
4. A clock selector without an enable port, and without a second PLL's rate file, from `make-ip.sh`. Three cores and this one carry the same `mm_clkmux.ip`.
5. A faster lane for the `EXT_BUS` command 0x61.
6. An address-crossing read port like `vram_read_cross.sv` as a shared module: every core with a two-clock video memory needs one.
7. Import the tools of 9c67d31 or later when this tree is refreshed; `de25/de10_revision`, which they require, is already here.

## Framework faults that touch this core (audit of 2026-12-24)

They are fixed centrally; nothing here patches the framework. Check this list when the import is refreshed.

| Fault | Here |
|---|---|
| C24: `UART_CTS` and `UART_DSR` read as asserted | fixed in dddef12; the core reads the lane's lines. `PCXT_DE25_NO_UART` (not set) still holds them idle |
| C4: the DE10 qsf's SDC files and macros are not compared | the tools of 9c67d31 confirm both |
| C5: nothing checks the SDRAM pins' I/O registers | read the fit report's rows for address, command and `SDRAM_DQ`; bits 15 to 8 have an output-enable register only (`de25/sdram_io.allow`). The tools of 9c67d31 check it |
| C1, C2, C17, C18: `build.sh` can end well after a timing miss, an SDC line not applied, a wrong HPS IO hash, or with an old image | until the import is refreshed, read `sta.rpt`, `PCXT-EGA_DE25.sdc`'s critical warnings and the hash by hand |
| C6: a PLL value the IP cannot make is replaced | compare with "Clocks" after ipgen |
| C19: a lost initial value (16754) in a core file is only listed | the list must be empty |
| C16: the shell is larger than documented | counted in "Size" |

Not touched: C3 and C20 (no clock made in the core), C7, C14 and C21 (no `arcade_video`, `video_cleaner`, `screen_rotate` or `sd_card`), C12 and C15 (no sector
slot), C13 (no second DDR port), C22 (no tape input), C32 (no 8-bit framebuffer).

## Upstream bugs found (nobody was contacted)

1. `PCXT-EGA.sv`: `gamma_bus` is driven by the core and by `hps_io`, and the mixer reads bits nobody drives, so gamma cannot work. It is repaired here:
   **gamma now has an effect on this board when it is on.**
2. `PCXT-EGA.sv`: `uart_dcd` reads `UART_DTR`, the core's own output, so COM2 sees a carrier whenever the guest raises DTR. Kept as it is.
3. `PCXT-EGA.sv`: `SD_SCK`, `SD_MOSI`, `SD_CS` driven twice; `uart2_*` nets without a driver.
4. `KFSDRAM.sv`: two refreshes at start-up instead of eight; a forced refresh 3 % over 64 ms; the SDRAM pin's clock at the controller's own phase.
5. `Peripherals.sv`: `ega_mem_map_sel_cfg` crosses from the video clock into the CPU's address decoder without a synchroniser.
6. `SYSTEM.sdc`: many of its `set_max_delay` bounds have no effect, see "Constraints".

## Board test plan

In this order; each step needs the one before it.

1. An SDRAM tester with this controller's settings at 50 MHz, phases 12000 to 19000 ps in steps of 500, cold and warm. Put the middle of the window in `de25/core_mhz`.
2. POST with a Micro8088 or IBM 5160 BIOS and an EGA BIOS, ten cold starts. Memory count. DOS from a floppy image, then from a hard disk image. Copy files both ways and compare them.
3. EGA text, 320x200, 640x200 and 640x350, smooth scrolling and split screen; CGA programs; the 5151 and 5153 monitor settings. Compare the pictures with a DE10-Nano's.
4. Mode 13h through `VGATSR.COM`, "Native 70Hz" and "TV 60Hz", changed twenty times each way: this switches the video clock. Then unchained 256 colours with scrolling, planar 16 colours, and Titus the Fox and Prehistorik 2 (palette).
5. The "350-line CRT" option in both settings.
6. One speed test (Landmark, CheckIt or TOPBENCH) at 4.77, 7.16, 9.54 MHz and Max, as 8088 and as 8086, and one that writes to video memory. All must equal the DE10-Nano's.
7. Sound: OPL2, Sound Blaster DMA, C/MS, Tandy sound, speaker.
8. Mouse on COM1, joysticks, keyboard with fast repeat, Ctrl-Alt-Del, clock chip, EMS and UMB (a memory test).
9. OSD: every line, save the settings, start again. Gamma on and off. Screen shot. `vsync_adjust` 0, 1, 2.
10. Four hours of a demo loop, warm.
11. COM2 to Linux at 115200, MPU-401 to a USB MIDI device.

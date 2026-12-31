# Tandy1000 on the DE25-Nano: port notes

Status: ported, elaborated and simulated, **built (`.rbf` with SHA-256 a1586e2d…: 21,830 ALMs, timing met), DOS and the disks tried on a board**. The whole core runs a test program in simulation with the DE10's bus cycles, wait states, picture and
sound ("Checks"). This branch, `de25-disk-pilot`, sends the disks' data
over ring 1 of the OCRAM mailbox: **tried on a board over both paths** (results in [DISK-LANE.md](DISK-LANE.md)). The framework is the Template's `de25-framework` branch at
6ac7cdb, in commits of its own, and one addition the Template does not have yet: `MISTER_OCRAM_IDE` (`sys/ocram_cfg.vh`, `sys/hps_io.sv`, two documents, two lists of the benches). The base is upstream's f160597 ("Release 20261203"), DE10 revision `Tandy1000`.

The PCXT core also has a Tandy 1000 machine. Its memory controller and top level are other code, so this port is not replaced by it.

## The DE10-Nano text

Every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file only the DE25 build lists: with the macro undefined, each file is upstream's,
byte for byte after the conditionals are resolved (`tb/de25/tandy_de10_same.py`). `sys/` is the framework's.

**Build DE10 images from upstream's tree, not from this branch.** `emu` keeps upstream's port list there, and the framework's newer `sys_top.v` connects five ports it
does not have (`LFB_FMT`, `LFB_BASE`, `LFB_WIDTH`, `LFB_HEIGHT`, `LFB_STRIDE`). The fix is `` `include "sys/emu_ports.vh" `` on both boards, for upstream to choose.

## Clocks

| PLL, output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `pll_core` 0 | `clk_100`: CPU core | 100 MHz | 100 MHz | 0 ppm |
| `pll_core` 1 | `clk_chipset`: chipset, `hps_io`, SDRAM controller | 50 | 50 | 0 |
| `pll_core` 2 | the SDRAM chip's clock | 50 at 0 ps | 50 at 16000 ps | 0 |
| `pll_vid` 0 | `clk_28_636`: CGA and Tandy video | 28.636364 | 28.636364 | 0 |
| `pll_vid` 1 | `clk_57_272`: mixer, `CLK_VIDEO` | 57.272727 | 57.272727 | 0 |

- `de25/core_mhz`: 50 x 64 = 3200 MHz, divided by 32, 64, 64. The phase step is 39 ps, so the pin gets 16016 ps. `de25/vid_mhz`: 50 x 63 = 3150 MHz, by 110 and 55. One PLL
  cannot make both: their common multiple is 6300 MHz.
- Both take the board's 50 MHz clock. No core clock comes from the trimmable V16 input. Nothing is reconfigured. CPU speeds, timer, sound and serial rates are
  clock enables, as upstream. The two PLLs start independently of each other, on the DE10 too; no crossing depends on their phase.
- `clk_114_544` (Hercules only, `ENABLE_HGC=0`) is not made; the nets that name it are 0. A Hercules build would add it: 50 x 252 / 5, divided by 88, 44, 22, makes all three exactly.
- `clk_video_out_ps` is 57.27 MHz a quarter period late on the DE10, for its pins. Here it is `clk_57_272`, because the framework has its own pixel path. Colour, sync, blanking and the pixel
  enable leave one 57 MHz clock later, together. Nothing of it feeds back into the mixer (`pre2x_LHBL` and `pre2x_LVBL` have no reader), so PCjr's extra step is not needed.
- Sites: `pll_core` `IOPLL_X63_Y0_N91`, `pll_vid` `IOPLL_X63_Y0_N84`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`: PCXT's and PCjr's set. N84 is free only without
  `MISTER_DE25_DDRAM2`. `pll_ddr` is in bank 6F, away from the SDRAM pads: at the Template's `X121_Y31_N846` it moved their timing in the NES core. This set has no recorded fit: read the
  sites and the HPS IO hash in the first fit report.
- **Fallback for `pll_vid`** is MemTest's set, and it takes four changes together: (1) `pll_vid` to `IOPLL_X106_Y2_N346`; (2) its reference from `CLK_50M` to `PLL_REFCLK`, its reset to `PLL_REFRST`, because a PLL
  there never locked on `CLK_50M` (`docs/DE25_PLL.md`, 2.2); (3) both outputs through a `de25_clkgate`, enabled by a register on `CLK_50M`, as in the PSX core's `de25/rtl/pll2.sv`;
  (4) `pll_ddr` to `IOPLL_X121_Y31_N846`, because `X121_Y6_N846` and `X106_Y2_N346` reach one clock gate between them (Error 175001).
  MemTest's set runs on the board, but with one gated output. This core needs two gates there, which nobody has fitted; N84 needs none and stays on `CLK_50M`. That is why N84 comes first.
- **Registers used as clocks** are enables here, on the same edges: `clk_14_318` (splash, resets), `HSYNC` (the CRTC's vertical sync delay), `ce_pixel_cga` (`HBlank_fixed`).
- In the CRTC, `vsync_raw` is `VSYNC_r` one clock later, and on the DE10 `HSYNC` reaches the delay line's clock after `vsync_raw` has moved. So the text here takes `VSYNC_r`.

**One doubt.** `HSync` and `ce_pixel_cga` change on the same 28.6 MHz edge, and `ce_pixel_cga` clocks `HBlank_fixed` on the DE10. Upstream puts no constraint on that clock, so routing decides which
value it samples. This text takes the **new** one, for the same reason as `VSYNC_r` above: a clock made by a register normally arrives after the data has moved (`tb/de25/tandy_border.sh`
simulates that reading, equal on every clock after the first blanking). `HSync_d` holds it, and the
comparison reads it one stage earlier, so `HBlank_fixed` moves on the DE10's clock. If board step 6 shows both border edges one 14.3 MHz pixel early, the DE10 samples the old value: use upstream's two lines
(`HSync`, `HSync_del == 2'b01`) here too. Only "Border: Yes" without the scan doubler is affected.

## Memory plan

- **SDRAM**, the first chip: main memory, EMS, BIOS. One byte a word, one bank.
- **HPS DDR**: not used by the core. `MISTER_DE25_DDRAM2` is not set.
- **Block RAM**: video RAM, microcode, fonts, credits, disk buffers.

### SDRAM controller

T = 20 ns, CL 2, single words. Read from `KFSDRAM.sv` and the chip's sheet (IS42VM16320G-6):

| Rule | Chip | Here | |
|---|---|---|---|
| tRCD, tRP | 18, 18 ns | 20, 20 | 2 ns to spare |
| tRAS | 42 | 80 (write), 120 (read) | |
| tRC | 60 | 100 or more | |
| tWR | 15 | 60 | |
| tRFC | 80 | 100 | |
| refresh | 8192 in 64 ms | in idle bus slots; forced after 400 clocks | about 66 ms if every one were forced (a halted CPU). Left alone, because a change could move a wait state |
| start-up | 200 us, precharge, 8 refreshes, mode | the same; **the DE10 text sends 2 refreshes** | fixed here |

**No cycle changes while the machine runs, so the CPU's wait states are the DE10's.** `KFSDRAM.sv` and `de25/rtl/vram.sv` are the PCjr port's files, byte for byte (its 8f81d08, a5b73bd). Under `MISTER_DE25`:

1. **Eight start-up refreshes**, 160 ns apart: 48 clocks more, at power-up only.
2. **One output-enable register for each data pin**, with the value and cycle of upstream's single one (0 = drive), so that each can sit in its I/O cell.
3. **The refresh counter has its own flag** in place of reading RAS, CAS, WE and CS back. Those registers then feed pins only.
4. **DQM comes from registers**, with the same value in the same cycle. **It must never be tied to 0.** When a write strobe ends in the clock in which the controller takes the request,
   the WRITE still goes out, with address and data already 0, and only DQM = 1 stops it from clearing column 0 of a row (`RAM.sv`, state `WAIT`).
5. The controller runs on `clk_chipset`. Upstream clocks it from the pin's net, which has a shifted clock here.

**Phase: 16000 ps, an estimate.** The data is taken three clocks (60 ns) after READ reaches the pins. With about 5 ns for the way to the chip and back (inferred, not measured) the phase must
lie between about 12.5 and 19 ns. In `tandy_sdram.sh`'s model (pins 3 ns, clock 4 ns, 4 ns back) 9 to 12 ns fail and 12.6 to 21 ns pass. 180 degrees (10000 ps) should fail. The sweep is the
first board test.

### Block RAM

| RAM | Shape | Here | M20K (EST) |
|---|---|---|---|
| Video RAM | 128K x 8, CPU at 50 MHz, picture at 28.6 | `de25/rtl/vram.sv`: two copies over the framework's RAMs, hold registers outside | 128 |
| Hercules RAM | 64K x 8 | not made: `generate if (ENABLE_HGC)` | 0 |
| Microcode | 4K x 32 | upstream's text | 8 |
| IDE buffers | 2 x 4K x 16, both ports write | `dpram` in `de25/rtl/dpram_a5.sv` over the framework's `a5_tdp` | 8 |
| Character ROM | 4K x 8 | one address, the blank rows applied after the register: same value, same clock | 2 |
| Credits | 8K x 10, 1K x 8 | `jtframe_dual_ram` with one clock, PCXT's text | 5 |
| Floppy FIFO | 1K x 8, read without a clock upstream | `de25/rtl/simple_fifo_a5.v`, PCXT's file | 1 |
| Scan doubler | 2 x 912 x 4 | `"M20K"`, one clocked read, the zero after a clear applied behind it | 1 |
| Splash | 4K x 8, no clock | upstream's: logic | 0 |

- The video RAM has no initial contents. Upstream loads the splash; the splash always starts within a few clocks of power-up, before the host has sent a setting, and the core copies those
  4,000 bytes itself in 80 us.
- The `.mem`, `.hex` and `.bin` files are found through `SEARCH_PATH`. Check them in the first synthesis report: without the microcode the CPU does nothing.

## What Quartus Prime Pro would have built wrong

All fixed under the macro. Most are silent.

- **Five accumulators with an initial value inside `always`** (`Peripherals.sv`, `rtc.v`): they would restart on every clock. The first access to the Tandy sound chip would **hang the CPU**, because its
  READY counts on that enable. AdLib and C/MS would be dead and the clock chip would stand still.
- **194 uses before the declaration** in 11 files, among them `EXT_BUS` (no disks) and `clk_chipset`. The declarations are moved up. `de25/tools/fwdref_scan.py` had missed one inside a macro, found by
  slang: `PS2Tr_STM` in `MSMouseWrapper.v`, which would have left the **serial mouse dead**.
- **OPL2's wave select**: `jtopl_csr.v` drives two bits only if `JTOPL2` is defined, and that `` `define`` stands in another file, `jtopl2.v`. Read file by file the bits have no driver, and every
  AdLib voice would be a sine. They are always driven here.
- `$readmemb` of `msg.bin`, 16384 words, into the credits' 8192: the second half is all 0. `rtl/common/msg_DE25.bin` is the first half.
- `HSync_del = 1'b11` (two digits in one bit), a constant in the EMS map's asynchronous reset condition, and `compr`, a static function called from two blocks: written plainly.
- **The menu string.** `cond ? "a" : "longer"` pads the short text with zero bytes, 102 of them here for the unused Hercules line, and Main stops reading at the first. The pieces are chosen directly;
  `tb/de25/tandy_confstr.py` evaluates the string and finds none.
- `gamma_bus` and `SD_*` with two drivers; nets written in processes; variables driven only by a port; three implicit nets in the CPU.
- `RAM.sv`'s output `case` without a default; the EMS map assigned with `=` and `<=` in one block (all `<=` now, no statement of the block reads it).
- Nets with bits that nobody drives, all 0 here: `port_c_in[7:4]` (the 8255 reads it), `SEGMENT[2]`, and `system_signals[15:14]` and `[10]` in the CPU, whose microcode reads the word. `build.sh`
  stops on each (16788). Nets that nothing drives **and** nothing reads (`clk_sys`, `INTA_n`, `de_o`, `pre2x_r/g/b`, some in `cga.v`, `hgc.v`, `jtopl`) are left: the NES build
  has the same kind (`last_sl` in `ppu.sv`), and its report does not name them.
- Open inputs, all tied to 0: `io_channel_check`, the CRTC's `nCLKEN`, two nets of the 8237.
- `"M10K"`, `altera_pll`, `altsyncram`, packages included three times each (listed once here).

## Constraints and files

`Tandy1000_DE25.sdc` replaces `SYSTEM.sdc`, the DE10 project's only SDC file. Its clocks: `de25_pll_core_outclk0` is `clk_100`, `1` `clk_chipset`, `2` the SDRAM chip's; `de25_pll_vid_outclk0` is `clk_28_636`, `1` `clk_57_272`.
Kept: the false paths between the 50/100 MHz clocks and the video clocks. 100 to 50 MHz and 28.6 to 57.3 MHz are timed.
**Upstream's `set_max_delay` bounds on the video bus have no effect**: they lie under its own clock-to-clock false paths, which win. Here they are `set_data_delay` 10 ns, which holds beside a false path.

Left out: `clk_14_318` as a clock (an enable now) and the lines about `CLOCK_VIDEO_OUT_PS` (the same clock now); the `hgc_*` registers (not built); single static levels, which the clock-level false
path covers; SDIO, OSD, scaler and `sys_top` lines (the shell has its own SDC); the SDRAM pin delays (the phase is found on the board).

Files of `files.qip` that `de25/files_de25.qip` does not list: `pll*.qip` (`de25/rtl/pll.sv`), `vram.v` (`de25/rtl/vram.sv`), `bram.vhd` (`dpram_a5.sv`), `simple_fifo.v` (`simple_fifo_a5.v`), `KFMMC` (no second SD slot),
and `ram.v`, `bios.v`, `clk_div3.v`, `cga_vram.v`, `cga_composite.v`, which nothing instantiates.

A register name that matches nothing gives a critical warning from `Tandy1000_DE25.sdc`: read the first timing report for them.

## Macros

| Macro | Why |
|---|---|
| `SYSTEM_VARIANT_TANDY`, `ROM_VARIANT_TANDY`, `ENABLE_TANDY_VIDEO`, `_TANDY_AUDIO`, `_TANDY_KBD`, `_CGA`, `_OPL2`, `_CMS`, `_EMS`, `_A000_UMB` = 1, `ENABLE_HGC` = 0 | upstream's default profile, `config.tcl` line for line. A missing one removes a device without a message. That file is not sourced, because it belongs to the DE10 project |
| `MISTER_DE25`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its HDMI path and the picture's clock trim. The trim does not reach a core clock |
| `MISTER_LW`, `MISTER_LW_PAD` | status, pads and sticks over the bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | OSD text through the mailbox |
| `MISTER_OCRAM_FIO`, `_FIO_GAP=4`, `_UIO`, `_FIO_SELS=13`, `_IDE` | ring 1 for what goes to the IDE and floppy controllers, and for menu and picture messages. Mask 13 has no file select, so BIOS files stay on the link |

Not set: `MISTER_LW_KBM` (refuses a core with `PS2DIV`), `MISTER_LW_EVT` and `MISTER_LW_OSD` (not served on this board), the mailbox's sector tier, `MISTER_OCRAM_LANE` (reads by capture: a second step), `MISTER_DE25_DDRAM2` (no use), and
`MISTER_DE25_UART` is set: the serial lane ("COM2").

## Host links

| Traffic | Carrier here |
|---|---|
| OSD | OCRAM mailbox |
| Pads, sticks | lightweight bridge |
| Keyboard, mouse | serial link: the core takes PS/2 bytes (`PS2DIV`, `PS2WE`) |
| BIOS files, 64 KB each at most | serial link |
| Floppy and hard disks, towards the core (0x61) | OCRAM ring 1 with a Main that knows C_CAPS bit 14, else the serial link |
| Reads from them and the poll (0x62, 0x63), clock chip | serial link. Reading the floppy FIFO with 0x62 removes the data, so 0x62 must stay there |

The guest waits for its disks by polling, so the link's speed changes loading time only. No `sd_*` slot, no save state and no ADC input is used by this core.

## COM2

COM2 (0x2F8) reaches Linux as `/dev/ttyS1` through the framework's serial lane (`MISTER_DE25_UART`, docs/DE25-UART.md), switched on 2026-12-25, not tried on a board. It needs the
kernel's part, which is not merged. Without the macro the six lines idle at 1 and the menu has no UART field. COM1, the serial mouse, works without it.
DCD follows the port's own DTR on both boards, as upstream.

## What this board does not have

- **The second SD card**: no slot. `KFMMC` is not in the build, its menu line is hidden, and the IDE controller is told it is not used, whatever a saved setting says.
- The user port. Upstream sends three signals there that have no driver, so nothing is lost.
- Analog video. The composite and scan doubler options stay and show through HDMI.

## Size

DE10 figures are upstream's README, default configuration, framework included. The rest are estimates, confirmed by no tool.

| | DE10 | DE25 (EST) | Device | |
|---|---|---|---|---|
| ALMs | 16,210 | 20,400 to 23,700 | 46,800 | 44 to 51 % |
| Block RAM | 403 M10K | 210 to 220 M20K | 358 | 60 % |
| DSP | 40 | 45 to 65 | 188 | 24 to 35 % |
| PLLs | | 5 | 11 | |

It counts the shell at 11,700 to 13,200 ALMs. Two levers are commented in the qsf (`MISTER_DISABLE_ADAPTIVE`, `MISTER_DISABLE_SPI_PAD`); neither should be needed. The tight path should be the 100 MHz CPU,
from the microcode ROM to its registers.

## Checks

All simulations ran on rented machines, from a copy of the tree without BIOS and disk images and with random bytes in place of the two character ROMs. "PASSED" is the script's own last line.

| Check | Result |
|---|---|
| `tb/de25/tandy_elab.sh` | PASSED: `de25_top` with the qsf's 19 macros in Verilator, `emu` in slang and yosys; 188 allowed hits (64 are one loop variable, most others open framework inputs), each with its reason in `tandy_elab.allow`, 0 others; 6 planted faults caught by their message |
| `tb/de25/tandy_machine.sh` | PASSED: 200 ms at each of six settings, 82 to 162 sums a setting equal, up to 499,414 bus cycles, no memory error counted by the program; 7 planted faults caught. Also 1.5 s of machine time (all but the 7.16 MHz setting): PASSED, 762 to 1356 sums equal |
| `tb/de25/tandy_disk.sh` | PASSED, 2026-12-30: the whole core with its IDE and floppy blocks, a guest of our own that copies and compares, a host that follows Main's text. Link, an older Main's session and the ring give the guest the same words, interrupts, requests and images (27 operations, two CPU speeds, three paces of the RAM); a record cut at 11 places, then a new start on the link; writes answered after 300 ms; the machine's reset in a record at 6 places, the drive's reset in a read; a file between two acts and in a pause; a core without bit 14; 8 planted faults caught; the four guards of `MISTER_OCRAM_IDE`. With the three rules of [DISK-LANE.md](DISK-LANE.md) in `ide.v`: every arm passed, `gap` (the old answer between a second command's registers and the command) among them |
| `tb/de25/ide_late.sh` | PASSED, 38,190 cases: `ide.v` clock by clock: commands, register writes and resets of a program that does not wait, over the host's poll and answer, and 1500 random programs; every sector of the disk compared; the DE10's text and eight planted faults fail |
| `tb/de25/tandy_equiv.sh` | PASSED: 11 changed parts proven equal to the DE10's by yosys (CPU, 8237, 8259, floppy, IDE, clock chip, mouse, character generator, colour converter, `hps_ext`, five clock enables); 1 planted fault found |
| `tb/de25/tandy_sdram.sh` | PASSED: 7,087,873 clocks, both texts equal, 41,646 reads checked, 0 errors of the strict chip model, longest refresh gap 8.2 us, 4 planted faults. Eight more seeds of 14 million clocks each: OK. Phases: see "SDRAM controller" |
| `tb/de25/tandy_vram.sh` | PASSED: 3,000,000 clocks, 3 planted faults |
| `tb/de25/tandy_video.sh` | PASSED: 200 mode changes, 100 million clocks, 0 differences, 3 planted faults |
| `tb/de25/tandy_border.sh` | PASSED: 742 lines, every sync width and offset, 2 planted faults. The first blanking after power-up is one pixel shorter than the DE10's and is left out |
| `tb/de25/simple_fifo.sh` | PASSED: 1,000,000 clocks, 3 planted faults |
| `port-check.py --pre Tandy1000_DE25` | passed, 0 findings; also with the tools of `de25-fix-tools` (627cba3), in a scratch copy |
| `lint-a5.sh --strict`, with the vendor's baseline (a copy of the PCXT port's) | PASS, 29 listed; the same with the tools of `de25-fix-tools` |
| `tb/de25/static.sh`, `manifest.sh`, `powerup.sh` | PASS (12632 checks) |
| `tb/de25/tandy_de10_same.py` | PASSED, 42 files |
| `tb/de25/tandy_confstr.py` | PASSED, 1291 bytes, 0 zero |
| `run.sh A B D P Q`, `lp4b.sh S L D G`, `ddr_ll.sh T`, `hdmi.sh`, `same16754.sh`, `f2h_ocram.sh`, `parity.sh`, `pclk.sh`, `si5332.sh` | PASSED here |
| `run.sh C`, `run_ddr.sh` | passed in the PCXT port, whose `sys/` and framework benches are the same bytes; not repeated here |
| `run.sh V` | not run here; in the PCXT port Verilator 5.053 stops with PROCASSINIT warnings on framework text |
| `KFSDRAM.sv`, `de25/rtl/vram.sv` against the PCjr port's | the same bytes |
| Any synthesis, fit, timing or board | Quartus and the board: see the status at the top; anything else named here: not run |

**What `tandy_machine.sh` does.** `emu` runs 1.5 KB of 8088 code of our own (`tandy_machine.py`) from its SDRAM, once in the DE10's text and file list, once in the DE25's. The program tests main memory, the A000 block,
four EMS pages and video memory, takes timer interrupts, plays AdLib, C/MS, the Tandy chip and the speaker, and shows text and 16 colours. Every bus cycle with its time, every pixel and a sample of the sound every 64 clocks are compared, at the four CPU
speeds, with the scan doubler and with the border. So the wait states are the DE10's, not only the controller's cycles. In the script's copies the one-second wait at power-up is 5 ms.

**Still open before a build:** nothing that a simulator can show is failing. **Not simulated:** disks, keyboard and mouse through the host (their logic is proven equal, `dpram_a5.sv` is not compared with `altsyncram`), the
boot picture's five seconds, gamma, the menu, and the framebuffer path to HDMI beyond the framework's own benches.

**Not for this tree:** `tb/de25/all.sh`, `top.sh`, `de10_same.sh`, `de10_same_faults.sh` and `tb/offstate.sh` need the Template's own files and history. `tandy_elab.sh` and `tandy_de10_same.py` stand in for them.

In the first synthesis report read warnings 16754, 16788 and 16746 one by one (each list must be empty for core files), the memory contents, and the RAM summary against the table above.

## Risks

1. **No Quartus has read it.** 27 core files changed; other tools accept them all. Sign: errors in the first synthesis.
2. **The SDRAM phase** is an estimate, and tRCD and tRP have 2 ns to spare.
3. **The second PLL's site** has no fit behind it with a core like this.
4. **The I/O cells of the SDRAM pins**: nothing in the framework checks them. At 50 MHz a register in the fabric should still do; read the `SDRAM_*` rows of the fit report.
5. One pixel of doubt at the border ("Clocks"): the DE10's own result is a race.
6. **The disks' lane** has met one test Main on one board (DISK-LANE.md, "Measured"). The bench's host gives sectors without Main's 1 ms rounds, so its times are too good.
7. The menu and picture messages ride ring 1 now too, also with an older Main.
8. The guest's reset and the video page register are used in the video domain without synchronisers, as upstream.

## Framework requests

1. Done in dddef12: the serial lane to Linux for `UART_*`.
2. The shell should hold `UART_CTS` and `UART_DSR` at 1 when nothing is connected. This port does it itself (audit C24).
3. A check that the SDRAM pins' registers sit in their I/O cells (audit C5).
4. A keyboard and mouse lane for cores with `PS2DIV` and `PS2WE`.
5. A form of `gamma_corr` for `video_mixer` that takes a pixel every two clocks (`gamma_fast` does, with three tables). Gamma would then work with the scan doubler too.
6. A shared per-core elaboration script, `de10_same` and forward-reference scan. PCXT, PCjr and this core each carry a copy.

## Framework faults that touch this core (audit of 2026-12-24)

They are fixed centrally; nothing here patches the framework. Check this list when the import is refreshed.

| Fault | Here |
|---|---|
| C24: `UART_CTS` and `UART_DSR` read as asserted | fixed in dddef12; the core reads the lane's lines |
| C4: the DE10 project's SDC files and macros are not compared | done by hand: `SYSTEM.sdc` is the only SDC, the 11 macros of `config.tcl` are in the qsf |
| C5: nothing checks the SDRAM pins' I/O registers | read the fit report |
| C1, C2, C17, C18: `build.sh` can end well after a timing miss, an SDC line not applied, a wrong HPS IO hash, or with an old image | read `sta.rpt`, `Tandy1000_DE25.sdc`'s critical warnings and the hash by hand |
| C6: a PLL value the IP cannot make is replaced | compare both PLLs' counters with "Clocks" after ipgen |
| C19: a lost initial value (16754) in a core file is only listed | the list must be empty |
| C16: the shell is larger than documented | counted in "Size" |

Not touched: C3 and C20 (no clock made in the core is left), C7, C12 to C15, C21, C22.

## Upstream bugs found (nobody was contacted)

1. `Tandy1000.sv`: `gamma_bus` is driven by the core and by `hps_io`, and the mixer reads bits nobody drives, so gamma cannot work. It is repaired here: **gamma now has an effect on this board when it is on,
   without the scan doubler.** With "Scandoubler Fx" or a forced scan doubler it stays without effect, as on the DE10: a pixel lasts two video clocks there, and `gamma_corr` needs four (it would mix neighbouring pixels).
2. `Tandy1000.sv`: `SD_SCK`, `SD_MOSI`, `SD_CS` driven twice; `uart2_tx`, `uart2_rts` and `uart2_dtr` go to the user port and have no driver.
3. `Tandy1000.sv`: menu texts chosen with `?:` contain zero bytes by the standard's rule. Quartus 17 evidently sizes them otherwise.
4. `Tandy1000.sv`: the SDRAM controller is clocked from the `SDRAM_CLK` pin's net. COM2's DCD reads the port's own DTR.
5. `KFSDRAM.sv`: two start-up refreshes; the chips ask for eight.
6. `SYSTEM.sdc`: its `set_max_delay` bounds on the video bus have no effect.
7. Open inputs: `io_channel_check` of the chipset, `nCLKEN` of the CRTC.
8. `Tandy1000.sv`: `SPLASH_RESET_HOLD = 17'd131072` does not fit 17 bits and is 0, so the reset after the boot picture is held for one clock, not 2.6 ms. The same on both boards; the main reset's own 1.3 ms follows.
9. `jtopl2.v`, `msg.bin`, `HSync_del`: see "What Quartus Prime Pro would have built wrong".

## Board test plan

In this order; each step needs the one before it.

1. An SDRAM tester with this controller at 50 MHz, phases 13000, 14500, 16000, 17500, 19000 ps, cold and warm. Put the middle of the window in `de25/core_mhz`.
2. Splash, then the Tandy BIOS: POST and the memory count to 640 KB, ten cold starts. Reset from the OSD and with the button.
3. **Three-voice sound first** (King's Quest or any Tandy game): it proves the sound chip's READY. Then AdLib (Monkey Island), C/MS (Silpheed), speaker, audio boost, stereo mix.
4. Floppy: boot a 360 KB DOS image, read, write; compare the files. Then a hard disk image with the XTIDE ROM: boot, copy both ways, compare.
5. Text in 40 and 80 columns, CGA graphics, 160x200 and 320x200 in 16 colours, 640x200 in 4, composite, each with and without the scan doubler. CRT offsets and sync widths.
6. "Border: Yes" with no scan doubler beside a DE10-Nano: the picture's left and right edges.
7. Speed: Landmark, CheckIt or TOPBENCH at 4.77, 7.16, 9.54 MHz and PC/AT, each equal to a DE10-Nano.
8. EMS at C000, D000 and E000 and the A000 UMB with a memory test; BIOS writable settings.
9. Keyboard with fast repeat, joysticks (analog, digital, swap), serial mouse with CTMOUSE.
10. The clock chip after an hour. A demo loop for four hours, warm.
11. OSD: every line, save the settings, start again. Gamma on and off, each with every "Scandoubler Fx" setting: it changes the picture without the
    scan doubler, and changes nothing (no wrong colours) with it. Credits on pause. Screen shot. `vsync_adjust` 0, 1, 2.
12. COM2 to Linux at 115200.

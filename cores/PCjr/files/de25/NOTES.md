# PCjr on the DE25-Nano: port notes

Status: ported, elaborated and simulated; **built (b34349c: 19,932 ALMs, setup slack +0.150 ns). Run on a board as `de25-pcjr-20261225`: starts.** What ran is under "Checks". The framework is the Template's `de25-framework`
branch at dddef12, in one commit of its own. The base is upstream's 0c3e124 ("Release 20261303").

**For the owner to decide:** the PCXT core also has a PCjr machine. Its memory controller, CRTC, UART and top level are other code, so this port is not
replaced by it, but a separate PCjr image may not be wanted.

## The DE10-Nano text

Every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file only the DE25 build lists. `tb/de25/pcjr_de10_same.py` proves it, with **one exception**:

- **The port list of `emu` is `` `include "sys/emu_ports.vh" `` on both boards.** The framework's `sys_top.v` connects five ports upstream's list does not have
  (`LFB_FMT`, `LFB_BASE`, `LFB_WIDTH`, `LFB_HEIGHT`, `LFB_STRIDE`), so the DE10 project would not build from this branch with the old list. The script compares the
  two lists: the 90 other ports have upstream's names, directions and widths, except `HPS_BUS`, 46 bits in place of 49, which only joins the framework's own `hps_io.sv` and
  `sys_top.v`.

`sys/` is the framework's; upstream's `sys/audio_out.v` went, because the framework has `audio_out.sv`. The DE10 image has not been rebuilt either.

## Clocks

| PLL, output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `pll_core` 0 | `clk_100`: CPU core | 100 MHz | 100 MHz | 0 ppm |
| `pll_core` 1 | `clk_chipset`: chipset, `hps_io`, SDRAM controller | 50 | 50 | 0 |
| `pll_core` 2 | the SDRAM chip's clock | 50 at 0 ps | 50 at 16000 ps | 0 |
| `pll_vid` 0 | `clk_28_636`: CGA | 28.636364 | 28.636364 | 0 |
| `pll_vid` 1 | `clk_57_272`: mixer, `CLK_VIDEO` | 57.272727 | 57.272727 | 0 |

- `de25/core_mhz`: 50 x 64 = 3200 MHz, divided by 32, 64, 64. The phase step is 39 ps, so the pin gets 16016 ps. `de25/vid_mhz`: 50 x 63 = 3150 MHz, by 110 and 55. One PLL
  cannot make both: their common multiple is 6300 MHz.
- Both take the board's 50 MHz clock. No core clock comes from the trimmable V16 input. Nothing is reconfigured. CPU speed, timer, sound and serial rates are clock enables, as upstream.
- `clk_114_544` has no user upstream and is not made.
- Sites: `pll_core` `IOPLL_X63_Y0_N91`, `pll_vid` `IOPLL_X63_Y0_N84`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`. N84 is free only without
  `MISTER_DE25_DDRAM2`. This set has no recorded fit: read the sites and the HPS IO hash in the first fit report.
- **N84 comes first** because `pll_vid` has two outputs in use. The other candidate, `IOPLL_X106_Y2_N346`, needs a gate after each output, and bank 6F has shown room for one (Error 175001, `docs/DE25_PLL.md` 1.1).
- **Fallback, three changes together:** `pll_vid` at `IOPLL_X106_Y2_N346`; its reference and reset from `emu`'s `PLL_REFCLK` and `PLL_REFRST`, with `de25_clkgate` on both outputs (it never locks on `CLK_50M` there,
  2.2 of the same document); `pll_ddr` moved from bank 6F to `IOPLL_X1_Y3_N346`, a site no board has run yet.
- The DE10's two PLLs start independently of each other too. No crossing depends on their phase.
- **Registers used as clocks** are enables here, on the same edges: `clk_14_318` (splash, resets), `HSYNC` (the CRTC's vertical sync delay), `ce_pixel_cga` (`HBlank_fixed`).

## Video

`clk_video_out_ps` is 57.27 MHz a quarter period late on the DE10, for its pins. Here it is `clk_57_272`, because the framework has its own pixel path. Changing the clock
alone would delay the picture by one clock, and with it the blanking that the credits send back into the mixer, against colour that did not move. So one register stage goes with it:
the nine `VGA_*_cga_src` signals are wires. Traced: a `_ps` register on the DE10 loads at n + 1/4 what `_src` took at n; here it loads the same value at n. The 57 MHz domain sees it at n + 1 on both.

**The border's edge.** `HBlank_fixed` runs on `ce_pixel_cga`, a clock made in the core on the DE10. With the menu's sync width on Auto, `HSync` changes on the very edge on which that clock rises: `clkdiv` and `clk_14_318` both start at 0,
so the pixel clock rises on odd edges, and `HSYNC` moves 123 edges (63 at 80 columns) after a multiple of 16. The clock leaves a register and arrives after the data has moved, so the DE10 most likely sees the new sync, and the text here takes the new one (`HSync_next`,
from the CRTC through `cga.v` and the chipset). With a fixed sync width the pulse can sit on even edges, where both are the same. The DE10's own race has no timing constraint, so only a DE10 beside it proves this (board step 6). It matters only with
"Border: Yes" and no scan doubler.

One difference is known: when the scan doubler is switched while "Border" is on, one blanking edge of the line in which the switch falls can be a pixel off, once, because the DE10's
border block sees the new setting on that very clock. The next line is right again (seen once in 21 random changes in the first form of `pcjr_lock.sh`, which now sets "Border" three lines after the scan doubler). Left as it is.

In the CRTC, `vsync_raw` is `VSYNC_r` one clock later, and on the DE10 `HSYNC` reaches the delay line's clock after `vsync_raw` has moved. So the text here takes `VSYNC_r`.

**Gamma works here only without the scan doubler.** Upstream's gamma has no effect at all ("Upstream bugs", 1). Repaired, it needs four 57 MHz clocks a pixel for its three table reads. Without the scan doubler a pixel lasts four; with it, two, and every
second pixel would get wrong colours. So `gamma_en` is held at 0 while the scan doubler is on, and the picture is then the DE10's. Gamma in that mode needs a mixer with three tables (`gamma_fast` in `sys/gamma_corr.sv`).

## Memory plan

- **SDRAM**, 1 MB of the first chip: main memory, BIOS, cartridges. One byte a word, one bank.
- **HPS DDR**: not used by the core. `MISTER_DE25_DDRAM2` is not set.
- **Block RAM**: video RAM, microcode, fonts, credits, floppy FIFO, scan doublers.

### SDRAM controller

T = 20 ns, CL 2, single words. Read from `KFSDRAM.sv` and the chip's sheet (IS42VM16320G-6):

| Rule | Chip | Here | |
|---|---|---|---|
| tRCD, tRP | 18, 18 ns | 20, 20 | 2 ns to spare |
| tRAS | 42 | 80 (write), 120 (read) | |
| tRC | 60 | 100 or more | |
| tWR | 15 | 60 | |
| tRFC | 80 | 100 | |
| refresh | 8192 in 64 ms | nearly every bus cycle while the CPU runs. Halted: one in about 8.08 us, 66 ms for all rows | 3 % over the sheet when halted. Left alone, because a change could move a wait state |
| start-up | 200 us, precharge, 8 refreshes, mode | the same; **the DE10 text sends 2 refreshes** | fixed here |

**No cycle changes while the machine runs, so the CPU's wait states are the DE10's.** What differs under `MISTER_DE25`:

1. **Eight start-up refreshes.** `INIT_CBR_2` sends seven, 160 ns apart. It costs 48 clocks at power-up. The mode register follows the last one after 100 ns.
2. **One output-enable register for each data pin**, with the value and cycle of upstream's single one (`sdram_dq_io_n`, 0 = drive), so that each can sit in its I/O cell.
3. **The refresh counter has its own flag** (`refresh_sent`) in place of reading RAS, CAS, WE and CS back. Those registers then feed pins only.
4. **DQM comes from registers**, with the same value in the same cycle. **It must never be tied to 0.** When a bus strobe ends just as a refresh finishes, `RAM.sv` goes to `WAIT` on the
   edge on which the controller starts the write. Address and data are then 0, and only DQM = 1 stops a write of 0 to column 0. The Tandy1000 core has the same state machine.
5. The controller runs on `clk_chipset`. Upstream clocks it from the pin's net, which has a shifted clock here.

`KFSDRAM.sv` is the same file in PCXT and Tandy1000: this commit is written to be copied. Whoever copies it changes `RAM.sv` with it (2 and 4).

**Phase: 16000 ps, an estimate.** READ reaches the pins at one edge and the data is taken three clocks (60 ns) later. With about 5 ns for the way to the chip and back (inferred, not measured) the data is there from about
49 to 63 ns, so the phase must lie between about 12.5 and 19 ns. 180 degrees (10000 ps) should fail. The sweep is the first board test.
In `pcjr_sdram.sh`, whose delays are guesses too (3 ns to the pins, 4 ns out and 4 ns back for the chip's clock and data), 13 to 21 ns pass and 12 and 22 ns fail.

### Block RAM

| RAM | Shape | Here | M20K (EST) |
|---|---|---|---|
| Video RAM | 128K x 8, CPU at 50 MHz, picture at 28.6 | `de25/rtl/vram.sv`: two copies over the framework's RAMs, hold registers outside | 128 |
| Microcode | 4K x 32 | upstream's text | 8 |
| Character ROM | 4K x 8 | one address, the blank row applied after the register: same value, same clock | 2 |
| Credits | 8K x 10, 1K x 8 | `jtframe_dual_ram` with one clock, PCXT's text | 5 |
| Floppy FIFO | 1K x 8, read without a clock upstream | `de25/rtl/simple_fifo_a5.v`, PCXT's file unchanged | 1 |
| Scan doubler | 2 x 912 x 4 | `"M20K"`, one clocked read, the zero after a clear applied behind it | 1 |
| Splash | 4K x 8, no clock | upstream's: logic | 0 |

- The video RAM has no initial contents. Upstream loads the splash; the splash always starts within a few clocks of power-up here, whatever its option says, and the core
  copies those 4,000 bytes itself in 80 us.
- The `.mem`, `.hex` and `.bin` files are found through `SEARCH_PATH`. Check them in the first synthesis report: without the microcode the CPU does nothing. `msg.bin` holds 16,384 words for a memory of
  8,192, as upstream: expect a warning, and if Pro makes it an error, limit the read.

## What Quartus Prime Pro would have built wrong

All fixed under the macro. Most are silent.

- **Four accumulators with an initial value inside `always`** (`Peripherals.sv`, `rtc.v`): they would restart on every clock. The first access to the sound chip would then **hang the CPU**, because its READY counts on that enable. The clock chip would stand still.
- **170 uses before the declaration** in 9 files (floppy, top, clock chip, CRTC). The declarations are moved up; `de25/tools/fwdref_scan.py` finds 0 now.
- **`PS2Tr_STM` in `MSMouseWrapper.v`** was used above its declaration, inside the macro `` `TXIDLE ``, where `fwdref_scan.py` does not look: a 1-bit net, and a dead serial mouse. slang found it.
- `compr`, the audio boost's function, is called from two clocked blocks and shared its storage: `automatic` now. A register with two asynchronous resets in its sensitivity list gets one net with their OR.
- Two literals wider than they say: `1'b11` for `HSync_del` (2'b01 on the DE10) and `17'd131072` for `SPLASH_RESET_HOLD` (0 on the DE10). The values Quartus 17 makes are written out.
- `gamma_bus` with two drivers. `ram_size` with an asynchronous load.
- Nets written in processes, registers driven only by a port, constant tables that were registers nobody writes.
- A sum read before it is assigned in `XT_CE_Generator.sv`'s `always_comb`; a `case` without a default in `RAM.sv`; open inputs (`io_channel_check`, `nCLKEN`), all tied to 0.
- Bits 15, 14 and 10 of `system_signals` in the CPU (`mcl86_eu_core.v`) have no driver and are read: Warning 16788, on which `build.sh` stops after the compile. They are 0 now, as on the DE10. Three 1-bit nets there were never declared.
- `"M10K"`, `altera_pll`, packages included three times each (listed once here).

## Constraints

`PCjr_DE25.sdc` replaces `SYSTEM.sdc`. Kept: the false paths between the 50/100 MHz clocks and the video clocks. 50 to 100 MHz and 28.6 to 57.3 MHz are timed. **Upstream's `set_max_delay` bounds have no effect**: they lie
under its own clock-to-clock false paths, which win. Here they are `set_data_delay` 10 ns, which holds beside a false path. New: the same bound on the video page register.

Left out: `clk_14_318` and `peripheral_clock` as clocks (the first is an enable now, the second does not exist); `mda_*` registers (not in this core); single static levels, which the clock-level
false path covers; SD card, OSD, scaler and `sys_top` lines (the shell has its own SDC); the SDRAM pin delays (the phase is found on the board).

A register name that matches nothing gives a critical warning from `PCjr_DE25.sdc`: read the first timing report for them.

## Macros

Upstream sets none. Set here:

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its HDMI path and the picture's clock trim. The trim does not reach a core clock |
| `MISTER_LW`, `MISTER_LW_PAD` | status, pads and sticks over the bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | OSD text through the mailbox |

Not set: `MISTER_LW_KBM` (refuses a core with `PS2DIV`), `MISTER_LW_EVT` and `MISTER_LW_OSD` (not served on this board), `MISTER_DE25_DDRAM2` and `MISTER_FB` (no use). `MISTER_DE25_UART` is set.

## Host links

| Traffic | Carrier here |
|---|---|
| OSD | OCRAM mailbox |
| Pads, sticks | lightweight bridge |
| Keyboard, mouse | serial link: the core takes PS/2 bytes (`PS2DIV`, `PS2WE`) |
| BIOS and cartridges, 64 KB each at most | serial link |
| Floppy, clock chip (0x61 to 0x63 on `EXT_BUS`) | serial link, as upstream |

No `sd_*` slot, no save state and no ADC input is used by this core.

**Cartridges have a time window.** The core takes a cartridge only for 0.56 s after it has cleared the cartridge area at start-up, and drops a later one without a message. The host has not been timed against that on this board, so the window is 3 s here.

## What this board does not have

- The serial port at 0x3F8 is there: `/dev/ttyS1` in Linux through the framework's serial lane (`MISTER_DE25_UART`, docs/DE25-UART.md), switched on 2026-12-25, not tried on a board. It needs the kernel's
  part, which is not merged. The serial mouse at 0x2F8 works without it.
- The user port. Upstream sends three signals there that have no driver, so nothing is lost.
- Analog video. The composite and scan doubler options stay and show through HDMI.

Cassette loading is not implemented upstream; its menu lines are shaded on both boards.

## Size

Upstream publishes no figures. These are estimates from the Tandy1000 core's README (16,210 ALMs, 403 M10K, 40 DSP with the DE10 framework) and a shell of 11,700 to 13,200 ALMs.

| | Estimate | Device | |
|---|---|---|---|
| ALMs | 16,300 to 22,300 | 46,800 | 35 to 48 % |
| M20K | about 200, 128 of them video RAM | 358 | 56 % |
| DSP | 40 to 60 | 188 | 21 to 32 % |
| PLLs | 5 | 11 | |

The tight path should be the 100 MHz CPU, from the microcode ROM to its registers.

## Checks

Run on 2026-12-24 on this text, with Verilator 5.053, Icarus 12, GHDL 7 and yosys with slang.

| Check | Result |
|---|---|
| `tb/de25/pcjr_elab.sh` | PASSED: `de25_top` with the qsf's 8 macros, 57 framework files and 70 of the core's list, read by Verilator, slang and yosys; 120 allowed hits, each by file and name with its reason, 0 others; 5 planted faults caught by their own message |
| `tb/de25/pcjr_lock.sh` | PASSED: **all of `emu`, upstream's text beside this one**, with a program of our own in place of the BIOS. CPU bus, SDRAM pins, sound, serial lines and every pixel equal over 60.3 million clocks of 50 MHz (7 video modes, 119 random OSD settings, a BIOS and a cartridge download, a reset, keyboard NMIs, timer interrupts), and the boot picture over 2.5 million; 6 planted faults caught at 12 million |
| `tb/de25/pcjr_equiv.sh` | PASSED: 11 modules (CPU, 8237, 8259, bus arbiter, clock enables, clock chip, floppy, mouse, `hps_ext`, monochrome tables) proven equal to upstream's by yosys; 1 planted fault found |
| `tb/de25/pcjr_sdram.sh 3000000` | PASSED: 106.6 million clocks equal on every pin and READY, 611,273 reads checked, 5,694 writes stopped only by DQM, no error of the chip model; 4 planted faults caught. Four more seeds with a million accesses each: OK |
| `tb/de25/pcjr_vram.sh 5000000` | PASSED: 7.9 million outputs equal; 3 planted faults caught |
| `tb/de25/pcjr_video.sh 400` | PASSED: 400 settings of seven modes, equal; 3 planted faults caught |
| `tb/de25/pcjr_border.sh` | PASSED: 774 lines, 438 of them on the pixel clock's own edge, 0 mismatches; 2 planted faults caught |
| `tb/de25/simple_fifo.sh 5000000` | PASSED: 0 mismatches; 3 planted faults caught |
| Framework benches: `run.sh A B D P Q`, `lp4b.sh S L D G`, `ddr_ll.sh T`, `si5332.sh`, `hdmi.sh`, `same16754.sh`, `f2h_ocram.sh`, `parity.sh`, `pclk.sh`, `run_ddr.sh` | PASS |
| `port-check.py --pre PCjr_DE25`, this tree's and the corrected one (`de25-fix-tools`, in a scratch copy) | passed, 0 findings |
| `lint-a5.sh --strict` with the vendor's baseline | PASS, 29 listed |
| `static.sh`, `manifest.sh`, `powerup.sh` | PASS, 10712 checks (12632 with the baseline fetched); PASS; PASS |
| `tb/de25/pcjr_de10_same.py` | PASSED, 39 files, with the port list exception above |
| `tb/de25/pcjr_confstr.py` | PASSED, 1113 bytes, 0 zero |
| Synthesis, fit, timing or board; the DE10 build | **not run** |

**What the lockstep changes in its copies.** Upstream's `KFSDRAM.sv` gets the eight start-up refreshes, because their number shifts every later refresh; its `RAM.sv` gets `<=` where the state
register is set with `=`, a race that only a simulator has; both sides clear 512 words of cartridge memory in place of 98,304 and read `sys/`'s video files in their DE25 form. The character ROMs were random bytes in all runs.
**Not in it:** the floppy, the serial mouse, a cartridge that comes late, gamma without the scan doubler (no effect on the DE10), and the real `hps_io`, PLLs and chip.

### Owed before the first build

Nothing is known. Not run: `run.sh` arms V and C, whose files are the framework's, byte for byte (V is known to fail with Verilator 5.053 on a warning about framework text).

**Not for this tree:** `tb/de25/all.sh`, `top.sh`, `de10_same.sh`, `de10_same_faults.sh` and `tb/offstate.sh` need the Template's own files and history. `pcjr_elab.sh` and `pcjr_de10_same.py` stand in for them.

## Risks

1. **No Quartus run has read the text.** 25 core files changed. `msg.bin` is twice as long as its memory, on which Verilator stops: see the first synthesis report.
2. **The SDRAM phase** is an estimate, and tRCD and tRP have 2 ns to spare.
3. **The second PLL's site** has no fit behind it with a core like this.
4. **The I/O cells of the SDRAM pins**: nothing in the framework checks them. At 50 MHz a register in the fabric should still do; read the `SDRAM_*` rows of the fit report.
5. The edge of the border depends on a race on the DE10 ("Video").
6. The guest's reset is used asynchronously in the video domain, as upstream. PCXT's newer text synchronises it.

## Framework requests

1. Done in dddef12: the serial lane to Linux for `UART_*`.
2. The shell should hold `UART_CTS` and `UART_DSR` at 1 when nothing is connected. This port does it itself (audit C24).
3. A check that the SDRAM pins' registers sit in their I/O cells (audit C5).
4. A keyboard and mouse lane for cores with `PS2DIV` and `PS2WE`.
5. A per-core elaboration script and a `de10_same` without a simulator. PCXT and this core each carry a copy.
6. `docs/DE25.md`: say that a core with its own `emu` port list must take `sys/emu_ports.vh` on the DE10 as well.

## Framework faults that touch this core (audit of 2026-12-24)

They are fixed centrally; nothing here patches the framework. Check this list when the import is refreshed.

| Fault | Here |
|---|---|
| C24: `UART_CTS` and `UART_DSR` read as asserted | fixed in dddef12; the core reads the lane's lines |
| C4: the DE10 project's SDC files and macros are not compared | done by hand: `SYSTEM.sdc` is the only SDC, `PCjr.qsf` sets no macro |
| C5: nothing checks the SDRAM pins' I/O registers | read the fit report |
| C1, C2, C17, C18: `build.sh` can end well after a timing miss, an SDC line not applied, a wrong HPS IO hash, or with an old image | read `sta.rpt`, `PCjr_DE25.sdc`'s critical warnings and the hash by hand |
| C6: a PLL value the IP cannot make is replaced | compare both PLLs' counters with "Clocks" after ipgen |
| C19: a lost initial value (16754) in a core file is only listed | the list must be empty |
| C16: the shell is larger than documented | counted in "Size" |

Not touched: C3 and C20 (no clock made in the core is left), C7, C13, C15, C21, C22.

## Upstream bugs found (nobody was contacted)

1. `PCjr.sv`: `gamma_bus` is driven by the core and by `hps_io`, and the mixer reads bits nobody drives, so gamma cannot work. It is repaired here: **gamma now has an effect on this board, without the scan doubler only** ("Video").
2. `PCjr.sv`: `uart2_tx`, `uart2_rts` and `uart2_dtr` go to the user port and have no driver.
3. `PCjr.sv`: `ram_size` loads `status` in an asynchronous reset branch.
4. `PCjr.sv`: the SDRAM controller is clocked from the `SDRAM_CLK` pin's net.
5. `KFSDRAM.sv`: two start-up refreshes; the chips ask for eight.
6. `SYSTEM.sdc`: its `set_max_delay` bounds have no effect, and several lines name registers this core does not have.
7. `PCjr.sv`: `SPLASH_RESET_HOLD` is 131072 in 17 bits, which is 0, so the reset after the boot picture is not held; `HSync_del` starts from `1'b11`. Open inputs: `io_channel_check` of the chipset, `nCLKEN` of the CRTC. In `mcl86_eu_core.v`, three undriven bits of `system_signals` and three undeclared nets.
8. `emu` lacks the five `LFB_*` ports of the current `sys_top.v`.

## Board test plan

In this order; each step needs the one before it.

1. An SDRAM tester with this controller at 50 MHz, phases 13000, 14500, 16000, 17500, 19000 ps, cold and warm. Put the middle of the window in `de25/core_mhz`.
2. Splash, then the BIOS: POST and the memory count at 128 KB and at 640 KB. Reset from the OSD and with the button.
3. BASIC and a game cartridge, both from a cold start with the names remembered, five times. Log the time of the first download.
4. Floppy: boot, read, write, format; compare the files.
5. 40x25 and 80x25 text, 160x200x16, 320x200x16, 640x200x4, 640x200x2, composite colour, each with and without the scan doubler. CRT offsets and sync widths.
6. "Border: Yes" with no scan doubler beside a DE10-Nano: the picture's left and right edges, with HSync Width Auto and 1.
7. Three-voice sound and speaker together, cassette SAVE tone, audio boost.
8. Keyboard with fast repeat, joysticks (analog and digital, centring, swap), serial mouse.
9. The clock chip after an hour. A demo loop for four hours, warm.
10. OSD: every line, save the settings, start again. Gamma on and off without the scan doubler; gamma on with each "Scandoubler Fx" setting must look like gamma off. Credits on pause. Screen shot. `vsync_adjust` 0, 1, 2.
11. 0x3F8 to Linux at 115200.

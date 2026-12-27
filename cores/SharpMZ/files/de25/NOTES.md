# SharpMZ on the DE25-Nano

Status: **ported, elaborated and simulated; built (85a1d9a: 28,623 ALMs, setup slack +0.163 ns), starts on a board**: see "Checks that were run" and "Owed before the first build".
Figures say where they come from: *traced* (followed by hand in the source), *model* (a small Python cycle model written from the source text), *calculated*, *estimate*.

Upstream base: `67d5d92` (2026-11-02). Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged in one commit. The revision is `SharpMZ_DE25`.
All nine machines, tape, floppies, Quick Disk, sound and every menu page are kept, with one exception that waits for the framework: **the printer** (see "The printer").

## The DE10 text

Five upstream sources changed: `SharpMZ.sv`, `rtl/wd1793.sv`, `rtl/mz_qdisk.sv`, `rtl/sharpmz_top.sv`, `rtl/tape_image.sv`. Every edit is under `MISTER_DE25`, or under `SHARPMZ_NO_UART`, which only that macro can define.
`tb/de25/sharpmz_text.py` takes those parts out and compares the rest with `67d5d92` byte for byte. VHDL has no preprocessor, so `mctrl.vhd` has a copy; `tb/de25/sharpmz_copies.py` holds its edit and checks it.
The DE10 revision is `SharpMZ` (`SharpMZ.qsf`). It sets no `VERILOG_MACRO` (four are commented out) and has one SDC file, `SharpMZ.sdc`, with `derive_pll_clocks` and `derive_clock_uncertainty` only: dropped (`de25/sdc_disposition`).
It has `ALLOW_POWER_UP_DONT_CARE` ON; here it is OFF.

| File here | In place of |
|---|---|
| `de25/rtl/sharpmz_ram_a5.vhd`, `.sv`, `init/*.hex` | `rtl/dpram.vhd`, `rtl/dprom.vhd`, `rtl/wd1793_mem.v` |
| `de25/rtl/wd1793_dpram_a5.sv` (the SVI-328 port's, unchanged) | the module `wd1793_dpram` in `rtl/wd1793.sv` |
| `de25/rtl/mctrl_a5.vhd` | `rtl/mctrl.vhd` |
| `de25/rtl/tape_ddr_a5.sv` | `rtl/tape_ddr.sv` |
| `de25/rtl/pll.sv` | `rtl/pll*` |

## Clocks

| Clock | Use | DE10-Nano | Here | Error |
|---|---|---|---|---|
| `clk_sys` | everything, by clock enables | 70.937600 MHz | 70.937500 MHz (50 x 227 / 4 / 40) | **-1.41 ppm** |

- One fixed IOPLL on BF23's 50 MHz (`de25/core_mhz`, `de25/rtl/pll.sv`), no run-time change. The trimmable V16 input feeds the HDMI pixel clock only. The next setting is +36 ppm; a crystal is worse than 1.4 ppm.
- `CLK_SYS_HZ` (`clkgen_pkg.vhd`) and `CLK_HZ` (`sharpmz_top.sv`) stay 70937600: they set the ratios of the clock enables, and the ratios stay the DE10's. Every rate of every machine moves by the same 1.41 ppm.
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`: a set that other cores have fitted with.

## Block RAM

Everything is on `clk_sys`, one clock from address to data. 239 M20K for the core (calculated).

| RAM | Size | Start | M20K |
|---|---|---|---|
| Monitor ROMs, `SYSROM` (`sharpmz.vhd:816`) | 128K x 8 | `combined_mrom` | 64 |
| Main memory, `SYSRAM` (`sharpmz.vhd:775`) | 64K x 8 | `combined_mainmemory`, 59,392 bytes | 32 |
| MZ-800 RAM disk (`mz80c.vhd:1238`) | 64K x 8 | 0 | 32 |
| Character generators (`VideoController.vhd:1351`) | 32K x 8 | `combined_cgrom`, 24,576 bytes | 16 |
| Graphics RAM, menu buffer, PCG, video RAM | 24 + 12 + 12 + 8 blocks | 0 | 56 |
| Sector tables 2 x 4096 x 57; sector buffers 2 x 2K x 8; D77 marks | | | 28 |
| Keymaps, ASCII table, tape header, small buffers, overlay font | | keymaps, table and font have contents | 11 |

- **Form.** `altera_syncram` refuses true dual-port on this family, so `sharpmz_a5_tdp` is inferred: the framework's `a5_tdp` form with contents, and with the clock enable outside the array (an enable inside is not inferred).
- **The enable** (traced). It moves on port A of `SYSRAM` and `SYSROM` only (`sharpmz.vhd:787`, `:828`, the CPU enable). `altsyncram` holds its address register while the enable is 0. Here the array reads on every clock;
  `was_a` says that the last clock was enabled, and then `q` is the array's word, else the word kept in `hold_a`. Same value on every clock. A write needs the enable, as upstream. With the enable tied to 1, `was_a` never leaves its start value 1 and the hold register goes away.
- **One clock** (traced by `sharpmz_copies.py`, 12 instances in the text): `MZ_IOCTL_CLK` is `CLKBUS(CKMASTER)` (`sharpmz.vhd:1245`), `SYS_CLK` and `clkA`/`clkB` too (`video_vc.vhd:225`, `VideoController.vhd:1144` on).
- **Contents.** The five `.hex` files are upstream's `rtl/software/mif/*.mif`, a byte a line, padded with 00 to the size of the RAM. They hold nothing that upstream's repository does not already hold. After a change of a `.mif`: `python3 -I tb/de25/sharpmz_copies.py --write`.
  `$readmemh` paths are from the project folder. **If a file is not found the machine starts with an empty ROM and maybe only a warning:** read the RAM summary of the first synthesis report.
- The VHDL wrapper turns the file name into a number, so no string crosses into Verilog. An unknown name stops the build in both files.
- `wd1793_dpram`: the host's side and the CPU's side never use one byte in one clock, because the controller waits for the block (traced).

## The tape buffer

The only DDR user of the core: 64 KB at byte 0x30000000, single beats, on the plain `DDRAM` port. No SDRAM is used, so there is no SDRAM timing or clock phase to check; its pins get idle levels. No `DDRAM2`.

A read takes about 35 clocks here on an idle bus, about 2.5 times the DE10-Nano's. The tape waits for the byte before each bit train (`cmt.vhd:1398`), so upstream's one-line cache makes a longer pause at every eighth byte: 1 to 12 CPU clocks more (calculated), harmless but not equal.
`tape_ddr_a5.sv` keeps two lines for the tape and fetches the next one while a byte plays (over 100 us). Going forward there is no pause at all, which is less than on the DE10-Nano. The pause remains after a jump.

- Model, 20 runs of 40,000 clocks with read delays of 3 to 100 clocks and random writes on both sides: no wrong byte.
- **The same model finds a wrong byte in upstream's form in 3 of 20 runs:** a write taken in the very clock in which a read's data arrives is missing from the line, and the line is marked valid. Here such a line is dropped and read again. In use the two sides seldom meet that way.
- The framework answers a read after the client's own earlier writes (`sys/de25/ddr_axi4.sv`, "Order per client"), which the module relies on, as upstream does.
- `ioctl_wait` = `hps_ioctl_download & tape_b_busy` (`sharpmz_top.sv:108`). The write strobe sets `wb_pend` on the next clock and `b_busy` follows it at once: one clock. `MISTER_OCRAM_FIO_GAP=5` allows two.

## The machine reset

`mctrl.vhd` stretches every reset with a counter that is loaded asynchronously with 15 or 31. This family has no asynchronous load, and `delay > 0` can glitch while it resets the whole machine. `mctrl_a5.vhd` loads the counter on the clock and gives the reset from a flop.
All sources are already on `clk_sys`. Traced, with the last clock on which the cause is up as T: both forms hold 31 at T, count 32 at T+1 and end 32 clocks after that. The start is one clock (14 ns) later, of a reset that lasts 32 clocks at least and about 1.85 ms from the menu (`reset_stretch`).
After a cold reset `RESET_MACHINE` is still 1 for one clock, so both forms go from 15 to 31. At power-up the flop starts at 1 and the counter at 15.
In `SharpMZ.sv`, `RESET | ~pll_locked` goes through the framework's `de25_rst_sync`: at once on, and off in step with `clk_sys`.

## The floppy requests

Two faults in `wd1793.sv` upstream, both by reading. A block takes five times as long over this board's serial link, so the windows are wider here.

1. `sd_lba` follows registers that the CPU can write while a request is up. The framework asks that the block number holds from request to acknowledge.
   Here `lba_q` (`wd1793.sv:136`) is loaded only while no request and no acknowledge is up.
2. A Force Interrupt during a transfer goes to idle and leaves the request open. The next command then takes the end of the old transfer for its own, and can read the old block's data. The MZ-800 IPL ends its multi-sector reads with such a command.
   Here a command, a write-back and the mount scan wait until the old transfer has ended: `!sd_busy & ~sd_ack & ~|ack` (`:588`, `:724`, `:837`).

Traced: `sd_busy` falls when `ack[5:4]` is `10`, and `ack` is 0 one enable later. In normal use the three places are reached later than that, so **no clock is added**. The values behind `lba_q` settle at least one clock before the request rises, also in the scan, where the enable is 1 on every clock (`mz_fdc.sv:296`).
`sd_ack` and `ack` are in the condition because a machine reset clears `sd_busy` while the host may still be sending.
Left, as upstream: a request withdrawn by a reset and answered late, and a new image mounted during a running command.
The tape and the Quick Disk load `sd_lba` with the request (`tape_image.sv:457`, `:503`, `:508`; `mz_qdisk.sv:465`, `:474`).

## The printer

The core prints through the HPS UART to the host's printer program. The framework has a serial path from a core to the HPS since `dddef12` (`docs/DE25-UART.md`), but it needs a kernel part that is not merged.
Until then `SHARPMZ_NO_UART` does three things in `SharpMZ.sv`: it takes the menu page "Printer" out, it holds the option (`status[47]`) at "None", as a saved setting could still ask for it, and it takes the baud rates out of field 1 of `CONF_STR`, from which Main makes its UART menu.
**The source is kept whole; the built chip has no printer.** With the option a constant 0, synthesis removes the FIFO, the code conversion and the transmitter (`rtl/mz_printer.sv:215`, `:233`, `:254`). So the first build says nothing about the printer's size, timing, memory or messages.
**To bring it back:** that kernel part, and `MISTER_DE25_UART` in `SharpMZ_DE25.qsf`. No source changes: the page, the option and the baud rates come back as upstream wrote them. The setting's bits keep their numbers.
The first build with that macro must check the printer anew: its FIFO in the RAM summary, its lines in the size by entity (they must not be 0), its warnings and the timing.

## The picture's rate

All native modes have 568 pixels at `clk_sys` / 8 (or 1136 at / 4) a line, with 260 or 312 lines (`VideoController.vhd:432-435`, `:444-445`). Calculated from 70.9375 MHz:

| Machines | Rate | 1080p totals | Pixel clock to follow it | Limit 148.500 MHz |
|---|---|---|---|---|
| MZ-80K/C/A/B, MZ-1200, MZ-2000, MZ-1500, Japanese MZ-700 | 60.0433 Hz | 2200 x 1125 | 148.607 MHz | refused |
| | | 2198 x 1125 | 148.472 MHz | fits |
| European MZ-700, MZ-800 | 50.0360 Hz | 2640 x 1125 (a 50 Hz mode) | 148.607 MHz | refused |
| | | 2638 x 1125 | 148.494 MHz | fits |
| | | 2200 x 1125 (a 60 Hz mode slowed down) | 123.839 MHz | fits |

Refused means that the output keeps its earlier clock. If that is 60.000 or 50.000 Hz, a frame is dropped about every 23 s or 28 s.
With `vsync_adjust=2` the trim (about 2,000 ppm either way) then still reaches the 720 ppm that are missing, so it can lock, if the screen shows the mode at all (C10). The DE10-Nano has no such limit. The fix belongs to the framework and Main.

## Links and macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO` | the board, its link, picture and sound, DDR |
| `MISTER_LW_PAD` | both joysticks |
| `MISTER_DE25_SI5332` | `vsync_adjust=2` |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the OSD |
| `MISTER_OCRAM_FIO`, `_GAP=5` | program, ROM, RAM and tape downloads. No mount depends on the file index, so the two carriers need no order between them |

- The four images (tape, two floppies, Quick Disk) are single 512-byte blocks, all read **and** written. They use the serial link; the framework's sector slot only reads. The keyboard uses the serial link too.
- **A floppy image is read whole at the mount.** Calculated at 1.4 ms a block: about 4.0 s for 1.44 MB against 0.8 s on the DE10-Nano, 0.9 s for 320 KB. The drive is not ready before. A disk mounted at core start may come too late for the IPL: reset once more. The writable disk lane removes this.
- The Quick Disk needs a block every 40 ms: no risk.
- Not `MISTER_LW_EVT`: no host serves it. Not `MISTER_LW_KBM`, `MISTER_FB`, `MISTER_DE25_DDRAM2*`, `MISTER_DE25_UP`: not needed.

## Quartus Prime Pro

- **37 names are used above their declaration** (Pro makes an undriven 1-bit net): 32 in `wd1793.sv`, 3 in `sharpmz_top.sv`, 2 in `mz_qdisk.sv`. They would have given a dead floppy controller without an error. Declared earlier under the macro; where the old line also gave a net its value, an `assign` stands there now.
- `config_pkg`, `clkgen_pkg` and `mctrl_pkg` are used from a library `pkgs` that upstream never creates. They get `-library pkgs` in `files_de25.qip`. Nothing uses them as `work.`.
- `rtl/vc/*.vhd` keep `VHDL_2008`. Three port maps in files read as VHDL-93 hold an expression: `sharpmz.vhd:829`, `mz80b.vhd:394`, `mz80c.vhd:475`. If Pro refuses them, add `-hdl_version VHDL_2008` to those three files.
- `ramstyle "M10K"` in `tape_image.sv` is `"M20K, no_rw_check"` here.
- `VERILOG_CONSTANT_LOOP_LIMIT 2000000` for the loops that zero the RAMs.
- No falling edges, gated clocks, latches, clock crossings or initial values inside `always` blocks were found.

## Size, estimated

Upstream's own figures for the whole DE10-Nano design: about 18,750 ALMs, 521 of 553 M10K (`TODO.md`).

| | Estimate, shell included | Of |
|---|---|---|
| ALMs | 22,900 to 26,700 | 46,800: 49 to 57 % |
| M20K | 290 to 297 | 358: 81 to 83 % |
| DSP | 35 to 39 | 188: 19 to 21 % |

**A first fit under about 20,000 ALMs means logic was swept away. One over 28,000 means a RAM became registers.**
Timing: the DE10-Nano build closes with +1.14 ns at 14.1 ns, with no exceptions. None are made here.

## Risks

1. **Inference of a 128K x 8 and a 64K x 8 true dual-port RAM with contents.** The form is used by other cores at smaller sizes. Fallback for `SYSROM`: a simple dual-port `altera_syncram` with an init file, port B's read (start-up copy of a loaded ROM) through port A while the CPU is held.
2. Names that Quartus reads its own way without an error (none found by slang, yosys and Verilator). Accept no 16788, 16746 or 16749 in a core file. Read the contents of all five RAMs, the size by entity, and the list of ignored power-up values.
3. `-library pkgs` and the three port maps: the cure for each is one line in `files_de25.qip`.
4. Block RAM at 82 % leaves little room for the fitter and none for the tape buffer.
5. The T80 here is a third text of that CPU, not built by Quartus Prime Pro in any port yet. It was read for the faults known from the other two.

## Faults known in the framework at 152b982

Written for 152b982 and still useful for reading the first build; `dddef12`, which this port has since 2026-12-25, brings the central fixes (`docs/DE25.md`).

From the audit of 2026-12-24. Nothing is patched here.

| Item | This core |
|---|---|
| C4: macros and SDC of the DE10 project | checked: no macro, one SDC, dropped with its reason |
| C15: LBA, count and direction must hold | met: "The floppy requests" |
| C16: the shell's size | counted with 11,700 to 13,200 ALMs |
| C24: no serial path | the printer |
| C8: `vsync_adjust=2` tears until it is in phase | every machine. Up to about 13 s at 60 Hz on a 148.5 MHz setting (calculated: one frame of phase, 1,300 ppm of the trim left). Not a fault of the port |
| C9: no pixel clock above 148.5 MHz | the 60 Hz machines at 2200 x 1125, and the 50 Hz ones at 2640 x 1125: "The picture's rate" |
| C10: a refused mode still changes the timing | follows from C9: the screen can go dark after a refusal |
| C11: HDR, brightness, contrast, sync polarity and the like have no effect; no valid 2560x1440 | common to all cores |
| C5, C7, C13, C14, C20, C21, C22 | not used: no SDRAM, no ADC, no `sd_card`, no user port, no clock of its own |

## Owed before the first build

- `de25/tools/fetch-baseline.sh` (a download), then `lint-a5.sh --strict` and `static.sh` again: they check the HPS pins only with it.
- The rest of upstream's regression, `sh tb/de25/sharpmz_regress.sh` (about 45 tests without the software that is not in the repository, `QUICK=1` for fewer). It needs the machines' ROMs from this repository.
  A frame takes about 5 s of one processor, so all of it is an estimated 17 hours of processor time. `TESTS='name|name'` picks tests, `JOBS=n` sets how many run at once.
- Not for this repository: the framework's `de10_same.sh`, `top.sh` and `all.sh` (they need the Template's history or sources). `sharpmz_text.py` compares the core's own files.

Then a build with `de25/tools/build.sh`, and `port-check.py --post`.

## Checks that were run

On 2026-12-24, and again on 2026-12-25 on framework `dddef12` but for `sharpmz_lock.sh F` and the regression with the real ROMs (their inputs are unchanged), with the oss-cad-suite's Verilator 5.053, GHDL 7, yosys with slang, and Icarus.

| Check | Result |
|---|---|
| `tb/de25/sharpmz_top.sh` | passed, also with `EXTRA_DEFS=-DMISTER_DE25_UART=1`. `de25_top` with the machine's netlist: no net of the core implicit, used early, undriven or driven twice, no latch, no open input. Eight findings in upstream's lines are allowed, each with its reason, in `sharpmz_top.allow` |
| `tb/de25/sharpmz_top.sh F` | passed: 8 planted faults, each found by its own message; upstream's `wd1793.sv` text is one of them |
| `tb/de25/sharpmz_benches.sh` | passed: `ram` (6 RAMs, 200,000 clocks, the contents, 3 planted faults), `fdc` (73 interrupted reads; upstream's text gives wrong bytes and moves the block number), `tape` (35 and 100 clocks of delay: no wrong byte, 1 of 5,900 forward steps waits, upstream's file 742; a line kept in spite of a write is found), `rst` (35 resets), `qd` (upstream's own bench on this text) |
| `tb/de25/sharpmz_lock.sh` | passed: 9 models, 2 seeds, 30 frames, 5 runs each. Every model read its disk, 6 of them wrote it |
| `tb/de25/sharpmz_lock.sh F` | passed: 4 planted faults (length of the reset, block number, busy bit, data on the bus) seen |
| `TESTS='boot_mz800\|fdd_mz700\|tape_image' sh tb/de25/sharpmz_regress.sh` | passed: with the real ROMs, the MZ-800's IPL menu, a disk boot on the MZ-700, and a tape image loaded by the MZ-700's monitor, each as upstream expects. The MZ-80A's monitor was compared with upstream's text for 60 pictures: the same |
| `tb/de25/sharpmz_text.py` | passed: 5 changed sources, each `67d5d92`'s without the macro; no finding in the DE25 text. The control finds the 37 early names in upstream's text |
| `tb/de25/sharpmz_copies.py` | passed: 5 contents, 1 VHDL copy, 12 RAM instances |
| `de25/tools/port-check.py --pre SharpMZ_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | passed, 30 listed, all in the framework or for want of the baseline and a fit |
| `tb/de25/static.sh` | passed, 10712 checks (HPS pins not checked: no baseline) |
| `de25/tools/pll-search.py 70.9376` | M 227, N 4, C 40, -1.410 ppm |

**What the lockstep is.** Upstream's text and the DE25 text of the whole machine, on all nine models, with a random program of our own (`sharpmz_prog.py`) in place of the monitors.
Pictures, opcode fetches with their CPU cycle, I/O data, sound, printer line and the written disk are compared. Nothing differs, with one known reason left out:
a menu reset stops the machine one clock later ("The machine reset"), so an instruction under way can get one clock further. That showed in 3 of 18 runs, all on the MZ-80B and MZ-2000: some pictures after the reset, and one opcode fetch. The arm `now` starts that reset at once and then must be, and is, equal to upstream.
The tape is not in it, because its pauses differ on purpose.

**GHDL 7.** Upstream's simulation was made for GHDL 5. With GHDL 7 it builds only after renaming, and then shows an empty picture, with upstream's text too: `always @*` with a constant on its right side never runs in Verilator.
`sharpmz_nl.py` corrects the netlist for the simulation. It is not a fault of the core.

## Board test plan

1. All nine models to their monitor or IPL. A blank or garbled screen: the ROM contents first.
2. A tape image on an MZ-700 and an MZ-80B, at real speed and at the fastest step; a tape saved and loaded again.
3. Load Direct with program start; auto load; Tape Image Start: Direct.
4. An Extended DSK and a D88 in drive A; a 1.44 MB image in drive B (time the mount); a write to a copy of an image, mounted again and compared. The MZ-800 IPL's disk boot, many times: that is the Force Interrupt.
5. MZ-1500: Quick Disk read and write, PCG title, stereo PSG.
6. MZ-800: 320 and 640 modes with scroll, the RAM disk, joysticks.
7. Region Japan; a remembered System ROM and CGROM at core start.
8. Menu reset 50 times in a row on every model; every change of model; the turbo steps.
9. The overlay messages, HQ2x, the scan-line effects. No serial connection is offered in Main's menu.
   Then `vsync_adjust` at 1080p, with "The picture's rate" at hand. A 60 Hz machine at 2200 x 1125: one dropped frame about every 23 s is expected, with `vsync_adjust=1` too.
   Test `vsync_adjust=2` on a 60 Hz machine at 2198 x 1125 (or in 720p) and on a 50 Hz one at 2200 or 2638 x 1125. It may tear for some seconds first (C8): note the time until it locks.
10. With the UART lane: the printer in both character sets at 1200 and 38400 baud.

## Framework requests

- 1080p at 60.043 and 50.036 Hz (C9), `vsync_adjust=2` without the tear (C8), and a refused mode that leaves the picture alone (C10).
- **UART lane** (`MISTER_DE25_UART`): the core sends only, 1200 to 38400 baud, and reads the speed from `hps_io`.
- **Writable disk lane** (`MISTER_OCRAM_DISK`), four single-block slots, read and write. The floppy controller samples the acknowledge on the CPU enable, up to 36 clocks apart at 2 MHz, so an acknowledge must last longer than that. Nothing in the core needs to change.
- An inferred two-port RAM in `ram_a5` with an init file and a clock enable; `sharpmz_a5_tdp` can serve as the text.

## Upstream's, for the record

Not reported anywhere. The first three are handled under `MISTER_DE25` or in the DE25 files.

- `wd1793.sv`: the block number can move during a request.
- `wd1793.sv`: a command after a Force Interrupt can take the old transfer's data.
- `tape_ddr.sv`: a write in the clock in which a read's data arrives leaves a stale line marked valid.
- `z8420.vhd:131` feeds an active-low reset into an active-high port; upstream lists it as a known quirk.
- `VideoController.vhd:1436` assigns `VIDEO_WR_HWORDi` to itself. The input is tied to 0, so nothing follows from it.

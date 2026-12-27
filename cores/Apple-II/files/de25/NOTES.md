# Apple II on the DE25-Nano

Status: **ported, elaborated and simulated in parts (2026-12-24), built (d4ea554: 34,869 ALMs, setup slack +0.230 ns), starts on a board**: see "Checks that were run" and "Owed before the first build".
Figures below say where they come from: *traced* (followed by hand in the source), *calculated*, *estimate*.

Upstream base: `ffc248a`. Framework: Template_MiSTer `de25-framework` at `152b982`, copied in one commit. Two of its files, `sys/emu_ports.vh` and
`sys/pll_cfg/pll_cfg.v`, have LF line ends here instead of CRLF, because this repository's `.gitattributes` says so; nothing else differs. The revision is `Apple-II_DE25`.

Nothing of the core was removed. One input waits for the framework (UART; "Needs framework"). The board or the framework does not offer: analog video, direct video,
S/PDIF and ALSA, and the host's `hdmi_audio_96k`, `dvi_mode` and `hdmi_limited` settings (`de25/README.md`, section 10).

## Framework update, 2026-12-25

`sys/`, `sys/de25/`, `de25/` and the framework's benches are now `de25-framework` at `dddef12`, in one commit; where these notes name `152b982`, they tell the history.
`hps_io` has a new input there, `save_idle` (DE25 only). It stays open: the host reads "not known" (`docs/DE25.md`, SAVE_STAT). C22 is in it, so `A2_DE25_ADC` is set: the tape input reads the board's ADC (`docs/DE25-ADC.md`).
Run again on this framework, with the results the tables below give: `apple2_top.sh` with its faults, every arm of `apple2_bench.sh`, `apple2_link.sh`, the text checks, `port-check.py --pre` and `lint-a5.sh --strict --allow-missing`.

## The DE10 text

Every change to the core's own sources (`Apple-II.sv`, `rtl/`) is under `MISTER_DE25`. With the macro undefined each file is upstream's, byte for byte: `tb/de25/apple2_same.py` shows it without a simulator.

**`sys/` is not covered by that.** It is the framework's at `152b982`, newer than upstream's, and the DE10-Nano project reads it too. With all the framework's macros off these still differ: `ascal.vhd` (counter ranges, a state reset at
VSync), `yc_out.sv` (a rewritten YC and CVBS encoder), `arcade_video.v` (screen rotation, not used here), `mcp23009.sv` (the I/O board's mode bit is read twice), `sys_top.v` with `sys_analog.tcl` (the analog audio pins get output registers), and `hps_io.sv`
and `emu_ports.vh` (new ports and parameters this core leaves alone). So a DE10-Nano build of this branch is not upstream's build.

VHDL has no preprocessor, so `rtl/hdd.vhd` has a copy, `de25/rtl/hdd_a5.vhd`; `tb/de25/apple2_vhdl.py` holds every edit, makes the copy (`--write`) and checks it.
`de25/rtl/apple2_ram_a5.sv` stands in for `rtl/dpram.vhd` and `rtl/woz/woz_bram.sv` under the same module names. `rtl/spram.vhd` and the T80 wrappers other than `T80s` are unused and not listed.

The DE10 revision is `Apple-II` (`Apple-II.qsf`). Its one active macro is `JOY_TO_KEY=1`, carried over. Its one SDC, `Apple-II.sdc`, is ported in `Apple-II_DE25.sdc`.
Upstream sets `ALLOW_POWER_UP_DONT_CARE ON`; here it is off, because many registers take their start value from an `initial` block.

## Clocks

| Clock | Use | Asked for | IOPLL | Error |
|---|---|---|---|---|
| `CLK_VIDEO`, `outclk_0` | video mixer, scaler input | 57.272727 MHz | 50 MHz x 63 / 55 | none (calculated) |
| `clk_sys`, `outclk_1` | the whole machine | 14.318182 MHz | 50 MHz x 63 / 220 | none (calculated) |

- One fixed IOPLL on BF23's 50 MHz, VCO 3150 MHz, both outputs with aligned edges. The trimmable V16 input feeds the HDMI pixel clock only.
- PAL changes the number of lines, not a clock, so nothing is reconfigured.
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y31_N846`, `pll_pix` `X106_Y53_N346`, the Template's.

**The Disk II's clock.** Upstream stops it with a gate in a LUT (`clk_14m_disk = CLK_14M & machine_ce & ~cpu_stall`). Here the drives get `clk_sys` and the same condition as a clock
enable, `CE`: `rtl/apple2_top.v`, `disk_ce`, passed to every clocked block of `rtl/woz`.
- Both enable terms are decoded from registers on the rising edge. So upstream's gate can give a short extra pulse just after an edge when the pause ends, and a short last one when it starts, and a glitch in the decode can reach its clock too. The enable has none of these. That is the only difference in behaviour (traced).
- Five blocks of `flux_drive.v` have an asynchronous reset. One of them (`:1341`) loads a value that is not constant (`bit_cell_base`), which this device could only build with latches. All five
  use `if (RESET || CE)`: a synchronous reset that works while the clock is paused, as the asynchronous one did. It takes effect one clock later; the shell's reset lasts milliseconds.
- "Pause when OSD is open" stops the drives on both boards. A disk swapped while paused can go unnoticed, as on the DE10-Nano. Not changed.

**The pixel enable.** `ce_pix` divides `CLK_VIDEO` by 4 or 8, and `Apple-II.sdc` promises `gamma_corr` four `CLK_VIDEO` clocks from the core's colours. Upstream's divider starts at any phase, so
the promise can be false. Here the divider's two low bits follow a toggle on `clk_sys`, so the capture edge is always `clk_sys`'s own edge. Traced, edge 0 being that of `clk_sys`: the toggle is
seen at edge 1, `div` reads 3 before edge 3, `ce_pix` is high from 3 to 4, and `gamma_corr` captures at 4. Each 14.3 MHz dot is taken once, at the same rate as before.

**The serial card** makes two clocks in logic: `CLK_6551[4]` (50 MHz / 27) and `TX_CLK_REG`. The logic is kept. Its counter's reset came from 14 MHz without a synchroniser and now has one.

## SDC

`Apple-II_DE25.sdc` holds the multicycle above (setup 4, hold 3) and the serial card's two clocks, each asynchronous to everything else. It is read after `de25_lw.sdc`, whose own clock groups were made before these two
exist (audit item C20): **clocks of the core's own: `a2_6551_xtal`, `a2_6551_baud`.**
It posts a critical warning when a pattern matches nothing. The register names are upstream's with this board's prefix and have never been seen by the timing analyser. If `gamma_index` is absorbed into the
block RAM, its path has one clock (17.5 ns) instead of four: stricter than needed, not wrong.

## Memory

| Memory | Here |
|---|---|
| SDRAM | not used. The pins idle: clock off, `CKE` low, commands at NOP. Upstream's `'Z` on them would read as 0 |
| DDR (`DDRAM_*`) | savestates only, 4 slots of 2 MB from `0x3E000000`, one beat at a time with the machine frozen. The DDR's longer latency makes a state slower, never wrong |
| Block RAM | everything else |

### Block RAM

| RAM | Edit |
|---|---|
| Main, auxiliary (64 KB each), Saturn (128 KB) | `dpram` is a wrapper of the framework's `a5_tdp`: same delay, own write gives the new data, as upstream's `altsyncram` |
| Track buffers and WOZ tables | `woz_bram` has a port `CE`. A RAM with an enable inside is not inferred, so the write is gated and the outputs are held outside it. A read of a word the other port writes gives the new word: see below |
| Hard disk sector | upstream writes one array from two processes, which this device's compiler refuses. Now one `a5_tdp`; a read of C0F8 shows the RAM's output in the same clock as before |
| 6805 microcode, 4096 x 39, two mouse cards | upstream reads it without a clock, which needs logic. See below |
| `CONF_STR` | in block RAM, `CONF_STR_BRAM(1)`: 2 M20K for 200 to 400 ALMs (the audit's estimate). The host's handshake leaves at least two clocks between bytes; the RAM needs one |
| Speech chips, composite line buffer | `ramstyle` `M10K` is refused; `M20K` |

**A word read and written in one clock.** Upstream's `woz_bram` gives the old word; an M20K with two full ports gives an undefined one, and Quartus Prime Pro refuses the old-data setting (16338, 23309, 23865). It matters where a track is saved (port A)
while the drive still writes bits (port B). `woz_bram` now forwards the new word. The old word would have lasted one clock: `sd_buff_din` takes the port again on every clock of the ack, so this is the same as the host asking 70 ns later. The same holds for the drive
reading a byte that is being loaded. The other RAMs need nothing: `dpram`'s `altsyncram` leaves this case undefined on the DE10-Nano too, and the CPU is stopped while the host uses the hard disk's sector buffer.

**The 6805.** The ROM is read on the clock at the address `uaddr` is about to take (`uaddr_nx`, `jt6805_ctrl.v`), so its word is there in the same clock as before. The conditions stand in the order of the block that writes `uaddr`.
After a reset rises the word follows one clock later. The mouse card's RAM write is not gated by the clock enable (`jtframe_6805mcu.v:65`), so `wr` is held at 0 during reset; upstream's word at the reset address (`0x820`) has `wr` = 0 too (read from `6805.uc`).

The simulations ran on a copy whose ROM tables held random bytes, so they say nothing about the ROMs' contents.
**Check the ROM contents in the first synthesis report's RAM summary.** `6805.uc` is found only through the `SEARCH_PATH` in the qsf; without it the mouse is dead and nothing fails.

## Other edits for Quartus Prime Pro

- 79 declarations moved above their first use (`Apple-II.sv` 37, `woz_floppy_controller.sv` 26, both 65C02/6502 cores 8, others 8). Pro makes such a name an undriven 1-bit net without an error. `SER_IRQ`, the CPU's
  index register and the floppy's save state were among them.
- Nine start values inside always blocks moved out (16754: Pro would apply them on every clock). The hard disk's state machine was one.
- `video_toggle`, `palette_toggle` and bits 0 and 2 of `sd_rd`, `sd_wr` were a `reg` driven by a port (13458). They are wires now.
- `disk_ii_woz.sv` read nets inside a generate block from outside (13406); they have copies at module scope.
- `mcu_pb_in` in `applemouse.v` was driven half by a clocked and half by a combinational block; split.
- `sd_blk_cnt[1]`, the hard disk's block count, had no driver: upstream leaves it open and its compiler reads 0. It is 0 by assignment now (found by the elaboration; `hps_io` sizes each hard disk
  transfer with it). `DISK_READY` and the Z80's `OUT0` got their 0 in the same way.
- The constants in a `case` of `hdd_a5.vhd` have bounds; GHDL refuses them as choices otherwise.
- `HDMI_BOB_DEINT` is tied to 0; upstream never assigns it. `CONF_STR` field 1 carries `SYS_LW_CAPS`.

## Links and macros

The reason for each macro is beside it in `Apple-II_DE25.qsf`.

| Data | Path |
|---|---|
| Pads, sticks, paddles | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Floppies (slots 0, 2), hard disk (slot 1), downloads, keyboard, mouse, clock, status and messages | the serial link |

Not used: `MISTER_LW_EVT` and `MISTER_LW_KBM` (no host serves them), `MISTER_OCRAM_FIO` (three downloads of 8 KB at most), the OCRAM sector slot (it serves reads only; every disk here is written),
`MISTER_FB`, `MISTER_DE25_DDRAM2*`, `MISTER_DE25_UP`.

**The host program.** The core reads WOZ only. Main converts `.dsk`, `.do`, `.po` and `.nib`, but only for a core named `Apple-II` with more than 50 `CONF_STR` fields and a build date of 2607 or later.
The board's Main must contain that code. Name, date and field count are kept.

**Requests hold until they are answered** (traced). Floppies: `sd_lba` moves with the first clock of a request or after an ack has fallen, `sd_blk_cnt` on the same edge. Hard disk: the CPU that could change the sector is stopped
from the request on. A reset or an eject **withdraws** a request without an ack; a future disk lane must accept that.

## Needs framework

| Feature | Core side | What is missing |
|---|---|---|
| Super Serial Card | complete, behind `A2_DE25_UART` (off). The card, its ROM and registers are always built | a UART lane between Main and `UART_*`. While off: `RXD` 1, `CTS` 0, `DSR` 0, and the baud list is not in `CONF_STR` |
| Tape input | complete: `A2_DE25_ADC` is set | nothing; not run on a board |
| Floppies and hard disk | complete and working on the serial link; `sd_*` untouched | a writable lane with many blocks per request, for speed only |

**`UART_CTS` must stay 0 while there is no lane.** `6551tx.v:204-210` waits for `!CTS` after every byte. If the framework's idle level becomes 1 (audit C24), a program that prints to slot 2 would hang;
the core ties its own level, so it does not depend on the shell's.

## Size, estimated: the first risk

No fit report of the DE10-Nano build was found.

| | Estimate | Of |
|---|---|---|
| ALMs, logic of the October 2026 release | 38,400 to 44,800 | 46,800: 82 to 96 % |
| ALMs with today's source (Phasor, two speech chips, two more AY chips) | not known; upper bound from Apple IIgs, which has the same card: 43,900 to 50,200 | 46,800 |
| M20K | 285 to 297 | 358: 80 to 83 % |
| DSP | 85 to 100 | 188 |

The release figure comes from the size of the compressed release file against cores with a known fit. That is a weak method. **Make the first synthesis early and read the count before anything else.**
`CONF_STR_BRAM(1)` is already set and not taken off the figures above. If the count is over the chip or close to it, in this order, none of it a loss of a feature:
1. build without `MISTER_OCRAM` and `MISTER_OCRAM_OSD`: about 1,100 to 1,200 ALMs. The mailbox carries only the OSD here, which then uses the serial link, as on the DE10-Nano;
2. tables into the 60 or so free M20K;
3. an area-oriented synthesis mode.

If it still does not fit, nothing may be dropped: stop and report the numbers.
A first fit far below the estimate means logic was swept away: look for both CPUs, the Z80, both mouse cards, the Phasor with two `ssi263`, both drives and `ssc` by entity.

Timing should be easy (70 ns and 17.5 ns). The long paths are the chained steps of `ssi263` and the 32-bit divisions of `hdv_seek_sound.sv`.

## Risks

1. **Size**, above.
2. Quartus Prime Pro reading something its own way, without an error. A net without a driver in the disk path damages images. Accept no 16788, 16746, 16749, 16754 or 13406 in the first synthesis report.
3. A Main without the WOZ path for this core: no floppy works.
4. The benches cover the parts that were changed, not the whole machine: no simulation has booted it. The drives' lockstep runs without the track RAM's forwarding (`apple2_bench.sh`), which has a bench of its own.

## Faults known in the framework at 152b982

From the audit of 2026-12-24. They are being fixed centrally; nothing is patched here.

| Item | This core |
|---|---|
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: read the timing, SDC and IP messages by hand. C3 matters for the serial card's clocks |
| C4: macros and SDC of the DE10 project | checked: `JOY_TO_KEY`, `Apple-II.sdc`, both carried |
| C8, C10, C11, C23, C26, C27, C31: `vsync_adjust=2` tears until it is in phase, refused modes, HDMI settings, LEDs inverted, link and PLL recovery | common to all cores |
| C9: 1080p above 60 Hz | not touched: 59.92 Hz |
| C12, C29, C30: sector and mount slots over OCRAM or LW | not built |
| C15: LBA, count and direction must hold from request to ack | met, above |
| C16: the shell is larger than documented | used in the estimate |
| C20: clocks from the core's own SDC | two, named under "SDC" |
| C22: ADC | in the framework now; the tape input uses it |
| C24: idle levels of the UART | applies the other way round: this core needs `CTS` 0, "Needs framework" |
| C5, C7, C13, C14, C21, C25, C28, C32: SDRAM, `arcade_video`, `video_cleaner`, `ddr_ll`, `screen_rotate`, `sd_card`, DDRAM split, framebuffer | not used |

## Owed before the first build

The HPS pins. No simulator, but a download, so not done here:
```sh
sh de25/tools/fetch-baseline.sh && sh de25/tools/lint-a5.sh --strict && sh tb/de25/static.sh
```

Then `sh de25/tools/build.sh`, and `python3 -I de25/tools/port-check.py --post Apple-II_DE25 FIT_RPT STA_RPT`. In the first synthesis report, before the size: the message numbers under "Risks" 2; the RAM summary (microcode `6805.uc`, all `rtl/roms/*.hex`,
`ssc_rom`, `hdd_rom`, and that both `woz_bram` and `dpram` are M20K); the power-up report. In the timing report: no critical warning from `Apple-II_DE25.sdc`, no clock without a constraint.

## Checks that were run

| Check | Result |
|---|---|
| `tb/de25/apple2_same.py` | passed: 16 core sources without the macro are `ffc248a`'s, byte for byte |
| `tb/de25/apple2_vhdl.py` | passed: 1 copy, 17 edits |
| `de25/tools/port-check.py --pre Apple-II_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | passed, 29 listed, all in the framework or for want of a baseline or a fit report |
| `tb/de25/static.sh` | passed: 10712 checks (HPS pins not checked: no baseline here) |
| framework files against `152b982` | the same but for the line ends of two files, above |
| `tb/de25/apple2_top.sh` | passed: `de25_top` with the build's macros and files, in Verilator, slang and yosys; 66 allowed messages, each with its reason in `apple2_top.allow` |
| `tb/de25/apple2_top.sh F` | passed: 8 planted faults, each found by its own message |
| `tb/de25/apple2_bench.sh` | passed, all six arms, and each planted fault was caught. `disk`: 16 track or header reads, 13 block writes, 324 bytes changed, 271,013 clocks stopped. `wram`: 7,097 reads of a word being written. `ucode`: 1,000,000 clocks. `hdd`: 10,722 reads of C0F8. `cepix`: 64 start phases. `serial`: 4 bytes |
| `tb/de25/apple2_link.sh` | passed at 14.318 MHz, seeds 1 to 3 each: the mailbox with the OSD, plain and with the crossings' delays (198 checks), and the pads (about 123,500 checks); both planted faults (`A2_FAULT`) turned it red |
| `tb/de25/f2h_ocram.sh`, with `F`; `tb/de25/hdmi.sh` | passed: 3 seeds and 8 mutants; 1,026 register writes |
| the framework's `tb/static.sh`, `tb/offstate.sh`, `tb/de25/de10_same.sh` | passed in the Template at `152b982`, whose `sys/` is this one; they need the Template's files and cannot run here |
| the declarations of the 16 changed Verilog files, with the macro against without | the same names, widths and start values, but for the edits listed in this file (a Python comparison, once) |
| `de25/tools/pll-search.py 57.272727 14.318182` | an exact plan |

## Board test plan

**Use copies of the disk images until writes are proven.** Nothing of this has been done.

1. Boot without a disk; the OSD; keyboard; 80 columns; self test. Both CPUs.
2. Floppies: DOS 3.3 from `.dsk` and from `.woz`; ProDOS from `.po`; drive 2; an image swap, also with "Pause when OSD is open"; protected disks (the source names Border Zone and Wizardry).
3. **Writes:** `INIT` and `SAVE` to a `.woz`, eject, read the image on a PC and on a DE10-Nano. Again with the OSD opened, with the pause option on, during the write.
4. Hard disk: ProDOS from `.hdv`, copy files, compare the image on a PC; a write-protected image; mounting another image.
5. Mouse card in slot 4 and in slot 5 (MousePaint). A dead mouse points at the microcode file.
6. Sound card as Phasor, Mockingboard and Echo+, slots 4 and 5; speech from both chips.
7. Z80 Softcard with CP/M; Saturn RAM with its test program.
8. All eight video modes, both pixel clocks, monochrome, comb filter, PAL; look for wrong single pixels (the pixel enable). `vsync_adjust=2`, scanlines, hq2x.
9. Savestates: all four slots, save and load; a state from a DE10-Nano; a load refused with the Z80 or Saturn card.
10. `PR#2` and print: the machine must not hang. No-Slot Clock against the board's time.
11. Joystick, paddles, joystick to keys with a custom map, on-screen keyboard. Custom palette, custom video ROM.
12. Warm and cold reset, and a change of the core and back, ten times.

## Framework requests

- A UART lane, a writable disk lane with many blocks per request: "Needs framework". The disk lane must accept a request that is withdrawn by a reset or an eject.
- C24: do not set the idle `UART_CTS` to 1 for every core; see above.
- The benches' `de25_pll_core` stub has one output; ports with two clocks replace it in their own scripts.
- `Template_DE25.qsf` sets `MISTER_LW_EVT`, which no host serves; new ports copy it.

## Upstream's, for the record

Not reported anywhere. The first three are handled under `MISTER_DE25`.

- The phase of `ce_pix` is free, so the multicycle in `Apple-II.sdc` is not always true.
- `CLK_6551`'s reset crosses from 14 MHz to 50 MHz without a synchroniser.
- `HDMI_BOB_DEINT` is not assigned.
- The on-screen keyboard's font RAM (`apple2_font_rom.v`) is written by any download, so a palette or key map file changes its first bytes. The same on both boards.
- `clamp_s8` in `video_pipeline.sv` returns -127 for values above 127; it seems not to be reached.
- Host bytes that arrive while the drives' clock is paused by the OSD option are lost. The same on both boards.

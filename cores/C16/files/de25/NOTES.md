# C16, C116 and Plus/4 on the DE25-Nano

Status: **ported, elaborated and simulated; built (95ca3e4: 21,499 ALMs, setup slack +0.526 ns), starts on a board.** Sizes and timings below are calculated or estimated.
What ran, and what it showed, is under "Checks".

Upstream base: `0f48b99`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged (first `152b982`). The revision is `C16_DE25`, from the
DE10 revision `C16` (`C16_Q13` is the old Quartus 13 project). The DE10 project has no SDC of its own and sets no active macro.

The clocks fit: two PLLs and three selectors on these sites, in the first build (95ca3e4).

Not a known fault, but open: `build.sh` also stops, after the fit, on any Warning 16788 whose net is not in `de25/tools/fwdref16788.allow`. The likely sources in this core are taken out ("The Verilog"),
but only a synthesis shows whether one is left. One may be: `rtl/t65/T65.vhd` declares `ABC`, `X` and `Y` with 16 bits and never drives the upper 8, which nothing reads. If it stops there: read the name it prints, cure it, or add it with its reason and run `sh de25/tools/build.sh --from reports`, which keeps the fit.

## What is different from the DE10-Nano

| Feature | Here |
|---|---|
| External IEC | **not on this board**, which has no user port. Its line (`OB`) is hidden, and it is held off, so a setting saved on a DE10-Nano cannot switch it on |
| Tape input from the ADC | the board's own ADC, by the framework's `sys/ltc2308.sv` (`C16_TAPE_ADC`, docs/DE25-ADC.md). Not tried on a board |
| Loading a track of a disk | slower until the framework has a disk lane: see "Transport" |
| PAL and NTSC clocks | two fixed PLLs and glitch-free selectors, in place of one PLL that is rewritten |
| Picture with "Vertical Crop" at 600 or 800 lines | works. In upstream's text the picture is lost: see "Upstream's" |

The board also has no analog video, direct video or S/PDIF. Everything else is kept: both models, both TV standards and their change by software, two 1541 drives with write,
TAP versions 0 to 2, PRG, cartridges, loadable ROMs, both SIDs with loadable filter curves, joysticks, keyboard and every video option.

## Clocks

| Clock | DE10 (from its K word) | Here | Difference | 50 MHz x M / (N x C) |
|---|---|---|---|---|
| PAL `clk_sys` | 28.375168 MHz | 28.375000 | -5.92 ppm | 227 / (4 x 100), VCO 2837.5 |
| PAL `CLK_VIDEO` | 56.750336 | 56.750000 | -5.92 ppm | 227 / (4 x 50) |
| NTSC `clk_sys` | 28.636360 | 28.636364 | +0.13 ppm | 63 / (1 x 110), VCO 3150 |
| NTSC `CLK_VIDEO` | 57.272720 | 57.272727 | +0.13 ppm | 63 / (1 x 55) |

- NTSC is the exact 315/11 MHz. PAL's 5.9 ppm is below the tolerance of either board's crystal. A cascade would give -0.010 ppm: `core_up`, `79 2 172 257 1 104 52`.
- The machine, both SIDs, the drives and the tape player run on enables counted from `clk_sys`, so their ratios are the DE10's. The drives' constants are the DE10's (28375168, 28636360, 16000000) divided by 8, which gives the same enable on every clock.
- `ce_c1541` is a register on the falling edge of `clk_sys`, as upstream: a half-cycle path of 17.5 ns.
- Both core PLLs take BF23. The trimmable V16 input drives the HDMI pixel clock only.
- The third output of each PLL and the third selector drive nothing. They are there so that the VIC20 port's `pll.sv` is used unchanged.

**Sites** (`C16_DE25.qsf`, the VIC20 port's): PAL `IOPLL_X63_Y0_N91`; NTSC `IOPLL_X106_Y2_N346`, an HVIO site, so on `PLL_REFCLK` and `PLL_REFRST`; `pll_pix`
`IOPLL_X106_Y53_N346`; `pll_ddr` `IOPLL_X1_Y3_N346`; `pll_audio` `IOPLL_X63_Y0_N0`. `X121_Y6_N846` is wrong for `pll_audio` in this build: without the fabric memory
`sys_top_de25.sv` feeds it `CLK_50M`, and an HVIO site locks only on a reference that runs from user mode.

**Change of TV standard.** The TED makes it, on a running machine: bit 6 of $FF07, or the OSD. On the DE10 nothing is reset by it, so:

- **`locked` is not connected.** The VIC20 port has it in the reset; do not copy that here.
- `c16_pal` powers up as 1. With 0, `pll.sv` would be asked for NTSC until the first clock.
- `quiesce` holds only two things: a new read of the tape image and `ioctl_wait`. The machine, the drives and a playing tape go on.
- `parked` is `quiesce` through two flops, since there is no SDRAM. `ddr_idle` is that and no tape byte on its way.
- The hold is 9 to 14 us (31 + 127 + 127 + 127 cycles of 50 MHz, and the last DDR read). A tape byte lasts 9 us or more, and the player's FIFO holds 64.
- Each selector stops low and starts again within a few clocks, not all in the same cycle. What crosses between `clk_sys` and `CLK_VIDEO` is the picture, a line or two of it, and slow settings.

## Memories

No SDRAM is used: the chips are deselected, CKE low, the pins at rest. DDR holds the tape image alone, 8 bytes a read, at most one read in 72 us: its latency does not matter, no `MISTER_DE25_DDRAM2`.

| Block RAM | Form | M20K, estimated |
|---|---|---|
| Main RAM, 64 KB | `gen_dpram` | 32 |
| Kernal twice, BASIC, two function ROMs, two cartridge halves: 7 x 16 KB | `gen_rom` | 56 |
| 1541 ROM, loadable and standard, 2 x 16 KB | `iecdrv_mem` | 16 |
| 1541 RAM, two track buffers | `iecdrv_mem`, `iecdrv_bitmem` | 10 |
| SID filter curves and tables | upstream's text | 5 to 10 |
| Unused buffers of the drives | swept, else 16 | 0 |
| **Core** | | **about 120 to 140 of 358** |

- `de25/rtl/c16_ram_a5.vhd` has `gen_dpram`, the VIC20 port's text on the same original, and `gen_rom`, this core's own form. Both ports of every RAM run on `clk_sys`.
- `gen_rom` without a file has the default `" "`, not upstream's `""`: the RAM below would take `""` for a file's name. The two cartridge halves use it.
- With `cs` low a ROM reads FF. The machine ANDs nine buses (`c16_din` in `C16.sv`), so one wrong mask would break all of it.
- The 1541's ROM is read in two clocks, and `c1541_multi.sv` counts on that in its time slots (`mem_a` in states 0 to 3, `drv_data` in 3 to 6). `iecdrv_mem` keeps it.
- The track buffer writes a bit one clock later than upstream's. `buff_we` is one clock long, 15 or more drive enables before the address moves, and `busy` stops the drive while the host transfers: neither case that module excludes can happen.

**ROM contents to expect in the RAM report** (all have 16384 words):

| File | First eight bytes | Last eight |
|---|---|---|
| `rtl/roms/c16_kernal.mif` | E0 02 90 0D D0 B8 20 F3 | FF 4C A4 F2 F6 FF B3 FC |
| `rtl/roms/c16_basic.mif` | 4C 19 80 4C 0A 80 00 43 | 03 02 04 FA FD 20 87 9D |
| `rtl/roms/3-plus-1_low.mif` | 4C 44 80 4C E0 80 0C 43 | 43 85 04 20 40 46 D0 18 |
| `rtl/roms/3-plus-1_high.mif` | A0 00 A5 03 38 ED 28 7D | 00 00 00 00 F6 FF B3 FC |
| `rtl/iec_drive/c1541_rom.mif` | 97 AA AA AA AA AA AA AA | 0F 05 01 FF A0 EA 67 FE |

## Shared texts

| File | From | Changed |
|---|---|---|
| `de25/rtl/pll.sv`, `de25/ip_core/core_clkmux.ip` | VIC20 port, 036c797 | no |
| `de25/rtl/iecdrv_misc_a5.sv`, `rtl/iec_drive/c1541_*.sv` | VIC20 port, e6a41cf; the originals are the same files | `c1541_multi.sv`: `N` and `NDR` stay below the ports, as upstream has them |
| `de25/rtl/c1530_a5.vhd`, `snes_fifo_a5.sv` | VIC20 port, e6a41cf | the name of the checking script |
| `de25/rtl/ddram_a5.sv` | the MSX core's `ddram.sv`, by way of the VIC20 port | no |
| `rtl/sid/sid_dac.sv`, `sid_filter.sv`, `sid_tables.sv`, `sid_top.sv` | C64 port, 3bdf4d5; the originals are the same files | no |
| `sid_voice.sv`, `ted.v`, `c16.v`, `mos8501.v`, `C16.sv` | this core's own | |

Compared again with VIC20 1a9034c and C64 3bdf4d5, after their own simulations. Their cure of constant accumulator bits is in the ports' top files, and is taken over here.

**The VHDL copies.** VHDL has no conditional text, so `c1530_a5.vhd` is a copy: its `tap_fifo` is `snes_fifo_a5` and an output register, in place of `scfifo`.
The FIFO stands above the player that uses it: upstream's order names `entity work.tap_fifo` before it is analysed, which GHDL refuses.
`tb/de25/c16_vhdl_same.py` holds the edits and checks the copy. T65 and the VIA are the core's own, unchanged.

## The Verilog

- 143 names were used before their declaration. In Quartus Prime Pro such a name can be a net of its own, with a warning only. Each file has one block of declarations at its top, upstream's under `ifndef`.
- Pro reports a register bit that can never change, or a register that nothing assigns, as a net without a driver (Warning 16788), as it did in the Minimig port. So under the macro:
  - `sum` in `C16.sv` moved in eights, and its three low bits stood still. The three constants are divided by 8.
  - `LPIrq` and `enLPIrq` in `ted.v` are constants, 1 and 0. Bit 2 of $FF09 must read 1.
  - `attrpointer`, `pwmcounter1`, `pwmcounter2`, `ch1pwm` and `ch2pwm` in `ted.v`, `irq1` and `keyreset` in `c16.v` are left out: nothing drives or reads them.
  - `ltc2308_tape` is not compiled before C22. Its `sum` would have seven such bits, so with `C16_TAPE_ADC` its `CLK_RATE` is 28375169, an odd number (0.04 ppm).
  - Two more names are neither driven nor read, and stay because their files are the VIC20 port's: `mem_d` (`c1541_multi.sv`) and `tap_dword` (`c1530_a5.vhd`).
- 12 lines had an initial value inside an `always` block, which Pro applies on every clock: the drives' clock enable (`sum`), the tape reader, the track loader, the SID filter, the program loader.
- Six nets were assigned in `always` blocks (`sid_top.sv`, `c1541_multi.sv`, `c1541_gcr.sv`), and `bus_data` in `sid_top.sv` mixed `=` with `<=`.
- `sid_dac.sv` filled its weights in an `initial` block. They are a constant here; a script compared all 31 with upstream's.
- Inputs left open are connected: T65's `BCD_en` (1: decimal mode), `c1541_multi`'s parallel port and `pause`, the SIDs' paddles, `video_cleaner`, `video_mixer`'s freeze, `ltc2308_tape` (with its macro), one ROM's load port, the main RAM's enables,
  the unused write port of the drives' five RAMs.
- `tap_reset` drives asynchronous clears from a 25-bit comparison. The comparison is a register here, so the end of a tape comes one clock later. The whole signal is not registered: `c1530` sees the autoplay pulse on one edge only.
- The player's error flag clears itself through `tap_reset` in upstream, a pulse shorter than a clock that no clocked register sees. Here it goes through a register to the player alone, for one clock: the same effect, without the race.
- `clamp` and `clamp18` in `sid_filter.sv` are called from two processes. They are `automatic` here: a static function's result is one variable with two drivers.
- `N` in `sid_top.sv`, `N` and `NDR` in `c1541_multi.sv` size ports and stand below the port list. Left as upstream has them: `DWIDTH` in the framework's `scandoubler.v` has the same form in every released core.
- Left out because nothing instantiates them: `iec_drive.sv`, the 1581 files, `rtl/pll*`, `sys/pll_cfg`.

## Transport

| Data | Path |
|---|---|
| Programs, cartridges, tapes, ROMs, SID filter curves | `MISTER_OCRAM_FIO`, `GAP=5`. Only a tape needs a wait: `ioctl_wait` is up one clock after `ioctl_wr`; the tier allows two |
| Disks 8 and 9 (slots 0 and 1) | the serial link: 32 blocks of 256 bytes a request, read and write |
| Joysticks | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Keyboard, status | the serial link |

- **A track of 8 KB takes about 23 ms over the serial link** (calculated); the DE10 takes 4.3. The drive sees no sync while it loads, so each head step gets longer. That is good enough for a first build and
  **not for a release**: it needs the disk lane ("Needs framework", 3). The seam is `hps_io`'s `sd_*` ports in `C16.sv`, which are upstream's.
- Block number, count and direction hold from request to ack: `c1541_track.sv` changes them only with a new request, after ack has fallen.
  For the lane's author: a reset of a drive takes its request back without an ack, and the next one has another block number.

**Macros.** The reason for each is beside it in `C16_DE25.qsf`. Set: `MISTER_DE25`, `MISTER_LW`, `_LW_PAD`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`, `MISTER_OCRAM`, `_OCRAM_OSD`, `_OCRAM_FIO`,
`_OCRAM_FIO_GAP=5`. Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_LW_KBM`, `MISTER_DE25_DDRAM2`, `MISTER_OCRAM_EVT`, `MISTER_OCRAM_SECTOR_SLOT`, `MISTER_OCRAM_DIAG`, `MISTER_DUAL_SDRAM`, and the core's own `C16_TAPE_ADC`.

## Size, estimated

No fit report of the DE10 build was found. The DE10 image is about the size of the NES's, which is a weak measure.

| | Estimate | Of |
|---|---|---|
| ALMs | 22,000 to 25,000 (the core 10,000 to 12,000) | 46,800: 46 to 54 % |
| M20K | 170 to 200 (the core 120 to 140) | 358: 47 to 56 % |
| DSP | 40 to 45, with the SID filter | 188 |
| IOPLL | 5 | 11 |

Under 18,000 ALMs means something was removed: look for a missing drive, SID or ROM. Far above means a RAM became registers.

## Needs framework

1. C7 is in `dddef12`: `sys/video_cleaner.sv` finds the polarity of the TED's active-low HSYNC on this device too.
2. C22 is in `dddef12`: `sys/ltc2308.sv` reads this board's ADC. `CLK_RATE` is odd here, so its rate accumulator has no constant low bits.
   `tape_adc_act` replaces the tape file for one or two seconds after any change at the ADC, as on the DE10. **Check on the board that an open input stays quiet.**
3. **A disk lane:** 32 blocks of 256 bytes a request, read and write, on slots 0 and 1.
4. Optional: the clock selector without `ENABLE` from `make-ip.sh`. This core carries its own `de25/ip_core/core_clkmux.ip`.

Not needed: a serial lane, `sd_card`, extra PLL rates. Other items of the framework audit of 2026-12-24: C13 does not touch this core (a tape read takes its data whatever BUSY is), C15 is met,
C4, C12, C14, C20 and C21 are not used, and the rest is common to all cores.

## Risks

1. Quartus has not read this. The simulations take the VHDL through GHDL and use stand-ins for the RAM primitive, the PLLs, the clock selector and `hps_io`.
2. The change of TV standard: three selectors on this set of sites. The Minimig port runs the same scheme on a board, with `pll_audio` elsewhere. If it does not fit, one TV standard is lost, and that would stop the port.
3. Quartus Prime Pro reading a `.mif`, a generic of type `string` from Verilog, or some VHDL differently. An empty ROM builds without an error: compare with the table above.
4. The track load time.

## Upstream's, for the record

Not reported anywhere. All four are changed for this board only.

- `rtl/ted.v`, `always @(hcounter)`: every decode is cleared but `hpos_321`, since commit dfd429c. It is a latch that never falls, so with `wide` the line is blanked from its first pixel:
  the picture is lost with "Vertical Crop" at 600 or 800 lines. `tb/de25/c16_text.sh` shows it: 4 clocks of a line are visible in upstream's text, 1280 here.
- `rtl/ddram.sv`: `we` and `rd` last one clock and are looked at only while `DDRAM_BUSY` is low. A request in a busy clock is lost, and so is data that arrives in one. In `tb/de25/c16_clksw.sh`, on a port that is
  often busy, the player waits for ever for its first byte.
- `C16.sv`: `tap_reset` drives asynchronous clears from a comparison, and the player's error flag clears itself through it.
- `C16.sv`: `.rom_addr` of `c1541_multi` gets 14 bits for 15. The loadable drive ROM is 16 KB, so nothing is lost.

## The DE10 build from this branch

The core's DE10 text is upstream's, but `sys/` is the framework's. Whether `C16.qpf` still builds from this branch has not been tried; build the DE10 image from upstream.

## Checks

All run on 2026-12-24 and again on 2026-12-25 with the framework at `dddef12` and the ADC on; no Quartus and no board. `hps_io`'s input `save_idle` (new in `dddef12`) stays open: it reads 0, "not known" to the host (docs/DE25.md).

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre C16_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | PASS, 30 listed |
| `sh tb/de25/static.sh` | PASS, 10712 checks |
| `python3 -I tb/de25/c16_de10_same.py`, `c16_vhdl_same.py` | PASSED: 15 Verilog files give upstream's text with `MISTER_DE25` undefined; 1 VHDL copy, 3 edits |
| `python3 -I tb/de25/c16_decl.py` | PASSED: 481 names have upstream's width, sign, depth and start value |
| `tb/de25/c16_top.sh` | PASSED: `de25_top` with this core's macros in Verilator, slang and yosys: no undriven, implicit or doubly driven net. What it allows is in the script, by file and name, with the reason. `F`: 9 of 9 planted faults named |
| `tb/de25/c16_vhdl.sh tb/out/x faults` | PASSED: 8 files analysed, no latch; `gen_dpram` 59,999, `c1530` 11,990,809 and `gen_rom` 40,000 clocks in lockstep with upstream's; 6 of 6 faults |
| `tb/de25/vic20_iecram.sh` | PASSED: the drives' RAMs, 200,000 clocks in lockstep; 1 of 1 fault |
| `tb/de25/c16_clksw.sh` | PASSED: 5 phases, 81 changes of TV standard each, in a download and in a tape: no byte lost, no short pulse, longest hold 689 cycles of 50 MHz (13.8 us); 2 of 2 faults |
| `tb/de25/c16_text.sh` | PASSED: both SIDs for 4 million clocks and the TED equal to upstream's; the wide picture; 4 of 4 faults |
| `tb/de25/c16_machine.sh` | PASSED: programs 1, 2 and 4, 40 million clocks each after the loads, every hash equal; `E`: two tapes that end; `F`: 6 of 6 faults. |
| `de25/tools/pll-search.py` on both clock lines | the counters in "Clocks" |
| Quartus, a board | Quartus and the board: see the status at the top; anything else named here: not run |

**`c16_machine.sh`** runs `emu` twice, from upstream's text and from this board's, with random 6502 programs of our own in the machine and in both drives, and compares picture, sound, bus, disk traffic
and tape clock by clock. It is the only check of `C16.sv` itself. Not compared, because both sides use the same: the VHDL, the main RAM and the ROMs (`c16_vhdl.sh` compares those), the PLLs (`c16_clksw.sh`),
the framework's video modules. The Commodore ROMs are not used. `E` lets the tape end: the player stops one clock later here, as "The Verilog" says, which is heard for that clock and changes nothing else.

**What the tools found in the core,** all corrected under `MISTER_DE25`: the order of the tape player's FIFO, the open write port of five drive RAMs, and two functions with one result variable for two processes.

Scripts take upstream's text from git, or from a directory where there is no history: `C16_UP`, `VIC20_UP`.

## Owed before the first build

1. A fit of the two PLLs, the three selectors and the shell. The VIC20 and C64 ports have the same question.

There is no SDRAM controller, so there is no SDRAM bench.
The framework's `tb/de25/de10_same.sh` and `tb/offstate.sh` compare with commits of the Template's own repository, which this one does not have.

### After the first fit, by hand

1. No Warning 16788, 16746, 16749 or 16754 in a core file, no latch, no RAM built from registers, and the ROM contents above.
2. The IP generation log: the four frequencies above. Timing met, hold between `clk_sys` and `CLK_VIDEO` included, and no critical warning from `C16_DE25.sdc` ("no register", "3 expected").
3. The ALM count against the estimate.

## Board test plan

| What | With |
|---|---|
| Start | C16 and Plus/4 to BASIC; the free bytes shown; F1 in the Plus/4 starts 3-plus-1 |
| TV standard | forced PAL and NTSC, and `POKE 65287,PEEK(65287) OR 64` and back twenty times while a program runs: no reset, no crash. The same during `LOAD` from disk and while a tape plays |
| Programs | a PRG at $1001 and one above $4000; `LIST` and `RUN` right after the load |
| Drives | D64 and G64 on #8 and #9: directory, load, save, format, copy from one to the other; a fast loader; JiffyDOS with its 1541 ROM; the time of a long `LOAD` against the DE10 |
| Tapes | TAP versions 0, 1 and 2, autoplay on and off, a long tape to its end, unload, rewind |
| Cartridges and ROMs | a Plus/4 cartridge of 16 and of 32 KB; a kernal set, and "Loaded" against "Original" |
| SID card | 6581 and 8580, mirrored and split, the C64 address, a loaded filter curve, digis, against the DE10 by ear |
| TED | timing-critical demos (Alpharay, Pets Rescue, FLI pictures), TED digis, compared with the DE10. `PRINT PEEK(65289) AND 4` gives 4 |
| Picture | HQ2x, scanlines, every scale, crop at 600, 720, 800 and 1080 lines, both TV standards |
| Decimal mode | a BCD test on the machine's CPU |
| Input | both joysticks, swap, every key |
| Settings from a DE10 | one saved with external IEC on: the drives must work |

# Apple IIgs on the DE25-Nano

Status: **ported, elaborated and simulated; built (fe0531b: 42,269 ALMs, setup slack +0.279 ns), starts on a board.** What ran is under "Checks that were run".
Figures below say where they come from: *traced* (followed by hand in the source), *calculated*, *simulated*, *estimate*.

Upstream base: `7adecde` (release 20261218). Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged (first `152b982`). The revision is `Apple-IIgs_DE25`.

**The first question is size: the estimate is 94 to 107 % of the chip ("Size"). Read the ALM count of the first synthesis before any other work.**

**Disks: slots 7 and 8 (Hard Disk 3 and 4) are told apart from the others since the framework's `dddef12`; their read-only flag waits for Main** ("Mounts").

Nothing was removed to fit. The serial port and the network card wait for the framework or for Main, with the core's side kept ("Seams"). The board has no user port, so
MT32-pi and SNAC pads have no connector. The framework does not offer analog video, direct video, S/PDIF, ALSA, or the host's `hdmi_audio_96k`, `dvi_mode` and `hdmi_limited` settings.

## Before a build: chr.mem

The character ROM is generated, and upstream keeps it out of the repository. Once per clone, in the project directory:

```sh
sh de25/chr_mem.sh
```

It runs upstream's `vsim/gen_chr.py` (the font table is inside the script; no Apple ROM is needed) and checks for 4,096 bytes. `de25/chr_mem.tcl`, called from the qsf, stops the project from opening without the file.

## The DE10 text

Every change to the core's own sources (`Apple-IIgs.sv`, `rtl/`) is under `MISTER_DE25`. With the macro undefined each file is upstream's, byte for byte: `tb/de25/iigs_same.py` shows it without a simulator.

**`sys/` is not covered by that.** It is the framework's, newer than upstream's, and the DE10-Nano project reads it too, so a DE10-Nano build of this branch is not upstream's build.
Its `sys/hps_io.sv` has upstream's decode for this core's nine image slots (`da0e9fc`, `1fe7026`) under `MISTER_DE25` only. See "Mounts". Do not use a DE10-Nano build of this branch.

`de25/rtl/bram_a5.sv` stands in for `rtl/dpram_bram.vhd` under the same module name. Not listed: `rtl/dpram.sv` (Verilator's), `rtl/ddr_trace.v` (a debug recorder), `rtl/smartport_dev.v` (instantiated nowhere).

The DE10 revision is `Apple-IIgs` (`Apple-IIgs.qsf`). It sets no macro and lists no SDC file of the core's own, so there is none to port.
Upstream sets `ALLOW_POWER_UP_DONT_CARE ON`; here it is off, because many registers take their start value from an `initial` block.

## Clocks

One fixed IOPLL on BF23's 50 MHz: M 252, N 5, VCO 2520 MHz (`de25/core_mhz`, calculated with `pll-search.py`).

| Clock | Use | DE10-Nano | Here | Error |
|---|---|---|---|---|
| `clk_114`, `outclk_0` | SDRAM controller, `CLK_VIDEO` | 114.545454 MHz | 50 x 252 / 110 | +0.005 ppm |
| `clk_28`, `outclk_1` | video | 28.636363 MHz | 50 x 252 / 440 | +0.022 ppm |
| `clk_sys`, `outclk_2` | the whole machine | 14.318181 MHz | 50 x 252 / 880 | +0.057 ppm |
| `clk_sdram_pin`, `outclk_3` | the SDRAM's clock pin, 6000 ps late | `altddio_out`, inverted | as `clk_114` | +0.005 ppm |

- The errors are the rounding of the DE10 PLL's text; the ratios are exactly 8 : 2 : 1. PAL changes the number of lines, not a clock, so nothing is reconfigured. No core clock uses the trimmable V16 input.
- The three clocks cross into each other without synchronisers, on both boards. They come from one IOPLL and must stay related: **never declare them asynchronous**. Expect the fitter to add hold delay.
- Sites (the ones NES runs with): core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`. The Template's `pll_ddr` site is next to the SDRAM's pads.
- The PLL's `locked` goes through `de25_rst_sync` to `clk_sys`. `RESET` is not part of it, because `locked` also restarts the SDRAM controller, whose contents must survive a `RESET` as they do on the DE10-Nano.

## SDC

No file of the core's own, as on the DE10-Nano: the PLL's three clocks are related, and every path between them is timed with its real relation. The SDRAM pins carry no constraint;
their registers must be in the I/O cells. **Check that in the first fit report** for all of `sdram_burst`'s: `dq_in`, `dq_out`, `dq_oe`, `SDRAM_A`, `SDRAM_BA`, the DQM pins (they share `SDRAM_A[12:11]`),
`SDRAM_nRAS`, `SDRAM_nCAS` and `SDRAM_nWE`. The address and bank registers keep upstream's clock enable, as those of PSX and N64 do, which run. If one stays in the fabric, the command's set-up at the chip shrinks and no report says so.
Then load them on every clock under the macro: `SDRAM_BA` from `a_bank(cur)`, which holds for the whole round, and `SDRAM_A` with 0 outside START and CONT (DQM must be 0 during a burst; 0 gives that).

## Memory

| Memory | Here |
|---|---|
| SDRAM, chip 0, 16 MB | fast RAM and the two system ROMs, `rtl/sdram_burst.sv` |
| DDR (`DDRAM_*`) | the network card's 64-bit single beats only; without a card nothing is read or written ("Seams") |
| Block RAM | slow RAM, sound RAM, WOZ tracks, tables |
| LPDDR4 of the fabric (DDRAM2) | not needed |

### SDRAM

114.545 MHz, T = 8.73 ns, CL3, bursts of 8 on reads, single writes, always auto precharge. The board's chips need more time for a refresh than the DE10 module's.

| Rule | Needs, ns | Has, ns (calculated) |
|---|---|---|
| tRCD | 18 | 26.2 |
| tRP | 18 | 26.2 or more |
| tRAS | 42 | 43.7 or more |
| tRC, write round | 60 | 78.6; 69.8 behind a refresh |
| write to the next ACTIVE | 33 | 52.4; 43.6 behind a refresh |
| **tRFC** | **80** | upstream 78.6; here **87.3** when a round follows at once |
| refresh interval | 7,812 | 7,430, plus the wait for a round to end |
| start-up | 200 us of NOP, PRECHARGE, 8 refreshes | upstream has neither wait nor refreshes; here 286 us and ten refreshes 87 ns apart |

**The longer refresh costs no time** (traced; simulated clock for clock by `iigs_sdram.sh`):
- The refresh round itself keeps its 9 clocks. Only a round that is dispatched in the first idle clock after it waits one clock (`STATE_HOLD`).
- That round then ends one state earlier (`late`), so its end, and the acks of channels 0, 1 and 2, fall on upstream's clocks. Its spare clocks at the end pay for it; the table shows what is left.
- Channel 1's ack then comes one clock before the last word of the line is stored. The cache takes the line after two `clk_sys` registers, 16 clocks later or more.
- Channel 3 (a native read) has its word one clock later, only when the read directly follows a refresh. The longest case, refresh then write then read, is unchanged: 27 clocks, and `nat_data` is taken 32 clocks after the request.
So the CPU sees the same wait counts as on the DE10-Nano: `iigs_lock.sh` runs the whole machine beside upstream's text and finds each byte taken on the same clock. Between those clocks one thing differs:
the byte on the CPU's input can change one `clk_sys` later than upstream's, behind a refresh. Nobody takes it there.

Other edits: the write data goes to the pins without a clock enable, so that it can sit in the I/O register; the command pins start at NOP; the mode register is written with BA = 0;
`SDRAM_CLK` is `de25_sdram_clk` on the PLL's fourth output.

**The capture phase is a starting point.** 6000 ps is what Minimig uses on this board at the same clock, with another controller that takes the data on the same clock as this one, 4 T after the READ command leaves the pins.
Minimig's fit (its NOTES.md, `report_datasheet`) gives 0.23 to 4.4 ns for the clock path plus the input path over all corners. For a chip with tAC 5.5 ns and tOH 2.5 ns that leaves (calculated):

| Clock path + input path | Phases that pass |
|---|---|
| 0.23 ns | 6000 ps and later |
| 3.0 ns | 3300 to 8900 |
| 4.4 ns | 1900 to 7500 |

Common to all corners: 6000 to 7500, so 6000 is at the **lower** end; an earlier text here put it near the upper one. In the model (`iigs_sdram.sh sweep`, steps of 1000 ps from 1000 to 8000) 6000 to 8000 pass with 1.2 ns each way, 4000 to 8000 with 2.5 ns.
Sweep 4000 to 8000 ps on the board and set `de25/core_mhz` to the middle.

**Ready.** The start-up is about 290 us long here, against 2.5 us upstream. `sdram_burst` has an output `ready` (low from a loss of lock until the mode register is written), and it holds `reset` and `cold_reset` through two registers.
Without it the CPU would take its reset vector from an unanswered channel 3 after a loss of lock, because a native read never waits. `ioctl_wait` needs no term: it falls only with channel 2's ack, which the controller gives after the start-up.

### Slow RAM

Upstream's 128 KB slow RAM has the CPU on `clk_sys` and the video on `clk_28` with the enable `ce_pix`. This chip has no RAM with two full ports on two clocks. Here both ports are on `clk_sys` and port B has no enable.
It is the same, cycle for cycle (traced, `Apple-IIgs.sv`, "sys_tgl_ce"): the toggle flips on a `clk_sys` edge, `ce_pix` rises one `clk_28` later, and the next `clk_28` edge, the only one that sees it high, is the next `clk_sys` edge.
A video read of the very byte the CPU writes on that edge is not defined on either board.

### Block RAM

- `bram_a5.sv` wraps the framework's `a5_tdp`. A RAM with an enable inside is not inferred, so the write is gated and the output held outside it. Verilog has no default for an open port, so the four instances
  that leave the enables open (`adb_ram`, `meta_ram`, both `track_ram`) name them under the macro. An enable read as 0 would have stopped every write to a disk's track buffer.
- What a port reads of a word that the other port writes on the same clock is not defined on either board. `iigs_lock.sh rdw` gives the wrong word there, in every one of these RAMs but the slow RAM, and the machine does the same.
- 23 `ramstyle` attributes say `M20K`; `M10K` is an error here (272006). `twgs_rom.sv` loses `ram_init_file`, which named a plain hex file; its `$readmemh` stays.
- `sdram_cache.sv` (16 lanes of 8 x 8) and two tables of `adb.v` are read without a clock: they should become MLABs. Look for them in the report. The lanes are in a module of their own, `de25/rtl/mlab_a5.sv`: Quartus Prime Pro
  builds an array with such a read, declared inside a generate loop, of registers. For Quartus it names `altdpram` with `CONSTRAINED_DONT_CARE`, so that the path from a write to a read in the next clock is timed.

### Microcode

`rtl/65C816/mcode.sv` holds 2,048 words of 53 bits behind a register with an asynchronous reset and a constant, which can only be logic. Here the table is an M20K ROM with the same clock and enable, and one flag register with the same reset
selects the constant after it: the same word in the same clock (traced), about 6 M20K instead of logic. The 871 rows of X in the table are unused states.

## Seams: what waits, and what the core does until then

| Feature | Switch | Waits for | Until then |
|---|---|---|---|
| Serial: IIgs ports, Super Serial Card, modem dial-out, MIDI over the UART | `MISTER_DE25_UART` | the framework's UART lane | `hps_uart_mode` is 0, upstream's own state for a port with nothing on it: CTS and DCD active, so ROM and GS/OS drivers do not stall. The baud list is not in `CONF_STR`. The cards, their menus and the modem's AT commands are there |
| WOZ and hard disks at speed | `MISTER_OCRAM_DISK`, `MISTER_OCRAM_DISK_GAP=2` | the framework's writable lane with many blocks per request | the serial link; `sd_*` is untouched. See "Disks" |
| Uthernet II | `IIGS_DE25_UTHERNET` | a mapping in Main of the card's window at `0x1FF00000` | no card in any slot, both menu lines hidden, and the card writes nothing: upstream's writes its three words, "card up" among them, after each reset even without a card; here they wait for `enable`. The address stays: MacLC's card and Minimig's mailbox use it too |
| MT32-pi, SNAC | none | a connector: this board has no user port | menu lines hidden, `snac_mode` 0, `mt32pi` not built. MIDI out over the UART keeps its logic |

Hidden menu lines change no status bit. The framework has the UART and disk lanes since `dddef12`; Main does not serve them yet.

### Disks

On the serial link a byte takes about 2.8 us against 0.52 us on the DE10-Nano (calculated by the framework's lane study, not measured):

| Transfer | DE10-Nano | Here, serial | With the disk lane |
|---|---|---|---|
| one side of a 3.5" track, 19 blocks | 5 ms | **27 ms** | 2.4 ms |
| both sides, loaded on every seek | 10 ms | **54 ms** | 5 ms |
| a 5.25" track, 13 blocks | 3.5 ms | **19 ms** | 1.7 ms |
| half a flux track, 8 KB | 4.3 ms | 23 ms | 2.0 ms |

Upstream notes that slow loading of a side made copy-protected loaders time out (`woz_floppy_controller.sv`). So **some protected and flux titles may fail here that work on the DE10-Nano**. This does not stop a first build;
it holds a release until the lane exists or a board test shows no harm.

### Mounts

Main announces a mount with an 8-bit command: a bit for the slot, and bit 7 for "read only" (`spi_uio_cmd8(UIO_SET_SDSTAT, (1 << index) | (writable ? 0 : 0x80))`). This core has nine slots, so bit 7 is also slot 7 and slot 8 does not fit.

| Mount | Main sends | `hps_io` with `MISTER_DE25`, as upstream's |
|---|---|---|
| slots 0 to 6, writable or read only | the slot's bit, and 0x80 for read only | right |
| slot 7, writable or not | 0x80 | slot 7, always read only |
| slot 8 (Hard Disk 4), writable | 0 | right |
| slot 8, read only | 0x80 | **slot 7: Hard Disk 3 gets the other image's size** |

The framework has this decode since `dddef12` (`tb/de25/sdstat.sh`), so the mask that `Apple-IIgs.sv` had for bit 7 is gone. The last row needs Main:
a 16-bit command, slot 7 and up in the high byte as the decode reads it, with bit 7 as the flag only. **Until then do not mount a read-only image as Hard Disk 4.**

### Requests

Traced: the hard disk and the clock chip's memory hold LBA, count and direction from the request to the ack. **The WOZ controller does not always**: a head step or a change of side during a load withdraws the request and sets another LBA.
**This leaves a race, upstream's and on the DE10-Nano too.** If the request changes after Main has read its LBA and before the ack, the controller takes that ack as the new request's (`request_issued` is set as soon as `sd_rd` is up, and nothing compares
the LBA that was served). The wrong side's blocks are then stored as valid, and a later write to that side saves them. Traced, not seen happening; it needs a change of side inside a short window.
Not changed here: a request held until its ack would make every withdrawn one run in full, 27 ms for a side on this link. The disk lane's tags remove it, because the answer to a withdrawn request is skipped.
**Never put these slots on the present mount or sector tiers of LW or OCRAM.**

## Macros and links

The reason for each macro is beside it in `Apple-IIgs_DE25.qsf`.

| Data | Path |
|---|---|
| Pads, sticks, paddles | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| `boot.rom`, `boot1.rom` | `MISTER_OCRAM_FIO`, GAP 5. `ioctl_wait` rises one `clk_sys` after `ioctl_wr`, inside GAP - 3 = 2 (traced) |
| All nine disk slots, keyboard, mouse, clock, status | the serial link |

Not used: `MISTER_LW_EVT` (no host serves it), `MISTER_FB`, `MISTER_DE25_DDRAM2*`, `MISTER_DE25_UP`.

**The host program** must send `boot.rom` (ROM3, index 0) and `boot1.rom` (ROM1, index 1), and convert `.dsk`, `.po`, `.do`, `.nib` and 3.5" images to WOZ for this core. The board's Main must contain that code.

## Other edits for Quartus Prime Pro

- 288 names in 14 files declared above their first use. Pro makes such a name an undriven 1-bit net without an error; `status`, `reset`, the address and data buses and the floppy controller's `state` were among them.
- `sd_rd` and `sd_wr` were `reg`s driven partly by a port (13458). They are wires, with the always block turned into assigns.
- `serial_loopback` of `iigs`, open upstream, is tied to 0. `CONF_STR` field 1 carries `SYS_LW_CAPS`, and the string is in block RAM (`CONF_STR_BRAM(1)`).

## Size, estimated: the first risk

| | DE10-Nano (upstream's report, `995fb50`) | Here, estimate | Of |
|---|---|---|---|
| ALMs | 38,906 of 41,910 | **43,800 to 50,100** | 46,800: 94 to 107 % |
| Block RAM | 470 M10K | 296 to 308 M20K, the microcode included | 358: 83 to 86 % |
| DSP | 81 | 80 to 100 | 188 |

How: the core alone is about 31,600 ALMs there; it changed by 0.98 (Minimig), 1.09 (NES) and 1.18 (SNES) in earlier ports; the shell with the host link is 12,800 to 13,000. SNES closed timing at 45,540.
Not in the figures: the three savings already made (microcode and menu string in block RAM, `mt32pi` not built), and the lanes still to come.

**The first synthesis reports a smaller core than the one that must fit.** Behind the seams that are off, logic is swept away:

| Not in the first count | ALMs, estimate |
|---|---|
| the framework's serial lane | 220 to 300 |
| the framework's disk lane | 450 to 600 |
| `uthernet2` (about 430 register bits) and the shell's path for it | 250 to 400 |
| the ADC driver, and what a constant `hps_uart_mode` and `hps_uart_speed` remove | 100 to 200 |
| **Reserve** | **1,000 to 1,500** |

So run synthesis twice and write both counts here: as the project stands, and with `IIGS_DE25_UTHERNET=1` added, for the count only. The limits below are for the first count and already leave 1,500 for the reserve.

| First synthesis | Then |
|---|---|
| up to 42,500 | go on |
| 42,500 to 45,000 | an area-oriented synthesis mode; more tables into the 50 free M20K (Super Serial ROM, modem and DOC registers) |
| more | all of these, then stop and report the numbers. **No card, mode or feature may be dropped to fit** |

A count far below the estimate means logic was swept away: look for the CPU, four `woz_floppy_controller`, the Phasor with two `ssi263`, `hayes_modem`, `twgs_card` and `es5503` by entity.
Timing: the SDRAM controller at 8.73 ns is the tight clock (+0.426 ns on the DE10-Nano).

## Risks

1. **Size**, above.
2. Disks: a read-only Hard Disk 4 until Main's fix ("Mounts"), the race of a withdrawn request ("Requests"), and the speed of the serial link. The first and the last hold a release.
3. The SDRAM's capture phase. Only a sweep on the board settles it.
4. Quartus Prime Pro reading something its own way, without an error. A net without a driver in the disk path damages images. Accept no 16788, 16746, 16749, 16754 or 13406 in the first synthesis report.
5. A Main without this core's disk conversion or ROM order.

## The framework audit's points

From the audit of 2026-12-24, against `152b982`; `dddef12` has the framework's fixes. Nothing is patched here. `hps_io`'s input `save_idle` (new in `dddef12`) stays open: it reads 0, "not known" to the host (docs/DE25.md).

| Item | This core |
|---|---|
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: read the timing, SDC and IP messages by hand |
| C4: macros and SDC of the DE10 project | checked: none of either |
| C5: SDRAM registers in the I/O cells | applies: read the fit report |
| C8, C10, C11, C23, C26, C27, C31: `vsync_adjust=2`, refused modes, HDMI settings, LEDs, link and PLL recovery | common to all cores |
| C12, C29, C30: sector and mount slots over OCRAM or LW | not built |
| C13: `ddr_ll` | not built |
| C15: LBA, count and direction must hold from request to ack | **not met by the WOZ slots**, "Requests" |
| C20: clocks from the core's own SDC | none |
| C22: ADC; C24: idle levels of the UART | the ADC is on (`IIGS_DE25_ADC`, docs/DE25-ADC.md): a full-scale input reads 3399 mV, so the top sixth of the DE10's range is not reached. With `hps_uart_mode` 0 the core does not read CTS and DSR, so a change of the idle level does no harm |
| C7, C14, C21, C25, C28, C32 | not used |

## Owed before the first build

Nothing in the core. The framework's comparisons with Template commits this repository does not hold (`tb/offstate.sh`, `tb/de25/de10_same.sh`) belong in the Template at `dddef12`, whose `sys/` is this one, file for file; they were not run here.

Then `sh de25/chr_mem.sh`, `sh de25/tools/build.sh`, and `python3 -I de25/tools/port-check.py --post Apple-IIgs_DE25 FIT_RPT STA_RPT`. In the first synthesis report: the ALM count; the message numbers under "Risks" 4; the RAM summary
(`chr.mem`, all `rtl/roms/*.hex`, the microcode and the tables filled in `initial` loops are not empty; slow RAM, sound RAM and the track buffers are M20K); the power-up report.

## Checks that were run

On 2026-12-24 and 25; all again on the 25th with the framework at `dddef12`, the ADC on and the line cache's RAMs in modules of their own (each arm of `iigs_lock.sh` with seed 1). Needed on PATH: GHDL, Verilator 5, yosys with slang, Icarus Verilog 12. The scripts are in `tb/de25/`.
They ran on a copy of the tree with random bytes in place of `rtl/roms/*.hex`, the character set and the speech chip's table, and without the vendor's DE10 PLL files, which none of these checks reads.

| Check | Result |
|---|---|
| `iigs_top.sh F`: `de25_top` with the core's macros in Verilator, `emu` in slang (Quartus Prime Pro's rules) and yosys | passed: 108 findings, each named with its reason in `iigs_top.allow`; 9 planted faults named |
| `iigs_moves.sh`, and `F`: each module with and without the macro, proven equal by yosys | passed: 13 modules proven register by register, 7 differ only in a RAM's attribute, 558 declarations and assignments of `emu` compared; 7 planted faults found |
| `iigs_sdram.sh`: the controller, a strict chip, upstream's text clock for clock | passed at 6000 ps: 3 runs, 7 planted faults. `sweep`: see "SDRAM" |
| `iigs_bench.sh`: slow RAM and wrapper, microcode, line cache, old against new | passed, 6 planted faults |
| `iigs_uth.sh`: the network card with a card against upstream's text, and without one | passed, 4 planted faults |
| `iigs_lock.sh`: the whole machine, upstream's text beside the DE25's, below | passed: `std`, `nat28`, `zip14`, `none7` with seeds 1 and 2 for 16 million clocks and seed 3 for 6 million, `twgs` with seeds 1 and 2 for 14 million; `F`: 6 planted faults; `rdw` for 12 million |
| `iigs_ocram.sh`: the framework's mailbox bench at 14.318 MHz, gap 5, OSD and downloads | passed: 6 runs of 465 checks |
| `f2h_ocram.sh` | passed: 3 seeds |
| `iigs_same.py` | passed: the core's sources without the macro are `7adecde`'s, byte for byte |
| `de25/tools/port-check.py --pre Apple-IIgs_DE25` | passed, 0 findings; also with the framework's corrected version, which reads `de25/de10_revision` |
| `de25/tools/lint-a5.sh --strict` | passed, 30 listed |
| `static.sh` | passed: 12632 checks, the HPS pins included |
| `sys/` against `dddef12` | the same files |
| a Python table of all 18 mount commands through the three decodes | as under "Mounts" |

**The whole machine** (`iigs_lock.sh`). `emu` is built twice with the same host, disks and SDRAM. A random 65C816 program of our own (`iigs_lock.py`, no Apple code) reads and writes fast RAM, slow RAM, language card, slots and soft switches,
steps the drives, and reads and writes blocks. Every 32,768 clocks the sums of the CPU's bus, the picture, the sound, the disk requests and data must be equal, and minimum counts must be reached.

| Arm | Machine |
|---|---|
| `std` | 2.8 MHz, Phasor, hard disk and both WOZ drives; the motors hold it near 1 MHz |
| `nat28` | 2.8 MHz, disks left alone |
| `zip14`, `twgs`, `none7` | ZipGS at 14.3 MHz, TransWarp GS at 4.8, no card at 7.2, on the cache path |

Not covered by it: interrupts (the program keeps them off), PAL, ROM1, the serial port, writes to a WOZ track, the start before the SDRAM is ready (both machines wait in reset), and anything of the real ROMs.

## Board test plan

**Use copies of the disk images until writes are proven.** Nothing of this has been done.

1. SDRAM phase: images at 4000, 5000, 6000, 7000 and 8000 ps; for each the ROM3 self test and the fast RAM test at 8 MB, at 2.8 and at 14.3 MHz. Set the middle of the passing range.
2. ROM3 and ROM1 boot, the control panel, both self tests, the OSD, keyboard, mouse, text in 40 and 80 columns (a blank text screen points at `chr.mem`).
3. GS/OS from a hard disk image; copy files; compare the image on a PC. With a hard disk in slot 7, mount a read-only image in each of slots 0 to 6: Hard Disk 3 must keep its size.
   After the framework's fix: Hard Disk 3 and 4, writable and read only, one at a time and all four together, on copies; the size and protection of each.
4. Changes of side while a side still loads (a seek and a read of both sides, over and over), then a write to each side; compare the image. 3.5" and 5.25" WOZ, both drives each; an image swap; format and write, eject, read the image on a PC and on a DE10-Nano.
5. A copy-protected 3.5" title and a flux image, against a DE10-Nano. Measure the time from `sd_rd` to the fall of `sd_ack`.
6. Each speed of ZipGS (2.8 to 14.3 MHz) and TransWarp GS with its control panel; a disk access at 14.3 MHz.
7. DOC sound (a demo with all voices), Phasor and speech, stereo card and mono.
8. All video modes, Super Hi-Res with palette changes per line, the border, composite and monochrome, PAL (LANGSEL), crop and scale; `vsync_adjust=2`.
9. Parameter RAM and TransWarp settings kept over a restart; the clock's time.
10. Pads, sticks, paddles. The modem's `AT` and `ATI`; printing to the serial port with nothing connected must not hang.
11. Warm reset, cold reset, a change of ROM and of RAM size, a change of the core and back, ten times.
12. When each seam's other end exists: serial at 115200 both ways, dial-out, MIDI; Uthernet II with a web page; the DOC's ADC input.

## Framework requests

- **`sys/hps_io.sv`: upstream's decode of `UIO_SET_SDSTAT` for `VDNUM` above 7** (commits `da0e9fc` and `1fe7026` of this core's upstream): bit 7 beside a lower bit is only the flag, 0 is slot 8, the high byte holds slots 7 and up.
  Required before any use of Hard Disk 4. The read-only alias also touches other cores with eight slots (Atari800, X68000).
- The UART lane; the ADC; the writable disk lane with many blocks per request, at 14.318 MHz with gap 2. It must accept a request that is withdrawn or changes its LBA, and never give the old one's ack or data to the new one.
- For Main: a 16-bit `UIO_SET_SDSTAT` for slots 7 and up ("Mounts"); a mapping of `0x1FF00000` for network cards (this core, MacLC, Minimig), and this core's disk handler on the disk lane.
- A hook in `build.sh` for files a core generates (`chr.mem` here).
- `de25_pll_core` in `tb/de25/de25_stubs.sv` with as many outputs as `de25/core_mhz` has entries, and an elaboration script for a core's own `de25_top`.
- A forward-reference scan in `lint-a5.sh`, and a RAM wrapper with port enables beside `a5_tdp`.
- `Template_DE25.qsf` sets `MISTER_LW_EVT`, which no host serves, and puts `pll_ddr` next to the SDRAM's pads; new ports copy both.

## Upstream's, for the record

Not reported anywhere. The first four are handled under `MISTER_DE25`; the last two are not.

- The SDRAM's refresh round is 78.6 ns. That is enough for a chip with tRFC 66 ns, short for one with 80.
- The SDRAM's start-up has neither the 200 us wait nor the refreshes that data sheets ask for.
- `serial_loopback` of `iigs` is not connected in `Apple-IIgs.sv`.
- `uthernet2.sv` writes WPTR, GEN and MAGIC to DDR after every reset, with the card switched off too, so the host sees a card that is not there.
- `woz_floppy_controller.sv` can take the ack of a withdrawn request as the answer to the next one ("Requests").
- Its `hps_io` cannot tell a read-only mount of slot 8 from slot 7, and slot 7 is always read only: the 8-bit command does not say more.

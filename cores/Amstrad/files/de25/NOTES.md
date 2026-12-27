# Amstrad CPC on the DE25-Nano: port notes

Status: ported, elaborated and simulated; **built (eadf82a: 20,218 ALMs, setup slack +0.278 ns), starts on a board**. "Checks run" below has the results, and
"Owed" what has not run.
The framework is the Template's `de25-framework` branch at dddef12 (first 152b982), each import in one commit of its own. The base is upstream's 6c2c39b (release 20260603).

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file that only the DE25 build
lists. `tb/de25/cpc_src.py` proves it byte for byte, with no simulator.

## The DE10-Nano build

The DE10 project is `Amstrad.qsf`, revision `Amstrad`. It sets no macro, and its only core SDC is `Amstrad.sdc`, from `files.qip`.

The framework commit replaces 19 files of upstream's `sys/` with a newer Template version plus the framework's guarded blocks. With every
framework macro off, a DE10 build from this branch still differs from release 20260603, read from the diff, not built:

| File | Difference on the DE10 |
|---|---|
| `yc_out.sv` | the Y/C and composite encoder is rewritten: pipeline, sine table, burst |
| `ascal.vhd` | the output side restarts at each vsync, wider output counters, the read acknowledge synchronisers are reset |
| `sys_top.v`, `sys_analog.tcl` | the three analog audio pins come from an output register on `clk_audio`; the framebuffer's `LFB_*` settings connected |
| `mcp23009.sv` | the I/O board's mode bit must be read twice before it counts |
| `hps_io.sv` | trigger and force feedback ports, `ioctl_rd` during an upload, a frame clock count for the host. This core uses none of the ports |
| `arcade_video.v` | `screen_rotate`'s buffers; not used by this core |
| `emu_ports.vh`, `sys.qip` | the `LFB_*` inputs; the framework's files and `lw_bridge.sdc` are listed, though nothing uses them |

The other 10 change under the framework's macros. **Treat a DE10 release from this branch as a `sys` update and test it as one.**

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`, `CLK_VIDEO`: everything | 64 MHz | 64.000000 MHz | 0 ppm |
| `outclk_1` | `SDRAM_CLK` only | 64 MHz, inverted | 64.000000 MHz at 11500 ps, not inverted | 0 ppm |

- 50 MHz x 64 = 3200 MHz, divided by 50 (`de25/tools/pll-search.py`). `de25/core_mhz` holds the line. Four PLLs in all: `pll_ddr`, `pll_pix`,
  `pll_audio` and the core's. The reference is the 50 MHz board clock at BF23; no core clock takes the trimmable V16 input.
- One set of clocks for all models. 50 or 60 Hz comes from the CRTC's registers, as on the machine. All logic is on `posedge clk_sys`;
  16, 8 and 4 MHz are clock enables, as upstream.
- `locked` was used as it came. Here it passes two flops, in the core and in the SDRAM controller.

## The phase

**This is the one thing that can make the whole core dead with no message.** The SDRAM controller takes a CPU request only if `oe` or `we`
rises in the clock where its slot counter `q` is 0, one clock in eight (`rtl/sdram.v:124`); it does not remember one it missed. The Z80's
strobes move on `PHI_EN_N`, which the gate array decodes from its sequencer `S` (`rtl/GA40010/ga40010.sv:153`). `S` steps every 4 clocks
and has no reset. So it can run in two phases against the slots: in one every strobe meets slot 0, in the other every strobe
meets slot 4 and no CPU access is ever served. A script that steps `S` from all 256 start values ends in the bad phase for 143 of them.

- `S` starts at 0, and the clock dividers start from 0 once, two flops after the PLL has locked (`Amstrad.sv:198-213`). `S` moves on `ce_16`
  only, so it stands still until then. That start is in the good phase: the strobes rise at clocks 9, 25, 41 and 57 of each microsecond, and `q`
  is 0 in the clock after.
- Nothing stops or restarts the dividers. A reset of `div` alone could change the phase.
- **Never put a register into the `oe`, `we` path.** One clock later is slot 1, and every request is lost.
- `ALLOW_POWER_UP_DONT_CARE` stays off: `S`, `div` and `run` need their power-up value.
- `cpc_sdram.sh` and `cpc_machine.sh` fail if a strobe rises outside slot 0. The second has the real Z80; with the divider or the sequencer
  started one step off, its strobes rise in slot 4 and nothing runs.

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link and its picture |
| `MISTER_LW_PAD` | the two pads, by the lightweight bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the OSD and all file downloads, by the mailbox |
| `AMSTRAD_ADC` | the core's own seam for cassette input ("Tape input") |

Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_LW_KBM` (keyboard and mouse stay on the serial link), `MISTER_OCRAM_SECTOR_SLOT` (the
floppies are written, and that lane is read only), `MISTER_FB` and `MISTER_DE25_DDRAM2` (the core has no frame buffer and uses no DDR),
`MISTER_DUAL_SDRAM` (it stops the build).

## Transport

| Traffic | Carrier |
|---|---|
| ROMs, expansion ROMs, Dandanator, tape (CDT), snapshots (SNA) | OCRAM mailbox (`MISTER_OCRAM_FIO`) |
| OSD | OCRAM mailbox |
| Pads | lightweight bridge |
| Two floppies (read and write), keyboard, mouse, options | serial link |

The player sends a byte, then waits for GAP clocks in a row without `ioctl_wait`. `ioctl_wr` follows its strobe by about 2 clocks and the wait
rises 1 clock after that, for ROMs, tape and snapshots: 3 of the 5. The wait also holds a download until the SDRAM is ready, 225 us after
the PLL's lock. That holds from the second byte on; the host needs milliseconds before it sends the first.

**Floppies: needs the framework.** The core asks for one 512-byte block at a time, for two drives that share one address and one buffer, and
writes as well as reads. Its request logic is untouched, so a writable disk lane can take it over without a change here. The address and the
direction are loaded only when no transfer is busy (`rtl/u765/u765.sv`, `sdcontrol`), so they hold still during a request. Until then the
serial link carries the disks: a block that takes longer than about 8 ms (EST) costs the program a turn of the disk, 200 ms.

## Memory plan

- **SDRAM**: all ROM and RAM, the video fetch and the tape, as on the DE10. **DDR**: none. **Block RAM**: small buffers (table below).

### SDRAM

`rtl/sdram.v` has guarded blocks. The slot schedule is upstream's: 8 clocks of 15.625 ns.

| `q` | What happens |
|---|---|
| 0 | choose: a CPU strobe, else video if its address changed, else tape, else refresh |
| 1 | ACTIVE or AUTO REFRESH (lines 237, 240) |
| 3 | READ or WRITE with auto precharge (238, 239, 258) |
| 6 | the data pins' register holds the word, 3 clocks after READ (282) |
| 7 | the word goes to its user (292) |

| Figure | Controller | Chip |
|---|---|---|
| tRCD | 31.3 ns | 18 |
| ACTIVE or REFRESH to the next | 125 ns | 60, 80 |
| tRAS, READ or WRITE to precharge | 46.9 ns at the earliest | 42 |
| WRITE to the next ACTIVE | 93.8 ns | 30 |
| Refreshes | every free slot, at least 150,000 per 64 ms in the slot model | 8,192 |

Clocks of each microsecond, traced by hand:

| User | Address | Slot | Word ready | Used | Spare |
|---|---|---|---|---|---|
| Z80 opcode, no wait state | 9 | 10 | 17 | 33 | 16 |
| Z80 data | 9 | 10 | 17 | 41 | 24 |
| Video | 30 | 34 | 41 | 46 to 52 | 5 |

What differs from the DE10's text:

1. **Start-up.** Upstream waits about 4 us and sends no refresh. Here, after `init` falls: 1790 frames of NOP (224 us), PRECHARGE ALL, 8
   refreshes, LOAD MODE (lines 173-190, 250). `mode` is set one frame ahead of its command. So `ready` needs `mode` to be normal
   as well as the counter to be 0, or a request in the first frame gets no command. `mode` starts at MODE_RESET, or refreshes go to a chip
   that is not started. The core's reset and the downloads wait for `ready`.
   The command registers power up as NOP (line 224): at 0 the chip's first clock would be a LOAD MODE before the wait.
2. **Data bus.** `dq_o` loads in every clock with no enable, `dq_oe` is its own register, one assign drives the pins (284-285).
3. **Bank pins** load in every clock too, with the bank held in `ba_l` from ACTIVE to READ or WRITE.
4. **Clock.** `de25_sdram_clk` from the PLL's second output instead of `altddio_out`.
5. The tape, below.

**Phase.** 11500 ps is computed, not measured. The bench's chip model accepts 8500 to 14000 ps with typical path delays, 10500 to 15000 with
short and 7812 to 13000 with long ones; 11500 is inside all three. From boards: another core's controller with the same 3 clocks from READ to capture failed at 8000 ps and ran
clean from 9500 to 14500 ps at 62.5 MHz. The DE10's half clock would be 7812 ps, too early here. Sweep 8500, 9500, 11500, 13000 and 14000 ps.

DQMH and DQML are copies of A12 and A11. After the first fit, read the I/O register columns for them.

### Tape download

Upstream has three faults that its slow host link hides. The mailbox would show them, so all are fixed under the macro:

- **No flow control.** Nothing tells the host to wait while a tape byte waits for its slot (up to about 25 clocks). Now `tape_wr` is in
  `ioctl_wait` (`Amstrad.sv:373`).
- **Every byte is written twice.** `tape_wr` falls one clock too late for the next slot. Now a write is not taken in the clock of its acknowledge
  (`rtl/sdram.v:137`).
- **The data is read later than the address.** Now both are taken together (`tape_d`).

Two consequences:

- **Video goes before tape in a slot**, which upstream has the other way round. A download at the mailbox's pace fills almost every free slot. With
  upstream's order a script model of the slots finds video words late about 1,500 times in 4.7 ms; with this order never. Video asks once a
  microsecond, so the tape does not starve. The DE10's schedule for the CPU and video is not changed by this.
- The address follows `tape_wr` as well as the download flag, so the last byte cannot go to the play address.

**The tape is behind column bit A9.** Upstream puts the tape at address 0 of bank 2, and since May 2026 the CPC 464 has its ROM and RAM in that
bank too. So loading a CDT in 464 mode overwrites the 464's ROM with its first 16 KB (read in the source, not reproduced). This board's chip has a
tenth column bit that the controller held at 0; the tape has it at 1.

### Block RAM

| Memory | Shape | M20K (EST) |
|---|---|---|
| Multiface 2 RAM | 8K x 8 | 4 |
| Floppy: track information, track offsets, sector buffer | 2K x 8, 1K x 16, 512 x 8 | 3 |
| Mixer and scandoubler lines | | a few |

`u765_dpram` wrote one array from two blocks, which Pro refuses. Under the macro it is the framework's `a5_tdp` (`de25/rtl/ram_a5.sv`). A read of
the word the other port writes in that clock is undefined there. The controller does not read a buffer while its block is on the way.

The Multiface RAM and the track offsets keep upstream's inferred text, which returns new data on a write. Nothing uses that word: the
Multiface RAM drives the bus only in a read, and the offsets are read after the write has ended ("Floppy mounts"
below keeps the two apart). So both carry `no_rw_check`, the same
form and attribute as `a5_tdp`. No fit has proved it for them.

### Floppy mounts

One address register serves the table of track offsets. Upstream lets the scan of a newly mounted disk and the other drive's sector search use
it at the same time. If a disk is mounted while the other drive turns, or two disks one right after the other, offsets go to wrong places
and the disk reads as empty tracks. The bench shows it with upstream's text too. Under the macro a scan starts only when no
search holds the table, and a search waits for the scan (`scan_take`, `scan_busy` in `rtl/u765/u765.sv`). The wait is one block's
transfer, in which the other disk stands still.

### Tape input

Cassette input comes from the board's own ADC through the framework's `sys/ltc2308.sv` (`docs/DE25-ADC.md`: header J5, pin 2 is the signal and pin 10 ground;
never above 3.4 V). `AMSTRAD_ADC` in the qsf turns it on; without it the input is silent. As on the DE10, a loaded CDT file goes before the input.
The reader has passed its bench, but has not run on a board.

## Timing constraints

`Amstrad_DE25.sdc` has only the false paths to the first flops of the lock synchronisers. `Amstrad.sdc` gives the floppy controller's registers
2 clocks. That rests on its enable, one clock in eight, but some of its sources change in any clock, and the names differ in Pro. So the first fit
holds those paths to one clock, which is stricter. If they fail, add this and compare the collections with the DE10's report first:

```tcl
# only between registers that load on the enable: these five also load on a mount or a reset, in any clock
set fdc {*|emu|u765|i_* *|emu|u765|fdc.i_*}
set free {}
foreach r {i_seek_start i_current_sector_pos i_secinfo_valid i_scan_lock i_srt} {
	lappend free "*|emu|u765|$r*" "*|emu|u765|fdc.$r*"
}
set fdc_to   [get_registers $fdc]
set fdc_from [remove_from_collection $fdc_to [get_registers $free]]
set_multicycle_path -from $fdc_from -to $fdc_to -setup 2
set_multicycle_path -from $fdc_from -to $fdc_to -hold 1
```

Not run in any tool: read the names of both collections first. Everything else stays at one clock: `sd_busy_*`, `sd_ack`, `img_*`, the CPU's
strobes and data, `reset` and the RAM outputs do not follow the enable. Upstream's `Amstrad.sdc` relaxes those too (it has no such `-from` for `i_*`).
If a path from another register fails, add it to `-from` only if every assignment to it is inside `if (ce)`.

Look at the path from the Z80's address through the MMU and the ROM selects to the SDRAM controller's `a`: one clock, and no register may go in.

## Changes for Quartus Prime Pro

- 114 names were used above their declaration. Pro makes an undriven net of such a name, with a warning only. They are declared at the top of each
  module under the macro. The worst was hidden in a `.*`: the gate array's `irq_reset`. `de25/tools/fwdref_scan.py` finds none now.
- Eight registers had their initial value inside an `always` block, where Pro applies it in every clock. They are at module scope.
- `SECTOR_SIZE` in `u765.sv` had its value at a declaration in a static function. It is an assignment now.
- The Z80's `OUT0` and `R800_mode` were left open; they get their VHDL defaults, 0.
- `buff_data_in` and `tinfo_data` in `u765.sv` and three ports of `ga40010.sv` were `reg` with only a port or an assign behind them.
- Not on this board and out of the OSD: SNAC (no user port). `snac_player` is held at 0, as a saved setting would replace the first pad.

## Size (EST, nothing was fitted)

| | Estimate | Of |
|---|---|---|
| ALM | core 8K to 11K, with the shell 21K to 24K | 46,800 |
| M20K | 55 to 85, core about 7 and a few line buffers | 358 |
| DSP | about 38 | 188 |

A first fit far below 20K ALMs means that something was swept away: read the reports on undriven nets first.

## Checks run

2026-12-25, after the import of dddef12: the text checks, port-check, lint-a5 and static.sh (17918 checks) pass. Run again and passed, with the ADC's tape input on: `cpc_elab.sh` and its `F`, `cpc_ghdl.sh`, `cpc_fdc.sh`, `cpc_sdram.sh` and its `sweep`, `cpc_machine.sh`. The rest below is from 2026-12-24.

Each ended with its PASS line on the present files (Icarus 12, Verilator 5, GHDL 7, yosys with slang):

| Command | What it showed |
|---|---|
| `sh tb/de25/cpc_elab.sh` | `de25_top` with this core's macros, the VHDL as netlists: no undriven, doubly driven or implicit net, no name used early, no cut vector. The exceptions, each with its reason, are in `cpc_elab.allow` |
| `sh tb/de25/cpc_elab.sh F` | 9 planted faults, each named by its check |
| `sh tb/de25/cpc_sdram.sh` | the start-up, CPU and video at their deadlines, tapes of 4 to 64 KB written once and read back whole; 15 planted faults caught |
| `sh tb/de25/cpc_sdram.sh sweep` | the phases in "SDRAM" |
| `sh tb/de25/cpc_machine.sh` | the whole core runs a Z80 program of our own from SDRAM: RAM, LDIR, banks, upper ROM, CRTC, interrupts, with the original and the fast timing. Every strobe rises in slot 0; 3 planted faults caught |
| `sh tb/de25/cpc_fdc.sh` | sectors of a DSK and an EDSK read and written, disks changed while the other drive turns; 4 planted faults caught |
| `sh tb/de25/cpc_ghdl.sh` | the VHDL compiles and elaborates |
| `python3 -I tb/de25/cpc_src.py` | the DE10 text, names, drivers, open inputs, file list |
| `python3 -I de25/tools/port-check.py --pre Amstrad_DE25` | 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | passed; `baseline_hps.tcl` and the fit report are missing |
| `sh tb/de25/static.sh` | 10712 checks |

`cpc_text.py` gives Icarus a copy of `sdram.v` with the width of three state constants written out: Icarus 12 makes the sum of two 3-bit
constants 4 bits wide, against the standard, and then sends no READ.

## Owed

- `sh de25/tools/fetch-baseline.sh`, then `sh de25/tools/lint-a5.sh --strict`: the pin and bank checks with the real baseline.
- No bench covers snapshots, expansion ROMs, the tape player, the Dandanator or PlayCity at work.
- The framework's `run.sh`, `f2h_ocram.sh`, `lp4b.sh`, `ddr_ll.sh`, `pclk.sh` have not run on this tree, and `si5332.sh` was cut off at 25 minutes.
  `manifest.sh`, `powerup.sh`, `parity.sh`, `hdmi.sh` and `same16754.sh` passed. The framework's files are
  152b982's, unchanged. `top.sh`, `de10_same.sh` and `tb/offstate.sh` are for the Template's own tree; `cpc_elab.sh` and `cpc_src.py` stand in.

After the first synthesis, read: the undriven and implicit net report, the power-up values of `S`, `div`, `run`, `mode` and `reset`, the
M20K list, and the I/O register columns. In the M20K list `mf2_ram` must have 4 and `image_track_offsets` 1. If either became registers (65,536
for the first), use the framework's `a5_spram_sz` for it.

## Risks

1. The benches model the board's delays; the SDRAM edits, the tape fix and the phase start have not met a chip.
2. The SDRAM clock's phase comes from another core's board runs.
3. The floppies are on the serial link. A slow block costs a turn of the disk: loaders would be slower than on the DE10, not wrong.
4. The Dandanator uses VHDL shared variables between clocked processes; VHDL stays at Quartus's default version, as VHDL-2008 forbids them.
5. The floppy controller must close at 64 MHz without the DE10's exception.

## Framework requests

1. A writable disk lane for two drives with one 512-byte block at a time.

## Upstream bugs (nothing was reported)

- Tape download: no flow control, each byte written twice, data not taken with its address ("Tape download").
- A CDT loaded in CPC 464 mode overwrites the 464's ROM in SDRAM bank 2. Check it on a DE10 first. Upstream's modules may lack column bit A9.
- The SDRAM start-up has no refresh and about 4 us of wait.
- `u765.sv`: a mount's scan and the other drive's search share an address register ("Floppy mounts"). Fixed under the macro.
- Kept as they are: `u765.sv` shows drive B busy from drive A's seek state (`m_status[UPD765_MAIN_D1B]`), and takes the high byte of an EDSK sector's length by
  the selected drive's format, not the searched one's. Alt+F1 writes back 32 status bits only. The PSG's register 15 reads port A.

## Board test plan

1. The SDRAM phase sweep above, then keep the middle of the good range.
2. The three models start: 6128, 664, 464. If the screen stays blank with a good picture signal, suspect the phase of the gate array first.
3. `CAT`, load and save on both drives; a protected EDSK. Time a full load against a DE10.
4. A CDT longer than 128 KB in 6128 and in 464 mode; after it, reset the 464: BASIC must still start.
5. A download of a tape while a program runs: no flicker in the picture.
6. Snapshots, versions 1 and 3; a Dandanator ROM; expansion ROMs; Multiface 2 (F11); PlayCity.
7. Demos for CRTC type 0 and 1, and games with raster splits (they show a fault in the interrupt counter).
8. The four mice, both pads, keyboard, Alt+F1.
9. A DE10 settings file with SNAC on: the first pad must still work.
10. Core reload ten times: it must start every time (the phase again).

# Amstrad PCW on the DE25-Nano: port notes

Status: ported, **built (1cc166c: 18,679 ALMs, setup slack +0.169 ns). Run on a board as `de25-amstrad-pcw-20261225`: starts.** The core elaborates, its benches pass, and a lockstep of the whole machine shows the
same bus, picture and sound as upstream's text ("Checks run").
The framework is the Template's `de25-framework` branch at dddef12 (first 152b982), in commits of its own. The base is upstream's 08fe13c.

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file that only the DE25 build
lists. `tb/de25/pcw_src.py` proves it byte for byte, and `pcw_decl.py` that the moved declarations kept width, sign, depth and start value. Some sources have CRLF line ends and some LF: keep each file's own.

Marks: SIM is a simulation of the RTL. MODEL is a small script model of the logic. EST is an estimate.

## The DE10-Nano build

The DE10 project is `PCW.qsf`, revision `PCW`. It sets no macro, and its only core SDC is `PCW.sdc`, from `files.qip`: it only derives clocks.

The framework commit replaces 21 files of upstream's `sys/`. With every framework macro off, a DE10 build from this branch still differs
from upstream's, read from the diff, not built:

| File | Difference on the DE10 |
|---|---|
| `ascal.vhd` | the output counters go to 4096 pixels |
| `hps_io.sv` | trigger and force feedback ports. This core uses none of them |
| `arcade_video.v` | `screen_rotate`'s buffers; not used by this core |
| `sys.qip`, `emu_ports.vh` | the framework's files and `lw_bridge.sdc` are listed, though nothing uses them |

The other files change under the framework's macros, or in line ends only. **Treat a DE10 release from this branch as a `sys` update and test it as one.**

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`, `CLK_VIDEO`: everything | 64 MHz | 64.000000 MHz | 0 ppm |
| `outclk_1` | `SDRAM_CLK` only | 64 MHz, inverted | 64.000000 MHz at 11500 ps, not inverted | 0 ppm |

- 50 MHz x 64 = 3200 MHz, divided by 50 (`de25/tools/pll-search.py`). `de25/core_mhz` holds the line. The reference is the 50 MHz board clock
  at BF23; no core clock takes the trimmable V16 input. The core never retunes its PLL, and there is no cascade and no selector.
- PAL and NTSC differ only in line counts: 1024 pixels at 16 MHz and 312 or 260 lines, so 50.080 Hz and 60.096 Hz.
- CPU, FDC and sound run on enables of one counter (`ce_generator.sv`), the pixels on a divider of their own. Nothing depends on the phase
  between the two.
- `locked` passes two flops (`lock_s` in `PCW.sv`, and `init_s` in the SDRAM controller); `PCW_DE25.sdc` cuts the paths to the first of each.
- `RESET` comes from the link's clock and passes the framework's `de25_rst_sync` (three flops, set at once, released in step with `clk_sys`; `de25.sdc` cuts its
  asynchronous input).
- `reset` is a register here. Upstream's is combinational and clears flops asynchronously in `ce_generator`, `psg` and the T80. It is high from
  power-up, and the boot copy starts on its falling edge (`pcw_starter.sv`), so the copy needs that first high level.

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link and its picture |
| `MISTER_LW_PAD` | the two pads, by the lightweight bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the OSD, by the mailbox |

Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_LW_KBM` (keyboard and mouse stay on the serial link), `MISTER_OCRAM_FIO` (the only file is a
16-byte palette), `MISTER_OCRAM_SECTOR_SLOT` (the floppies are written, and that lane is read only), `MISTER_FB` and `MISTER_DE25_DDRAM2` (the core
uses no DDR), `MISTER_DUAL_SDRAM` (it stops the build).

## Transport

| Traffic | Carrier |
|---|---|
| Two floppies (read and write), palette file, keyboard, mouse, options | serial link |
| Pads | lightweight bridge |
| OSD | OCRAM mailbox |

The core needs nothing from the host before its first picture: the boot code is in `boot_loader.sv`.

**Floppies: needs framework, a writable disk lane.** The core asks for one 512-byte block at a time, for two drives that share one address and one
buffer. The request logic is upstream's, so the lane can take it over with no change here. Until then the serial link carries the disks:

- A block takes about 1.4 ms, against 0.27 ms on the DE10 (computed by the framework's lane study, not measured), plus the host's time.
- **A late block cannot corrupt data.** The CPU sees no request before the block is there (`u765.sv`, state EXEC6, waits for `sd_busy`),
  and the disk stands still in EXEC5 to EXEC7. The last block of a written sector goes out in EXEC8 while the disk turns: the next sector is 11.1 ms away.
- **Loads are slower than on the DE10 by about 10 to 20 % of a sector's time (EST).** On a usual 9-sector disk every second track starts at an odd
  multiple of 256 bytes, so each of its sectors needs two blocks.
- The block address and the direction are loaded only while no transfer is open (`sd_busy` clear: `u765.sv:384, 985, 999, 1432`; EXEC7, line 1088, follows EXEC6,
  which has tested it). A terminal count waits for the transfer in the result state. So they hold from request to answer, **except over a reset**.
- **A reset drops an open request** (`u765.sv:436-460` clears `sd_rd`, `sd_wr`, `sd_busy` and `ack`, and restarts a running image scan). The next request can then
  load a new address while the old block still arrives, and the old block's acknowledge would be taken for the new one's. This is upstream's logic. On the
  serial link it needs a reset while Main is sending a block; Main is expected to do one after the other, but its source was not read for this. A lane that runs by itself has
  no such order: it must finish or discard a transfer whose request fell before it takes the next one, and must not acknowledge the discarded one.

## Memory plan

- **Block RAM**: the first 256 KB, 128 M20K. **SDRAM**: only above 256 KB, up to 2 MB, all in bank 0. **DDR**: none, so its latency does not matter.
- With the OSD's default (256K) no PCW byte is in SDRAM. But the boot code is copied only while the controller says `ready`: a dead controller is a
  black screen.

### SDRAM

`de25/rtl/sdram_a5.sv` is `rtl/sdram.sv` (v2.1) for this board; the DE10 file is untouched. Clocks of 15.625 ns, 0 is the request's edge:

| Clock | Read | Write |
|---|---|---|
| 1 | ACTIVE | ACTIVE |
| 3 | READ with auto precharge | WRITE with auto precharge, `ready` |
| 6 | the pins' register holds the word, `ready` | first possible refresh |
| 7 | | next ACTIVE |
| 8 | first possible refresh | |
| 9 | next ACTIVE | |

| Figure | Controller | Chip | Upstream |
|---|---|---|---|
| tRCD | 31.3 ns | 18 | the same |
| ACTIVE to the next ACTIVE | 94 ns or more | 60 | 78 |
| ACTIVE to REFRESH | 78 ns or more | 60 | 62.5 |
| WRITE to REFRESH | 46.9 ns | 33 | **31.25** |
| WRITE to ACTIVE | 62.5 ns | 33 | 46.9 |
| REFRESH to the next command | 125 ns | 80 | the same |
| Longest gap between refreshes | 489 clocks, 7.64 us | 7.81 us | **about 1570 clocks** |
| Start-up | 208 us, PRECHARGE ALL, 8 refreshes, mode, 125 ns apart | 200 us, 8 refreshes | **189 us, 2 refreshes** |

The chip's figures are the ones the finished ports use for the IS42VM16320G-6. What differs from upstream's text:

1. **Start-up, refresh rate and the gap after a write**, in the table. Upstream's constant is for 100 MHz.
2. **Each write keeps its own address.** Upstream reads the address when it starts the access, not when the CPU writes. The CPU does not wait
   for a write, so at 32 MHz with a refresh in the way the byte could go to the next cycle's address (SIM: planted fault `upstream_late_address`). Here two entries
   hold address and byte. Two are enough: a third write starts after a cycle that waits for `ready`, and `ready` rises when all are done.
3. **Data pins**: `dq_i`, `dq_o` and `dq_oe` load on every clock, as do the address and bank registers, so they fit the I/O cells.
4. **Clock**: `de25_sdram_clk` from the PLL's second output instead of `altddio_out`.

The CPU waits for `ready`, so a slow read is only late, never wrong. `ready` falls in the clock after RD, as upstream; at 32 MHz the Z80 samples its
wait in the clock after that. **So no register may go between `rd` and `ready`.**

Time against upstream (SIM, `pcw_sdram_tb.sv` with each controller, 100,000 machine cycles, half or all of the accesses in SDRAM):

| CPU | Half | All |
|---|---|---|
| **4 MHz, the real PCW** | 0 | 0 |
| 8 MHz | 0.007 % (a fifth in SDRAM) | 0 |
| 16 MHz | +0.22 % | +0.48 % |
| 32 MHz | +0.05 % | +0.14 % |

That is the price of the refreshes the chip needs. The turbo speeds are the core's own; no PCW had them. At 4 MHz the whole machine with this
controller and the whole machine with upstream's agree at every clock (`pcw_lock.sh`, OWN 1).

**Phase.** 11500 ps is computed, not measured: another core's controller with the same 3 clocks from READ to capture failed at 8000 ps and ran
clean from 9500 to 14500 ps at 62.5 MHz. The DE10's half clock would be 7812 ps, too early here. Sweep 8500, 9500, 11500, 13000 and 14000 ps.
In the bench (SIM, guessed pin delays, three sets) every set passes at 10500 to 13000 ps; 7812 passes only with the longest delays.

DQMH and DQML are copies of A12 and A11. After the first fit, read the I/O register columns for them and for the data pins.

### Block RAM

| Memory | Shape | M20K (EST) |
|---|---|---|
| Main memory, `dpram.sv` | 256K x 8, picture on port A, CPU on port B | 128 |
| Floppy buffers, `u765_dpram` | 4K x 8, both ports write | 2 |
| Floppy track offsets | 1K x 16 | 1 |

All three wrote one array in ways Pro refuses or builds otherwise. The first two are the framework's `a5_tdp`.

- **Where picture and CPU meet.** On the DE10 the picture reads the old byte when the CPU writes that byte in the same clock. M20K has no such answer
  between two true ports, so the framework's form gives an undefined byte. `dpram.sv` keeps the old one: `held` is what port A had one clock before, or
  the byte of the write before. It is right if port A's address stood still for the clock before. It does: everything that makes `vid_addr` moves on
  the pixel enable, one clock in four, and the byte is taken at the next enable.
- **One copy, not two.** The picture's port never writes. Pro builds such a RAM as two simple dual-port copies: the SNES port's synthesis report lists its OAM, a RAM of the same
  form with one port that never writes, as `mem_rtl_0` and `mem_rtl_1`. Here that would be 256 M20K instead of 128, and about 325 to 335 of 358 in all.
  `never` in `dpram.sv`, a preserved register that is always 0, gives port A a write enable the tool cannot prove constant (SharpX1's port does the same).
  **It has not been through Quartus**: look for `mem_rtl_1` under `main_mem` in the first synthesis report. With two copies the core should still fit, but tightly.
- Main memory keeps its contents over a reset, as on the DE10.
- The floppy controller does not use its buffer while a block is on its way. The word that a write to the track offsets returns is not used.

## Changes for Quartus Prime Pro

- 45 names were used above their declaration, two of them parameters. Pro makes an undriven net of such a name, with a warning only.
  They are declared at the top of each module under the macro. The worst: `sdram_ready` (the boot code is never copied), the 212-bit register bus of the CPU, the
  keyboard's and the floppy controller's data. `de25/tools/fwdref_scan.py` finds none now, connections by `.*` included.
- Four registers of `u765.sv` had their initial value inside the `always` block, where Pro applies it in every clock: no mounted disk would ever be
  scanned. They are at module scope. The two in `sdram.sv` went with that file.
- `PCW.sv` drove all SDRAM pins to `'Z` beside the controller. That line is out.
- Bits 24 to 16 of the boot copy's address had no driver, and two of them reach the main memory. They are 0.
- `reg` names with only a port or an assign behind them are wires; `bleeper.sv` no longer mixes `=` and `<=` on one register; the initial values of names that an
  assign, a port or `always_comb` drives are out.
- T80: no edit. It is the newer text (`CEN` is a named signal, unequal widths are gone).

**One fix for the user**, `video_sync.sv`: "CRT H-Sync Adjust" and "CRT V-Sync Adjust" with a negative value. By the language's rules the sign is not
extended beside an unsigned number, so -1 becomes 511: the sync then starts after the end of the line or frame and never comes. The scaler needs the vertical one.
The DE25 text extends the sign by hand. `pcw_sync.sh` tries all 512 settings: this board's text is right, upstream's fails. What Quartus 17 makes of upstream's text was not tried.

**A second fix for the user**, `pcw_core.sv`: disk accesses at 8 MHz. The controller takes a byte when it sees the end of the write, and looks at `a0`
in that clock. At 16 and 32 MHz upstream latches the access (`fdc_slow`); at 8 MHz the CPU's address goes straight to it and may have moved on, so a byte is
lost and the transfer hangs. In `pcw_lock.sh` both texts stopped in the first sector written at 8 MHz; with `fdc_slow` set at 8 MHz too, the
sectors are written and read back. The fault `upstream_disk_bus` puts it back. 4, 16 and 32 MHz are not touched.

Harmless and kept: `pcw_starter.sv` copies 276 bytes of a table of 275. The extra byte goes to address 0x113, behind the boot code.

Nothing is hidden in the OSD. This board has no analog video, so the sync adjustments move nothing on the screen.

## Size (EST, nothing was fitted)

| | Estimate | Of |
|---|---|---|
| ALM | core 8K to 11K, with the shell 19.7K to 24.2K | 46,800 |
| M20K | 185 to 205, core 131 and a few line buffers; 325 to 335 if the main memory is built twice | 358 |
| DSP | about 38 | 188 |

There is no DE10 fit report to compare with. A first fit far below 19K ALMs means that something was swept away: read the reports on undriven nets first.
Above 40K, a RAM became registers.

## Checks run

All passed on the present text. The benches ran with Icarus 12, Verilator 5.053, GHDL 7 and yosys with slang, on a copy of the tree with other bytes in the boot code.

| Check | Result |
|---|---|
| `pcw_elab.sh` | `de25_top` as the project builds it: Verilator, slang and yosys (undriven and doubly driven bits). No finding without a reason in `pcw_elab.allow`. `F`: 9 planted faults named |
| `pcw_ghdl.sh` | the T80 compiles and elaborates as VHDL-93 |
| `pcw_sdram.sh` | 9 runs of 60,000 machine cycles on a strict chip, all four CPU speeds; longest refresh gap 7.66 us; 14 planted faults caught. `sweep`: "Phase" above |
| `pcw_vram.sh` | the main memory answers as upstream's when picture and CPU meet; 3 faults |
| `pcw_fdc.sh` | a DSK and an EDSK read and written, across blocks, late blocks, a terminal count, a reset between blocks; 4 faults |
| `pcw_sync.sh` | the sync adjustments, 512 settings; upstream's text fails |
| `pcw_lock.sh` | the whole `emu` beside upstream's text, clock for clock, below |
| `pcw_src.py`, `pcw_decl.py` | 31 checks of the text; 518 declarations equal but for the listed ones |
| `port-check.py --pre PCW_DE25`, `lint-a5.sh --strict`, `static.sh` | passed: 0 findings; 29 listed; 12632 checks |
| the framework's `lp4b`, `ddr_ll`, `f2h_ocram`, `hdmi`, `same16754`, `si5332`, `pclk` (without `vadj`), `manifest`, `powerup`, `parity` | passed |

**The lockstep.** A Z80 program of our own takes the boot code's place in both texts: RAM in every bank, CPC paging, video modes, two sound cards, mice, joysticks,
keys, printer, both disks, a reset. Seven runs of 200 to 400 ms: 4, 8, 16 and 32 MHz and changing, 256K to 2MB, both models, HQ2x and CRT effects.
Bus, picture, sound and disk requests were the same at every clock; 8 planted faults were seen. Not in it:

- The disks turn ten times as fast (`CYCLES`), in both texts.
- Upstream's `reset` is a register as here, so that both start together; its `fdc_slow` is on at 8 MHz too ("A second fix").
- Both have this board's SDRAM controller, except the run at 4 MHz with upstream's own.
- Both use the T80 as one netlist and `sys/` as this board reads it. Negative sync adjustments are left out: they differ on purpose.

## Owed before the first build

Nothing of the core's own. The framework's `run.sh`: arms A, B, C, D, P and Q passed; the lint arm V fails
only on Verilator 5.053's PROCASSINIT in unchanged framework files.
The framework's `top.sh` (and so `all.sh`) builds the Template's own core and cannot run here;
`pcw_elab.sh` takes its place. No real CP/M disk has been tried: that is board test 1.

After the first synthesis, read: the undriven and implicit net report; the power-up values of `reset`, `state`, `command`, `save_we`,
`image_scan_state` and `i_scan_lock`; the M20K list (128, 2 and 1 above; no second copy of `main_mem`); the I/O register columns; the reached PLL value.

## Risks

1. The SDRAM controller and the RAM forms pass their benches, but on models of the chip and of M20K.
2. The SDRAM clock's phase comes from another core's board runs. It matters only above 256 KB.
3. Slower disk loads until the disk lane exists, and up to 0.5 % slower CPU at 16 MHz with everything in SDRAM (SIM).
4. All paths are held to one clock of 15.6 ns; upstream has no exceptions either. The longest should be Z80 address, page registers,
   the 128-block RAM and back, and the floppy controller. If the latter fails, note that mounts, `buff_wait` and `ready` change in any clock, so a blanket multicycle is wrong.
5. Main memory built twice, if the tool sees through `never` ("Block RAM"): 91 to 93 % of the M20K.
6. **Licence**: `pcw_core.sv`, `boot_loader.sv`, the video, mouse and other files of the same author allow non-commercial use only, beside GPL files in one core.
   Upstream ships it that way. Decide before an image is published.

## Framework requests

1. A writable disk lane for two drives with one 512-byte block at a time (speed only). It must finish or discard a transfer whose request fell in a reset before it takes
   the next one ("Transport").
2. `vsync_adjust` at 1080p for cores above 60.000 Hz: NTSC is 60.096 Hz (framework audit item C9).
3. A `de10_same` for a core's own files, with a base commit as its argument. `pcw_src.py` is a start.

The audit's items for the build script (C1 to C6, C17 to C19) apply to this core's first build. Not needed: serial lane, ADC, `sd_card`, `video_cleaner`, fabric memory.

## Upstream bugs (nothing was reported)

- `sdram.sv`: a write's address is taken late, so at 32 MHz a byte can land elsewhere (SIM; TODO.md lists "intermittent disk corruption", which may or
  may not be this); WRITE to REFRESH in 2 clocks; a refresh constant for 100 MHz at 64 MHz; a short start-up.
- `video_sync.sv`: negative sync adjustments lose their sign by the language's rules. SIM: no sync at the negative settings. Check it on a DE10 first.
- `u765.sv`: a reset while a block arrives lets that block's acknowledge answer the next request ("Transport"; read, not tried).
- `pcw_core.sv`: `fdc_slow` leaves out 8 MHz, and bytes written to the disk controller are lost there (SIM, above).
- `pcw_starter.sv`: `BOOT_ROM_END` is one too high.
- `PCW.sv`: the SDRAM pins are driven twice; the PLL's comment says 32 MHz.

## Board test plan

1. 256K, a CP/M disk in drive A: boot, `DIR`, write a file, read the disk back on a PC. This needs no SDRAM data. Black screen with a good signal: suspect the SDRAM
   controller's `ready` first, then undriven nets.
2. The SDRAM phase sweep above with a memory tester, then keep the middle of the good range.
3. 512K, 1MB and 2MB: a RAM test, and a copy to and from drive M:. Leave one running warm for an hour.
4. The 9512+ model with a 3.5" disk; both drives; a protected EDSK. Time a full load against a DE10.
5. Head over Heels and Abadia (CPC paging). Batman and Tomahawk for speed and sound.
6. A PCW Plus title, a `.gbp` palette, EGA; F9 to F11.
7. The joystick types and the three mice; DKTronics sound with one and two chips.
8. 8, 16 and 32 MHz, with disk writes and a RAM test at each.
9. NTSC; CRT H-Sync and V-Sync Adjust at -8, 0 and +7: the picture must stay.
10. PSI-5 Trading Company (upstream says it can fail to boot). Reset from the OSD and core reload, ten times each.

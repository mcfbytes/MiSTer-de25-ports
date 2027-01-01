# C64 on the DE25-Nano: port notes

Status: ported, **built (2215f63: 34,671 ALMs, setup slack +0.215 ns), starts on a board**. `de25_top` elaborates with this core, and the core's benches pass in simulation ("Checks").
What no bench covers was traced by hand: the machine and the drives as a whole have not been simulated.
The framework is the Template's `de25-framework` branch at dddef12, in commits of its own. The base is upstream's ba3d793 (2026-12-18).

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file that only the DE25 build
lists. `tb/de25/c64_de10_same.py` proves it: the same tokens with the macro off, and not one base line changed or removed.

RS232 and tape input have worked through the framework's own parts since dddef12 ("Serial port and tape input").

## The DE10-Nano build

The DE10 project is `C64.qsf`, revision `C64` (`C64_Q13` is an old one: do not use it). It sets no macro and lists no SDC of the core's own.

The framework commit replaces 19 files of upstream's `sys/` with a newer Template version plus the framework's guarded blocks. With every
framework macro off these still differ from upstream's in a DE10 build: `yc_out.sv` (the Y/C and composite encoder), `ascal.vhd`, `sys_top.v`
and `sys_analog.tcl` (an output register on the analog audio pins, the `LFB_*` settings), `mcp23009.sv`, `hps_io.sv` (ports this core does not
use), `arcade_video.v` (not used), `emu_ports.vh`, `sys.qip`. **Treat a DE10 release from this branch as a `sys` update and test it as one.**

## Clocks

| Clock | Use | DE10 PAL / NTSC MHz | DE25 PAL / NTSC MHz | Error |
|---|---|---|---|---|
| `clk_sys` | the machine, the drives, DDR | 31.527955 / 32.727268 | 31.527778 / 32.727273 | -5.6 / +0.15 ppm |
| `clk64` | SDRAM controller, video | 63.055910 / 65.454536 | 63.055556 / 65.454545 | the same |
| SDRAM clock | the pin only | `clk64` inverted | `clk64` at 11.8 ns / 11.3 ns | the same |
| `clk48` | the OPL only | 47.291933 / 49.090902 | 47.291667 / 47.291667 | -5.6 ppm / see below |

- PAL: 50 MHz x 227 / 4, divided by 60, 45 and 90 (`de25/core_mhz`, `pll_core`). NTSC: 50 MHz x 216 / 5, by 33 and 66 (`de25/vid_mhz`,
  `pll_vid`). Both from the 50 MHz board clock at BF23; no core clock takes the trimmable V16 input. The ratios 2 : 1 are exact, as upstream.
- If -5.6 ppm is not wanted: `de25/core_up` with `178 5 71 83 1 44 33 66 ...` gives +0.05 ppm for one more PLL. A crystal of the time was
  worse than either.
- **The OPL clock stays at the PAL rate in both regions (owner's decision, open).** The core tells the OPL 47291931 Hz whatever the region,
  so on the DE10 the expander plays 3.8 % sharp in NTSC. A real one had its own crystal. Here it is right in both, and a fourth selector,
  which nobody has fitted, is not needed. In NTSC `clk48` is then unrelated to `clk_sys`, hence the crossings in `c64_opl_a5.sv`.

### The PAL/NTSC switch

The DE10 rewrites its PLL while the machine is in reset. No IOPLL here can do that from the core, so `de25/rtl/pll.sv` (from the Minimig core)
has both PLLs running and three glitch-free selectors without a clock enable (`de25/ip_core/mm_clkmux.ip`), moved by one select:

1. `ntsc_r` changes as on the DE10, 150 ms after the option, with the same pulse that closes the OSD.
2. `quiesce` stops new DDR requests and `locked` falls: the core's reset, and the SDRAM controller's `init`.
3. The select moves only when the SDRAM controller is `parked` (its last access over, no bank open) and `ddr_idle` (no DDR word owed).
4. 127 clocks of 50 MHz, all three clocks seen running, 127 more; then `locked` rises and the core comes out of reset after its usual 3 ms.

- The SDRAM keeps its contents: 230 us without refresh of 64 ms allowed. RAM is erased only if the "Clear RAM on Reset" option says so.
- `ddr_idle` counts words owed at the DDR port (`c64.sv:136-150`), not the drives' own state: with both drives in reset their arbiter
  forgets a burst that is still coming back.
- A download running across a switch loses no byte. From the lock's fall until the controller is `ready` again (`mem_open`), `ioctl_wait` is high
  and no slot takes a request. A request already taken runs in a later slot of the same 32-clock cycle, so the controller's `init` follows
  128 clocks after the lock (`mem_on`). Upstream has no such guard. `c64_clksw.sh` shows it: 5 to 8 such bytes a run, none lost.
- `clk64` and `clk_sys` pass separate selectors: expect 0.4 to 1.3 ns between them. Read the hold margins from one to the other in each fit.

### PLL sites

`pll_ddr` X1_Y3_N346, `pll_pix` X106_Y53_N346, `pll_audio` X63_Y0_N0, `pll_core` X63_Y0_N91, `pll_vid` X106_Y2_N346: Minimig's layout without the fabric memory.
Five of 11. `pll_vid` takes `PLL_REFCLK`, not `CLK_50M`: at that site a PLL on `CLK_50M` never locked in another core.

### Constraints

`C64_DE25.sdc` is new; there was no core SDC to port. PAL and NTSC are logically exclusive, `clk48` is asynchronous to both, the first flops of
the synchronisers are cut, and the OPL FIFO's Gray pointers have a 5 ns skew limit. `clk_sys` to `clk64` stays timed: those paths are real.
The core makes no clock of its own. Every pattern that matches nothing prints a critical warning: read them.

## Macros and settings

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link, its picture and the DDR port the 1541 needs |
| `MISTER_LW_PAD` | the pads, by the lightweight bridge |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=5` | the OSD and all downloads, by the mailbox. `ioctl_wait` rises 1 clock after `ioctl_wr`; 2 are allowed |
| `MISTER_DE25_UART`, `C64_DE25_UART`, `C64_DE25_ADC` | RS232 and the cassette input ("Serial port and tape input") |

Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_LW_KBM` (keyboard and mouse stay on the serial link in the first build), the sector and mount
slots (read only, one block; here the disks are written, 32 blocks at a time), `MISTER_FB` and `MISTER_DE25_DDRAM2` (not needed), `MISTER_DUAL_SDRAM`.

- `ALLOW_POWER_UP_DONT_CARE` is OFF; `C64.qsf` has it ON. Many counters here have a power-up value and no reset.
- No `VHDL_INPUT_VERSION`, as in `C64.qsf`. Expressions as port actuals are accepted that way: the SNES port ships with them.
- `SEARCH_PATH rtl/opl3`: `opl3seq.sv` reads its two tables by bare name. **Check their contents in the first RAM summary.**

## Memory plan

### SDRAM (`rtl/sdram.v`)

RAM, cartridge, tape, REU and GeoRAM, as on the DE10. One request in each slot of 4 `clk_sys` = 8 `clk64`:

| `clk64` edge after the slot starts | What happens |
|---|---|
| 1 | ACTIVE, or AUTO REFRESH |
| 3 | READ or WRITE with auto precharge |
| 6 | the pins' register holds the byte, 3 clocks after READ |
| 8 | the core uses it, and the next slot starts |

| Figure, at the shorter NTSC period | Controller | Chip |
|---|---|---|
| tRCD | 30.6 ns (2 clocks; 1 clock failed on this board in another core) | 18 |
| ACTIVE or REFRESH to the next | 122 ns | 60, 80 |
| WRITE to the next ACTIVE | 92 ns | 33 to 49 |
| Refreshes in 64 ms | 15,764 or more, before any other user of the slot | 8,192 |

`dout` changes on the same clock as upstream's `dout_r` (`dq_new ? dq_in : dout_h`), so every reader sees what it sees on the DE10. Readers
traced: CPU at each turbo speed, VIC-II, REU, loader read-back, tape, EasyFlash. All take the byte at edge 8.

What differs from the DE10's text: the command register's power-up value (NOP: at 0 the chip's first clock, which can come before the first of
`clk64`, would be a LOAD MODE), the start-up (1790 frames of NOP, PRECHARGE ALL, 8 refreshes, LOAD MODE; upstream waits 4 us and refreshes
never), the state counter's power-up value (0, written out: from an unknown value
it never starts), registered data and output enable, the bank driven again with READ and WRITE, `de25_sdram_clk` in place of `altddio_out`, and the ports
`clk_ph`, `ready` and `parked`. `init` stops the controller only between accesses, or a lock loss could leave a row open.

**Phase.** In `c64_sdram.sh sweep` 10.5 to 12.5 ns pass in both regions at each of three board delays; 11.8 ns PAL and 11.3 ns NTSC lie inside.
The board delays are assumed, not measured. In another core's controller with the same 3 clocks from READ to capture
8.0 ns failed there and 9.5 to 14.5 ns ran clean at 62.5 MHz. The DE10's half clock (7.9 ns) is too early here. Sweep 8.8, 9.8, 11.3, 12.8 and
13.8 ns in **both** regions. If no phase works there is one spare clock: capture at edge 7.

### DDR

The 1541 images only, drive 8 at 0x30000000 and drive 9 at 0x30200000, 2 MB each. A track change reads 8 KB in bursts of 32 words: about 52 us
with this board's latency (calculated) against the 2.2 ms at which some protections begin to fail. The head reads the old track meanwhile, as
on the DE10. A saved track is read back by the background flush: the framework's `ddr_axi4` keeps one client's reads behind its earlier writes.

### Block RAM

| Original | Here |
|---|---|
| `dprom` (6 ROMs), `iecdrv_mem` (drive ROMs and RAM), flush buffer | `a5_dpram_difclk`: one port writes, one reads. Contents from the same `.mif` files |
| `spram` (colour RAM), `fdc1772_dpram` | `a5_tdp`: a write shows its new data, as upstream |
| `opl3_mem` (8 and 16 bits, with contents) | two byte lanes with `opl3prg_lo.mem` and `_hi.mem`, made from `opl3prg.mem` by `tb/de25/c64_opl_mem.py` |
| `iecdrv_bitmem` (8 bits and 1 bit) | see "Track buffer" |
| `scfifo` in `tap_fifo` | the SNES port's `snes_fifo_a5` and an output register: the player uses the byte of the previous read |
| `dcfifo` in `opl3_fifo` | Gray pointers, show-ahead, in `c64_opl_a5.sv` |

`iecdrv_mem` reads an undefined byte if the other port writes it on the same clock. No user does: in the drives both ports carry the CPU's
address and the CPU takes no data on a write; the ROMs are written only by the loader.

### Track buffer

Agilex 5 has no RAM with an 8-bit and a 1-bit port. A bit write here reads its byte and writes it back one clock later (the shared drive
module). That needs three things, traced in the source:

- Bit writes are at least 48 periods of the 16 MHz enable apart (`buff_we`, `c1541_direct_gcr.sv:304`), so two never overlap, and the read at
  the write's second clock is not used.
- A track load may write the same byte: a program can step while it writes. Without a guard the old byte would come back in the other seven
  bits. So a byte written on the clock of the read is merged (`fwd`), and one written on the clock of the write drops the bit (`wb_ok`).
- The background flush never touches this RAM (`dma_buff_wr`, `c1541_track.sv:237`).

The reciprocal table (`c1541_direct_gcr.sv:186-192`) is read on a clock, or it would become 30,688 registers a drive. `recip` is used only when
the track length changes, and its index has then stood still since the last track change.

## Host links

| Traffic | Carrier |
|---|---|
| PRG, CRT, REU, TAP, filters, ROMs | OCRAM mailbox |
| OSD | OCRAM mailbox |
| Pads | lightweight bridge |
| Disk writes, D81 sectors, EasyFlash save, keyboard, mouse, clock | serial link |

- The 1581's sector number was made without a register from values its CPU can change while a request waits. It is now held from the request to
  the end of the ack (`fdc1772.v:150-156`). The 1541's is a register already.
- **A PRG holds `ioctl_wait` until the C64 has booted**, some seconds, as on the DE10. The mailbox serves nothing else meanwhile, the OSD
  included. Main must allow for it, or send index 01 over the serial link. Test early.
- **Main must translate its writes of the 1541 images** to the CPU addresses 0xB0000000 and 0xB0200000. If it does not, every D64 and G64 reads
  as empty. This is the first host item to check.

## Not on this board

There is no user port. External IEC, external RS232 and the SNAC joystick are not in the OSD, and their bits are held at 0, because a settings
file from a DE10 may have them set. `USER_OUT` stays driven. There is no analog video.

## Serial port and tape input

- **RS232**: `MISTER_DE25_UART` is the shell's serial lane, `/dev/ttyS1` for Linux (`docs/DE25-UART.md`); `C64_DE25_UART` brings options 43 and 51 and the
  `UART9600:2400` field back. RXD, CTS and DSR pass upstream's two registers and its comparison. The kernel's and Main's part of the lane is not merged yet.
- **Tape**: `C64_DE25_ADC` builds upstream's `ltc2308_tape` on `sys/ltc2308.sv`, which reads the board's TLA2518 (`docs/DE25-ADC.md`).
- Elaborated, linted and covered by the framework's own benches only. Neither was tried on a board.

## Needs framework

| Part | What the core keeps | How to switch it on |
|---|---|---|
| A disk lane for writes of 32 blocks and for two slots | the request logic, unchanged | the lane's macro. Until then the serial link carries them |
| The selector IP without ENABLE as an option of `make-ip.sh` | a copy in `de25/ip_core/` | drop the copy |
| RAM with contents and two write ports, in `ram_a5.sv` | `c64_tdp_init` | drop the copy |

Audit C9 touches this core: at 1080p50 a PAL C64 (50.1246 Hz) needs a pixel clock of 148.87 MHz, over the shell's limit of 148.5, so the lock is
refused and a frame is dropped about every 8 s. The host can shorten the line to 2633 clocks. NTSC is under the limit.

## Quartus Prime Pro

- **Used before declaration: 280 names in 23 files.** Pro makes a 1-bit net of its own, silently. Each declaration moved to the top of its
  module under the macro. `tb/de25/c64_fwdref.py` finds none left.
- **Values set in an `always` block's declarations: about 30.** Pro sets them again on every clock: no drive clock, no region change, a dead
  RTC, no 6581 filter. All moved to the module.
- Nets assigned in `always` (29), `always` without an event list (2), blocking and nonblocking on one variable (3), `wire` in a function's
  arguments (6), constants held by `initial` in `sid_dac.sv` (now `localparam`), and `default_nettype none` left on after that file.

### Constant bits

`build.sh` stops in its reports step, after the fit, on any Warning 16788 that `de25/tools/fwdref16788.allow` does not list. An accumulator whose
steps share a factor of two has a low bit that never moves, and Pro reports that bit so (seen in the Minimig and Template builds).

| Accumulator | Here |
|---|---|
| `sum` of the drive clock, `c64.sv` | its three numbers halved under the macro: the same enable on every clock |
| `sum` of the TOD divider, `fpga64_sid_iec` | halved in the VHDL copy, the same way |
| `dma_ptr` (`c1541_track.sv`, steps of 8), `spin_up_counter` (`floppy.v`, multiples of 8 or 16) | text kept, listed in the allow file under the names Pro is expected to print |
| `threshold` (`tape_counter.sv`, 2693 and steps of 6: bit 0 is always 1) | text kept, not listed: no build has shown whether Pro reports a bit stuck at 1 |

If the first build still stops there, read the name it prints, add it with its reason, and run `sh de25/tools/build.sh --from reports`:
the fit is kept.

### VHDL

VHDL has no preprocessor, so `cpu_6510`, `fpga64_rgbcolor` and `fpga64_sid_iec` are copies in `de25/rtl/`. `tb/de25/c64_vhdl.py` holds their edits:
`entity` in an instance, 10 `case` statements that get an `others` arm (no simulated value changes), `ext_in_l`/`ext_in_r` associated whole, and
the TOD divider's halved numbers, and a colour set before `fpga64_rgbcolor`'s cases (`others => null` alone made a latch in GHDL).
It also checks that no other VHDL file of the build has a `case` without one. Run it with `--write` after an upstream change.

## Size (estimate, no build)

| | DE25 | of |
|---|---|---|
| ALMs | 36K to 41K, the shell's 11.7K to 13.2K included | 46,800 (77 to 88 %) |
| M20K | 230 to 235 | 358 |
| DSP | 45 to 60 | 188 |
| IOPLL | 5 | 11 |

From the size of upstream's release file against two finished ports: a weak measure. A first fit far below it means swept logic; far above
it, a RAM built from registers.

## Risks

1. Quartus has not read this yet. Dead parts in an image that boots to BASIC are the likeliest first fault: read the 16788, 16746 and 16754
   lists, the RAM summary (contents of every ROM) and the SDC's critical warnings after the first synthesis.
2. Three selectors without an enable fitted in Minimig, but not yet in this design.
3. At 77 to 88 % full, timing will be the work. `dout` to PLA to the CPU has 2 `clk64` periods.
4. The SDRAM phase is computed.
5. T65 has a record port left open and is instantiated from SystemVerilog; no DE25 build with that form is on record.
6. The host items above: DDR addresses and the long PRG wait.

## Upstream findings (written up only)

- `opl3.sv`: both OPL timers count `clk_sys` but divide by `OPLCLK`, so timer 1 runs at 8,333 Hz in place of 12,500. Left as it is.
- The OPL plays 3.8 % sharp in NTSC ("Clocks").
- The SDRAM start-up waits 4 us, has no refresh, and its comment says 1 ms.
- A reset drops 1541 tracks that are not yet on the card (`dirty_tracks <= 0`, `c1541_track.sv:297`). The same here.
- The 1581's sector number ("Host links"), and the 1581 controller's `sd_rd` is not cleared by a reset.

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration with RS232 and tape input on and with planted faults, the SDRAM controller, the PAL/NTSC clock switch, the RAM forms, the text and static checks.

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre C64_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | PASS, 30 listed, none in the core (the baseline and a fit report are absent) |
| `tb/de25/c64_de10_same.py` | PASSED, 114 checks: the DE10 text is upstream's |
| `tb/de25/c64_fwdref.py` | PASSED, 0 forward references in 44 files |
| `tb/de25/c64_vhdl.py` | PASSED, 3 copies |
| `tb/de25/c64_opl_mem.py` | PASSED, 4096 words |
| `tb/de25/static.sh`, `powerup.sh`, `manifest.sh` (Python and shell only) | PASS: 10,712 checks; 11 cases; manifest (its step on the baseline's build outputs is skipped) |
| Framework files against dddef12, by hash | equal, but for the files named under "Owed" |
| The halved drive and TOD dividers against upstream's numbers, in Python, 3 million clocks with region changes | the same enable on every clock |
| `tb/de25/c64_decl.py` | PASSED: 1,359 nets and variables have the same sign, width and depth with the macro as without it |
| `tb/de25/c64_elab.sh` (GHDL, Verilator, slang, yosys) | PASSED: `de25_top` with this core's files and macros; no undriven, implicit or doubly driven net of the core, no open input or lost bit without a line in `c64_elab.allow`. `faults`: 6 planted faults caught |
| `tb/de25/c64_sdram.sh` | PASSED: both regions, 3 board delays, a second start-up; the unfaulted design at the faults' length; 8 planted faults caught |
| `tb/de25/c64_sdram.sh sweep` | 10.5 to 12.5 ns pass everywhere ("Phase") |
| `tb/de25/c64_clksw.sh` | PASSED: 6 runs of 8 switches, 5 planted faults caught |
| `tb/de25/c64_ram.sh` | PASSED: 3 runs, 4 planted faults caught |
| Quartus, board | Quartus and the board: see the status at the top; anything else named here: not run |

What the first runs found in the port: the two 6502s of the drives left inputs with a VHDL default open (`rdy`, `nmi_n`, `so_n`, `abort_n` in the
1581, `BCD_en` in both), now connected under the macro; the latch and the unknown state counter above; and two functions of `sid_filter.sv` shared
by several processes without `automatic`. The rest was the benches' own. `c64_elab.sh` counts a width finding on an upstream line as upstream's: `c64_decl.py` is
the reason it may.

## Owed before the first build

`sh de25/tools/fetch-baseline.sh`, then `sh de25/tools/lint-a5.sh --strict`: the lint again with the baseline's pins. Then `sh de25/tools/build.sh`.

The framework's own files are dddef12's byte for byte, apart from the three each core writes (`de25/files_de25.qip`, `de25/rtl/pll.sv`,
`de25/sdc_disposition`) and the lines added to `de25/tools/fwdref16788.allow`. So its benches add nothing here. If one is wanted, these need
neither the Template's sources nor its history: `run.sh`, `lp4b.sh`, `ddr_ll.sh`, `pclk.sh`, `si5332.sh`, `hdmi.sh`, `same16754.sh`, `f2h_ocram.sh` and `parity.sh` in `tb/de25/`.

**Not for this repository:** `tb/static.sh`, `tb/offstate.sh`, `tb/run.sh`, and in `tb/de25/` `top.sh`, `de10_same.sh`, `de10_same_faults.sh` and
`all.sh`. They read `Template.sv` or compare with commits of the Template's repository (d6324f2, fcdd6ff), which this one does not have, so they fail
whatever the port is like. Run them in the Template at dddef12.

## Board test

1. The phase sweep in both regions, with the core running and a RAM test in BASIC or a cartridge.
2. BASIC, keyboard, PAL and NTSC, a switch while a program runs, twenty switches in a row.
3. D64 with a fast loader, G64 with copy protection and half tracks; write, reset, read back; two drives; the parallel cable with DolphinDOS.
4. D81 read and write, with the OSD open.
5. TAP: play, wind, counter, sound. CRT of several types, EasyFlash with save, a PRG by "Reset & Run" with the OSD opened during the wait.
6. REU at 512 KB, 2 MB and 16 MB, a REU file, GeoRAM.
7. 6581 and 8580, two SIDs, custom filters, DigiMax; the OPL in both regions, with the pitch against a reference.
8. Pads, 1351 mouse, paddles, turbo at 2x, 3x and 4x, pause with the OSD, the clock in GEOS.
9. A settings file from a DE10 with SNAC, External IEC and RS232 set: the pads and drives must still work.
10. 720p60, 1080p60 and 1080p50 with each region; `vsync_adjust=2`.

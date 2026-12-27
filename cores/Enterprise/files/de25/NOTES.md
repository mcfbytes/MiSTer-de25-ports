# Elan Enterprise on the DE25-Nano: port notes

Status: ported, simulated and elaborated with free tools, **built (71c3e98: 17,247 ALMs, setup slack +0.361 ns), starts on a board**.
"Checks run" lists what passed, "Owed before the first build" what is left.
The framework is the Template's `de25-framework` branch at 152b982, in one commit of its own. The base is upstream's 86ed4fd (first official release).

Every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file that only the DE25 build lists. `tb/de25/ep_src.py` proves it byte
for byte, with no simulator.

## Framework update, 2026-12-25

`sys/`, `sys/de25/`, `de25/` and the framework's benches are now `de25-framework` at `dddef12`, in one commit; where these notes name `152b982`, they tell the history.
`hps_io` has a new input there, `save_idle` (DE25 only). It stays open: the host reads "not known" (`docs/DE25.md`, SAVE_STAT). C21 (`sys/sd_card.sv`) and C22 (the ADC) are in it: `EP_TAPE_ADC` is set, and nothing holds the first build any more.
Run again on this framework, with the results the tables below give: `ep_elab.sh F`, `ep_ghdl.sh`, `ep_sdram.sh`, `ep_unit.sh`, `ep_machine.sh` with its faults, `ep_src.py`, `ep_decl.py`, `port-check.py --pre` and `lint-a5.sh --strict --allow-missing` (no error left).

## The DE10-Nano build

The DE10 project is `Enterprise.qsf`, revision `Enterprise` (`de25/de10_revision`). It sets no macro. Its one SDC, `Enterprise.sdc`, comes through `files.qip`.

**This branch does not build for the DE10-Nano as it stands.** Upstream's `Enterprise.sv` has a port list of its own, older than the framework's `sys/`: `HPS_BUS`
has 49 bits where `sys_top.v` now has 46, and the `LFB_*` inputs are missing. Rule here: the DE10's text stays upstream's. Two ways out, for the
owner to choose: keep the DE10 build on upstream's branch, or let the DE10's text include `sys/emu_ports.vh` too, as a `sys` update that is tested as one.
The DE25 build includes that file already.

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `pll32` `outclk_0` | `clock32`: CPU, Dave, disks, `hps_io` | 32 MHz | 32.000000 MHz | 0 ppm |
| `pll32` `outclk_1` | the SDRAM controller | 64 MHz | **96.000000 MHz** | 0 ppm |
| `pll32` `outclk_2` | `SDRAM_CLK` only | 64 MHz, 180 degrees | **96.000000 MHz at 5885 ps** | 0 ppm |
| `pll` `outclk_0` | `clock56`: Nick, `CLK_VIDEO` | 56.944444 MHz | 56.944444 MHz | +0.008 ppm |

- `pll32`: 50 MHz x 48 = 2400 MHz, divided by 75, 25 and 25 (`de25/core_mhz`). `pll`: 50 x 41 = 2050 MHz, divided by 36 (`de25/vid_mhz`). Computed by `pll-search.py`.
- Two PLLs because no VCO makes both groups; the DE10 has two unrelated ones as well. With the shell's three there are five, at sites that MemTest's fit used together.
- The reference is the 50 MHz board clock at BF23. No core clock takes the trimmable V16 input.
- `pll`'s output passes a clock gate that opens in user mode, as in MemTest; its reference is `PLL_REFCLK`, because an IOPLL at that site never locked on the fabric's clock.
- The machine cannot see the 96 MHz: its CPU never waits for memory, on either board. A byte only has to be there in time.
- The CPU's 4, 8 and 16 MHz, Dave's and Nick's rates are clock enables in upstream's untouched text (`rtl/ep.v`). They are registers on the **falling** edge: half-clock paths
  of 15.6 ns, and 8.8 ns at `clock56`. Correct, and to be read first in the timing report.
- Upstream resets both PLLs with `RESET`, which stops `hps_io`'s clock. Here `RESET` goes into `power` instead (`pwr_s`), so it restarts the SDRAM and the ROM copy as before.

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link and its picture |
| `MISTER_LW_PAD` | the two joysticks, by the lightweight bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the OSD and the ROM download, by the mailbox |
| `EP_TAPE_ADC` | the tape input from the board's ADC ("Tape input") |

Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_LW_KBM` (keyboard and mouse stay on the serial link), `MISTER_OCRAM_SECTOR_SLOT` (both images are written, and that
lane only reads), `MISTER_FB` and `MISTER_DE25_DDRAM2` (no frame buffer, no DDR), `MISTER_DUAL_SDRAM` (it stops the build).

## Transport

| Traffic | Carrier |
|---|---|
| System ROM (`boot.rom` or the OSD), up to 1 MB | OCRAM mailbox (`MISTER_OCRAM_FIO`) |
| OSD | OCRAM mailbox |
| Joysticks | lightweight bridge |
| Slot 0 (`.vhd` behind the SPI SD card) and slot 1 (floppy), read and write; keyboard, mouse, options | serial link |

- **Download pace.** Bytes come 5 or more `clock32` apart (`MISTER_OCRAM_FIO_GAP=5`), 15 clocks of the controller. It needs 12 when a forced refresh is in the way. Do not go below 4.
- **`ioctl_wait`.** Upstream's is practically never true, and a `boot.rom` that comes during the start-up copy is lost, because the copy owns the SDRAM. Here a download waits for the end of the copy
  (65 ms at 4 MHz). It is a fix of an upstream bug that the faster lane would show more often.
- **Disk lanes: need the framework's writable disk lane.** `sd_lba`, `sd_rd`, `sd_wr` and the buffers go straight to `hps_io`, so that lane needs its macro in the qsf and no edit here.
- **The floppy's block number holds** from request to answer (`lba_h` in `rtl/wd17xx.v`, audit item C15). Upstream's follows the side bit, which a program may write at any time. The number is final at least 4 clocks before the
  request rises, so nothing is later.
- **A request that a program abandons.** Force Interrupt ends the command but not its request. If the next command came before the host's answer (an SD card stall of more than about 130 us), upstream would take
  the old block's bytes for the new sector, or send an abandoned write to the new sector's place. Here the new command waits in state 4 until the old request has ended. In every other case it finds nothing to wait for, so no clock changes.
- Slot 0's is `sd_card`'s own and had the same weakness, on the serial link too. Since the framework's `7e0db53` a new command waits for the old answer (`docs/DE25.md`, site T).

## SDRAM

4 MB at most, all in bank 0 of chip 0, one byte on the 16-bit bus. `de25/rtl/sdram_de25.sv` replaces `rtl/sdram.v`, with its module name and ports plus `refen`.

**Why a new controller.** Upstream's sends READ and WRITE twice: first one clock after ACTIVE (15.6 ns; the chip wants 18), then again into a bank that already precharges. The DE10's chip lives with it. This board's chip
dropped such a command in the N64 port. At 64 MHz a legal READ gives the byte one clock too late for a 16 MHz CPU, and 128 MHz is too fast for CL2. 96 MHz fits, in step 3:1 with `clock32`.

T = 10.417 ns. X is the `clock32` edge at which `rd`, `wr` rise or `rfsh` falls:

| Clock | Read | Write |
|---|---|---|
| X+1 | request and address registered | the same, with the byte |
| X+2 | ACTIVE | ACTIVE |
| X+4 | READ, once, A10 low | WRITE, once, A10 low, data driven |
| X+7 | DQ register takes the byte; PRECHARGE ALL | PRECHARGE ALL |
| X+8 | `q` | |
| X+9 | T80pa takes an opcode at 16 MHz (X+18 at 8 MHz, X+36 at 4) | |
| X+10 | next command at the earliest | the same |

| Figure | Controller | Chip (as recorded by the SNES port) |
|---|---|---|
| tRCD | 2 T = 20.8 ns | 18 |
| tRAS | 5 T = 52.1 ns | 42 |
| Write recovery | 3 T = 31.2 ns | 15 |
| tRP | 3 T = 31.2 ns | 18 |
| tRC, tRFC | 8 T = 83.3 ns | 60, 80 |
| Refresh | one an opcode fetch, or every 7.5 us by itself; longest gap 7.6 us | 7.81 us |

- **The margin at 16 MHz is one clock**: `q` has 10.4 ns to the Z80. If that path fails, use `q = t == 6 ? dq_in : held`, which gives two clocks.
- **Explicit PRECHARGE**, no auto precharge: legal for reads and writes whether or not the chip delays its own precharge to tRAS.
- **Start-up**: 200 us without a command, PRECHARGE ALL, 8 refreshes, LOAD MODE with BA 0. Upstream's is 175 us.
- **`refen`, a refresh by itself.** Upstream has no refresh while the CPU is in reset (reset key, a long ROM load), and this board's chip loses data after seconds of that. While `refen` is on, the controller refreshes every 7.5 us.
  It must end before the CPU starts: a refresh begun in the last clocks of a reset would hold the first opcode back, about once in 240 resets at 16 MHz. So the reset leaves through a shift register (`rsr`), and `refen` ends at
  its first bit, three `clock32` before the CPU's release. One more refresh is made as `refen` ends, unless one ran in the last 64 clocks, so that the wait for the CPU's first refresh starts from there.
  The slot is free 7 clocks before the first ACTIVE at the latest, as with a refresh that falls due in that clock.
- **The start-up copy.** `refen` also ends 8 counts (2 us at 4 MHz) before the end of the ROM copy, with that same last refresh, so that the last write cannot meet a late one. During the copy at 16 MHz a write comes every 12 clocks; with a refresh in front, its
  column goes out at request + 11 and the next address loads at request + 13. A small step model in Python (not a simulation of the RTL), over every start phase and a third of the refresh ages at 4, 8 and 16 MHz,
  gave a longest gap of 7.61 us at the end of the copy and 7.52 us at the end of a reset, no address replaced too early and no read later than usual.
- `q` starts at 0, a NOP, which is what the Z80 runs on during the copy, as on the DE10.
- The upper byte of DQ is driven 0 and never read, so 8 pins lack two registers: `de25/sdram_io.allow` lists them for the framework's next `port-check.py`.
- **Phase.** 5885 ps is computed, not measured. Clean points of MemTest on the board, at 85.9 and 101.6 MHz, put the window here at 3.15 to 6.07 ns or wider. The bench's chip (tAC 8 ns, tOH 2.5 ns) accepts, for four
  sets of clock path + input path (`ep_sdram.sh sweep`): 2.5 ns, 5500 to 10000 ps and more; 3.5 ns, 4500 to 9000; 5.0 ns, 3000 to 7500; 6.5 ns, 2000 to 6200. The first value, 5208 ps, failed with the shortest path;
  5885 passes with all four and lies inside the board's window. Minimig's fit has paths down to 0.23 ns, which want a later phase still. Sweep 4200 to 8000 ps on the board.

### Block RAM

| Memory | Shape | Form | M20K (EST) |
|---|---|---|---|
| System ROM | 128K x 8 | `rom`, on `a5_spram_sz` | 64 |
| Nick's copy of the video RAM | 64K x 8, two clocks | `dprs`, on `a5_dpram_difclk` | 32 |
| Floppy sectors | 4K x 8, two writing ports | `wd177x_dpram`, on `a5_tdp` | 2 |
| SD card buffer | two one-way RAMs | `sys/sd_card.sv` with C21 | 2 or 3 |
| Mixer, gamma, HQ2x | | `sys/` | about 8 |

- The three core RAMs are in `de25/rtl/ep_ram_a5.sv` with upstream's module names, ports and one clock from address to data.
- **The ROM's path** is written from the project's root (`rom/exos_exdos_isdos_file_sdext.mif`, upstream's own file). Upstream's `../rom/` would point outside the tree. An empty ROM gives a black machine and no error.
- A video read that meets a write to the same byte is undefined, as in upstream's text on the DE10.

## Dave's noise clock

Upstream clocks the noise registers with `nClk`, a multiplexer of a counter bit and three comparators. On this board that would be a clock without a constraint, and its glitches depend on routing. Under the macro its rise is
an enable, `nCe`. The registers then load one `clock32` later, so three bypass nets (`nOut_v`, `nOut_prv_v`, `lfsr7n0_v`) show the tone channels and both outputs the new values in the clock where the DE10 has them. Traced by hand
with ring modulation, both filters and register swap: cycle for cycle the same, and `ep_unit.sh` confirms it over 12 million clocks of random register writes. One case is not comparable: a CPU write that changes the noise source, where the DE10's
multiplexer may glitch by itself. The bench gives the DE10's clock 1 ns to settle, so it compares the noise without such a glitch.

## Clock crossings

| Signal | What was done |
|---|---|
| Nick's interrupt `irqv`, 56 to 32 MHz | two flops (`rtl/interrupts.v`). Upstream samples it raw into two registers at once; if they disagree a frame's interrupt is lost |
| `power` | two flops on `clock32` (`Enterprise.sv`), two on the falling edge of `clock56` for Nick's enables (`rtl/ep.v`) |
| Nick's registers, `count`, `forceload` | as upstream: written seldom and held, or recovering in one step |
| Video RAM | inside the RAM |

The machine's `reset` was a gate of eight signals on asynchronous clears. It now comes from one flop. It ends four `clock32` (125 ns) later than upstream's and starts one later; a program cannot see either.

## Tape input

The tape comes only from the ADC (bits 7 and 6 of port B6h); there is no tape file. This board has an ADC, but another one than the DE10's: `sys/ltc2308.sv` reads it behind the same ports (`docs/DE25-ADC.md`).
The core's instance is under `EP_TAPE_ADC`, which `Enterprise_DE25.qsf` sets; without it the input is silent.

`CLK_RATE` stays at its default, 50 MHz, as upstream has it, although the clock is 32 MHz: the sampling rate is 30.7 kHz on both boards. The instance is then the only driver of `ADC_BUS`; upstream has two.

## Changes for Quartus Prime Pro

- 42 names were used above their declaration, among them `clock32`, `reset`, `status` and `nFreq`. Pro makes an undriven net of such a name, with a warning only. They are declared at the top of their modules under the macro.
  `de25/tools/fwdref_scan.py` finds none now. Six of the 42 are in `sys/sd_card.sv` and go with C21.
- `` `default_nettype none `` at the top of `Enterprise.sv` stays off here: the framework's files read after it have untyped ports.
- `rtl/keyboard.v`: rows 10 to 15 do not exist. Upstream reads past the end of the array; here they give FF, "no key". What the DE10 gives there depends on its fit.
- `sd_buff_addr` is cut to the nine bits the floppy controller takes.
- VHDL: nothing to change. The T80 files are the text of the Amstrad-PCW port. The package is listed first.

## Timing constraints

`Enterprise.sdc` held only `derive_pll_clocks` and `derive_clock_uncertainty`; it is not carried over. `Enterprise_DE25.sdc` makes the machine's three clocks and Nick's asynchronous to each other, and cuts the path to the first flop of `power`.
It reports a pattern that names nothing. The 32 to 96 MHz paths stay at one 10.4 ns clock. The long one is CPU address, page register, size compare, request; the address is stable one `clock32` before the strobe, so two clocks on `ra` (not on `prd`, `pwr`) would be true
if it is needed.

## Size (EST, nothing was fitted; there is no DE10 fit report either)

| | Core | With the shell | Of |
|---|---|---|---|
| ALM | 3,500 to 5,500 | 15,200 to 18,700 (32 to 40 %) | 46,800 |
| M20K | about 108 | about 154 (43 %) | 358 |
| DSP | 0 to 2 | about 37 (20 %) | 188 |

A first fit below 14,500 ALMs means that logic was swept away; above 25,000, that a RAM became registers; fewer than 140 M20K, that the ROM or the video RAM is missing.

## Checks run

On 2026-12-24, on the present files. Simulations: Icarus 12, Verilator 5.053, GHDL 7, yosys with slang. The system ROM was replaced by random bytes, except where a bench has a program of its own.
`sys/sd_card.sv` was the framework's repaired one (C21) in a scratch copy on 2026-12-24; since `dddef12` it is this branch's own.

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre Enterprise_DE25` | passed, 0 findings; also with the framework's next `port-check.py` (`de25-fix-tools`) |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | PASS on `dddef12`, no error |
| `sh tb/de25/static.sh`, `manifest.sh`, `powerup.sh` | passed, 10712 checks (12632 with the baseline); passed; passed, 11 cases |
| `python3 -I tb/de25/ep_src.py`, `ep_decl.py` | passed: DE10 text byte for byte, names, drivers, file list; every moved declaration keeps its width, sign, depth and start value |
| `sh tb/de25/ep_elab.sh F` | passed: `de25_top` with this core's macros, the T80 and `ascal` inside. No undriven, implicit, doubly driven or cut net, latch or loop in the core; 101 findings allowed by name in `ep_elab.allow` (open pins, zeros put in front of unsigned values). 10 planted faults named |
| `sh tb/de25/ep_ghdl.sh` | passed: 6 files |
| `sh tb/de25/ep_sdram.sh` | passed: upstream's controller fails the strict chip for tRCD and a precharging bank. The new one passes the whole start-up copy at 16 MHz, all three speeds, four sets of path delays, 520 resets a run, a download at a byte every 4 clocks and a 2 ms reset; longest refresh gap 7.61 us. 15 planted faults seen |
| `sh tb/de25/ep_unit.sh` | passed: Dave and the floppy controller in step with the DE10's text (3 seeds each), the held block number, the right sector after a Force Interrupt, the RAM forms. 9 planted faults seen |
| `sh tb/de25/ep_machine.sh F` | passed: three speeds; the strict SDRAM chip has no complaint; 10 planted faults seen (16 MHz) |
| the framework's `parity`, `f2h_ocram`, `hdmi`, `ddr_ll`, `lp4b`, `same16754`, `si5332`, `pclk` (six arms), `shared.sh S` (C21) | passed on this tree |
| the framework's `run.sh` | every simulated arm passed (A to D, P, Q, short setting). Its lint arm V fails: Verilator 5.053 warns PROCASSINIT 260 times on unchanged framework files |

`ep_machine.sh` runs the whole `emu` with a Z80 program of our own, once from the DE10's text and once from this one: RAM, ROM and its write protection, keyboard, joysticks, every video mode, sound, SD card and floppy read, written and
read back, the video and the 1 kHz interrupt. What the program says, the blocks asked for and the picture's sum are equal, at 4, 8 and 16 MHz; the sums of
the SD card's and the first floppy sector are also the right ones by calculation. The two are not in step (the reset ends 4 clocks later here), so times are not compared.

What the first runs corrected: the SDRAM phase; `R800_mode`, an input of the T80 that upstream leaves to the VHDL's default, is connected in `rtl/cpu.v`. The rest were faults of the benches.
Two edits that had been planned as faults are harmless and were replaced: a second READ one clock after the first, into the open bank, and `!prf` in the refresh line, without which a refresh may come twice in a row, too early to delay the CPU.

## Owed before the first build

1. Done on 2026-12-25: the framework with C21 and C22, and the checks after it.
2. `sh de25/tools/fetch-baseline.sh`, then `sh de25/tools/lint-a5.sh --strict`: the pin and bank checks with the real baseline. It needs the network.

**`all.sh` cannot pass in a core's tree** and is not owed: its `top.sh` compiles `Template.sv`, `rtl/lfsr.v` and `rtl/mycore.v`, and `de10_same.sh` and `de10_same_faults.sh` need the Template's history. `ep_elab.sh` and `ep_src.py`
do their work here.

Not covered by any bench: the machine's real ROM, the mouse, the HQ2x picture, the 1 Hz interrupt, and everything about time inside the chip.

After the first synthesis and fit, read:

1. The undriven and implicit net report; no warning 16788 may be left.
2. The contents of the system ROM in the RAM summary.
3. ALM and M20K against "Size"; `wd177x_dpram` and `dprs` as M20K.
4. The power-up list: `rsr`, `pwr_s`, `cmd` and `ready` of the SDRAM controller must keep their values.
5. The I/O register columns: input, output and enable registers on DQ 0 to 7, enable registers on DQ 8 to 15; output registers on the command, address, bank and DQM pins. Bank and DQM may be copies or constants. If a pin has none, look
   first at the synchronous clears: `Enterprise_DE25.qsf` forbids them on this controller, because the framework's own line only reaches registers named `SDRAM_*`.
6. The paths from the falling-edge enables, `q` to the Z80, and CPU address to `ra`, in this order.

## Risks

1. The SDRAM controller has met a strict model, not a chip.
2. The SDRAM clock's phase is computed from another core's board runs. If no phase is clean at 96 MHz, the fallback is 64 MHz with READ three clocks after the strobe and DQ taken on the falling edge.
3. One clock of margin at 16 MHz, and the 8.8 ns half-clock paths in Nick.
4. An empty system ROM gives a black machine with no error.
5. C21 is written but not built. A fault there could lose disk writes: test on a copy of the image.
6. What an open tape input reads on this board is not known; noise above 64 mV would toggle the tape bit.

## Framework requests

1. C21, `sd_card` for Agilex 5: in the framework now. C15 inside it, a new command that moves the block number of a waiting request: done in 7e0db53.
2. C22, the ADC: in the framework now.
3. A writable disk lane for two slots, 512-byte blocks, one at a time. Speed only.
4. `docs/DE25.md`: say that a core with a port list of its own loses its DE10 build when `sys/` is replaced.
5. A bench stub for `de25_pll_core` with as many outputs as `de25/core_mhz` has entries, and one for `de25_pll_vid`.
6. `de25_pins.tcl`: `ALLOW_SYNCH_CTRL_USAGE OFF` reaches only registers named `SDRAM_*`. `docs/DE25.md` should say that a controller with other names needs a line of its own.
7. `tb/de25/all.sh`: a mode for a core's tree, without the three scripts that need the Template's.

C1 to C6, C11, C16 and C23 are build checks. C7, C13, C14, C20 and C24 do not touch this core: no DDR, no clock made in its SDC, no serial port.

## Upstream bugs (nothing was reported)

- `rtl/sdram.v`: READ and WRITE are sent twice, the first too early after ACTIVE, the second to a precharging bank.
- `rtl/sdram.v`: no refresh while the machine is held in reset; the start-up is 175 us, with LOAD MODE's value a bit too wide for its bus.
- `Enterprise.sv:291`: `ioctl_wait` needs three conditions at once and is practically never true; a `boot.rom` sent during the start-up copy is lost.
- `rtl/interrupts.v:68`: a signal of the video clock goes raw into two registers; a frame interrupt can be lost, computed as about one in 4000.
- `rtl/audio.v`: `nClk`, a gate's output, is a clock. Also, channel A's ring modulation uses `aOut` where B and C use their filtered `_hp` value. **Kept**: it is audible behaviour and the same on both boards.
- `rtl/keyboard.v`: `key[a]` is read past its end for rows 10 to 15.
- `rtl/wd17xx.v`: the block number moves with the side bit while a request waits. A command that follows a Force Interrupt takes the answer to the old request for its own.
- `Enterprise.sv`: `ADC_BUS` has two drivers; `RESET` stops `hps_io`'s clock; `hs`, `vs`, `hbl`, `vbl` are never read.
- `files.qip` lists `rtl/audio.v` twice.

## Board test plan

1. The SDRAM phase sweep in a tester around this controller, 4200 to 8000 ps. Keep the middle of the good range.
2. The EXOS start screen from plain power-on, ten times; then ten core reloads.
3. BASIC at 4, 8 and 16 MHz. Every RAM size with a memory test, 16 MHz above all.
4. 100 resets at 16 MHz. The reset held for 10 s, then a check that the ROM and a RAM disk are intact.
5. A ROM from the OSD, and a `boot.rom` at core start.
6. A `.vhd` in slot 0, on a copy: directory, a long read, write and read back. Time a large load against a DE10.
7. 9 and 10-sector floppies, read and write, both sides.
8. Games with raster effects and video interrupts for 30 minutes.
9. Music with noise and ring modulation against a DE10 recording.
10. Mouse, two joysticks, the whole keyboard; HQ2x, crop and scale at 720p and 1080p; `vsync_adjust=2` at 50.03 Hz.
11. Load a program from tape, and look at the tape bit with nothing plugged in.

# Sinclair QL on the DE25-Nano: port notes

Status: ported and simulated, **built (8fc6b5e: 17,944 ALMs, setup slack +0.149 ns), starts on a board**. `de25_top` elaborates with this core's macros, and
the core as a whole runs in step with the DE10's text ("Checks run").
The framework is the Template's `de25-framework` branch at dddef12, in one commit of its own. The base is upstream's 1844a2a (release 20260603).

The hard disk image goes through the framework's `sys/sd_card.sv`, whose form for this device came with dddef12 (C21). "C21" below marks
what first ran on a scratch copy with that fix (c12abd7); the elaboration, the SDRAM and RAM benches, `shared.sh S` and the 12-million-clock machine runs passed again in this tree on 2026-12-25.

Every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file that only the DE25 build lists. `tb/de25/ql_src.py` proves it byte
for byte, with no simulator.

## The DE10-Nano build

The DE10 project is `QL.qsf`, revision `QL`. It sets no macro, no `VHDL_INPUT_VERSION` and no SDC of its own; `QL.sdc` and `rtl/fx68k/fx68k.sdc`
come through `files.qip`. It has `ALLOW_POWER_UP_DONT_CARE ON`; the DE25 project keeps it off, as the framework asks.

The framework commit replaces 19 files of upstream's `sys/` with a newer Template version plus the framework's guarded blocks. So a DE10 image
from this branch is upstream's core on a newer `sys/`: **treat it as a `sys` update and test it as one.**

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`, `CLK_VIDEO`: everything | 84 MHz | 84.000000 MHz | 0 ppm |
| `outclk_1` | `SDRAM_CLK` only | 84 MHz, inverted | 84.000000 MHz at 7440 ps, not inverted | 0 ppm |

- 50 MHz x 42 = 2100 MHz, divided by 25. `de25/core_mhz` holds the line. Four PLLs in all: `pll_ddr`, `pll_pix`, `pll_audio` and the core's, at the
  sites of the NES port. The reference is the 50 MHz board clock at BF23; no core clock takes the trimmable V16 input.
- PAL and NTSC use the same clock with other line and frame lengths, as upstream. No clock is switched or retuned.
- Everything slower is a clock enable, and upstream's text for them is untouched (`QL.sv:209-243`): CPU 7.499, 16.0, 24.0 or 42 MHz ("Full"), pixels 10.5 MHz,
  8049 11.0 MHz, SPI 25 MHz, refresh and clock 131.25 kHz. The QL's clock has its own divider here (`QL.sv:253`, "Upstream bugs").
- `locked` and `RESET` pass two flops in the core (`QL.sv:438-439`), and `locked` two more in the SDRAM controller. Upstream used both as they came.

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link and its picture |
| `MISTER_LW_PAD` | the two pads, by the lightweight bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the OSD and both downloads, by the mailbox |

Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_LW_KBM` (keyboard and mouse stay on the serial link), `MISTER_OCRAM_SECTOR_SLOT` (the disk
image is written, and that lane only reads), `MISTER_FB` and `MISTER_DE25_DDRAM2` (no frame buffer, no DDR), `MISTER_DUAL_SDRAM` (it stops the build).

## Transport

| Traffic | Carrier |
|---|---|
| OS ROM (`boot.rom` or the OSD), 48 or 64 KB; microdrive image, 174,930 bytes | OCRAM mailbox (`MISTER_OCRAM_FIO`) |
| OSD | OCRAM mailbox |
| Pads, which press keys of the QL | lightweight bridge |
| QL-SD disk image (read and write, one 512-byte block at a time), keyboard, mouse, clock, options | serial link |

- `ioctl_wait` is a constant 0: both downloads go into block RAMs that take a word in every clock, so any gap is safe.
- **Disk: needs the framework's writable disk lane.** `sd_lba`, `sd_rd`, `sd_wr` and the buffer go straight from `sd_card` to `hps_io`, so that lane needs its
  macro in the qsf and no edit in the core. Until then a block takes about 0.7 ms (computed). The QL-SD driver waits on the card's busy bytes, so this
  costs speed only.
- **`sd_card` holds its block number** from the request to the end of the answer since the framework's `7e0db53` (audit item C15; `docs/DE25.md`, site T).
  Upstream's text loads `sd_lba` with a new command without looking whether an answer is still under way. After CMD18 and CMD12 the new command then
  gets the old block, or a write carries other data. The serial link did not tolerate it, as this text said before: it is slower than the DE10's.

## Memory plan

- **SDRAM**: the QL's RAM and the Gold Card's shadow RAM, at most 4 MB, all in bank 0 of chip 0. **DDR**: none. **Block RAM**: ROMs, video RAM and the microdrive.

### SDRAM

`rtl/sdram.sv` has one CPU port, CL2, single words. T = 11.905 ns. Clocks count from the edge that loads ACTIVE into the pins' registers:

| Clock | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | next command |
|---|---|---|---|---|---|---|---|---|---|---|
| Read | ACTIVE (280) | | | READ (311) | READ of the next word, auto precharge (318) | `dtack` (324) | word 0 in `dq_reg` (217) | `dout` (333), word 1 in `dq_reg` | `cache_data` (339) | 10 |
| Write | ACTIVE, `dtack` (289) | data in `wdata` (361) | data in `dq_out` (212) | WRITE (374) and `dq_oe` (213) | | | | | | 6 |
| Refresh | REFRESH (268) | | | | | | | | | 7 |

A write waits in clock 1 until the CPU's data strobes come. The numbers in brackets are lines of `rtl/sdram.sv`.

| Figure | Controller | Chip (as recorded by the SNES port) |
|---|---|---|
| tRCD | 3 T = 35.7 ns | 18 |
| tRAS | 47.6 ns (read), 50 ns or more with write recovery | 42 |
| tRP, tRC after a read | 71, 119 ns | 18, 60 |
| WRITE to the next ACTIVE or REFRESH | 3 T = 35.7 ns | tDAL 30; tWR + tRP 33 |
| REFRESH to the next command | 7 T = 83.3 ns | 80 |
| Refresh interval | 7.62 us on average | 7.81 |
| Command to a bank that is still precharging | never: the first READ leaves the row open | |

Upstream's clock counts are kept in every path, so **no access takes longer than on the DE10**, and `ql_timing.sv` is untouched. Do not add a clock "to be safe":
at "Full" each one is a wait state.

What differs from the DE10's text:

1. **Write data.** Upstream drives the data two clocks before WRITE and lets go one clock before it, about 1.5 clocks before the chip samples. The charge on the wires carries the word to the chip. Here
   the data waits in `wdata`, and data, output enable and WRITE leave their registers in the same clock, the clock of upstream's WRITE. `dq_out` loads
   in every clock, so that it can sit in the I/O cell.
2. **Start-up.** Upstream waits about 0.5 us and sends two refreshes. Here, after `init` falls: 16,900 clocks (201 us) without a command, PRECHARGE ALL, 8
   refreshes, LOAD MODE with BA 0, each 10 clocks (119 ns) apart (lines 136-147, 225-248). `ready` rises 10 clocks after LOAD MODE.
3. **The core waits for it.** `!sdram_ready` is in the reset (`QL.sv:445`). Without it the reset would end after 4,095 CPU enables, 97 us at "Full". It costs
   0.2 ms at power-up. Downloads need not wait: they do not go to the SDRAM.
4. `sd_cmd` powers up as INHIBIT. At 0 the chip's first clock would be a LOAD MODE.
5. `SDRAM_CLK` is a PLL output through `de25_sdram_clk` instead of `altddio_out`.
6. An empty read cache has address `FFFFFF`, which the core never asks for, instead of 0, and it is empty at power-up. So the first read of word 0 after a byte write
   goes to the chip, where upstream answers at once with a wrong word. No other access changes.

**Phase.** 7440 ps (225 degrees) is computed and simulated, not measured. `ql_sdram.sh sweep` tries 4464 to 10416 ps in steps of 744 with the chip's data 8.0 ns after its clock:

| Clock path less `clk_sys`'s, and input path | Phases that pass |
|---|---|
| 0 and 0 ns | 9672 to 10416 |
| 2.0 and 1.0 ns | 6696 to 10416 |
| 3.3 and 1.5 ns | 5208 to 10416 |
| 4.5 and 2.5 ns | 4464 to 8184 |

So 7440 holds for a round trip of about 3 to 7 ns, and not for one near 0. The word is taken three clocks after READ, and the next word follows one clock behind it. With the
round trip that the other ports inferred, about 5 ns, the window is 4,405 to 10,810 ps. Below the lower edge the core reads **word 1 in place of word 0**.
The DE10's half clock is 5,952 ps, only 1.5 ns above that edge. Sweep 180 to 300 degrees with long-word reads. If no phase is clean, the sample must move one clock later. `dtack` comes
two clocks before the data, so that has to be checked against the CPU first.

### Block RAM

| Memory | Shape | File | M20K (EST) |
|---|---|---|---|
| Microdrive image | 88,000 x 16 | `de25/rtl/dpram_a5.sv` | 86 |
| OS ROM, video RAM | 32K x 16 each | the same | 64 |
| Gold Card boot ROM | 32K x 16 | `de25/rtl/mgc_rom_a5.sv` | 32 |
| fx68k microcode, nanocode | 1K x 17, 336 x 68 | upstream's text | 3 |
| 8049 program, 8049 RAM | 2K x 8, 128 x 8 | `de25/rtl/rom_t49_a5.vhd`, upstream's text | 1 or 2 |
| SD card buffer | two one-way RAMs of 2 KB | `sys/sd_card.sv` with C21 | 3 |

- `dpram_a5.sv` has upstream's module name and ports. Each byte is a RAM of its own, so no RAM has a byte enable inside, a form no fit of ours has shown. `numwords`
  stays 88,000: the framework's `a5_dpram_difclk` would round the microdrive up to 128 M20K.
- A read of the word that is being written is undefined, as in upstream's `altsyncram`, which leaves the setting at its default, "don't care". It can only touch the
  picture word the CPU is writing at that moment.
- `mgc_rom` keeps both of upstream's clocks from address to data; `rom_t49` its one.
- **The two ROMs load `.mif` files.** `de25/tools/ql_mif.py` makes them from upstream's `.hex`, and `--check` compares them. The framework's RAMs have only been seen to load `.mif`, and
  a ROM that loads wrongly gives no error. The byte order was checked by reading the Gold Card's own title in the text.
- `de25/rtl/ram_a5.vhd` is not listed: it defines an entity `dpram`, a name this core has for another module.
- The 8049's RAM keeps upstream's text, an asynchronous read from a registered address. It should become an MLAB. As registers it would be 1,024, which is no harm.

## Timing constraints

`QL_DE25.sdc` has fx68k's own exceptions and the false paths to the first flop of each synchroniser.

- **fx68k**: all four pairs of its author's file, two clocks each; `rtl/fx68k/fx68k.sdc` here has only two of them. They hold at every CPU speed, "Full" included, where each T state
  is one clock: `Ir` and `microAddr`, `nanoAddr` load on T1, four clocks apart (`fx68k.sv`, `enT1`); `nanoLatch` and `pswCcr` on T3; `oper` loads on T4 and `pswCcr` three clocks later.
  `nanoLatch` is also cleared on phase 1 (`rstUrom`), two clocks before the next T3 at the least.
- **`QL.sdc` is not carried over.** It gives two clocks to every path from fx68k and to `video_mixer`. At "Full" `ce_bus_p` and `ce_bus_n` alternate in every clock, and the SDRAM controller samples
  the CPU's strobes and address in every clock at every speed, so such paths have one clock. The DE10 works because its real delays are short enough. If a path fails here, relax that path
  only, with its reason.
- **The clock enables are registers on the falling edge of `clk_sys`** (`QL.sv:209`), so each path from `ce_bus_p`, `ce_bus_n`, `ce_vid`, `ce_11m`, `ce_sd` and `ce_131k` (the refresh) has 5.95 ns. They reach the whole
  CPU. Read them first in the timing report. The way out if they fail is to make them one step earlier on the rising edge, which leaves the CPU's clocks where they are.

## Changes for Quartus Prime Pro

- 64 names of the core were used above their declaration, among them `cpu_addr`, `cpu_dout`, `status` and `irq_pending`. Pro makes an undriven net of such a name, with a warning only. They
  are declared at the top of their modules under the macro. `ql_timing` connects by `.*`, where nothing in the text shows the name. `de25/tools/fwdref_scan.py` finds none now.
- `timeout` in `QL.sv` had its value at a declaration in an `always` block. Pro applies that on every clock, and the disk LED would stay on. It is at module scope now.
- `Irc` in `fx68k.sv` is `logic`: only a port drives it. This is Minimig's fix, and apart from an unused optional port the file is the text that runs on the board there.
- Six files of the 8049 (`de25/rtl/alu_a5.vhd` and so on) are upstream's less the regions between `pragma translate_off` and `translate_on`. Whether Pro honours that spelling is not
  confirmed, and two regions name a test bench package that is not compiled. `tb/de25/ql_vhdl_same.py` compares them with upstream; `--write` makes them again. The method is the
  AdventureVision port's.

## Not on this board

- **The physical QL-SD card.** Upstream gives the core the secondary SD slot: WIN1 with no image mounted, WIN2 with one. This board has no such slot. The shell holds `SD_MISO` at 1, so the driver
  sees no card, as on a DE10 with an empty slot. The mounted image serves WIN1. A second image for WIN2 would be a new feature, for the owner to decide.
- Analog video and S/PDIF. The core has no OSD option for either, so none is hidden. It uses no user port, serial port, tape input or second SDRAM.

## Size (EST, nothing was fitted; there is no DE10 fit report either)

| | Core | With the shell | Of |
|---|---|---|---|
| ALM | 4,500 to 6,000 | 16,200 to 19,200 (35 to 41 %) | 46,800 |
| M20K | 190, and about 8 for the mixer's lines | about 244 (68 %) | 358 |
| DSP | 0 to 2 | about 36 | 188 |

A first fit far below 16K ALMs means that something was swept away: read the reports on undriven nets first.

## Checks run

"C21" marks what ran on a scratch copy of this tree with the framework's fix. For the simulations the ROM files held random bytes; no ROM of the machine is needed by any of them.

| Check | Result |
|---|---|
| `sh tb/de25/ql_elab.sh F` (C21) | passed: Verilator on `de25_top`, slang and yosys on `emu` with the 8049's netlist; 0 findings, 104 names allowed one by one with a reason (`ql_elab.allow`), 9 planted faults named |
| `sh tb/de25/ql_sdram.sh` | passed: the DE10's text fails a strict chip for undriven write data; the new text passes 4 runs of 20,000 rounds in step with it; 12 planted faults caught |
| `sh tb/de25/ql_sdram.sh sweep` | the table under "Phase" |
| `sh tb/de25/ql_ram.sh` | passed: 400,000 clocks, 3 planted faults caught, both `.mif` files equal to their `.hex` |
| `sh tb/de25/ql_ghdl.sh` | passed: 29 files, and the netlist the other benches use |
| `sh tb/de25/ql_machine.sh MODE SEED CLOCKS` (C21) | passed: the whole of `emu` against the DE10's text. 12 runs: 4 of 12 million clocks (a RAM setting and a CPU speed each) and 8 of 90 million (each RAM setting at two speeds, each speed twice). Every bus cycle, SDRAM command, pixel, sound level and disk block agreed on every clock |
| `sh tb/de25/ql_machine.sh 3 7 6000000 F` (C21) | passed: 8 planted faults seen |
| `sh tb/de25/shared.sh S` (comes with C21) | passed: `sd_card`, this core's 16-bit case included |
| `python3 -I de25/tools/port-check.py --pre QL_DE25` | passed, 0 findings; also with the framework's coming version of the tool, which reads `de25/de10_revision` |
| `sh de25/tools/lint-a5.sh --strict` (C21) | passed with the real baseline.  |
| `sh tb/de25/static.sh` | passed, 10712 checks |
| `python3 -I tb/de25/ql_src.py`, `python3 -I tb/de25/ql_vhdl_same.py`, `python3 -I de25/tools/ql_mif.py --check` | passed: the DE10 text byte for byte, names, drivers, file list; the 8049's copies; the ROM files |

What `ql_machine.sh` does: a 68000 program of our own (`ql_machine.py`) reads a block from the SD card through the QL-SD registers, writes it to another block, reads that back
and compares; then it runs random byte, word and long accesses and arithmetic over RAM, screen, ROM, the Gold Card's shadow RAM, the microdrive, the clock and the mouse, with interrupts.
An 8049 program of our own scans the keyboard and works COMCTL and COMDATA. An exception that the program does not expect fails the run, and so does a part that did not run.
What it leaves out: both sides share one text of `sys/`, one GHDL netlist of the 8049, and a chip model without delays (that is `ql_sdram.sh`'s work); a read of a RAM word while it
is written gives the old word on both sides; the QL's seconds are started together, because the DE10's run ahead in a reset. Real software (Minerva, SMSQ/E, a real driver) has not run.

`tb/de25/de10_same.sh` compares the framework with a commit that only the Template's repository holds; `ql_src.py` does that job for the core.

## Owed before the first build

1. Done 2026-12-25: the framework update with C21, and the benches again.
2. `sh de25/tools/fetch-baseline.sh`, then `sh de25/tools/lint-a5.sh --strict`.

The framework's own benches in this tree: passed are `f2h_ocram.sh`, `hdmi.sh`, `same16754.sh`, `lp4b.sh S L D G`, `ddr_ll.sh`, `powerup.sh`, `manifest.sh`, `parity.sh`, `si5332.sh`, and of `run.sh`
the arms A, B, D, P, Q and C at 53 and 100 MHz (this core's clock is 84). `run.sh V` fails with the newer Verilator used here on a style warning in unchanged framework text. Not run: `pclk.sh`, `run.sh`'s other
C arms, `top.sh` (it is made for the Template). They wait for the framework update, which needs them again anyway.

The benches need Icarus 12, Verilator 5, GHDL and yosys with its slang front end (`DE25_TB_IMAGE` names a container for the first).

After the first synthesis and fit, read:

1. The undriven and implicit net report; no warning 16788 may be left.
2. The contents of all four ROMs: `de25/rtl/mgc_rom.mif`, `de25/rtl/ipc8049.mif`, `microrom.mem`, `nanorom.mem`. An empty ROM still compiles.
3. The parameter `gate_port_input_g` of `t8049_notri`: it must be 0. Verilog sets it by position (`rtl/ipc.v`).
4. The power-up list: `reset`, `init_s` and `sd_cmd` of the SDRAM controller and the seven registers that start at 1 in `qlromext.v` must not be in it.
5. The I/O register columns: input, output and enable registers on all 16 data pins; output registers on the command and address pins. `SDRAM_DQMH` and `SDRAM_DQML` are copies of A12 and A11.
6. The paths from the falling-edge enables, then the paths out of `fx68k`. `QL_DE25.sdc` reports a pattern that names nothing.

## Risks

1. The SDRAM clock's phase is computed from other cores' board runs, and this controller's back-to-back reads make the early edge strict.
2. The half-clock enables, and the one-clock CPU paths that `QL.sdc` used to hide.
3. C21 is simulated but not built. A fault there could lose disk writes: test on a copy of the image.
4. 86 M20K for one memory may be hard to place at 84 MHz.

## Framework requests

1. C21, `sd_card` for Agilex 5. Done in dddef12. C15 inside `sd_card`: done in 7e0db53.
2. A writable disk lane for one slot with one 512-byte block at a time. Speed only.
3. C9: the NTSC mode is 60.356 Hz, which needs 149.38 MHz at 1080p's standard totals, above the 148.5 MHz limit. Frames are dropped now and then until the host uses a line total of 2187 or less. PAL,
   50.08 Hz, is not affected.

C1 to C6 and C17 to C20 are build checks for every core. C7, C12 to C14, C22, C24, C25 and C28 do not touch this one. It makes no clock of its own (C20).

## Upstream bugs (nothing was reported)

- `rtl/sdram.sv`: the data is driven two clocks before WRITE and released one clock before it, about 1.5 clocks before the chip samples. Fixed here. An early version (de1e5be) held it; commit 26fe3b9 lost that.
- `rtl/sdram.sv`: the start-up is short of the data sheet, and its counter has no initial value. Fixed here.
- `rtl/sdram.sv:355` (288 upstream): a byte write empties the read cache by giving it address 0, which is a real address. A read of word 0 of the Gold Card's shadow RAM can then return an unrelated word.
  Fixed here ("SDRAM", item 6).
- `QL.sv` and `rtl/zx8302.v`: **the QL's clock runs 640 times too fast during reset.** Reset holds `div131k` at 0, so `ce_131k` stands at 1, and the clock's divider in `zx8302` has no
  reset: one second in every 131,250 clocks, 1.56 ms. A reset of 4,095 CPU enables is 546 us at QL speed, 0.35 s of the QL's time; an OS download adds about 640 s for each second it lasts,
  unless Main sends the time again after it (not checked). Fixed here: the clock counts `ce_rtc`, whose divider does not stop. The SDRAM keeps `ce_131k`, so refreshes fall as on the DE10.
- `rtl/sdram.sv`: a CPU reset between the address and the data strobe of a write leaves the row open, with no refresh, until the next bus cycle, which then writes one stray word. Kept; the machine is being
  reset anyway.
- `QL.sdc`: both exceptions promise a second clock that is not there ("Timing constraints").
- `sys/sd_card.sv`: the block number can move under a waiting request ("Transport"). The DE10 build keeps that.

## Board test plan

1. The SDRAM phase sweep above in a tester around this controller, 180 to 300 degrees, with long-word reads and byte writes. Keep the middle of the good range.
2. Minerva as `boot.rom`, 128 KB, QL speed. If the screen is blank or shows only the RAM test's pattern, suspect the SDRAM. If there is a picture but no keys, suspect the 8049's ROM.
3. The RAM test at 640 KB, 896 KB and 4 MB; every CPU speed, "Full" above all; a benchmark against a DE10 at each speed.
4. A microdrive image, both directions: `DIR mdv1_`, load a program.
5. A QL-SD image, on a copy: read, write, read back after a core reload. Time a large load against a DE10.
6. The Gold Card boot ROM and SMSQ/E at 4 MB.
7. Both video modes with flashing, PAL and NTSC, the scandoubler and HQ2x; `vsync_adjust=2` in PAL. Fast scrolling: no wrong words.
8. The QL's clock against a watch, after several OSD resets and after a change of the OS: the DE10 runs ahead there, this board must not. Mouse, sound, both pads as keys, change of the OS from the OSD while a program runs.
9. Core reload ten times: it must start every time.

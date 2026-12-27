# 3DO on the DE25-Nano: port notes

Status: ported, **built (6db9001: 29,887 ALMs, setup slack +0.141 ns), starts on a board**. `de25_top` elaborates with this core's macros, and the core's own benches pass, with
planted faults (see "Checks"). The whole core has never been simulated with a BIOS.

- Base: upstream 2cf0583. DE10 revision compared with: `3DO.qsf`, `3DO.sdc` (`3DO_Q13` is a debug revision).
- Framework: Template `de25-framework` at dddef12, unchanged, in one commit of its own.
- The DE10 text is upstream's: every change to a shared source is an added line under `` `ifdef MISTER_DE25 ``
  (`tb/de25/p3do_de10_same.sh`, run, passes).

Marks below: [calculated], [estimate], [measured] = measured on a board earlier with another core or a test build.

## Clocks

| Output | Use | DE10 | DE25 | Error against the wanted value |
|---|---|---|---|---|
| `outclk_0` | `clk_sys` | 50 MHz | 50 MHz | 0 |
| `outclk_1` | `clk_mem` | 100 MHz | 100 MHz | 0 |
| `outclk_2` | `SDRAM_CLK` | `clk_mem` inverted at the pin | 100 MHz at 5000 ps | 0 |
| `outclk_3` | `clk_vid` | 49.0908 MHz (second PLL) | 49.090909 MHz | +0.002 ppm; +2.2 ppm against the DE10 |

- One IOPLL: 50 MHz x 54 = 2700 MHz, divided by 54, 27, 27 and 55 (`de25/core_mhz`, found with `pll-search.py`).
- The reference is the 50 MHz board clock. No core clock takes the trimmable V16 input; only the HDMI pixel clock does.
- 49.090909 MHz is four times the NTSC square-pixel rate exactly, so this is nearer to the console than the DE10.
- `pll2` and the reconfiguration block `pll_cfg` are out. `pll_cfg` only writes the same NTSC setting again: its PAL
  branch cannot be reached (`pald` is always 0). PAL runs on the same clock on both boards.
- The video clock enable from `clk_sys` is 27/55 of 50 MHz, so it stays at exactly half of `clk_vid`. The DE10's
  24,545,400 Hz would drift against the new `clk_vid`.
- PLL sites are the N64 port's (it has the fabric LPDDR4 too): the controller of that memory takes `IOPLL_X63_Y0_N84`.

## Memory

| Data | DE10 | DE25 |
|---|---|---|
| DRAM, 2 to 8 MB (ARM60, cel engine) | SDRAM | SDRAM, chip 0, banks 0 and 1 |
| Video RAM, 448 KB in three windows and the last 16 KB | block RAM | block RAM |
| Video RAM, the other 576 KB | HPS DDR | fabric LPDDR4 (`DDRAM2`) |
| BIOS, kanji ROM, 32 KB backup RAM | HPS DDR | fabric LPDDR4 |

Main never reads or writes this memory itself, so nothing needs the HPS DDR and `DDRAM_*` is tied off.

Why the fabric LPDDR4. Read latency to the last word, **measured with a test core whose client runs at 125 MHz, not with this core**:

| Read | DE10 [measured] | HPS DDR | `DDRAM2`, `_LL` | `DDRAM2`, `_LL _FAST _AP` (used) |
|---|---|---|---|---|
| 8 bytes | 156 ns | 387 to 436 | 263 | 209 |
| 128 bytes, one line of the video RAM cache | 276 ns | 507 to 556 | 381 | **338** |

This core's client clock is 100 MHz on both boards. 16 words then take 150 ns after the first instead of 120, and the few
client-side stages of the port 10 ns instead of 8. For this core [calculated from the table, not measured]:

| Wait | DE10 | DE25 |
|---|---|---|
| Line miss, whole line | about 310 ns | about 375 ns, **60 to 70 ns more** |
| Line miss, to the first word | about 160 ns, not used: the core waits for the line | about 225 ns, not used either |
| Line miss just after a write to the same 4 KiB | not known | **more than 375 ns, not known** |
| BIOS or backup RAM word, alone | about 160 ns | about 215 ns, 53 ns or more extra |
| BIOS words in order, mean | about 160 ns | about 110 ns: the second half of each 64-bit word needs no read |

**A line miss is the one place where the port is slower than the DE10 in continued use**; a lone BIOS word is the other, small one.
The core halts the ARM60 and the cel engine in steps of 40 ns while it waits (`pause` in `3DO.sv`), so a miss costs one or
two more steps; video and audio keep running. Code that runs straight through such memory loses 2 to 2.5 % [calculated].

That figure is **not** the worst case. `ddr_ll` lets a read of more than 32 bytes wait for the answer of every earlier write in its
4 KiB block, and a line is four such beats. A cel that blends reads and writes along two rows of 2 KB, one such block, so its misses
normally wait for the writes just before them. What that costs is not measured. Most games keep their frame buffers in the block
RAM windows and never see it. The real console has no such wait at all: the DE10 is off too, by less.

This needs an **owner decision before a release**, not before a first build. Measure first: `ddrlat` with a 100 MHz client, with and
without a write to the same 4 KiB before each read, on both boards; and the pauses for line misses in a game that blends into the slow
windows. Then, cheapest first:

**Option C: go on at the word that was asked for (recommended to try first; designed, not written).** The core needs one word of the
line but waits for all 16. The first word is there at about 225 ns, before the DE10 has its line at about 310 [calculated].

- Read from the missed word to the end of the line, then from its start (two commands, `16 - k` and `k` words). `read_lbusy` and
  `read_rbusy` fall when the missed word is written into the cache; the clock relation to `lcache_load` stays today's.
- One valid bit per word and half, cleared when the tag changes. A look-up in a line still loading waits only if its bit is 0.
  Words arrive every 10 ns and the bus asks at most every 40 ns, so a walk forwards does not wait again.
- `read_laddr` is the tag today. A look-up in another line while a fill runs changes it, so the fill needs its own line address, and its
  remaining words must not be written into that half's cache.
- The fill's `vram_fw_baddr` wraps with the words: the flash bit and colour belong to the word on `DDRAM2_DOUT`.
- A posted write waits for state 0, so for the end of the fill. Read, then write one bus cycle later: about 375 ns in all, against
  310 + 80 on the DE10. A second miss at once waits for the rest of the first fill: 225 + 80 + 70 + 225, against 310 + 80 + 310.
- It does not remove the wait behind writes to the same 4 KiB. If the measurement shows that one, make the first command a read
  inside one 32-byte beat: `ddr_ll` compares those by line, not by block.
- Cost: 60 to 100 lines of `ddram.sv`, about 100 ALMs [estimate], no RAM.

**Option B:** keep a copy of the slow 576 KB in banks 2 and 3 of the SDRAM, read it in the DRAM's slots with no wait at all, and leave
only the row transfers on the LPDDR4. That is better than the DE10, and a much larger change (stale bits per 128 bytes after masked
and flash writes, and the refresh rate must be proven again).

**Option A:** accept it.

### `rtl/ddram.sv` under MISTER_DE25

1. Read data is taken when `DDRAM_DOUT_READY` says so. Upstream looks at it only while `DDRAM_BUSY` is low;
   `sys/de25/ddr_ll.sv` may raise BUSY while words return (framework audit C13), and the core would lose words and stop.
2. `ram_read` and `ram_write` fall only at a clock without BUSY.
3. A posted write that BUSY refuses, or that waits behind another one, counts as `busy`. Upstream reports busy only from
   the state at the strobe. A BUSY that rises one clock later would let the next strobe, 4 clocks on, replace the write.
   Trace: strobe after clock 2, seen at 3, normally taken at 4; `CE_F` looks at 6; the next strobe comes after 6. The
   added term is 0 at 6 when the write was taken at 4 or 5, so no pause is added in the normal case.
4. The address base is 0: the memory is the core's own.
5. The flash bits (`VRAM_FW`) may hold state 0 for one clock, see "Block RAM".
6. **A menu reset does not cut a transfer.** Upstream drops to state 0 at the rise of `rst`, also in the middle of a row write of 128
   beats. `ddr_ll` then waits for the rest for ever: it completes a cut burst only on the shell's reset request, which `status[0]`
   and the board button are not. Every read would see BUSY (`c_waitrequest`, `in_b ? rd_try`), and a BIOS upload would be
   taken as the missing beats, at the burst's address. Both are normal: Main holds `status[0]` while it uploads the BIOS for a disc.
   Here every state runs to its end. The rest of a cut row goes out with byte enables 0 and clears no flash bits. A burst takes
   1.3 us and `mem_rst` lasts at least 163 us.
   The same for a request already taken (`io_*_busy`, `nvram_*_busy`): it is served, so no late word meets a later request.
7. What a reset leaves behind is cleared, which upstream does not do: the half counter `wpos` (a row cut in its second half
   would make the next row write do one half only) and the line tags (a look-up cut before its fill would count as loaded).
   The cleared tag is the last line of the video RAM, which is block RAM and never looked up here.
8. A BIOS or backup RAM write goes out once. Upstream sets `io_write_pend` again while the first write waits and sends a second one with
   whatever is on the port by then. If BUSY held that second one, a new BIOS word could arrive and be lost with `io_busy` low. The
   first capture comes 3 clocks after the strobe, and all strobes are 4 clocks wide: `PHASE1` on the bus side, `ioctl_wr` and its
   delayed copy in an upload. Address and data are stable from the strobe's first clock, `PDO` from its second.
9. The 64-bit word of the last BIOS or backup RAM read is kept, and its other half is answered from it with no `io_busy`. Any write to
   that memory from the bus, an upload or a save file, and a reset, drop it.
10. **A write into a line buffer lasts one clock.** Upstream holds its byte enables (`lcache_wren`) through the whole of state 6, so for as long
   as BUSY lasts. The next strobe then puts its address and data under them, and bytes that this strobe masks are written into the buffer
   too: a later read of the line gets them. The bench found it (3 wrong reads in 1.08 million); the memory itself stays right.

## Block RAM

Agilex 5 has no true dual-port RAM on two clocks, none of two widths, and Quartus Prime Pro does not infer one with byte
enables. `altsyncram` and `altdpram` of the DE10 text are replaced by the forms in `de25/rtl/`.

| RAM | Form here | M20K |
|---|---|---|
| `VRAM_MEM`, three windows in each half | 16 banks on `clk_mem`; the 16-bit port reads at the edge between two `clk_sys` edges and writes at the second | 224 |
| `VRAM_FW`, flash bits, 128K x 1 and 8K x 16 | one 8K x 16 RAM, a clear is read, change, write | 8 |
| `VRAM_COLOR` | simple dual port | 1 |
| `VE_LINE_BUF` | simple dual port, two clocks | 3 |
| disc table, sector, save buffers (`dpram_dif`) | 16-bit write, 8-bit read | 3 |
| gamma, scandoubler | shared `sys/` text | about 4 |
| shell | | 50 to 61 |
| `DDRAM2` | | 29 |
| **Total** | | **322 to 333 of 358** [calculated] |

- `VRAM_MEM`: the bank's data changes on `clk_sys` as on the DE10. A 256-bit write to the row that the 16-bit port reads at
  the same edge is bypassed. The smallest window is 1K deep: as byte lanes it would waste half of each block and the total
  would be 354 to 365, too many. It is 16 bits wide, and a byte write merges with the word just read.
- `VRAM_FW`: a clear normally hits the word already on the RAM's output, and is written at the DE10's clock. If not, it
  reads first and holds state 0 of `ddram.sv` for one clock (10 ns).
- All `altdpram` are MLAB with a read without clock (`p3do_dpram`), as on the DE10. They start at 0. Each row of 32 words is a
  module of its own, `p3do_mlab`: Quartus Prime Pro builds an array with such a read, declared inside a generate loop, of
  registers (seen in the Saturn port, warnings 24257 and 24136). For Quartus it names `altdpram` with the core's own
  `CONSTRAINED_DONT_CARE`, so the path from a write to a read in the next clock is timed. In the first synthesis report
  every `mlab` under `emu` must be an MLAB.
- The divider of the matrix unit (`lpm_divide`, 64 by 32 bits, combinational on the DE10) is a sequential one in
  `p3do_math_a5.sv`: 7 bits a clock, ready before the 12th clock, when the core reads it. The state machine that waits
  those 12 clocks does not stop in `pause`, traced in `MADAM.sv`. Checked with a Python model: 200,110 divisions against
  the definition of `LPM_REMAINDERPOSITIVE`, 0 wrong. For a division by zero the result is all ones or 0; what
  `lpm_divide` gives there is not documented. A program that changes the numerator while a division runs gets the old
  numerator's result here and an undefined one on the DE10.

## SDRAM

`de25/rtl/sdram_a5.sv` replaces `rtl/sdram.sv`: 100 MHz, CL2, bursts of one, the same client ports. A bus cycle of the 3DO is
80 ns, 8 clocks. M0 is the `clk_sys` edge where MADAM's PHASE1 rises; slot s is the clock from Ms.

| Rule | Limit | Upstream | Here |
|---|---|---|---|
| tCK at CL2 | 10 ns | 10 | 10, no margin |
| tRRD | 12 ns | **10** | 20 |
| tRCD | 18 ns | 30 | left 30, right 20 |
| tRAS, a row opened and not used | 42 ns | **30** | 50 |
| tRP | 18 ns | 30 or more | 30 |
| tRFC | 80 ns | 80 | 80, no margin |
| tWR | 15 ns | 20 | 20 |
| Refreshes in 64 ms | 8192 | about 9060 | about 9060 [calculated] |

The values of this table are calculated by hand from the source. `tb/de25/p3do_sdram.sh` finds none of these limits broken here, and
in upstream's controller tRRD and tRAS, as the table says.

- **The right half opens at slot 7, not 6.** Slots 6 and 7 are the same `clk_sys` cycle, so the address and the code are the
  same values. The first read comes in the next bus cycle, two clocks later: enough for tRCD at 100 MHz.
- **A row opened and not used** is closed only 5 clocks after it opened (slots 2 and 4). A refresh goes out only with every
  row closed. Every grant of MADAM but the cel engine's first one passes through a state that lengthens PHASE2, so no
  refresh follows such a late precharge at once.
- **Start-up:** 328 us after the PLL's lock, precharge all, 8 refreshes, mode register. Upstream sends no refresh there and
  does not wait for the lock. A reset from the menu repeats it without the wait, in 1.8 us (upstream 2.17 us).
- **Read data:** `dout` changes at upstream's clocks. The left word is taken at M8 only, so there is no slack to give: the
  pins are sampled 3 clocks after the command is on them, with the SDRAM clock at 180 degrees. The PSX port uses the same
  latency, about the same phase and the same sampling at 101.6 MHz and runs on boards. This controller's own phase is not measured.
- If CL2 at 100 MHz fails on a board: CL3 with the data taken straight from the input register gives the same latency.

## Host links

| Data | Way |
|---|---|
| BIOS and kanji files | OCRAM mailbox, `MISTER_OCRAM_FIO`, GAP 5 |
| CD sectors (index 8), disc table (index 0xC) | the same; they are file downloads to the core, not a block slot |
| CD commands and status (`hps_ext`, 0x34 and 0x35, about every 3 ms) | serial link |
| Backup RAM, 64 blocks of 512 bytes | serial link; LBA and direction hold from request to acknowledge (audit C15) |
| Pads 0 to 3, both flight sticks | `MISTER_LW_PAD` |
| Mouse, keyboard, status | serial link |
| OSD | OCRAM mailbox |

- `ioctl_wait` is always 0 upstream. Here it follows the DDR's `io_busy` while a BIOS or kanji file loads: `io_busy` rises one
  `clk_mem` after `ioctl_wr`, so the word source sees it at the next `clk_sys` edge, inside GAP 5's allowance.
- The LPDDR4 needs about 1.19 s to calibrate after configuration. RESET does not wait for it (`_SELF_HOLD`); the first BIOS word
  waits on `ioctl_wait`. Main's time limit for a stalled word was not checked.
- The macros and the reason for each are in `3DO_DE25.qsf`. `MISTER_FB` is off as upstream.
- Not on this board: analog video, direct video, user port, a second SDRAM module. No OSD line of this core names one.
  Upstream's light gun is commented out.

## SDC

`3DO_DE25.sdc` ports `3DO.sdc`. The two PLL groups became `clk_vid` against the other three clocks; the HQ2x multicycle is kept.
Not carried over:

- `set_false_path -to MATH_M[*]`: it hides the divider and with it every other input of that register. The divider is
  registered here, so the paths are timed.

Added: a false path to the first flop of the lock synchroniser. The core's SDC creates no clock (audit C20 does not apply).
`ALLOW_POWER_UP_DONT_CARE ON` of `3DO.qsf` is not carried over.

Paths to look at first in the timing report: `VRAM_MEM` address and merge from `clk_sys` (10 ns, 16 banks), `DDRAM2_BUSY` through
`ddram.sv` to `pause` (10 ns), `PA` through the kept word's address compare to `io_read_busy` (10 ns), `sdram1` from MADAM's address (10 ns, as upstream), the 32 x 32 multiplier of the matrix unit.

## Size

| | Estimate | Available |
|---|---|---|
| ALM | not known; at most 45,500 to 47,500 | 46,800 |
| M20K | 322 to 333 | 358 |
| DSP | low (matrix 32 x 32, DSP 16 x 16, small ones in the cel engine) | 188 |

There is no fit report of the DE10 build. The bound is: a full DE10 device (41,910) less its 8,000 to 10,000 of framework [estimate], that is
at most 32,000 to 34,000 for the core, plus 14,500 for this shell with `DDRAM2`, less about 1,000 for the sequential divider. The
DE10 device is surely not full, so the real figure is lower, but **that it fits is not shown.** The first build answers it.

If it does not fit, in this order (lines are in `3DO_DE25.qsf`, commented out): the scaler's adaptive filter, its downscaler and
its VGA scaler; then the serial paths that the LW and OCRAM links replace. None of them touches the console.

## What Quartus Prime Pro would have built wrongly

Done under the macro: initial values moved out of `always` blocks (16754); outputs written in `always` made `logic` (13386);
declarations moved above their first use; `P3DO_PKG` imported in `CLIO_VIDEO.sv`; `SIM` and `DEBUG` defines between
`translate_off` comments shut out; `CEGen.vhd` rewritten in SystemVerilog, so the core has no VHDL.

Left as it is, to watch in the first synthesis log: `'{2{'0}}` patterns on unpacked arrays (`CLIO_DSP.sv` and others), `casex`,
registers without a reset in blocks with an asynchronous one, `CD_GET` and `CD_SET` named above their `localparam` in
`hps_ext.v` (the PSX port builds with the same text).

Found by the elaboration and corrected: the shifter's control in `ARM6_CORE.sv` is a `case` over five of eight codes with no `default`, in an
`always_comb`: 12 latches. `Decode` never gives the other three codes (`p3do_arm.sh` watches for them), so the `default` changes nothing else.

## Checks

Run on this branch, all passing; the core's own benches and the static checks again on 2026-12-25, on framework `dddef12`. The simulators were Verilator 5.053, yosys 0.69 with slang, and GHDL 7.

| Check | Result |
|---|---|
| `de25/tools/lint-a5.sh --strict --allow-missing` | pass; `baseline_hps.tcl` is not fetched here and there is no fit report |
| `python3 -B -I de25/tools/port-check.py --pre 3DO_DE25` | pass, 0 findings; also with the newer form that reads `de25/de10_revision` |
| `tb/de25/static.sh` | pass |
| `tb/de25/p3do_de10_same.sh` | pass, 22 files |
| `tb/de25/p3do_top.sh` | pass: no error, implicit, undriven or doubly driven net, late declaration, latch or loop. The width cuts left are upstream's (ports of `hps_io` wider than the core needs, a debug input), each in `p3do_top.allow` with its reason; 7 planted faults reported |
| `tb/de25/p3do_sdram.sh 300000` | pass: 86,358 reads right, no limit broken, 8 refreshes before the mode; 6 planted faults fail |
| `tb/de25/p3do_ddram.sh 50000` | pass: 2,779,142 checks with random BUSY and 2,798,390 on `ddr_ll`, 0 wrong; 11 planted faults fail |
| `tb/de25/p3do_ram.sh 1000000` | pass: 12,116,554 checks of the RAM forms, `p3do_dpram` in four shapes included, and the divider; 7 planted faults fail |
| `tb/de25/p3do_arm.sh 3000000` | pass: the ARM60 with its MLAB register file agrees with upstream's text at every clock, 194,251 exception steps, every processor mode; 3 planted faults fail |

What the runs showed in the core: one latch (above), and the line buffer's write enables under BUSY ("Memory", 10).
The rest were faults of the benches. `p3do_ram_tb.sv` drove one signal twice in one time step and lost clears that were not lost in the design. In `p3do_sdram.sh` the fault "data one clock early" was no fault: the word
then stays on `dout` for longer. It is now two clocks early and one late.

`p3do_ddram.sh` runs against a memory with random BUSY and against the framework's own `ddr_ll.sv` on its AXI stand-in at 266.7 MHz. The
stand-in has none of the LPDDR4's timing, so nothing here measures the latency of a line miss.

Owed: `de25/tools/fetch-baseline.sh`, then `lint-a5.sh --strict` without `--allow-missing`, on the machine that builds.

The framework's own benches (`tb/de25/all.sh`) need the Template's `emu`: run them in the Template, not here.

Not covered by any bench: the whole core with a BIOS; the refresh rate with real bus traffic (the 9060 above is a count
from the source); how often a game misses in the slow video RAM; any path of the timing report.

## Risks, worst first

1. ALMs, see "Size". Then M20K: 25 to 36 blocks are left.
2. The slower line misses in video RAM, see "Memory": an owner decision, and the worst case is not measured.
3. The whole core has not been simulated. The SDRAM controller, the RAM forms and the DDR master have passed their benches alone.
4. CL2 and tRFC at their limits at 100 MHz, and an SDRAM phase taken over from another core.
5. `DDRAM2` with `_FAST`, `_AP` and the memory at 1333 MHz has had little time on boards.
6. A BIOS upload in the first 1.2 s waits for the calibration.

## Framework requests

- C13 (`ddr_ll` BUSY while a long read delivers): this core no longer depends on it. Its reads are up to 128 beats.
- `ddr_ll`: a client that drops a write burst blocks its reads for good, and only a shell reset frees them. Say so in the port's
  contract (`docs/DE25-DDR-LATENCY.md`), and let the bench's client check for it. Cores with their own reset (`status[0]`) are open to this.
- `tb/de25/de25_stubs.sv`: the stand-in for `de25_pll_core` has one output. A form with as many outputs as `de25/core_mhz` has
  entries would save each core its own.
- `tb/de25/de10_same.sh` compares with the Template's base. A form for a core (base commit as argument, `sys/` left out) would
  replace the copies in the ports.

## Upstream findings (nothing sent)

Found by reading, none shown on a board; 1 (the spacing of commands), 9, 10 and 11 also shown by a tool:

1. `rtl/sdram.sv`: 10 ns between the two ACTIVEs of every row opening (tRRD is 12 ns on common parts); a row opened and not used
   is closed after 30 or 20 ns; no AUTO REFRESH in the start-up.
2. `rtl/ddram.sv`: `VRAM_FW` is given address and data to clear it in reset, but its write enable is `bfw` only, so the flash
   bits survive a reset. The same here: the text is not changed.
3. `rtl/ddram.sv`: read data is taken only while BUSY is low.
4. `3DO.sdc`: the false path covers every input of `MATH_M`, not only the divider.
5. `3DO.sv`: the PAL branch of `pll_cfg` cannot be reached.
6. `rtl/ddram.sv`: a reset drops a write burst of 128 beats in the middle. What the DE10's bridge does with the rest was not checked.
7. `rtl/ddram.sv`: `wpos`, the line tags and `vram_fw_brd` survive a reset that cuts a transfer; the next one can start wrong.
8. `rtl/ddram.sv`: each BIOS or backup RAM write is sent twice (`io_write_pend` is set again behind `io_write_pend2`).
9. `rtl/ddram.sv`: `lcache_wren` and `rcache_wren` last as long as BUSY after a single write; the next strobe's masked bytes get into the
   line buffer. Shown in simulation. On the DE10 it needs BUSY within a clock of a write to a loaded line and a byte write after it.
10. `rtl/ARM6/ARM6_CORE.sv`: no `default` in the shifter's `case` (12 latches, never open).
11. `rtl/ARM6/ARM6_RB.sv`: with `SIM` set, `GR_R15` is declared twice; a simulator refuses it.

## Board test plan

Before a game: the SDRAM test build at 100 MHz CL2; then a phase sweep with this core (`de25/core_mhz`, third value, +-1 ns).

| Step | Program | Looks at |
|---|---|---|
| 1 | an NTSC BIOS alone, from power-on and from a warm reload | upload during calibration, SDRAM, video, sound of the logo |
| 1b | Reset from the menu and a disc change, 50 times each, during moving pictures | a reset inside a row write: no hang, the BIOS starts each time |
| 2 | a PAL BIOS, Region PAL and BIOS | 313 lines, the one-PLL clock |
| 3 | a game with the usual frame buffers, 30 minutes | SDRAM refresh, CD over the mailbox, sound against the DE10 |
| 4 | Alone in the Dark, The Need for Speed, FIFA International Soccer | the disc table's special block RAM windows |
| 5 | Blade Force, Killing Time | `NEED_DSP_PAUSE`: these react to the length of a pause, so also to the slower video RAM |
| 6 | 240p and 480i, both interpolations, crop and scale | `VE`, the video clock crossing |
| 7 | 2, 4 and 8 MB of DRAM | both SDRAM halves, the refresh |
| 8 | save, power off, load; autosave | backup RAM in the LPDDR4 |
| 9 | a game on several discs: save, change the disc | the disc table, `CDMDCHG` |
| 10 | four pads, flight stick, mouse | pads over LW, the rest over the serial link |
| 11 | the arcade BIOS with the trackball | `cd_bios.rom` upload, service switch |
| 12 | a kanji ROM with a Japanese BIOS | upload to the second ROM area |

Compare steps 3 to 5 side by side with a DE10-Nano: upstream itself has "popping and noise" in some games. Count the pauses
for line misses in steps 4 and 5 (a debug counter on `ddr_busy`) before deciding between the options of "Memory".

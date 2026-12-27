# ZX Spectrum Next on the DE25-Nano: port notes

Status: built (660b0d3, 2026-12-25: 23,154 ALMs, setup slack +0.163 ns) and boots from `boot.vhd` on a board; not tested further. The whole machine runs beside upstream's text in simulation with every output equal, the SDRAM
controller passes a strict chip model, and `de25_top` elaborates ("Checks run").
The framework is the Template's `de25-framework` branch at dddef12 (first 152b982) and its commit 9bb2334, each import in one commit of its own. The base is upstream's 7daebd1.

The two things a first build waited for came with dddef12: `sys/sd_card.sv` without its Cyclone V RAM (C21) and `sys/ltc2308.sv` for this board's ADC, with its pins (C22).

Every change to an upstream core file is under `` `ifdef MISTER_DE25 ``; everything else is in files that only the DE25 build lists.
`tb/de25/zxn_src.py` proves it byte for byte, with no simulator.

## The DE10-Nano build

The DE10 project is `ZXNext.qsf`, revision `ZXNext`. It sets no macro and no `VHDL_INPUT_VERSION`; its one SDC, `ZXNext.sdc`, comes through `files.qip`.

The framework commit replaces 19 files of upstream's `sys/` with a newer Template version plus the framework's guarded blocks. So a DE10 image
from this branch is upstream's core on a newer `sys/`: **treat it as a `sys` update and test it as one.**

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`, the machine | 28 MHz | 28.000000 MHz | 0 ppm |
| `outclk_1` | `CLK_VIDEO`, and the CPU's enables | 56 MHz | 56.000000 MHz | 0 ppm |
| `outclk_2` | the SDRAM controller | 112 MHz | 112.000000 MHz | 0 ppm |
| `outclk_3` | `SDRAM_CLK` only | 112 MHz, inverted | 112.000000 MHz at 6000 ps | 0 ppm |
| - | 14 and 7 MHz | two PLL outputs | enables on `outclk_0` | 0 ppm |

50 MHz x 56 = 2800 MHz, divided by 100, 50, 25 and 25 (`de25/core_mhz`). The reference is the 50 MHz board clock at BF23; no core clock takes the
trimmable V16 input. Nothing is switched or retuned: 50 and 60 Hz differ in line and frame lengths, as upstream. PLL sites are the NES port's.

**14 and 7 MHz.** 45 clock edges in the video VHDL became enables on `CLK_28`. On the DE10 the phase of the machine's counter `clk_28_div` against the
7 MHz clock is whatever the start gave, one of four. Here it is fixed: the 7 MHz clock rises where the counter's low bits are 0, which is where upstream evaluates contention.

### The CPU clock

Upstream makes it from LUTs, two flops with asynchronous resets, and either `CLK_i0` (3.5, 7, 14 MHz) or `CLK_28` itself. An Agilex clock network should not be fed that way.
Here the CPU's 59 edges run on the 56 MHz clock with two enables, `ce_cpu_r` and `ce_cpu_f`, one in the clock before each edge upstream's `CLK_CPU` makes. So every CPU edge stays at its time.

- A CPU register and a 28 MHz register that change on the same edge read each other's old value. That is what a DE10 with met hold times does. At 3.5, 7 and 14 MHz the DE10's SDC does not describe
  the skew between the two, so there it is not defined.
- `q0_enable` has a race in upstream's text when `q1` is released on the edge where `CLK_i0` falls. The copy follows the VHDL order: the release comes first.
- `tb/de25/zxn_cpuclk_model.py` walks every reachable state of both forms with every input: 817 states, 1177 edges, no difference. `zxn_cpuclk.sh` runs the two texts themselves, and in
  `zxn_lock.sh` upstream's generator runs beside the enables with the machine's own speed changes and contention.

### The VHDL copies

VHDL has no preprocessor. `tb/de25/zxn_vhdl.py` holds the edits, writes the 16 copies `de25/rtl/*_a5.vhd` and checks that each equals upstream plus those edits.
It counts the edges, so an upstream update with a new one fails the script and not the board. **After an update of upstream: `python3 -I tb/de25/zxn_vhdl.py --write`.**

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link and its picture |
| `MISTER_LW_PAD` | the two pads, by the lightweight bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the OSD, by the mailbox |

Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_LW_KBM` (keyboard and mouse stay on the serial link), `MISTER_OCRAM_FIO` (Main writes tapes straight into DDR and the core loads nothing else),
`MISTER_OCRAM_SECTOR_SLOT` (both disk images are written, and that lane only reads), `MISTER_DE25_DDRAM2` (a tape reader needs no private bank), `MISTER_DE25_DDRAM_LL` (`ddram.sv` takes data only
while BUSY is low, which that port does not promise), `MISTER_FB` (no frame buffer), `MISTER_DUAL_SDRAM` (it stops the build).

## Memory plan

| Memory | Where |
|---|---|
| 2 MB of Next RAM | SDRAM, bank 0 of the first chip, as on the DE10 |
| Tape images | HPS DDR at 0x30000000 through the framework's port. The player reads 8 bytes at a time with tens of microseconds between, so this board's longer latency does not matter |
| Banks 5 and 7, palettes, copper, sprites, UART, boot ROM | M20K |
| Sprite attributes and line buffers, the tilemap buffer, UART transmit FIFOs (asynchronous reads) | MLAB, about 57 |

### SDRAM

`de25/rtl/sdram_a5.sv` replaces `rtl/mister/sdram.sv`, which is untouched. At 112 MHz the DE10's text runs this chip outside its limits: CAS latency 2 at 8.93 ns (10 needed), tRCD 17.86 ns (18), refresh 71.4 ns (80).
It also starts the chip without a refresh. The chip figures are those other ports recorded from the sheet; the sheet was not read again.

E is the 112 MHz edge that takes a request:

| Edge | DE10 | DE25 |
|---|---|---|
| E | request into registers | the same, and ACTIVE into the pins |
| E+1 | ACTIVE | |
| E+3 | READ or WRITE, CL2 | READ or WRITE, CL3 (tRCD 26.8 ns) |
| E+7 | data out, WAIT falls | first word in `data_reg` and from there straight out, WAIT falls |
| E+8 | next request | next request (tRC 71.4 ns, tRAS 44.6 ns) |

Without a refresh in the way, WAIT falls and Layer 2's byte comes in the DE10's clock.

- **Refresh** needs 9 clocks (80.4 ns), one more than the DE10's. It starts on odd clocks only, those between two edges of `CLK_56`; where the DE10 would start on the even clock after, it starts one clock early.
  A request changes on an even clock and is first seen on an odd one, so it can meet the ninth clock and be taken one clock later than on the DE10. WAIT then also falls one clock later,
  but the CPU and the DMA read WAIT on even clocks only. Without this rule the model shows up to 0.36 % more CPU time and late Layer 2 bytes.
- **Layer 2 has no clock to spare** in the worst case: a refresh, then a CPU access taken at 0, Layer 2 at 8, its byte good from the edge at 16, used at 16. The DE10's text has none either.
  **Nothing may add a register between `sdram_a5.sv` and Layer 2's use of `RAM_B_DO`.**
- **The one case that is not the DE10's to the clock: the DMA at 28 MHz while Layer 2 reads along columns (320x256, 640x256).** The slots are then back to back, a refresh can end a clock late just as a
  Layer 2 request comes, and the DMA waits one slot more. In the RTL bench the DMA falls up to **8 bus cycles behind the DE10's and stays there**: 1 to 8 after 4,000 cycles, 8 after 60,000 and 8 after 150,000
  (three seeds, DMA cycles of 2 and 3 clocks). It is a fixed lag of about a microsecond, not a lower rate; no byte is wrong or late. It cannot be hidden: the DE10's refresh is 71.4 ns and this chip
  needs 80. Holding the refresh back was tried in the hand model: it moved more cycles, in the Z80's cases too, so it was not taken. **For the owner to accept.**
  There a refresh also waits, up to 17.9 us in the bench; the average stays under 6.3 us (7.8 needed).
- **A line that is not full**: the second word arrives a clock into the next slot, so a Layer 2 hit waits while `b_dir` or `b_fill` is set.
- **A request in the clock where WAIT falls** is kept. The DE10's text loses it (`rtl/mister/sdram.sv`, WAIT is cleared after it is set).
- **Address**: the row is `ADDR[12:2]`, bits that come straight from the CPU; the bits behind the MMU are in the column, three clocks later. Nothing else reads the SDRAM, so the order is free.
- **Start-up**: 208 us of NOP, PRECHARGE ALL, 8 refreshes, mode 0x231, in 9-clock steps. `ready` holds the core's reset.
- **Phase**: 6000 ps, as Minimig's port, which runs CL3 at 113.5 and 114.5 MHz on the board. The computed window is about 1.4 to 7.4 ns, so 6000 is in its upper half: sweep 3000 to 7000 on the board.
  `zxn_sdram.sh sweep` accepts 4000 to 8000 with 2.0 ns of clock path and 1.0 ns of input path, 2000 to 7000 with 3.3 and 1.5, 0 to 5000 with 4.5 and 2.5. So 6000 fails if the board's paths are as long as the last pair.

`tb/de25/zxn_sdram_model.py` runs both controllers clock by clock, each with a master of its own: the Z80 (fetch, read, write, idle), or the DMA from memory to memory in bus cycles of 2, 3 and 4 clocks. Four speeds, Layer 2 off,
along lines and along columns: 48 cases. Every byte is right, no Layer 2 byte is late, and every bus cycle ends in the DE10's clock except in the DMA case above. With the Z80 a refresh comes at most 562 clocks (5.0 us) after the last.
Two planted faults are found. Not in it: the DMA to or from an I/O port, and its prescaler. It is a transcription by hand; `zxn_sdram.sh` runs the RTL on a chip model with pins.

### Block RAM

`de25/rtl/bram_a5.vhd` has the entity names of `rtl/mister/bram.vhd`, on the framework's `ram_a5.sv`.

- `dpram2` reads on both ports with two clocks, a form M20K does not have. It is two copies with one writer. Port A answers its own write with the new data, as altsyncram does, through a register beside the RAM.
- `tdpram` (UART) has both ports on one clock in this core, so it is `a5_tdp`.
- The asynchronous reads are `zxn_mlab_a5.sv`, the text of the SNES port's MLAB module, which has been built.

## Timing constraints

`ZXNext.sdc` is not used (`de25/sdc_disposition`). Its clocks `CLK_i0` and `CLK_CPU` no longer exist. `ZXNext_DE25.sdc` creates no clock; it cuts the first flop of `locked` and of `RESET` and nothing else.

**To and from the SDRAM controller there is no multicycle, on purpose.** Upstream allows two clocks from the CPU to it and back. Both paths have one clock in fact: a 28 MHz write raises its request two 112 MHz clocks before the CPU samples WAIT, and the controller
must see it on the first. So Quartus never checked them on the DE10. Here it does: 8.93 ns through the MMU to the request and WAIT, the hardest paths of the port. If they do not close:

1. ACTIVE a clock later (E+1, READ still at E+3). The core sees no difference, but tRCD is then 0.14 ns under the sheet.
2. Hold the CPU by a "request seen, not done" term in `CPU_WAIT` and take the request a clock later. Not modelled: model it first.

**Inside the CPU's part, most failures of a first report would be false.** The CPU runs on 56 MHz with enables, so Quartus asks 17.86 ns of paths that have 35.7. What really holds:

| From | To | Clocks of 56 MHz | In `ZXNext_DE25.sdc` |
|---|---|---|---|
| `ce_cpu_r` registers | `ce_cpu_r` registers | 2 | on for the Z80N (`cpu_mod/z80n`, all 8 edges take that enable). Not covered: `t80na`'s, the DMA's, the interrupt logic's |
| `ce_cpu_f` registers | `ce_cpu_f` registers | 2 | no; add by name if they fail |
| `ce_cpu_r` | `ce_cpu_f`, and back | **1** at 28 MHz | must stay 1 |
| 28 MHz, rising edge | `ce_cpu_r` registers, and back | 2: the CPU clock rises only with CLK_28 | written for the Z80N, off (`zxn_more`) |
| 28 MHz, falling edge | the same | **1** | must stay 1 |
| anything on a rising edge, through `zxn_clock_contend` | `CLK_i0`, `q0`, `cpu` and all the enabled registers | 2 or more | written, off (`zxn_more`) |
| `CLK_i0`, `q0`, `q1`, `cpu`, `t28`, `t56`, through `ce_cpu_r` and `ce_cpu_f` | every CPU register, about 2,000 | **1** | must stay 1 |

- The contention path is the longest: CPU address, MMU, `mem_contend` or `port_contend`, `o_cpu_contend`, `i0_n`, `q0_n`, `cpu_n`, the enable, its fan-out. It is read only at 3.5 MHz with `clk_28_div(1:0)` = 0, once in 8 clocks.
  Upstream's path ends at the one register `CLK_i0`.
- `zxn_cpuclk_model.py` checks both facts these rest on, in every state: no rising edge of the CPU clock away from one of CLK_28, no contention read in the clock after a CPU edge.
- In the first timing report check that each pattern matched (the file posts a critical warning if not) and that nothing outside the table was relaxed. Then set `zxn_more` to 1 if those paths fail.
- If the enables themselves fail on fan-out, let Quartus duplicate the registers that drive them; do not relax them.

## Changes for Quartus Prime Pro

- 48 names in `ZXNext.sv` and 7 in `ddram.sv` were used above their declaration, among them `hw_reset`, `sdclk`, `sdmosi`, `rgb_*` and the I2C lines. Pro makes undriven nets of those.
- Values at declarations inside `always` blocks (`cnt`, `timeout`, `state`, and four in `rtc.sv`) are applied in every clock by Pro: no hard reset, no tape, no clock chip. They moved to module scope.
- `mouse_scale`'s `case` has a last arm `when others`; `t80n.vhd`'s 9-bit `and x"7"` is written out; `joy_left` and `joy_right` are 12 bits wide at the instance.
- `RESET` passes two flops in the core. The tape input's `reset`, open upstream, is tied to 0.
- `mouse_scale` returned `(others => '0')` from a function whose result has no width: not VHDL, and GHDL refuses it. The copy returns `X"00"`.
- `Z80N_seq_s`, a signal in a package that nothing uses, is gone, and so is `dma_mreq_n_d`, a net nobody drives (it read as 0, for an output left open). Either could have stopped the build at Warning 16788.
- `fifop.vhd` gave -1 to `to_unsigned`, whose argument is a natural; the copy compares with a constant of ones. Only RTS outputs use it.
- `sdpbram_16k_8` (the sprite patterns) has `WEA` as a vector of one bit, as the component in `sprites.vhd`. As a plain bit the two did not match and the RAM could have stayed unbound. The other RAM components match their entities.
- **Left as they are:** expressions as port map actuals (`i_CLK_28_n => not CLK_28`, `RESET_n => not reset`, `a & b`), 28 of them. VHDL-93 does not allow them. The SNES port has the same kind (`SNES.vhd`, `BCDAdder.vhd`), sets no
  VHDL version either, and Pro builds it. `zxn_ghdl.sh` shows that they are the only thing in the 45 files that is not VHDL-93. In the first synthesis check that `i_CLK_28_n` is a plain inverted clock.

## Not on this board

- **The second SD card.** There is no slot, so an unmounted drive C reads as "no card", and **the machine needs a mounted `boot.vhd`**. The core's text for the slot is untouched.
- Analog video and the user port: the shell compiles them out.

## The automatic mount

On the board (2026-12-25, one normal load of e5df878) the core stayed at "Error initializing SD card!" although Main mounts `boot.vhd` by itself. The same file mounted from an MGL two seconds after the start boots, and the DE10's release boots with the automatic mount.

**What happened, by simulation.** `ZXNext.sv` clears `vsd_sel0`, the "there is a card" bit, for as long as `RESET` is high, and a mount is one pulse. A mount that falls into the start-up reset is forgotten for good. The text is upstream's and does the same on the DE10; the shell around it differed:

| | DE10 | DE25, framework dddef12 | DE25, framework 9bb2334 |
|---|---|---|---|
| start-up `RESET` | 20 ms (2,000,000 clocks at 100 MHz) | 40 ms (2,000,000 clocks at 50 MHz) | the same 40 ms |
| counted from | the configuration | the release of the fabric (`FABRIC_CTRL`) | the same |
| Main's first word | after the bridges are back | as soon as `SHELL_STAT.released` reads 1, which was at once | as before, but `released` rises after the 40 ms |

`hps_io` is not in reset and answers all that time, so Main could not see that the core was still held. The boot ROM asks for the card for about 4 s (16 tries of CMD0, 0.26 s each at 3.5 MHz) and then stops, so a late mount works and a lost one never does.

**The fix is the framework's** (Template_MiSTer 9bb2334, imported here alone): `SHELL_STAT.released` rises only when the start-up hold has ended. Main already waits for that bit, up to 100 ms, so the core's text stays upstream's. A core load takes 40 ms longer.

`zxn_mount.sh` shows it with the real `ZXNext.sv`, `hps_io.sv` and `sd_card.sv` and both shells' own reset text. The DE25's host waits for `released`, as Main does, and mounts 2.1 to 40.1 ms later: always a card.
With `released` as it was, the same host loses the card up to 39.9 ms, and a soft reset does not bring it back. A host that does not wait for `released` still loses it.

**On the board (2026-12-25),** plain loads, no remembered image: e5df878 (framework dddef12) stops at "Error initializing SD card!" (one load); 660b0d3 (with 9bb2334) boots from `boot.vhd` in 3 of 3 loads.
**Not measured:** the moment Main's mount arrives. That it fell into the 40 ms is concluded from Main's text, which waits for nothing after `released`, from the simulation and from these loads.

## Needs framework

The core's text for each is unchanged, so only the framework has to move.

| Item | Seam | Until then |
|---|---|---|
| UART lane, with RTS (the ESP's reset) | `UART_RXD`, `UART_TXD`, `UART_RTS` | no Wi-Fi |
| A writable multi-block disk lane | the `sd_*` ports of `hps_io` | disks work over the serial link: about 0.7 ms for 512 bytes against 0.15 ms on the DE10 (computed) |

The disk rate is the one place where this board can be slower than the DE10 in a way a user may notice: loading takes longer, and a program that streams from the card may stutter. The CPU itself waits only during a sector write.
`ltc2308_tape` counts the input as active for a second or two after any change, and it then replaces the tape file. Check that an open input stays quiet.

## Size (EST, nothing was fitted; there is no DE10 fit report either)

| | DE25 | Of | |
|---|---|---|---|
| ALMs | core 9,000-13,000 + shell 11,700-13,200 = 20,700-26,200 | 46,800 | 44-56 % |
| M20K | about 110-140 | 358 | 31-39 % |
| DSP | about 36, 35 of them the shell's | 188 | 19 % |

A first fit under about 18,000 ALMs means logic was swept away; one over 32,000 means a RAM became registers.

## Checks run

2026-12-25, after the import of 9bb2334 alone: port-check, lint-a5 `--strict`, static.sh and `zxn_mount.sh` and `zxn_elab.sh` pass. The other benches were not repeated: no file they read changed but comments.

2026-12-25, after the import of dddef12: the text checks, port-check, lint-a5 and static.sh (17918 checks) pass. Run again in this tree and passed: `zxn_elab.sh` and its `F`, `zxn_ghdl.sh`, `zxn_ram.sh`, `zxn_cpuclk.sh`, `zxn_sdram.sh`, `shared.sh S` and `zxn_lock.sh` (seeds 1 to 8, 40 million steps each). Not repeated: the 200 million step runs, `zxn_lock.sh F` and the SDRAM `sweep`, whose files did not change.

2026-12-24, on this branch's last text. Those marked * ran in a scratch copy with the framework's fixes, which came with dddef12: C21 (`sys/sd_card.sv` and the shared video files) and C22 (`sys/ltc2308.sv`, the shell's ADC pins).
Where the simulators ran, the boot ROM's bytes were replaced by others.

| Command | Result |
|---|---|
| `sh tb/de25/zxn_lock.sh "1 .. 16" 200` | pass: 16 seeds of 200 million steps (3.6 s of machine time each, all four CPU speeds, 176 to 213 frames), every output equal |
| `sh tb/de25/zxn_lock.sh F` | 11 planted faults, each seen: 7 and 14 MHz phases, CPU enables, DMA, IM 2, SPI, sprites, ULA, CPU data, the banks' bypass |
| `sh tb/de25/zxn_sdram.sh` | pass, 60 runs, 10 planted faults caught by their own message; the DE10's text fails the strict chip at tRCD |
| `sh tb/de25/zxn_sdram.sh sweep` | the phases are under "SDRAM" |
| `sh tb/de25/zxn_elab.sh` * | pass: Verilator, slang and yosys on `de25_top` and `emu` with the VHDL's netlists. No undriven, implicit or doubly driven net, latch, loop, open input or cut width of the core without a line and a reason in `zxn_elab.allow` |
| `sh tb/de25/zxn_elab.sh F` * | 10 planted faults, each named |
| `sh tb/de25/zxn_ghdl.sh` | pass, 45 files, 2 entities, 28 port map expressions |
| `sh tb/de25/zxn_mount.sh` | pass, 20 runs with 9bb2334: the automatic mount on both boards, and with `released` as it was before |
| `sh tb/de25/zxn_cpuclk.sh`, `sh tb/de25/zxn_ram.sh` | pass, each with its planted fault caught |
| `sh tb/de25/shared.sh S` * | pass: the framework's `sd_card`, with `WIDE=1` too (its version of the script and bench) |
| `python3 -I de25/tools/port-check.py --pre ZXNext_DE25` | passed, 0 findings; also with the framework's newer version of the tool |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | pass with dddef12, also `--strict` alone with Altera's baseline in place |
| `sh tb/de25/static.sh` | pass, 10712 checks |
| `python3 -I tb/de25/zxn_src.py`, `python3 -I tb/de25/zxn_vhdl.py` | pass: upstream's text byte for byte; 16 copies, 59 CPU and 45 pixel edges |
| `python3 -I tb/de25/zxn_cpuclk_model.py`, `python3 -I tb/de25/zxn_sdram_model.py` | pass |

**What the lockstep is.** `zxnext_top` twice: upstream's VHDL with `CLK_7`, `CLK_14` and `CLK_CPU`, and the copies with their enables and RAMs. Both run a random program of ours that uses the CPU at its four speeds, DMA, copper,
sprites, tilemap, Layer 2, LoRes, palettes, AY, DACs, ULAplus, UART, SPI, I2C, CTC and interrupts, with keyboard, mouse and joystick input, in four machine timings at 50 and 60 Hz. All 24 outputs are compared after every edge of 56 MHz, the CPU clock too, and both memories at the end.
Upstream's clocks rise with `CLK_28` there, as with met hold times. Every RAM of this port answers wrong data where the device promises nothing. SDRAM is a model with the controller's timing.
Two faults the bench did not see were replaced: the IM mode register and the SPI's read register, each half a CPU clock off.

**Not run:** the board test plan, but for three normal loads with the automatic mount. `tb/de25/de10_same.sh` needs the Template's history and is the Template's check; the files of `sys/`, `sys/de25/` and `de25/tools/` it covers equal 9bb2334's.
**No bench covers** the tape player with `ddram.sv` (its text is upstream's; it takes data only while BUSY is low, and `ddr_axi4.sv` raises BUSY only for a full FIFO, an open write burst or a reset, none of which this client meets
with a read open, short of a warm reboot), the clock chip, `hps_io`, and two disks on `sd_card` inside the core.

## Owed after the first build

After the first synthesis and fit, read:

1. The undriven and implicit net report, and any combinational loop in the MMU, DivMMC and automap logic.
2. The RAM report: about 57 MLABs, no RAM as registers, and the contents of `keyjoy_sdpram_64_6.mif` and the boot ROM.
3. The paths between `outclk_1` and `outclk_2`, and the table under "Timing constraints": which exceptions matched, and the enables' fan-out.
4. The I/O register columns of the SDRAM pins, and that the start-up registers of `sdram_a5.sv` keep their power-up values.

## Risks

1. The one-clock paths between the CPU and the SDRAM controller, then the CPU's two enables with their fan-out and the contention path into them.
2. The simulations know no delays inside the FPGA: the one-clock paths above are Quartus's to prove.
3. The SDRAM clock's phase is taken from another core.
4. C21 with `WIDE=1` has not run on a board. A fault there could damage a disk image: test on a copy.
5. The disk rate over the serial link.
6. The DMA at 28 MHz with a 320x256 or 640x256 Layer 2: up to 8 bus cycles behind the DE10 ("SDRAM").

## Framework requests

- Done in 9bb2334: `SHELL_STAT.released` only after the start-up hold ("The automatic mount").
- `sd_card` with `WIDE=1` proven on a board; the UART lane with RTS (its kernel part is not merged); a writable disk lane.
- A two-clock RAM form whose port A also reads (`dpram2` here).
- `sd_card` steps its LBA after the acknowledge and asks again a clock later. The lanes must take the LBA with the request.
- Done in 7e0db53: a command waits for the end of an answer still under way (`docs/DE25.md`, site T). Before it, a command soon after CMD18 and CMD12 could take the old answer's data, on the serial link too.

## Upstream bugs (nothing was reported)

- `ZXNext.sv`: `if (joy_0[10] && joy_0[10])`. Start alone opens the debug menu; the comment says Start and Y. Left as it is.
- `ZXNext.sdc`: two clocks on paths that have one (above).
- `rtl/mister/sdram.sv`: a request in the clock where WAIT falls is lost; no refresh in the start-up; three chip limits broken. All fixed in the DE25's file.

## Board test plan

1. SDRAM: a phase sweep, 3000 to 7000 ps, with a tester around this controller. Then ten minutes idle and a memory check.
2. Boot NextZXOS from `boot.vhd` at 50 and 60 Hz. Ten normal loads with the automatic mount, no MGL. Then with no image: the machine must say there is no card.
3. All four CPU speeds by F8 while a program runs. Contention and timing tests on 48K, 128K, +3 and Pentagon against a DE10.
4. Layer 2 at 256x192, 320x256 and 640x256 with the CPU and DMA at 28 MHz: no wrong pixels. Sprites with collision and overtime flags; tilemap; copper.
5. Sound: three AY chips, DACs, beeper. Compare pitch with a DE10.
6. Tapes: TZX and CSW, at each speed, with restart and pause.
7. Disks C and D: write, read back, compare on a PC, **on copies**. Time a large load against a DE10. Hard reset on mount.
8. Clock, keyboard, mouse with wheel, both pads, F1 and F4 resets, 1080p crop and integer scaling.

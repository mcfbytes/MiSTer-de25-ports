# Mattel Aquarius on the DE25-Nano: port notes

Status: ported, elaborated and simulated, **built (0576f03: 15,455 ALMs, setup slack +0.163 ns), starts on a board**. What ran, and with what
result, is under "Checks". The base is upstream's 78a8a44 (release 20260603). The framework is the
Template's `de25-framework` branch at dddef12 (first 152b982), each import in one commit of its own.

Outside `sys/`, the DE10-Nano text is upstream's. Verilog changes are under `` `ifdef MISTER_DE25 ``. VHDL has no preprocessor, so its
changes are copies in `de25/rtl/` that only the DE25 build lists. `tb/de25/aquarius_src.sh` proves both. Line numbers below are upstream's.

## The DE10-Nano build

The DE10 project is `Aquarius.qsf`, revision `Aquarius`. It sets no macro and no VHDL version and lists no SDC, nor does `files.qip`, so
there is nothing to carry over.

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

The other 10 (`audio_out.sv`, `ddr_svc.sv`, `gamma_corr.sv`, `hq2x.sv`, `iir_filter.v`, `mt32pi.sv`, `osd.v`, `scandoubler.v`,
`sysmem.sv`, `video_mixer.sv`) change under the framework's macros. **Treat a DE10 release from this branch as a `sys` update and test it as one.**

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys` and `CLK_VIDEO`: everything | 50 MHz x 63 / 55 = 57.272727 MHz | the same ratio | 0 ppm |

- The VCO is 3150 MHz, near the top of the range. If the IP generator refuses it, M 126, N 5, C 22 is the same ratio from 1260 MHz.
- The reference is the 50 MHz board clock (BF23), never the trimmable V16 input. No reconfiguration: the core has one video standard.
- PLL sites are the ones NES was fitted with; `pll_ddr` is at `IOPLL_X121_Y6_N846`, not at the Template's site.
- Everything runs on `clk_sys` by enables, **made on its falling edge** (`Aquarius.sv:102`, `rtl/video.v:24`). From an enable to a register
  is half a period, 8.73 ns; `ce_3m5` reaches the whole CPU. Keep that edge: it is the DE10's order of events.
- During a fast tape load `ce_3m5` is high on every clock, so the CPU runs at 57.27 MHz. No multicycle exception is allowed.

| Enable | Rate |
|---|---|
| `ce_3m5` | 3.579545 MHz, the CPU; x2, x4, x8; every clock while a tape loads fast |
| `ce_1m7` | 1.789773 MHz, the sound chip |
| `ce_3k33` | 3332.13 Hz, the tape; 53,326.6 Hz in a fast load |
| `ce_7mp`, `ce_7mn` | 7.159091 MHz, half a pixel apart: 458 x 262, 15,631.2 Hz, 59.661 Hz |

## Memory

No SDRAM, no DDR, no saves: neither memory's timing matters, and there is no SDRAM controller to test against a chip model. The unused SDRAM pins
are driven to idle levels (chip 0 deselected, CKE low). Upstream floats them, which this board's shell must not see.

| RAM | Where | Size | M20K (estimate) |
|---|---|---|---|
| main memory and cartridge | `main_ram` | 64K x 8 | 32 |
| tape | `tape_ram` | 64K x 8 | 32 |
| screen: characters, colours | `video_data`, `video_color` | 2 x 1K x 8 | 2 |
| BASIC, character shapes | `main_rom`, `char_rom` | 8K x 8, 2K x 8 | 5 |

- **`gen_dpram`** was an `altsyncram` in `BIDIR_DUAL_PORT`, which this family refuses. `de25/rtl/gen_dpram_a5.sv` has the same name, parameters and
  ports on the framework's `a5_tdp`. **The port enables stay outside the array.** A true dual-port RAM with a live enable is not inferred: 64K x 8
  would become registers and not fit. `ram_a5.vhd` is not listed; nothing uses it.
- Trace of the hold register. On a clock with the enable high the array takes the address, and `was_b` rises: `q_b` is the array's word one clock after
  the address, as on the DE10. On the first clock with the enable low, `hold_b` takes that word and `was_b` falls: `q_b` does not change,
  whatever the array reads next. A write needs its port's enable, as on the DE10.
- A SystemVerilog module has no VHDL port defaults. **An enable left open would be an undriven net and a dead RAM.** All four instances tie every
  input, and `aquarius_src.sh` fails on an open one.
- All instances tie both clocks to `clk_sys`, so using `clock_a` for both ports changes nothing.
- **One port reading what the other writes** is undefined on both boards. Only the screen RAMs can do it. A CPU write lands on phase 0 of the 8 clocks of a pixel
  (phases 0 and 4 at x4), and the picture uses the words read on phase 2 (character) and phase 7 (colour), so it never meets one. At x8 and in a fast tape load a write
  can land on phase 2 and spoil one character row for one field, on the DE10 too. `aquarius_lock.sh` gives a wrong word at every meeting
  of a write and a read: 86 to 451 meetings a run, none on a word the picture uses and no change at x1, x2 and x4; at x8 the picture changes (without a tape).
- The contents start at 0, as upstream's setting says. This is expected of the M20K, not stated in the text; BASIC clears what it uses.

## Host links

| Macro | Why |
|---|---|
| `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board's floor: the link, the picture, `vsync_adjust=2` |
| `MISTER_LW_PAD` | the two pads |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the OSD's rows over the mailbox |

- `MISTER_OCRAM_FIO` is left out: a cartridge is 16 KB and a tape at most 64 KB, and the serial link is quick enough. If it is ever set, set `MISTER_OCRAM_FIO_GAP=5`.
  No wait is needed, the RAMs take a byte on every clock. The tape's length is `ioctl_addr` after the download; `hps_io` keeps it on both paths.
- `MISTER_LW_EVT` and `MISTER_LW_KBM` are left out: no host uses the first, and the second waits for a first core to prove it. The keyboard is on the serial link.
- Nothing the board lacks has to be hidden. The core never offered a real cassette input, so the board's ADC does not matter. "Scandoubler Fx" also works on HDMI.

## What was changed for Quartus Prime Pro

| Where | Change | Why |
|---|---|---|
| `Aquarius.sv` | 24 names declared at the top, eight of them the whole picture, connected through `.*` | used before their declaration: Pro would make undriven 1-bit nets of them (16746, 16788) |
| `rtl/video.v`, `rtl/ym2149.sv` | `hc`, `vc`; `ymreg`, `dout` moved up | the same |
| `rtl/tape.v` | `state` at module scope | its initial value is inside the `always` block: Pro applies it on every clock (16754) and no tape would load |
| `Aquarius.sv` | every input of the RAMs and the CPU tied; `1'b0` for wide zeros | open inputs, port widths |
| `Aquarius.sv` | one of two identical SD pin lines left out | two drivers |
| `Pla1_a5.vhd` | a port `CE`; the process runs on `clk_sys` | the DE10 clocks it with `clk_sys & ce_3m5` (:223), below |
| `PS2_to_matrix_a5.vhd` | `(5 downto 0 => addr(n))` for `(std_logic_vector(5 downto 0)'range => addr(n))` | an attribute of a sliced type is not legal VHDL; Quartus 17 takes it |
| `Pla1_a5.vhd`, `PS2_to_matrix_a5.vhd` | `rising_edge` for `wait until (clk = '1')` | the plain form |
| `main_rom_a5.vhd`, `char_rom_a5.vhd` | the table is a `constant` | it was a signal with an initial value and no driver. If Pro read it as undriven, the ROM would be empty without an error |
| `T80_a5.vhd`, `T80s_a5.vhd` | the Astrocade port's copies (6a1d16a) with this core's script named in the first line: four `entity work.X`, and line 614 with `"000000111"` for `x"7"` | 4 bits ANDed with 9 (13825) |

`ALLOW_POWER_UP_DONT_CARE` is off (the DE10 project has it on). No register needs a start value other than 0, read register by register.

**`Pla1`'s clock.** `ce_3m5` changes only on the falling edge, so `clk_sys & ce_3m5` rises exactly once for each rising edge of `clk_sys` that finds `ce_3m5` high, also
when it stays high. Every input of the process comes from `clk_sys` registers and is taken at that same edge. So the clock enable loads the same values at the same
edges. The reset is inside the enable because the stopped clock did not reset either.

## Size (estimate)

No fit report of the DE10 build was found. ALMs: 11.7K to 13.2K for the shell, 2K to 3K for the core (CPU about 1.1K; mixer and HQ2x; sound, keyboard,
glue): **13.7K to 16.2K of 46,800**. M20K: 71 for the six memories and 5 to 8 for the mixer's lines, **122 to 129 of 358** in all. DSP: about 35 of 188, the shell's.

**A first fit near the bare shell's size, or without `emu|T80s`, means logic was swept**: read the undriven-net report first.

## Checks

2026-12-25, after the import of dddef12: the text checks, port-check, lint-a5 and static.sh (17918 checks) pass. Run again and passed: `aquarius_top.sh` and its `F`, `aquarius_ram.sh`, `aquarius_pla1.sh`, `aquarius_core.sh` (all three arms, with the real ROM) and `aquarius_lock.sh 1` with its planted faults. The rest below is from 2026-12-24.

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre Aquarius_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict` (with the vendor baseline in place) | passed; its 29 listed lines are framework files and the checks that need a fit |
| `sh tb/de25/static.sh` | passed, 12,632 checks |
| `tb/de25/aquarius_src.sh` | passed, 31 checks: the DE10 text, the six VHDL copies, names above their use, drivers, open inputs, the file list, and that the three Verilog benches list every module they use. It caught each of 30 planted faults |
| Minimig's `fwdref_scan.py` on the core's seven Verilog files | 0 forward references with `MISTER_DE25`, 28 without |
| `tb/de25/aquarius_top.sh` | passed: `de25_top` elaborates with this project's macros and files. No implicit, undriven, doubly driven or cut net and no name used above its declaration in the core; the 54 allowed kinds of message have a reason each in `aquarius_top.allow` |
| `tb/de25/aquarius_top.sh F` | passed: 12 planted faults, each named by the check that should name it |
| `tb/de25/aquarius_ram.sh` | passed: `gen_dpram_a5` against a model of altsyncram, 1K x 8 and 64K x 8, 200,000 clocks each; the planted fault is seen |
| `tb/de25/aquarius_pla1.sh` | passed: `Pla1_a5.vhd` against upstream's unedited `Pla1.vhd` on the gated clock, five speeds; the planted fault is seen |
| `tb/de25/aquarius_core.sh` | passed with the machine's own ROM: 21 checks from the start screen to BASIC, all 64,000 pixels, a key, two tapes, a cartridge; both planted faults are seen |
| `tb/de25/aquarius_lock.sh` | passed: upstream's DE10 text and the DE25 text agree on every output and on the CPU's bus for 16 million clocks at each of the four CPU speeds, seeds 1, 2, 3 and 5; six planted faults are seen at every speed (seed 1) |
| SDRAM controller against a chip model | does not apply: the core has no SDRAM |
| `tb/de25/de10_same.sh` | does not apply in this repository: it compares with a Template commit. `aquarius_src.sh` compares the core's own text |
| Quartus Prime Pro, a board | Quartus and the board: see the status at the top; anything else named here: not run |

All of them are run from the repository's root with GHDL, Verilator 5, Icarus and yosys with slang on `PATH`. `aquarius_core.sh` needs about 2 minutes, `aquarius_lock.sh` with its
faults 20 minutes; the others less than a minute, `aquarius_top.sh F` three.

What the lockstep does and does not cover: it runs `emu` whole, upstream's DE10 text beside the DE25 text, on a random Z80 program of our own, and compares every output and the CPU's bus on both
clock edges. The T80 and `PS2_to_matrix` are the DE25 copies on both sides, because GHDL does not read upstream's; for those two `aquarius_src.sh` compares the text. The framework's `sys/` is
read with `MISTER_DE25` on both sides. Loading a program with `CLOAD` is a board test.

## Owed

Owed before a release, not before a build: Quartus 17.0.2's truth table of `rtl/T80/T80.vhd:614`. It is expected to be `ioq and "000000111"`. It affects
one flag of the block I/O instructions, and every core with this T80 text.

After the first synthesis, read:
- `Aquarius_DE25.fwdref.txt` and the messages: no 16788 and no 16754 in a file of the core.
- the RAM summary: six memories under `emu`, 1,146,880 bits, none in registers, and **the contents of `main_rom` and `char_rom` present**.
- `emu|T80s` in the hierarchy, with a believable size.
- the PLL's report: "Able to implement PLL with user settings", 63/55 or an equal ratio.
- the timing of `clk_sys`, falling to rising edge.

## Risks

1. **The VHDL copies and `gen_dpram_a5.sv` have been read by GHDL, Verilator and slang, not by Quartus Prime Pro.** Sign: an analysis error in the first minutes, or RAM built from registers.
2. **The half-period enable paths** (8.73 ns, `ce_3m5` to the CPU and the RAMs' write enables). Answer if they fail: make the same enables half a clock earlier on
   the rising edge, and prove them identical in a bench.
3. **The T80 has not been through Quartus Prime Pro in a port of this series.** A fault found there is shared with every Z80 core.
4. The PLL's VCO of 3150 MHz. Answer: the second counter set above.

## Framework

- **Fixes that touch this core**, being made in the framework, not here: `vsync_adjust=2` before it is in phase (C8), refused video modes and the HDMI chip's
  picture settings (C10, C11), the build script's reports (C1 to C6, C17 to C19: read the timing, SDC and IP messages by hand until then), the inverted LEDs (C23).
- **Needs from the framework:** nothing. The core has no serial port, disks, extra clock rates, SD card or tape input.
- **Request:** a `dpram` with port enables that hold their data, in `ram_a5`. `gen_dpram_a5.sv` is written so that it can be taken as it is.

## Upstream observations (nobody was contacted)

The same on both boards; nothing was changed for them.

1. A `.BIN` always loads from C000 (`Aquarius.sv:207`), but the ROM starts a cartridge at E010. An 8 KB file would then sit at C000 to DFFF and not start; a 16 KB image is needed.
2. A second tape loaded without a reset sends its first byte from the old address: `addr` is cleared on `loaded` and the byte is taken on the next clock, before the RAM has answered
   (`rtl/tape.v:24-39`). It is a leading sync byte, so probably harmless.
3. `rtl/ym2149.sv:190` reads `ymreg[7][i]` with `i` from 1 to 3, where the tone-disable bits are 0 to 2.
4. `rtl/tape.v:19` and `Aquarius.sv:32,35`: the initial value inside an `always` block, and the SD pins assigned twice. Quartus 17 accepts both.

## Board test plan

1. The start screen: colours, position, text. RETURN, then `PRINT 1+1`; every key, with shift and control.
2. All characters and colours: `FOR I=32 TO 255:PRINT CHR$(I);:NEXT`, and `POKE` to 13312 and up for the colours. No stray pixels while the screen scrolls.
3. Each RAM size: `PRINT FRE(0)` after a reset, against a DE10-Nano.
4. A 16 KB cartridge (Night Stalker, Astrosmash), then OSD reset: it unloads the cartridge, by design. A second cartridge over the first.
5. `CLOAD` at normal and at fast speed, then a second tape without a reset, then with one.
6. CPU at x2, x4, x8. A tape always loads fast at these, by design.
7. Sound: all three channels, noise and envelopes, against a DE10-Nano recording; the cassette's tones while a tape loads.
8. Both pads with six buttons; the keyboard as a pad (cursor keys, F1 to F6), TAB to change the pad.
9. Every Scandoubler Fx, both aspect ratios, the four Scale settings. `vsync_adjust=2` with the 59.661 Hz picture. An hour without a drop of picture or sound.

An image for the card goes to `_Computer/`.

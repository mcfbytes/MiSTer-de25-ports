# Fairchild Channel F on the DE25-Nano

Status: **ported, built (f00b90e: 13,803 ALMs, setup slack +0.228 ns), starts on a board.** `de25_top` elaborates
with this core's macros, and the console boots in simulation (Verilator, from GHDL's netlist): see "Checks". Sizes are estimates.

Upstream base: `173e094`. Framework: Template_MiSTer `de25-framework` at `152b982`, copied unchanged in one commit. The revision is
`ChannelF_DE25`. Master is ahead of the last release (20250907): its "CPU Fixes" commit changes branch lengths and timing, so a
comparison with a DE10-Nano needs a DE10 image of this same commit.

## Framework update, 2026-12-25

`sys/`, `sys/de25/`, `de25/` and the framework's benches are now `de25-framework` at `dddef12`, in one commit; where these notes name `152b982`, they tell the history.
`hps_io` has a new input there, `save_idle` (DE25 only). It stays open: the host reads "not known" (`docs/DE25.md`, SAVE_STAT). Nothing else of the core changed.
Run again on this framework, with the results the tables below give: `chf_elab.sh`, `chf_boot.sh`, `chf_faults.sh`, `chf_slow.sh`, `chf_de10_same.sh`, `port-check.py --pre` and `lint-a5.sh --strict --allow-missing`.

## What changed

- `channel_f.sv`, all under `MISTER_DE25`: the port list is `sys/emu_ports.vh`; the unused SDRAM is driven to idle levels; `status`,
  `clk_sys` and `pll_locked` are declared before their first use; `CONF_STR` names the LW window; the trailing comma in `hps_io`'s
  port list is gone (not legal SystemVerilog); `pll` has no reconfiguration ports, and the unused `cfg_*` and `reconfig_*` nets are out.
- The six VHDL files are upstream's, byte for byte. `rtl/base/ovo.vhd` is not listed: nothing instantiates it.
- No function of the core is dropped and no OSD option is hidden: none of them concerns an output the board lacks.
- **Outputs the board lacks.** On the DE10-Nano the picture and sound also reach analog VGA, direct video, analog audio, S/PDIF and ALSA.
  The DE25-Nano has HDMI only (docs/DE25.md, de25/README.md). This is a limit of the board and the framework, the same for every core.
- The DE10 revision is `ChannelF` (`ChannelF.qsf`, `files.qip`). It lists no SDC file and sets no macro, so there is nothing to carry over
  (`de25/de10_revision` names it, for the framework's newer `port-check.py`).

**The DE10 text.** With the macro off, `channel_f.sv` is upstream's token for token (`tb/de25/chf_de10_same.sh`). Upstream's `emu` has its own older
port list: `HPS_BUS [48:0]`, 8-bit `VIDEO_ARX`/`VIDEO_ARY`, no `LFB_*`. The framework's `sys/sys_top.v` connects `LFB_*` by name, so this
branch is **not expected to build for the DE10-Nano** (read, not tried). Build DE10 images from upstream's branch with its own `sys/`.
To build both from here, include `sys/emu_ports.vh` on both boards; that is one deliberate change to the DE10 text, left to the owner.

## Clock

| Clock | Use | Wanted | DE10-Nano makes | Here | Against 315/88 MHz | Against the DE10 |
|---|---|---|---|---|---|---|
| `clk_sys` | CPU, video, sound, `hps_io`, `CLK_VIDEO` | 3.579545 MHz | 3.579545 MHz | 50 x 63 / 2 / 440 = 3.579545455 MHz | 0.000 ppm | +0.127 ppm |

- One PLL, one output (`de25/core_mhz`), from BF23 (`CLK_50M`), which nothing trims. `CE_PIXEL` is always 1.
- Line 228 clocks, frame 262 lines: 15.700 kHz and 59.9228 Hz.
- The IP picks its own counters. The next best sets are 35 ppm away, so check after `--ipgen-only` that it took a ratio of 63/880. If not, use
  `de25/core_up` with `63 1 10 4 1 352` in place of `core_mhz` (also 0.000 ppm; docs/DE25_PLL.md lists what a cascade needs).
- C = 440 is inside the limit of 510. No earlier port has an output this slow.
- **PAL.** "Video standard" does nothing on the DE10-Nano: the PLL retune is commented out upstream and `chf_core` never reads `pal`. It does nothing here.
- `locked` is not synchronised. It only reaches the asynchronous clear of `vreset_na` (channel_f.vhd:490-493), a 16-stage shift. At the end of a
  reset only its first stage can change, and 15 stages follow it.

## Memories

SDRAM and DDR are not used, so there is no controller to check, no capture phase and no latency question. `SDRAM_CKE` is 0, `SDRAM_CLK` stands still and
all command lines are 1. The shell selects one of the two chips at any time (`nCS2 = ~nCS`); without a clock neither takes a command.

| RAM | Where | Shape | M20K, estimate | A read during a write to the same address |
|---|---|---|---|---|
| Six PSUs | f8_psu.vhd:79, 431-443 | 1K x 8, one read, one write port | 6 | does not matter: only a download writes, and it holds the CPU in reset |
| Picture | channel_f.vhd:152, 376, 409 | 8K x 2 | 2-4 | old data, as written; one dot of one frame if it ever differed |
| Microcode | f8_cpu.vhd:104 | 2K x 24, constant | 0-3 | none |
| Scratch registers | f8_cpu.vhd:84-93 | 64 x 8 | 0-1, or MLAB | never used, see below |
| Maze and Hangman RAM | channel_f.vhd:114, 309-337 | 2 x 1024 x 1, bit vectors | 0: 2048 registers | - |

All on `clk_sys`, all inferred.

- Scratch registers: `sreg_wr` is set in phase 4 (f8_cpu.vhd, `WHEN 4`), so the RAM is written at the end of phase 5. The operand is taken in phase 3 of a later cycle.
  The read register loads on every clock, so it has the new value several clocks before.
- The two bit vectors cost most of the core's logic. There is room, so they stay as upstream wrote them.

## Host link

| Use | Way |
|---|---|
| Pads (12 digital bits each) | LW window (`MISTER_LW_PAD`) |
| Cartridge, at most 4 KB | OCRAM mailbox (`MISTER_OCRAM_FIO`), default gap of 4 clocks |
| OSD | OCRAM mailbox (`MISTER_OCRAM_OSD`) |
| Status bits | serial link |

- `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`: the board, its link, its picture. `MISTER_DE25_SI5332`: `vsync_adjust=2`. `MISTER_OCRAM`: the mailbox.
- Not set: `MISTER_LW_EVT` (the core raises no status, info, upload or block request), the sector slots (no disk, no save), `MISTER_FB`,
  `MISTER_DE25_DDRAM2`. The DE10 project sets no macro.
- The loader takes a byte in one clock (channel_f.vhd:348-362) and never raises `ioctl_wait`.

**A 3.58 MHz `clk_sys`.** The framework's bench of the register pair (`hps_lw_bridge_a5` and `lw_gp`, `tb/de25/run.sh` arm C) has arms at 2 MHz and
at 12 MHz and up, so this clock lies inside its range. The benches of the pads, the player and the mailbox start at 12 or 20 MHz. For those, and
for the pair as well, this was read crossing by crossing:

- The register pair (sys/de25/lw_gp.sv, `gpo_x`, `gpi_c`), the pads (sys/lw_pad.sv), the mailbox's words and answers (sys/ocram_xing.sv, `rx_fwd`,
  `rx_done`) and the mode words for `pll_pix` (sys_top_de25.sv, `pf_xfer`) all go through `lw_xfer` (sys/lw_cdc.sv). It launches a word only after the last one's
  acknowledge is back, so a slow side makes it slower and nothing else.
- The mailbox's enable link (`lw_fence`, sys/lw_cdc.sv) counts bridge clocks in two places. Ten clocks before IDLE: they start after `clk_sys` has reported rest,
  when nothing is in flight. Four clocks before the level falls: its condition is that no word waits for its answer (`drain` = `!x_out`).
- The player (`lw_link_seq`, sys/lw_lane.sv) and the OSD writer count `clk_sys` clocks only.
- The levels that cross by themselves (`fb_core_lwx`, `vs_fix` into `vs_r`) last far longer than two clocks of 279 ns; an HDMI vsync is over 40 us.
- The limits in the timing files are upper bounds on delay (8 ns), not a function of the period.
- Speed: 6 clocks a byte, so a 4 KB cartridge takes about 7 ms. An OSD row is well under 1 ms.

All of them have since run at this clock in the framework's benches (`tb/de25/chf_slow.sh`), see "Checks".

## Quartus Prime Pro: what to look at

| Point | State |
|---|---|
| `--pragma synthesis_off` around the log writer (channel_f.vhd:496-553) | Pro 26.3's synthesis report has a setting "Ignore translate_off and synthesis_off directives", Off by default, so it knows the word. If it still reads the process, it stops with an error (a file, `wait`). Fix: `sed '/^--pragma synthesis_off/,/^--pragma synthesis_on/d' rtl/chf/channel_f.vhd > de25/rtl/channel_f_a5.vhd`, and list that file |
| System ROMs | GHDL's netlist has them whole (`chf_elab.sh`); Pro must do the same. Their bytes reach the RAM through a VHDL generic (`ROM`, channel_f.vhd:197, 213; f8_psu.vhd:79). **If they are lost the console is dead and no message says so**: check the report, below |
| `case` without `others` | two, both complete: `aluop` (21 of 21 operations), `To_String` (9 of 9 `std_logic` values, never called) |
| `and`/`or` of unequal widths, negative integers in a `natural`, `std_logic` generics set from Verilog | none |
| Initial values inside `always`, Cyclone V blocks, `ramstyle` | none in the files listed |
| Registers without a reset | they start at 0 (`ALLOW_POWER_UP_DONT_CARE OFF`); the PSU timers are never reset, as upstream |
| `VHDL_INPUT_VERSION` | not set, as on the DE10. Do not set VHDL-2008: base_pack.vhd has its own `To_String` |

## Size (estimate; no DE10 fit report was available)

| | Core | With the shell | Of | |
|---|---|---|---|---|
| ALMs | 3,000-4,500 | 14,700-17,700 | 46,800 | 31-38 % |
| M20K | 8-14 | 55-75 | 358 | 15-21 % |
| DSP | 0 | about 35 | 188 | 19 % |

The shell is counted at 11,700 to 13,200 ALMs, from the fits of earlier ports. Timing inside the core is not a concern: the period is 279 ns.

## Checks

**Run** (2026-12-24), all pass:

| Check | Result |
|---|---|
| `python3 de25/tools/port-check.py --pre ChannelF_DE25` | 0 findings |
| `de25/tools/lint-a5.sh --strict` | PASS (30 listed, all the framework's) |
| `tb/de25/static.sh` | 12632 checks, 0 failures |
| `tb/de25/powerup.sh`, `tb/de25/manifest.sh` (Python only) | pass: 11 cases; all negatives refused (its step 2 needs a Quartus output, skipped) |
| `tb/de25/chf_de10_same.sh`: with `MISTER_DE25` off `channel_f.sv` is upstream's token stream, every other upstream file outside `sys/` and `releases/` its bytes (`README.md` and `.gitignore`: text added at the end) | 26 checks, 0 failures; a planted edit in `channel_f.sv` and one in a VHDL file each fail it |
| connections of `hps_io`, `chf_core` and `pll` read by a script | every name exists; the widths match, but for the top bits of `status`, `ioctl_index` and `ioctl_addr` that upstream leaves off too; every `emu` output is driven; no net is used before it is declared |

**Elaboration and simulation** (2026-12-24, GHDL 7.0-dev, Verilator 5.053, yosys with slang, Icarus 12), all pass:

| Check | Result |
|---|---|
| `tb/de25/chf_elab.sh` | PASSED. `de25_top` with the project's macros: no error, no implicit, undriven, multiply driven or truncated net, latch or loop in the core; both system ROMs whole, byte for byte, in one PSU's RAM each |
| `tb/de25/chf_boot.sh` | PASSED. The console from GHDL's netlist: 228 x 262 clocks a frame, the "G?" screen, button 1 starts Hockey; the last byte of a 4 KB and of a 2 KB cartridge is read; past the end of a 2 KB one after a 4 KB one reads 0 |
| `tb/de25/chf_faults.sh` | PASSED: 11 faults planted for the elaboration (mistyped net, clock without a driver, output driven twice, narrow pad bus, wrong port name, a pin missing, a pin empty, a net used before its declaration, a loop, a lost ROM, an undriven VHDL signal) and 3 for the console, each red with its own message |
| `tb/de25/f2h_ocram.sh`, and with `F` | PASS, seeds 1 to 3; 8 mutants, every one red |
| `tb/de25/run.sh C2_50 C2_100 C12_50 C12_100` (the register pair on both sides of this clock) | PASSED, seeds 1 to 3 |
| `tb/de25/chf_slow.sh` (the framework's benches at 3.58 MHz) | PASSED, seeds 1 to 3: `osd` and `fio` (198 and 454 checks, plain and with the delay models), `dl` (51 and 49), `pad` (134,000). |

- Three widths are allowed by name in `chf_elab.sh`: `hps_io`'s outputs `status` (128 bits, 32 used), `ioctl_index` (16, 8 used) and `ioctl_addr` (27, 25 used).
  Upstream leaves the same bits off, and the core has no option or address up there. `hps_io`'s open inputs and early uses are allowed by name too.
- `chf_slow.sh` compiles the framework's benches with their own macros and a half period of 139682 ps. Only their limits in simulated time change, four times as
  long (tb/lw_tb.sv, tb/ocram_tb.sv, tb/fio_tb.sv). `osd` and `fio` are the mailbox, `dl` the download player, `pad` the window.
- Its planted faults, seed 1: `CHF_FAULT=ack` turns `pad` red, `CHF_FAULT=late` turns `osd` and `fio` red. `ack` alone does not: the mailbox also waits for the answer to each word.
- `pad` runs the DE10 bridge (`hps_lw_bridge.sv`) in front of the same window and pads. The DE25 bridge pair is what `run.sh` C tests.

What the tools showed about themselves, no fault of the core and no RTL changed:

- GHDL 7.0-dev stops with an internal error on `arr_uv8(INIT_SL31253)` in a generic map. The script gives it a copy in which the two constants have that type from the
  start, and then compares the bytes with rom_pack.vhd. GHDL 4.1 reads the files as they are; `DE25_GHDL_IMAGE` names a container with it, and that passed too.
- GHDL 7 names a net `\i_cpu.dv`, which yosys' flattening also makes: the script renames it.
- GHDL writes `ce <= '1'` as an `always @*` that reads nothing, so a simulator would keep `ce` at 0; the script rewrites that one assignment.

### Owed

Nothing before the first build. `tb/de25/chf_slow.sh all` (the window with the sector, lane and OSD tiers, which this core does not build) gave no result: two seeds were
stopped after 120 minutes without a verdict. The lost-ROM and `synthesis_off` questions need Quartus: "First build", below.

**Not for this tree:** `tb/de25/all.sh quick` cannot pass here. It runs `top.sh`, which needs `Template.sv`, `rtl/lfsr.v` and `rtl/mycore.v`, and `de10_same.sh`
and `de10_same_faults.sh`, which need the Template's history. Run it in the Template at `152b982`. The framework files here are the same bytes, so a pass
there covers them. The core's own counterparts are `chf_elab.sh`, `chf_faults.sh` and `chf_de10_same.sh`.

There is no SDRAM controller, so no memory model bench is owed.

## First build

1. `de25/tools/fetch-baseline.sh`, then `de25/tools/build.sh --ipgen-only`: read the counters of `de25_pll_core` (above).
2. After synthesis: six 1K x 8 RAMs named `chf_core|i_psu0..5|mem`, `i_psu0` and `i_psu1` with an initial content that is not zero; one 8K x 2 RAM (`vram`).
   A fit below about 13,000 ALMs means that something was swept.
3. Any Warning 16788 in a core file: find out why before adding it to `de25/tools/fwdref16788.allow`.

## Board test plan

1. The clock: Main's video information should show 59.9 Hz and 15.70 kHz. A frame is 16,688 us; `hps_io` measures it with a clock that does not come from the core's PLL.
2. No cartridge, Reset: the "G?" screen. That alone proves both system ROMs. Play Hockey (1) and Tennis (2).
3. A 2 KB cartridge, a 4 KB one, then a 2 KB one after it: the loader masks what is past the last image's end.
4. Maze (Videocart 10) and Hangman (Videocart 18): the two 1 Kbit RAMs, each its own.
5. Both pads: four directions, push, pull, both twists, the four console buttons, and "Swap Joystick".
6. The three tones by ear against a DE10-Nano: 874 Hz, 437 Hz, and 218 Hz gated at 55 Hz.
7. Both aspect ratios; the OSD opened, moved through and closed during play; Reset from the OSD; `vsync_adjust` 0, 1 and 2.
8. Side by side with a DE10-Nano image of the same commit: the length of a two-minute Hockey period.

## Risks

- Nothing known stops the port. Pro may refuse `synthesis_off` (minutes to fix) or lose the ROMs' contents (silent; step 2 of the first build shows it).

## Faults known in the framework at 152b982 that touch this core

They are being fixed centrally, so nothing here works around them.

| Fault | Here |
|---|---|
| C6: a PLL frequency the IP cannot make is replaced without an error | the first check of the first build, above |
| C1, C2, C17, C18: `build.sh` can end well after a timing miss, an unapplied constraint, a wrong HPS IO hash or with an old image | read `sta.rpt` and its critical warnings by hand; do not resume with `--from reports` and trust the exit code |
| C19: a register whose initial value is lost (16754) in a core file is only listed | read the list: the PSU timers have no reset and rely on it |
| C8: `vsync_adjust=2` can tear until it has locked | test 7 of the board plan |
| C10, C11: a refused video mode, and the HDMI chip's picture settings | as for every core |
| C23: the board's LEDs are inverted | "PLL locked" is dark when locked |
| C26, C27: the mailbox when `clk_sys` stops or `pll_ddr` loses lock | the core uses the mailbox; its clock never stops by design |

Not touched: C3 and C20 (no clock of its own), C5 and C13 to C15 (no SDRAM, DDR or disk), C7 and C21 (no `arcade_video`, `screen_rotate`, `video_cleaner` or
`sd_card`), C9 (59.92 Hz is below the limit), C12 (no sector slot), C22 (no tape input), C24 (no serial port).

## Framework requests

- A `tb/run.sh` arm at 3.58 MHz, for the pads, the player and the mailbox, in place of `chf_slow.sh`, and the same rate (139682 ps) in `sys_hp()` of `tb/de25/run.sh`. Other old consoles have clocks this slow.
- `tb/de25/all.sh`: skip `top.sh` and `de10_same*.sh` in a core's tree, where they cannot run.
- One elaboration script for all cores that takes the macros and files from the project and VHDL through GHDL. Each port now writes its own.
- A core-level `de10_same` beside the framework's, for the same reason.

## Upstream (notes only, nothing sent)

- "Video standard, PAL" has no effect.
- The loader ignores address bits 12 and up (channel_f.vhd:352-355), so an image over 4 KB overwrites its own beginning. Kept as it is.
- `channel_f.sv` has a comma after `hps_io`'s last port, and uses `status` and `clk_sys` before their declarations.

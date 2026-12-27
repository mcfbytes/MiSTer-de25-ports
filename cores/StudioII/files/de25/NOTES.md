# RCA Studio II on the DE25-Nano: port notes

Status: **ported, elaborated and simulated, built (997be2b: 17,955 ALMs, setup slack +0.230 ns), starts on a board.**
"Checks" lists what has run. Everything else here comes from reading the source or is an estimate, and says which.

Base: upstream 767d914 (release 20261115). Framework: Template_MiSTer `de25-framework` at dddef12, unchanged.
The revision is `Studio-II_DE25`; the DE10-Nano's is `Studio-II` (`Studio-II.qsf`). With `MISTER_DE25` off, every core file is upstream's token for token (`tb/de25/studio2_text.py`).

## What is different from the DE10-Nano

Nothing in the machines, the menu or the controls. The board has no analog or direct video output, so `MISTER_DIRECT_VIDEO`,
the only macro `Studio-II.qsf` sets, is not set here.
No menu line needs hiding. The FujiNet cartridge is left out here as in upstream's releases (below).

## Clocks

One PLL from the 50 MHz board clock at BF23, never retuned. Nothing takes the trimmable V16 input.

| Clock | Use | DE10 asks for | DE25 | Error |
|---|---|---|---|---|
| `clk_sys` | the machine, `hps_io` | 7.040229 MHz (1225/174) | 7.0402299 MHz | 0 ppm |
| `clk_vid` | `CLK_VIDEO`, 6 x `clk_sys` | 42.241379 MHz (1225/29) | 42.2413793 MHz | 0 ppm |

- `de25/core_mhz` holds the line. `pll-search.py`: 50 x 49 = 2450 MHz, divided by 348 and 58. The next set is 61 ppm away, so read the
  ratio in the IP generator's report.
- PAL (312 lines, 50.37 Hz) and NTSC (262 lines, 59.98 Hz) both run on this clock on the DE10 too. There is no PAL clock to add.
- 1.760 MHz for the machine (`clk_sys` / 4) is upstream's choice for an adjusted RC oscillator. Do not "correct" it to 1.7898 MHz.
- `clk_sys` to `clk_vid` (`Studio-II.sv`, the `vmix_*` registers) is edge aligned and timed: palette and keypad overlay in 23.7 ns. It is the
  path to read first in the timing report.
- `CLK_50M` to `clk_sys` (reset counters, `rom_loaded`) is not synchronised, as upstream. The two are asynchronous groups in
  `de25_lw.sdc`. The counters only lengthen resets, and `ioctl_addr == 100` lasts at least 4 `clk_sys` (28 ticks of `CLK_50M`).
- `RCAStudioII.sdc` holds only `derive_pll_clocks` and `derive_clock_uncertainty`: dropped (`de25/sdc_disposition`).
  Both `files.qip` and `Studio-II.qsf` list it, and neither lists another.

## Memories

**SDRAM and DDR: not used by the core.** So there is no controller, phase or latency question. Upstream floats the SDRAM pins; here they are wired
to two chips, so they are driven to idle levels with CKE low, and only DQ floats.

**Block RAM.** Twelve RAMs on `clk_sys`, all `rtl/dpram.sv`: firmware (4 x 4K x 8), CHIP-8 interpreter (4K x 8, from `rom/openstudio2.hex`),
CHIP-8 RAM (4K x 8), cartridges (4 x 4K x 8), main RAM (512 x 8), Visicom plane 1 (256 x 8).

`de25/rtl/dpram_a5.sv` replaces it: the same module, one inferred M20K port, because every instance ties port B off.
`no_rw_check` leaves the output undefined in a clock that writes. That never reaches the machine (traced):

- `ram_wr`, `ram_a` and `ram_d` are decoded from the CPU's state, which moves only on `cpu_ce`, one `clk_sys` in 32 (`cdp1802.v`, "cycle commit").
  So a CPU write holds for a whole machine cycle, and `ram_q` is undefined for all of it.
- The CPU uses `ram_q` only in FETCH, branches, RET/DIS and the ALU and load instructions. The cycles that write (STR, STXD, SAV,
  MARK, INP) take the default or `io_din` arm of `DFD_n`. DMA-IN is never requested.
- The display chips take `ram_q` and `pl1_q` only at `cpu_ce` in a DMA-OUT cycle, which reads. OUT 2 and OUT 4 follow `ram_q` for the whole
  cycle; that cycle reads, and so does the FETCH before it.
- Downloads write while `ioctl_download` itself holds the CPU in reset. The CLEAR wipe writes the display page with the CPU in reset (but see
  "Upstream's, for the record").

`tb/de25/studio2_sim.sh` arm `rdw` tests this by making the output wrong in every writing clock: no difference in 256 random programs. Wrong for
40 clocks longer (arm `late`), it is seen.

Three arrays are read without a clock (`R`, `colour_ram`, `st2_page`; 960 bits): `ramstyle = "logic"` keeps them in registers.

**FujiNet cartridge.** Upstream always instantiates it and holds `enable` at 0. It declares 128K x 8, 4K x 8, 2 x 512 x 16 and 4K x 32 of memory
(about 80 M20K) and trusts synthesis to remove them. Here the instance is left out unless `FUJINET` is set, and its outputs are what it gives
with `enable` low (`active`, `hold`, `drive` and `tx_valid` 0). A `FUJINET` build would also need its two files in `files_de25.qip` and
`SYS_LW_CAPS` in that `CONF_STR` line; it has not been looked at further.

## Quartus Prime Pro

| Trap | Where | Here |
|---|---|---|
| names used before their declaration (Warnings 16746, 16788) | 41: 9 in `Studio-II.sv` (`clk_sys` among them), 28 in `rcastudioii.sv` and its include (the CPU's buses), 1 in `cdp1861.v`, 3 in `cdp1864.v` | declared first |
| initial value inside an `always` block, applied on every clock (16754) | `apply_d`, `apply_reset_d` in `Studio-II.sv` | at module scope. Left alone, a PAL/NTSC change would get a hard reset of a clock or two in place of 5 us |
| `reg` driven by an instance's port (13458) | `cpu_dout` | a wire |
| `input reg` | `ce_pix` | a plain input |
| `default_nettype none` over ports that name no net type | `cdp1802.v`, `cdp1861.v` to `cdp1864.v` | the directive is off; `studio2_text.py` finds undeclared names instead |
| include files found by name alone | `studio2_input_mapping.svh`, `studio2_beeper_inline.svh` | `SEARCH_PATH` in `de25/files_de25.qip` |
| Cyclone V PLL | `rtl/pll` | `de25/rtl/pll.sv` |

No `altsyncram`, `altddio`, FIFOs, gated clocks or VHDL. `ALLOW_POWER_UP_DONT_CARE` is OFF, where upstream has ON.

**Read in the first synthesis report:**

- No Warning 16788 from a core file, and none added to `de25/tools/fwdref16788.allow`.
- Twelve RAMs from `dpram`, one of them with contents. A RAM that is not inferred is 32,768 registers, and the fit fails.
- No latch in `numstick.sv`: `draw_overlay` sets its `int` locals on some paths only, and reads them only there.
- `Studio-II_DE25.powerup.txt` must not list `chip8_fw_loaded` or `chip8_fw_os2` (the bundled CHIP-8 would be dead) or `info_pending`. The custom
  palette registers listed there would show black "Custom" palettes.

## Host links

| Use | Path |
|---|---|
| Firmware, cartridges, CHIP-8, palettes (16 bytes to 4 KB) | `MISTER_OCRAM_FIO`, default gap: a byte is taken in one `clk_sys` and there is no `ioctl_wait` |
| Pads and both sticks | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Keyboard, status, status write-back (joystick profile), info popups | the serial link |

`MISTER_LW_EVT` is not set: no host serves it, and it costs 125 to 183 ALMs. There are no saves or mounts. The files are so small that the serial link would do; the lanes are the other cores'.

**`clk_sys` is 7.04 MHz.** The framework benches its lanes from 12 MHz, the GPO/GPI pair from 2 MHz. The lanes cross by toggle handshakes
whose only limit is an upper one (about 220 MHz). `tb/de25/studio2_slow.sh` runs the framework's benches of the lanes this core uses at 7.04 MHz.

**The saved machine.** `boot_follow_cnt` applies the saved machine once, 0.6 s after the core's clock starts. If the first status word came
later, the core would stay a Studio II until "Apply and Reset". On this board the clock starts at the fabric release, not at configuration,
and the host cannot reach the core before that, so the count should start no earlier in the host's own sequence than on the DE10. The time was
not measured: check it on the first load with a saved Studio III. If it is late, start the count at the first status write, under the macro.

## Size, estimated

No fit report exists for either board. The shell is taken from the SNES port's fit, which has the same mailbox macros and no
`MISTER_LW_EVT` either: 12,906 ALMs without its `emu`. `hps_io` and `video_mixer` are inside `emu` and are counted with the core.

| | Core | With the shell | Of |
|---|---|---|---|
| ALMs | 4,000 to 6,500 | 17,000 to 19,500 | 46,800 |
| M20K | 26 to 29 | about 75 | 358 |
| DSP | 1 or 2 | about 37 | 188 |

Do not judge by the total alone: the shell is most of it. Read the `emu|rcastudio` row of the fit's per-entity table. It must hold thousands
of ALMs, the twelve RAMs, and `cdp1802`, `cdp1861` and `cdp1864`. A total below about 16,000 ALMs is a reason to look for swept logic.

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration with planted faults, the upstream tests and 256 random programs on all three texts with a planted fault, the host link benches at 7.04 MHz, the text and static checks.

Run on this branch, all passing:

| Check | Result |
|---|---|
| `python3 -B tb/de25/studio2_text.py` | 8 changed files under 12 macro sets equal upstream's; in the DE25 text no name is undeclared, used early or driven twice, and every port exists. Without the macro it finds the 41 early names |
| `python3 -B de25/tools/port-check.py --pre Studio-II_DE25` | 0 findings |
| `de25/tools/lint-a5.sh --strict` | pass, with the fetched baseline in place; 80 files |
| `tb/de25/static.sh` | 10,712 checks, 0 failures |
| widths of 371 port connections, by a script | one difference: `ioctl_addr` is 25 bits on a 27-bit port, as upstream |
| `tb/de25/studio2_elab.sh` | `de25_top` elaborates with this core's 8 macros and files; nothing in the core is undriven, implicit, driven twice, cut or late outside `studio2_elab.allow`; six planted faults seen |
| `SEEDS=64 tb/de25/studio2_sim.sh` | pass: 12 upstream tests and 256 random programs, equal on all three texts; 713,631 instructions traced, all 256 opcodes; the planted late RAM changes 114 programs |
| `tb/de25/studio2_slow.sh` | pass: 21 runs with three seeds, with and without the crossings' delay models |

`tb/de25/studio2_text.py` compares conditional text, not expanded macros. The elaboration covers that with Verilator, slang and yosys, not with Quartus.

**What the simulation is.** Upstream's regression, a CHIP-8 program and random 1802 programs (half of them run from the RAM, half with the display on) at the
real pixel enable, on the DE10 text, the DE25 text (as shipped, without the FujiNet cartridge), and the DE25 text with every RAM output wrong while it writes.
All must give the DE10 text's results, instruction traces, memories and pictures. The one field left out is the raw RAM output that the
harness prints in a cycle that writes. `pll` and `hps_io` are upstream's test stubs, and `MISTER_LW` is not set.

**Not shown: the real firmware.** The four files are not in the repository, so synthetic ones stood in: the loaders and memories ran, the built-in games
did not. Whoever has them can put them in `rom/` (names in the script; git ignores them) and run it again.

**The lane benches.** `studio2_slow.sh` changes only the benches' limits in simulated time, four times as long. The bench of the LW window's sector and download
tiers (`all`) is not part of the check: this build sets neither `MISTER_LW_SECTOR_SLOT` nor `MISTER_LW_LANE`. At this clock it **fails**: LANE 21 with
all three seeds, and with seed 3 also LANE 20, a frame that does not complete and an SPI transfer. The cause, bench or design, is not known (framework request).

There is no SDRAM controller, so no SDRAM bench is owed. `sys/` is the framework commit's, blob for blob, so its own checks stand for it;
`tb/de25/top.sh` and `de10_same.sh` need the Template's repository and are not for this one.

## Risks

1. RAM inference (above): the one thing that would stop the fit.
2. The 0.6 s window for the saved machine.
3. Quartus Prime Pro reading something in a way the text checks and the elaboration do not see: read the first synthesis report.

## Known framework faults that touch this core

Being fixed in the framework, not here. Do not take these for faults of the port. The numbers are the framework audit's.

| | What to expect, and what to do |
|---|---|
| C1, C2 | `build.sh` can end with exit 0 on a build that missed timing or dropped a constraint. Read the timing report by hand: no 332148, and no critical warning from an `.sdc` file |
| C4 | Done with the framework at dddef12: `port-check.py` reads `Studio-II.qsf`; its macro is in `de25/macro_disposition` |
| C6 | an IP that cannot make a clock takes the nearest one without an error. Compare `de25_pll_core` with the clock table after `--ipgen-only` |
| C8 | `vsync_adjust=2` shows a tear until the output is in phase: 8 s at best, often much longer |
| C9 | no HDMI pixel clock above 148.5 MHz. Studio III PAL is 50.37 Hz, so 1080p50 with its standard 2640 x 1125 total would need 149.59 MHz and is refused: one frame is dropped about every 2.7 s, also with `vsync_adjust` 1 or 2. A total of 2200 x 1125 needs 124.66 MHz and 720p50 needs 74.8 MHz; both fit. NTSC, 59.98 Hz, stays below the limit |
| C10 | a refused mode still changes the timing, so the screen may go dark in the C9 case |
| C11 | HDR, brightness, contrast, saturation, hue and game mode settings do nothing |
| C16 | the documents' shell size is too small; the estimate above does not use it |
| C23 | the board's LEDs are inverted |

C12 and C15 (sector slots), C13 and C14 (DDR, rotation), C20 (clocks of a core's SDC), C21 (`sd_card`) and C22 (ADC) do not apply: the core uses none of them.

## Framework requests

- Bench arms for the lanes at 7 MHz and below (`tb/run.sh`; ChannelF runs at 3.58 MHz), with its limits in simulated time stretched to match, in place of `studio2_slow.sh`.
- The LW window's lane tier at 7.04 MHz: explain the failures of `studio2_slow.sh all` ("The lane benches", above). It touches a slow core that sets `MISTER_LW_LANE`.

## Upstream's, for the record

Not reported anywhere. All are the same on the DE10-Nano, and none is changed here.

- The CPU's asynchronous reset (`cdp1802.v`, `reset_mode`) is released without synchronisation. The CPU acts on one `clk_sys` in 32, so the
  exposure is small.
- The CLEAR wipe takes 256 `clk_sys` (36 us). A menu CLEAR lasts only from Main's write of 1 to its write of 0. If that is shorter, the CPU starts
  while the wipe still owns the main RAM's address, for at most 8 machine cycles.
- `files.qip` compiles `rtl/audio/studio2_beeper.sv`, which nothing instantiates; the built copy is `studio2_beeper_inline.svh`.

## Board test plan

| What | With |
|---|---|
| Starts with no firmware | a CHIP-8 program: picture, keys, sound |
| Each machine | its firmware and built-in games: Studio II, Studio III PAL (50.37 Hz), Studio III NTSC (59.98 Hz), Visicom |
| Saved machine | save Studio III PAL, power off, load the core: it must come up as Studio III PAL. Ten times |
| Change of machine | Studio II to Studio III PAL and back with Apply and Reset; the picture must come back each time |
| Cartridges | the `homebrew/` files: Pacman, Berzerk and Scramble (ROM paged over RAM), Race DX; then Unload Software |
| CLEAR | F3, the pad's Select, and the menu line, 20 times each during a game |
| Input | both keypads, automatic and manual profiles, two pads, Numstick on pads A and B |
| Sound | the seven beeper pitches, the CDP1863 pitch, the three Studio III filters |
| Palettes | every built-in one, and a custom file for each machine |
| Picture | borders off, 216p crop at 1080p, the integer scales, `vsync_adjust` 0 and 1. `vsync_adjust=2` waits for the fix of C8 |
| PAL following | Studio III PAL with `vsync_adjust=1` at 720p50, or at 1080p with a 2200 x 1125 total; not at 1080p50 with a 2640 total (C9) |
| Menu | info popups on and off; the joystick profile shown in the menu follows the game |

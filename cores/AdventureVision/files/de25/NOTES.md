# Adventure Vision on the DE25-Nano: port notes

Status, 2026-12-24: ported, **built (9330dad: 14,914 ALMs, setup slack +0.228 ns). Run on a board as `de25-adventurevision-20261225`: starts.** The whole design has
been elaborated and the whole machine simulated ("Checks"). The framework
is the Template's `de25-framework` branch at dddef12, in commits of its own. The base is upstream's aaae279.

The words used below: READ (from the source), COMPUTED, CHECKED (a script was run), ESTIMATE.

## What was changed

In upstream's files, `AdventureVision.sv` alone, each change under `` `ifdef MISTER_DE25 ``. No VHDL file of upstream's is changed. The
DE25 project compiles 66 of the 74 as they are and eight as copies (`de25/rtl/*_a5.vhd`, below).

| Change | Why |
|---|---|
| `emu` includes `sys/emu_ports.vh` | upstream's own port list has a 49-bit `HPS_BUS` and no `LFB_*` or `PLL_REF*`; the shell needs 384 bits |
| `clk_sys`, `clk_vid` declared above `hps_io` | `clk_sys` was used first and declared later. Quartus Prime Pro can leave `hps_io` with an undriven clock then: no menu, no files, no pads |
| `RESET` through `de25_rst_sync` on `clk_sys` | `RESET` is made on the shell's 50 MHz clock and ends in the T48's asynchronous clears, so its release needs re-timing. The other three terms stay as they were: `status[0]` and `buttons[1]` are `clk_sys` registers, and `cart_download` is decoded from `clk_sys` registers (`ioctl_index` is set by its own command before `ioctl_download` rises), as on the DE10 |
| SDRAM pins driven: clock and CKE 0, the command pins at NOP, DQ released | upstream floats them; here a floating `nCS` would also settle chip 2's select, its complement |
| `HDMI_FREEZE` of `video_mixer` tied to 0 | it was an open input. The picture stops if it reads 1 |
| Four actuals sliced to the VHDL port's width (`exp_t0_i`, `exp_p1_i`, `exp_p2_i`, `addr_a_i`) | upstream passes 8 bits to 1, 5 and 4, and 25 to 12. The slices are the low bits Quartus 17 takes. The first three are all ones anyway |
| `` `SYS_LW_CAPS `` in `CONF_STR` | the host finds the pad window by it |

**The eight copies.** Upstream marks simulation-only text with `-- pragma translate_off`. Whether Quartus Prime Pro honours that
spelling is not confirmed, so the project does not depend on it. The copies are upstream's files with those regions left out, line
numbers kept: `alu`, `decoder`, `t400_pmem_ctrl`, `t400_stack` (they name test-bench packages that are not compiled), `opc_table` (it calls
`now`), `clock_ctrl`, `cond_branch`, `dmem_ctrl` (`assert false`). `tb/de25/av_vhdl_same.py` compares them with upstream's text and the
file list with `files.qip`; `--write` makes them again. The regions left in seven other files do no harm if they are read: range checks
that are true, a zero start value for two RAMs, and in `psw.vhd` one unused signal.

**The DE10-Nano build.** The core's DE10 text is upstream's, line for line (`tb/de25/av_de10_same.sh`). But the
framework's `sys/sys_top.v` connects the `LFB_*` ports, and upstream's own port list has none, so this branch as a whole
is not expected to build for the DE10-Nano (READ). DE10-Nano images come from upstream's tree. When upstream takes a
newer `sys/`, it will include `sys/emu_ports.vh` itself and the difference goes away.

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: the whole machine | 11.000000 MHz | 11.000000 MHz | 0 ppm |
| `outclk_1` | `clk_vid`: `CLK_VIDEO` | 44.000000 MHz | 44.000000 MHz | 0 ppm |

- 50 MHz x 44 = 2200 MHz, divided by 200 and 50 (`de25/tools/pll-search.py 11 44`; the IP may choose other counters with the
  same result). Integer mode on the DE10 too, with no reconfiguration. There is no PAL mode: the raster has one, but
  nothing selects it.
- One PLL of the core's, at `IOPLL_X63_Y0_N91` on the 50 MHz board clock (BF23). No core clock takes the trimmable V16
  input. PLLs in all: 4 of 11.
- The video registers in `AdventureVision.sv` take 11 MHz signals straight into 44 MHz flops. That is safe while both
  clocks come from this one PLL, where they are related and timed (22.7 ns). Do not move one of them.
- Everything slower is a clock enable: the T48 divides by 3, the COP411 by 13 (846 kHz).
- COMPUTED, the same on both boards: line 233 x 3 = 699 clocks (15.737 kHz), 87 x 3 = 261 lines, 60.29 Hz. The mirror turns in
  (737698 + 1) + (2220 + 1) = 739,920 clocks, 14.87 times a second.

### Resets

- `CLK_50M` has no edge before the host releases the fabric. `de25/rtl/pll.sv` then holds the PLL in reset for 15 more
  reference clocks. The shell keeps `RESET` up for at least 20 ms, far longer than a PLL lock.
- The core's own power-on reset (`rtl/tech/spartan/av_por.vhd`) counts 6,316 clocks (574 us) from a preset counter and has no
  reset input, as on the DE10. A warm reboot of the HPS holds the T48 in reset but not the mirror, the raster or the COP411.
- If synthesis lost the counter's preset, that reset would last one clock. It would still reach every register, and
  `RESET` holds the T48 anyway, so the machine should start; but look for it (below).

## Memory plan

SDRAM and DDR: not used by the core, on either board. There is no controller, so no SDRAM timing, clock phase or DDR
latency question, and no SDRAM bench. `MISTER_DE25_DDRAM2` is not set. The core has no saves.

| RAM | Where | Shape | M20K (ESTIMATE) |
|---|---|---|---|
| Two frame pages | `av_frame_buffer.vhd` | 8192 x 1 each | 8 |
| Cartridge | `AdventureVision.sv`, `cart_ram` | 4096 x 8, one write port, one read port | 2 |
| CPU's external RAM | `av_main.vhd` | 1024 x 8 | 1 |
| BIOS | `rtl/assets/adventurevision_bios.vhd` | 1024 x 8, a case table | 1, or logic |
| COP411 program | `rtl/assets/rom_t41x.vhd` | 512 x 8, a case table | 1, or logic |
| 8048 internal RAM | `t8048_notri.vhd` | 64 x 8 | MLAB, or 1 |
| COP411 RAM | `t410_notri.vhd` | 32 x 4, with an enable | MLAB, or logic |
| Gamma, line doubler, HQ2x | the framework's | | about 10 |

- All are plain inferred RAMs on one clock (both clocks of `cart_ram` are `clk_sys`), with no byte enables and no init file, so
  none needs an Agilex 5 form.
- **Do not add `de25/rtl/ram_a5.vhd` or `.sv` to the file list:** they define an entity `dpram`, and so does
  `rtl/tech/generic/dpram.vhd`, with other ports.
- If Quartus did not recognise `cart_ram`, it would build 32,768 registers. The machine would still work, but the
  synthesis report's RAM summary must list it.

## Host links and macros

| Traffic | Carrier |
|---|---|
| Cartridge, up to 4 KB (index 0 and 1), and the 16-byte palette (index 3) | serial link |
| Pads: two, digital, four buttons | lightweight bridge |
| OSD rows | OCRAM mailbox |
| Status, menu mask, gamma | serial link |

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW` | the board, and the link every core needs |
| `MISTER_LW_PAD` | pads without the serial link's delay |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture, sound, and `vsync_adjust=2` |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | OSD rows |

- Not set: `MISTER_LW_EVT` (no host serves it, it costs about 150 ALMs, and the core sends the host nothing), `MISTER_OCRAM_FIO` (the largest file is 4 KB, so there is nothing to gain), the sector and mount slots (no disk, no
  saves), `MISTER_DE25_DDRAM2` (no DDR client). The DE10 project (`AdventureVision.qsf`, the only revision) sets no macro and one SDC
  file, whose two lines the framework's SDC files cover (`de25/sdc_disposition`), so none is lost.
- **11 MHz is a slow `clk_sys` for these tiers.** The framework's benches go down to 12 MHz for the pads and 20 MHz for the
  mailbox. By its documents and text there is no lower limit: each crossing holds its data until it is acknowledged,
  and "no crossing carries a clock-ratio parameter" (docs/LW_BRIDGE.md). An OSD row should take about 75 us in place of
  41 (ESTIMATE, by the clock ratio). `tb/de25/av_ocram11.sh` runs the bench at 11 MHz and passes. The way back is to remove the two OCRAM macros; the
  OSD then uses the serial link.

## What this board does not have

Analog video. No option of the menu depends on hardware the board lacks, so none is hidden, and no feature is dropped.

## Quartus Prime Pro: what was looked for

Every compiled VHDL file but the opcode table and ROM contents was read. Nothing found needs a change.

| Class | Result |
|---|---|
| A name used before its declaration | `clk_sys` only; fixed |
| Integer that can be negative given to a `NATURAL` operand | none. The one mixed line, `av_raster.vhd:408`, takes 4 or 7 minus a 3-bit counter: vector arithmetic modulo 8 in both tools |
| Ranged integer compared with a value outside its range | none. `cyc_v` in `t400_decoder.vhd:285` is 0 to 4, and its counter stops at 4 |
| `case` without `others`; unequal widths in `and`, `or`; latches | none found |
| `std_logic` generic set from Verilog | none: both generics set from Verilog are integers |
| Gated or derived clocks | none: every process is on `clk_sys` |
| Cyclone V primitives | the PLL only; replaced |
| Initial value inside an `always` block | none in the core |

To look at in the first build's reports:

1. **Asynchronous loads.** `av_raster.vhd:223` and `:270` reset a counter to a signal. The signal is a constant
   (`hstart_s`, `vstart_s`), so each bit should become a plain preset or clear. A message about latches or an
   asynchronous load there means a copy with constants is needed.
2. **Power-up values.** `por_cnt_q` of the two `av_por` (6315 and 3706) and `palette` in `AdventureVision.sv` start at non-zero
   values. They must not be in `<rev>.powerup.txt`. A lost `palette` shows as a black picture with Custom Palette on
   and no palette loaded. (`t400_por`'s "4" is cut to 2 bits, so it starts at 0 on both boards.)
3. **RAM summary:** the memories of the table above. The COP411 RAM must not get an unknown start value (see "Random power-up").
4. **Port maps with a function call:** `To_X01Z(t0_i)` and `To_X01Z(t1_i)` in `t48_core.vhd`. On inputs, unlike the output form Pro refused in
   the N64 port.

## Traced by hand

- **Same machine, cycle for cycle.** Both boards clock the same VHDL at 11 MHz and its RAMs answer in one clock. No signal
  of the machine depends on anything outside the FPGA but the pads and the cartridge load, which holds the T48 in
  reset (`cart_download`).
- **Cartridge read.** The address latch follows the bus while ALE is up, and ALE falls in state 4 (`clock_ctrl.vhd`); `P2` carries the
  upper bits from state 4 on; the byte is taken at the end of state 1. That is about 5 clocks for a RAM that needs one.
- **Read during write.** The frame page being written is never the one on show (`av_frame_buffer.vhd`, `frame_q`). The CPU's
  two RAMs are read again after a write, since an address stands for 3 clocks a state. The COP411's exchange
  instruction reads and writes one word in one clock and uses the old data, which is what the RTL says.
- **Scale options.** `video_freak` gives sizes above the screen here (see the upstream bugs); `sys_top_de25` cuts them to the
  screen exactly as `sys_top` does.

## Size (ESTIMATE)

No DE10 fit report was found.

| | This core | Device | |
|---|---|---|---|
| ALMs | 14,000 to 16,500 | 46,800 | 30 to 35 % |
| M20K | 65 to 95 | 358 | 18 to 27 % |
| DSP | none in the machine; the framework's 31 to 37 | 188 | 16 to 20 % |
| PLLs | 4 | 11 | |

The shell with the mailbox is about 12,900 ALMs and 46 to 73 M20K in the finished fits (the framework audit's figures, less
`emu`). The two CPUs and the display are about 1,200, `hps_io` and the video mixer with HQ2x and gamma 1,000 to 2,000. The core's periods are 90.9 ns and 22.7 ns, so its own timing
should be easy; that is an expectation, not a result.

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration with the real ROM contents and with planted faults, the whole machine in lockstep over 120 frames and its faults, the mailbox at 11 MHz (seeds 1 to 3, with a longer time limit in the script), the text and static checks.

| Check | Result |
|---|---|
| `python3 -B de25/tools/port-check.py --pre AdventureVision_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | PASS. It reads Verilog only; `--allow-missing` because the vendor baseline is not fetched |
| `tb/de25/static.sh` | PASS, 10,712 checks |
| `tb/de25/av_vhdl_same.py` | PASSED, 8 copies, 20 regions, 74 files in `files.qip`'s order; a changed copy and a file put back to upstream's both turn it red |
| `tb/de25/av_de10_same.sh` | PASSED, 170 files; an unguarded edit and a changed VHDL file both turn it red |
| VHDL structure, by a script outside the repository: package and entity order, component against entity, every port map | 51 instances, none wrong (run before the eight copies were made; they change no port or instance). 10 component declarations of chip variants have no entity compiled; nothing instantiates them. It does not check types or widths |
| `tb/de25/av_top.sh` (GHDL 7, Verilator 5, slang, yosys) | PASS. All 74 VHDL files read in the project's order; `de25_top` elaborated with the project's macros; no latch, no implicit, undriven, doubly driven or narrowed net and no open input left without a reason. The netlist from the eight copies is the one from upstream's files, line for line |
| `tb/de25/av_top.sh --faults` | PASS, 7 planted faults, each named by the check meant for it |
| `AV_SIM_FRAMES=120 tb/de25/av_sim.sh` | PASS. The whole of `AdventureVision.sv` with the real BIOS and a test cartridge, two seconds from power-on: the DE25 and the DE10 text give the same picture, sound and cartridge bus on every clock; 699 clocks a line, 261 lines; all eight cartridge pages read; every button of both pads pressed |
| `tb/de25/av_sim.sh --faults` | PASS, 6 planted faults, all seen |
| `tb/de25/av_ocram11.sh` | PASS for seeds 1, 2 and 3, plain and with the crossing cells' delay models, 198 checks each: the mailbox and the OSD work with `clk_sys` at 11 MHz |
| `tb/de25/f2h_ocram.sh`, and with `F` | PASS, 3 seeds; 8 mutants red |
| Quartus, any board | Quartus and the board: see the status at the top; anything else named here: not run |

What `av_sim.sh` does not cover: `hps_io` and the PLL are stand-ins there, and `sys_top_de25` is not in it. Both texts use the
framework's DE25 `video_mixer`, since its DE10 text relies on Quartus 17's reading of a generate block.

**Random power-up** (CHECKED, `av_sim.sh`): with every register and RAM that has no start value set at random, picture and cartridge
bus stay the same. The sound does not: the COP411's program uses bits of its RAM that it never wrote. With that RAM at zero the sound
is the same too. So its RAM must start at zero, as an FPGA RAM without an init file does; look at how it is built (below).

## Owed before the first build

- `de25/tools/fetch-baseline.sh`, then `de25/tools/lint-a5.sh --strict` without `--allow-missing`. No simulator, but a download.

`tb/static.sh`, `tb/offstate.sh` and `tb/de25/de10_same.sh` belong to the Template (they read its `Template.sv` or its history) and cannot run
here; this tree's `sys/` is the Template's at dddef12.

To repeat the simulations: `tb/de25/av_top.sh`, then `tb/de25/av_sim.sh`, which uses its netlists; `tb/de25/av_ocram11.sh` alone.

## Risks

1. **VHDL that Quartus Prime Pro has not read.** GHDL accepts all of it. A refusal is possible; it stops the build, it does not hide.
2. **The mailbox at 11 MHz.** It passes in simulation. Sign of a fault: the OSD does not draw. Answer: remove the two OCRAM macros.
3. **Power-up values.** Answer: a copy of `av_por.vhd` with a reset input.

## Framework faults known at 152b982 that touch this core

They are being fixed in the framework; nothing is patched here. `video_mixer` is used, not `arcade_video`, `screen_rotate` or `video_cleaner`, and
there is no DDR client, disk slot, tape input or clock of the core's own, so the faults in those do not apply.

- **C9:** 60.29 Hz at standard 1080p totals needs a 149.2 MHz pixel clock (COMPUTED), over the 148.5 MHz limit. `vsync_adjust=2` is
  refused there until the host shortens the porch; one frame is then dropped about every 3.4 s. 720p needs 74.6 MHz.
- **C8:** `vsync_adjust=2` can tear for some seconds before it locks.
- **C16:** the shell is bigger than the documents say; the estimate above uses the measured size.
- **C23:** the board's LEDs are inverted.

## Framework requests

- A mailbox bench shape at 11 to 12 MHz: several small consoles have a `clk_sys` that slow. `tb/de25/av_ocram11.sh` does it from here; `tb/ocram_tb.sv` needs
  only a longer time limit.
- A word in docs/DE25.md for cores whose top has its own `emu` port list: what happens to their DE10 build when `sys/` is replaced.

## Upstream bugs found (nobody was contacted)

All are the same on both boards, so none is changed here.

1. `AdventureVision.sv:307` upstream: `{av_audio[0], (av_audio[1] ? 8'd0 : 12'd0)}` is 12 zero bits either way. The sound chip's
   volume bit does nothing.
2. `:463-464`: `video_freak` gets `HDMI_HEIGHT` as the width and `HDMI_WIDTH` as the height. At 1080p, V-Integer then finds 11 x 174 =
   1914 lines, more than the screen, which is cut to 1080: not a whole multiple (COMPUTED).
3. `:185` and `:406`: `VGA_SL` is 0 and the computed `sl` is never used. "CRT 25%", "50%" and "75%" double the lines but draw no
   scanlines.
4. `:248`: `clk_sys` is used before it is declared.
5. A cartridge file over 4 KB wraps and overwrites the start.

## Board test plan

1. No cartridge: the BIOS runs. The menu opens, all rows drawn; repaint it quickly many times (the mailbox at 11 MHz).
2. Each retail game: Defender, Super Cobra, Turtles, Space Force. Picture, sound, and no tearing in Super Cobra (its
   left edge, which the mirror's closed time clears).
3. The two homebrew games.
4. Both pads: the four directions and all four buttons, each button alone and together with a direction.
5. Load a game over a running one, ten times; reset from the menu and from the button.
6. Simulate Mirror on and off. Off must be a steady picture; on, the flicker of a DE10-Nano beside it.
7. Custom Palette on without a palette loaded (the built-in green), then with a `.gbp`, then off.
8. HQ2x and the line doubler; aspect ratio; each Scale option against a DE10-Nano.
9. The frame rate Main reports: 60.3 Hz, a line rate of 15.74 kHz. `vsync_adjust=2` at 720p, and at 1080p once C9 is fixed.
10. A cold power-on into the core, a warm reboot, and a switch from and to other cores.

# AY-3-8500 on the DE25-Nano: port notes

Status: ported, elaborated and its game chip simulated against upstream's; **built (26b6a82: 13,986 ALMs, setup slack +0.369 ns), starts on a board**. The framework is the Template's `de25-framework` branch at dddef12, in commits of its own. The base is upstream's
2588235.

The DE10 revision is `AY-3-8500` (`AY-3-8500.qsf`). It sets no macro (all are commented out) and lists no SDC file of the core.

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file only the DE25
build lists (`tb/de25/ay_text.py`, check `same`). `sys/` is the exception: the framework's DE10 text is that of Template
d6324f2 (2026-11-20), newer than the `sys/` of upstream's release. So a DE10 build of this branch is not upstream's
2588235 build: among others, the analog Y/C output (`yc_out.sv`) and the audio pins (registered now, `sys_top.v` and
`sys_analog.tcl`) differ. Those are the Template's changes, not this port's.

Marks: **measured** is from a Quartus report of the NES port on the same framework, **counted** is from the source text,
**estimate** is neither.

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`, `CLK_VIDEO` | 48.000000 MHz | 48.000000 MHz | 0 ppm |

- 50 MHz x 48 / 50 (`de25/tools/pll-search.py 48`; the IP may choose other counters with the same result). `de25/core_mhz` is
  `48`.
- The reference is the 50 MHz board clock at BF23. No core clock takes the trimmable V16 input.
- One PLL and no reconfiguration, as on the DE10. PLLs: 4 of 11 (`pll_ddr`, `pll_pix`, `pll_audio`, the core's), at the
  Template's sites.
- The chip's 2 MHz clock and the 6 MHz pixel clock are clock enables of `clk_sys`, /24 and /8.
- The picture: `counter2` restarts at 64 on a 1 MHz count, so a line is 64 us; `counter3` restarts at 131 and counts every
  second line, so a frame is 262 lines. That is 15.625 kHz and 59.64 Hz, the same as on the DE10.

## Memory

- **SDRAM: not used.** Upstream leaves its pins floating. Here the chips are soldered to the board, and a floating
  `SDRAM_nCS` would leave the second chip selected, so `emu` holds `SDRAM_CKE` low: both chips then ignore their other pins.
- **DDR: not used by the core.** Only the scaler uses it, so the slower DDR reads of this board do not concern this core.
- **Block RAM:** none in the core's own files. The video modules of `sys/` have the hq2x line buffers and the gamma table.

## The game chip (`rtl/ay38500NTSC.v`)

The file is a gate netlist, all on `clk_sys`. 198 of its names (192 nets, 6 registers) are read above their declaration.
Quartus Prime Pro accepts many such uses with Warning 16749: a build of the NES port has 1,938 of them. In other places it
made an undriven net instead, and the SNES port's first build lost its coprocessors that way, without an error. Nobody has
built this file with Quartus Prime Pro, so the port does not depend on which of the two would happen:

- With `MISTER_DE25`, all 303 nets and the 6 registers are declared at the top of the module. Each `wire X = E;` line is
  written `` `AY_NET X = E; ``, where `AY_NET` is `assign` here and `wire` on the DE10.
- `` `default_nettype none`` applies to the DE10 only, because the ports of the module have no net type. What it guards
  against, an undeclared name, is checked by `tb/de25/ay_text.py`.
- The same script shows that both texts hold the same assignments, `always` blocks and registers, each once. Only the place
  of the declarations differs, so the logic is the same.

Read for the other traps: no latch, no asynchronous logic, no RAM, no vendor primitive, no combinational loop. Every register
has its initial value at module scope. The longest chain is 14 gates in a 20.8 ns period.

`emu` does not use `RESET`, as upstream: the chip starts from its registers' initial values, all 0, and is reset by the menu
or the button. If synthesis ignored any of them, `<rev>.powerup.txt` lists it.

## `emu` (`AY-3-8500.sv`), under `MISTER_DE25`

- Nine names are declared above their first use: `status`, `hs`, `vs`, `ballHide` and the five `btn` registers.
- `r`, `g`, `b`, `lpIN_reset`, `rpIN_reset` and `isBlanking`, which nothing drives or reads, are left out.
- The PLL's reset is tied to 0, the SDRAM pins are idle (above), and `CONF_STR` names the LW window.

Left as they are, because both tools do the same with them: `colorOut` has 13 bits for a 12-bit port, and the palette `case`
statements have no default, so the seven values the menu does not offer keep the last colour.

## Video

The core uses `arcade_video`: the framework's `sys/arcade_video.v`, which builds here since dddef12, with `sys/de25/sync_fix.sv` from
`de25/de25.qip`. The private copy this port had until then (`de25/rtl/arcade_video_a5.v`) had the same text and is gone.

## Host links and macros

| Traffic | Carrier |
|---|---|
| Pads, left sticks, paddles of players 1 and 2 | lightweight bridge |
| Keyboard, menu status, gamma table | serial link |
| OSD rows | OCRAM mailbox |

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW` | the board and the host link; required |
| `MISTER_LW_PAD` | all three kinds of controller this core reads are in its opcode table |
| `MISTER_DE25_VIDEO` | picture and sound |
| `MISTER_DE25_SI5332` | `vsync_adjust=2` |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | a fast OSD, as in the NES port; there is room for it |

Not set: `MISTER_LW_EVT` (the Template sets it, but no host program uses it, and it costs about 150 ALMs),
`MISTER_OCRAM_FIO` (the core loads no file), the sector and mount slots (no disk, no save), `MISTER_DE25_DDRAM2` (no
DDR client).

## What this board does not have

Analog video. The core uses no user port and no ADC. Every menu option is kept: "Scandoubler Fx" (HQ2x, scanlines) also acts
on HDMI.

## Size

No fit report of the DE10 build was found. The estimate adds this core's parts to the shell of the NES port's build of
2026-12-24 (measured: everything outside its `emu` is 13,150 ALMs, 61 M20K and 37 DSP).

| | Shell | `hps_io` | `video_mixer` | Chip and `emu` | Estimate | Device |
|---|---|---|---|---|---|---|
| ALMs | 13,150 measured | 1,110 measured in NES | 1,114 measured in NES | 300 to 500 estimate | **14,000 to 16,000**, 30 to 34 % | 46,800 |
| M20K | 61 measured | 0 | 6 counted | 0 | **up to 67**, 19 % | 358 |
| DSP | 37 measured | 0 | 0 | 0 | **37**, 20 % | 188 |

The shell should come out smaller than in NES: this core uses no DDR port and no download tier.

**Use the first fit as a test.** The chip has 151 register bits (counted). If the hierarchy has no `the_chip`, or the chip
has far fewer registers than that, nets were lost.

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration with planted faults, the DE10 text and static checks. The chip lockstep (`ay_chip.sh`) reads no framework file and its inputs have not changed since it passed, so it was not part of this rerun.

| Check | Result, 2026-12-24 |
|---|---|
| `de25/tools/port-check.py --pre AY-3-8500_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict`, with Altera's baseline fetched | passed |
| `tb/de25/static.sh` | 12,632 checks, 0 failures |
| `tb/de25/ay_text.py --faults` | passed, 10 of 10 planted faults found |
| `tb/de25/ay_de10_same.sh` | passed: both files give the base's token stream |
| `tb/de25/ay_top.sh`, with the framework at dddef12 | passed: Verilator 0 errors, yosys `check` 0 problems, 6 of 6 planted faults found |
| `tb/de25/ay_chip.sh`, each game, 1200 frames | passed: 0 differences in 965,836,800 clocks a game |
| `tb/de25/ay_chip.sh`, `AY_SIM=iverilog`, 3 frames a game | passed: 0 differences, X counted as one |
| `tb/de25/ay_chip.sh`, `AY_RUN=bad` | both planted faults found (a sync gate, a score bit) |
| SDRAM controller bench | does not apply: no controller |
| Quartus: IP generation, synthesis, fit, timing | Quartus and the board: see the status at the top; anything else named here: not run |
| Board | not run |

## The simulator checks

Run them from the root of the repository, with Icarus Verilog 12 or later, Verilator, GHDL and yosys (with its slang plugin)
on `PATH`. No simulator check is owed.

1. `sh tb/de25/ay_top.sh`: elaborates `de25_top` with the core's macros and file list, half a minute. It finds a missing
   module, an implicit net, an undriven or doubly driven bit, a cut value, an early use. What it lets pass is named with its
   reason in `tb/de25/ay_top.allow`: `hps_io` inputs left open and outputs into narrower nets, all as upstream has them.
2. `sh tb/de25/ay_chip.sh`: the DE25 text of the chip against upstream's in lockstep, every output on every clock, and the
   262 lines of 3072 clocks. About 15 to 30 minutes a game (`AY_GAMES="0 0"` to `"6 6"`, one machine each). The scores
   reach 11, 5, 6, 12 and 9 in the five games of the menu. The two rifle games, not in the menu, run without a rifle: their
   hits, scores and sound are not exercised.
3. `sh tb/de25/ay_de10_same.sh`: the DE10 text through Icarus's preprocessor, the framework's method.

The framework's own benches (`tb/run.sh`, `tb/de25/top.sh`) build the Template's `emu`, which is not in this repository.

After the first build, read `<rev>.fwdref.txt` (no line may name the core's files), `<rev>.powerup.txt`, and the register
count above.

## Risks

1. **Nets lost by synthesis.** High impact, low chance after the edits. The sign: a black or frozen picture, and the register
   count above. The build also stops on an undriven net (Warning 16788).
2. The rest is the framework's own: this core has no memory timing, no second clock and no clock error.

## Framework requests

1. Done in dddef12: `sys/arcade_video.v` usable on this board, `sync_fix` in the DE25 file set.
2. `port-check.py --pre` could report a module that no listed file defines, and names used above their declaration in the
   core's files. On a scratch tree both faults of this core passed every static check.

## Upstream (nobody was contacted)

No bug that affects play was found. `README.md` lists keys the source does not handle (R, V, C, X, Z, 1 to 7) and says
joysticks are not supported, though they are. The two rifle games are in the chip but not in the menu, on both boards.

## Board test plan

1. Start the core: a picture at 1080p and 720p, 59.64 Hz, and the frame rate held with `vsync_adjust=2`.
2. Tennis: serve with the button, the space bar and auto serve; the ball bounces, the score counts, all three sounds are
   heard.
3. Soccer, Handicap, Squash, Practice. In Practice both paddles follow player 1.
4. Size, angle, speed, "Invisiball" (the ball shows for a moment after each sound).
5. Each control mode for both players: digital, stick Y, stick X, paddle, each also inverted; then the keys W, S, up and
   down. The paddles must reach both ends and stand still when the control does.
6. All nine palettes. The two paddles have different colours in all but Mono and RGB1.
7. All "Scandoubler Fx" settings: HQ2x and the three scanline levels must look different from None. Gamma on and off.
8. Both aspect ratios, the reset option, a load of another core and back.
9. A side-by-side with a DE10-Nano: ball speed, paddle size and picture position must match.

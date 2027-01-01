# ColecoVision, SG-1000 and Super Game Module on the DE25-Nano

First Quartus build (2026-12-25, text of 120a7db): 17,539 ALMs (37 %), 82 M20K, 37 DSP. Timing met: worst setup
+0.146 ns on `hdmi_tx_clk`, worst hold 0.000 ns. Core clocks: +14.590 ns at 42.67 MHz.

The framework is now Template_MiSTer `de25-framework-next` 206dc07 plus the `OSD_STATUS` commit. The text below was written
before that import and this build: its sizes are estimates, and what it says 152b982 lacks or gets wrong is from before the import.

Status: **ported, elaborated and simulated; built. Run on a board as `de25-colecovision-20261225`: starts.** See "Checks that were run".
Figures below say where they come from: *simulated*, *traced* (followed by hand in the source), *model* (a small Python model of one state machine), *estimate*.

Upstream base: `af4d36f`. Framework: Template_MiSTer `de25-framework-ddr` at `152b982`, copied unchanged in one commit. The revision is `ColecoVision_DE25`.
Of the core itself nothing is missing. The board or the framework does not offer: analog video, direct video, S/PDIF and ALSA, and the host's
`hdmi_audio_96k`, `dvi_mode` and `hdmi_limited` settings (`de25/README.md`, section 10).

## The DE10 text

`ColecoVision.sv` is the only upstream source file that changed. With `MISTER_DE25` undefined it is upstream's, byte for byte: `tb/de25/coleco_same.py` shows it without a simulator.
Everything else is in new files. VHDL has no preprocessor, so ten VHDL files have a copy in `de25/rtl/*_a5.vhd`; `tb/de25/coleco_vhdl.py` holds every edit, makes the copies
(`--write`) and checks them. `sdram_a5.sv` stands in for `rtl/sdram.sv` under the same module name.

The DE10 revision is `ColecoVision` (`ColecoVision.qsf`). It sets no `VERILOG_MACRO` and lists no SDC, nor do `files.qip`, the T80's qip, `sys/sys.tcl` and `sys/sys_analog.tcl`;
only the framework's own `sys/sys.qip` lists SDC files. So there is nothing to carry over. `ColecoVision_Q13.qsf` is an old Quartus 13 project, also without macros or SDC, and is not ported.

## Clocks

| Clock | Use | DE10-Nano asks for | Here | Error |
|---|---|---|---|---|
| `clk_sys` | everything, by clock enables (/4, /8, /12) | 42.666 MHz | 42.666667 (50 MHz x 64 / 75) | +15.6 ppm |
| `clk_sdram` | the `SDRAM_CLK` pin only | `clk_sys` inverted in the fabric | the same, 19400 ps late | +15.6 ppm |

- One fixed IOPLL on BF23's 50 MHz. The trimmable V16 input feeds the HDMI pixel clock only.
- 15.6 ppm is one frame in 18 minutes and inside a crystal's tolerance. The framework's cascade could give +0.010 ppm (`core_up` = `53 1 158 145 1 57`); it is not worth a second PLL.
- A real console runs at 42.954545 MHz / 12, so this core is 0.67 % slow on both boards. The port keeps the DE10-Nano's rate.
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`, the ones another core has fitted with.

## SDRAM

It holds the cartridge only (up to 1 MB, byte reads). T = 23.44 ns, CAS latency 2, single accesses with auto precharge, one at a time.
Limits are the slowest figures seen for this family of 1.8 V parts; check them against the exact part's sheet.

| Rule | Here (traced, model; the bench checks each limit) | Limit used |
|---|---|---|
| ACTIVE to READ or WRITE | 3 T = 70 ns | 18 ns |
| READ or WRITE to the next ACTIVE or REFRESH | 5 T = 117 ns or more | write recovery + tRP, 33 ns |
| ACTIVE to REFRESH; to ACTIVE | 8 T = 188 ns; 9 T, or more | 60 ns |
| REFRESH to ACTIVE | 8 T = 188 ns | 80 ns |
| a command to a bank whose precharge is pending | cannot happen: accesses do not overlap | |
| start-up | 282 us, PRECHARGE ALL, 8 refreshes, mode register 0x220, 8 T apart, BA 0 | 200 us, 2 refreshes |
| refresh | one per 328 clocks: 8192 in 63.0 ms; longest gap 8.2 us | 64 ms |

**What changed against `rtl/sdram.sv`**

- *Refresh.* Upstream's 780 clocks were worked out for 100 MHz; at 42.67 MHz a refresh of all rows takes 150 ms. Here 328.
- *One refresh at a time.* Without cartridge reads upstream waits for twice the interval, then sends two refreshes back to back, and a read behind them takes 22 clocks instead of 6.
  Here an idle controller refreshes at interval + 16, one at a time.
- *Registered data pins.* Upstream passes the pins straight to the CPU for one clock. Here all data registers load on every clock, as the I/O cells need, and a word arrives **one clock later**.
- *Declarations.* A state variable had its initial value inside the always block. Quartus Prime Pro would apply it on every clock and the controller would never leave its start-up.
- **The clock in which a command leaves did not move.** The address must be taken in the same clock as upstream's: a read of FFC0-FFFF changes the MegaCart page one clock before (`cv_addr_dec.vhd`).

**The CPU does not wait for the SDRAM**, so what counts is whether the byte is there when the Z80 takes it. Edges are counted from the one at which the controller sees `rd` (traced in `T80pa`, `cv_clock`):

| Read | Taken at edge | Ready after edge: normally | worst here (model, simulated) | worst upstream (model) |
|---|---|---|---|---|
| Opcode, with the console's wait state | 31 | 7 | 16 | 22 |
| Data | 23 | 7 | 16 | 22 |
| Opcode after DD CB or FD CB | 19 | 7 | 16 | 6: the prefix was just read, so no double refresh |
| First fetch after a savestate load | 19 to 22 | 7 | 16 | 22: too late at times |

So the CPU sees the same bytes in the same clocks as on the DE10-Nano, and the rare late fetch after a savestate load is gone.

**Capture phase.** Data is taken 3 T after READ leaves, so phase + round trip must reach T - tOH. Upstream's 180 degrees (11.7 ns) should fail here. Carrying over the window another core
measured on this board, the lower edge is at 15.4 to 16.9 ns and the upper near 21.9 ns. **Start: 19400 ps** (`de25/core_mhz`); sweep 15500 to 22000 on the board.
The bench's own window, with assumed delays (clock path less `clk_sys`'s / pin to register): 18000 to at least 23000 at 2.0/1.0 ns, 17000 to 22000 at 3.3/1.5, 14000 to 20000 at 4.5/2.5. 11719 (180 degrees) passes in none.

## Download

`MISTER_OCRAM_FIO` sends a byte every `GAP` + 2 = 7 clocks. A write takes 4 to 13 and upstream connects no wait, so the core gets
`ioctl_wait = ioctl_download & ~sdram_ready`. Traced: with the strobe up after edge 0, `ioctl_wr` is up after 2, `ready` down after 3, and the lane looks up to edge 5. The wait also keeps
`ioctl_addr` still until the controller has taken it, and holds the first byte until the SDRAM's start-up is over. Simulated at `GAP` 4 to 7: every byte is written once, in order; without the wait 3252 of 6000 arrive.

## Block RAM

BIOS 8 KB (`rtl/bios.mif`), CPU RAM 32 KB, VRAM 16 KB: `rtl/bram.vhd`'s `spram` comes from the framework's `ram_a5.vhd` / `ram_a5.sv`, 28 M20K.
**The `.mif` path is from the project folder: check in the first synthesis report that the BIOS was read.**

Its read-during-write value is undefined, where the original gives the new data. Nobody uses that value: in the lockstep bench the copy gets a random byte there and upstream the new data
(CPU RAM and VRAM, 276127 writes), and no output differs. The reasons, traced:
- CPU RAM: a write lasts one clock (`ce_10m7`), the address stays, and the CPU takes data on a later clock.
- VRAM: `vdp18_cpuio` uses the word at the end of an access slot. A write and a read could meet only with two VDP accesses in one slot of 375 ns; an `OUT` takes 11 Z80 clocks, 3 us.
- Savestates: writing the RAMs (load) and reading them (save) are separate passes, with the machine frozen.

## The VHDL copies

| File | Edit | Why |
|---|---|---|
| all with instances | `entity work.X` for `work.X` | Quartus Prime Pro is stricter; not shown that it refuses the short form |
| `T80` | `ioq and "000000111"` for `x"7"` | 9 against 4 bits: an error in Pro (13825) |
| `sn76489_audio`, `ym2149_audio` | the DAC table is a `constant` | it was a signal with an initial value and no driver. If Pro ties it to 0, that chip is silent without an error |
| `sn76489_audio` | `ready_x <= '1'` in the idle state | a real bug, below: a reset in the middle of a sound write leaves `ready_r` at 0 for ever. Equal in every other state |
| `cv_console`, `vdp18_ctrl`, `cv_por` | `pragma translate_off` regions gone | the access logger opens a file; it must not depend on how Pro reads the pragma |
| `cv_console`, `T80pa` | expressions in port maps have signals; `audio_o` is a `std_logic_vector` | safer at the language boundary; no change in logic |
| `cv_console` | the two bytes of WZ in the right order | a real bug, below |
| `cv_ctrl` | the clocked half of a mixed process is a process of its own | the same statements |
| `vdp18_hor_vert` | asynchronous reset to the constant | it was reset to a signal that is constant |

Upstream's block RAM file, `T80s.vhd` and the DE10-Nano's `rtl/pll*` are not in `de25/files_de25.qip`.

## Other edits in `ColecoVision.sv`

- 24 names were used before their declaration. Pro makes such a name an undriven 1-bit net without an error (the savestate RAM address among them). They are declared at the top.
- `ctrl_p6` was a `wire` assigned in an `always_comb`: Pro stops there. `ctrl1` lost an initial value beside an `always_comb`.
- `HDMI_BLACKOUT` and `HDMI_BOB_DEINT` are tied to 0; upstream never assigns them.
- `CONF_STR` field 1 carries `SYS_LW_CAPS`.

## Links and macros

The reason for each macro is beside it in `ColecoVision_DE25.qsf`.

| Data | Path |
|---|---|
| Cartridges | `MISTER_OCRAM_FIO` |
| Pads | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Savestates (48.5 KB each), keyboard; slot, status and messages from the core | the serial link. The machine is frozen while a savestate moves, so its speed has no effect on the game |

Not used: `MISTER_LW_EVT` (the host does not serve it, so the slot, status and messages go over the serial link with or without it; it costs 125 to 183 ALMs and
excludes `MISTER_OCRAM_EVT`), `MISTER_FB`, `MISTER_DE25_DDRAM2*`, `MISTER_DE25_UP`. The core uses no DDR, user port, ADC or UART.

Upstream has no SDC. `ColecoVision_DE25.sdc` holds one line: the PLL's `locked` into a synchroniser is a false path. Look at the recovery path of `m1_wait` in `cv_console` in the timing report:
it is cleared by a register, asynchronously, on the same clock.

## Size, estimated

No fit report of the DE10-Nano build was found. The shell with the OCRAM mailbox is about 13,000 ALMs (fitted: 12,906 in SNES, 13,151 in NES).
On top of it, all inside `emu`: `hps_io`, the video mixer, hq2x and the crop, 1,000 to 2,500; one Z80, one VDP, two sound chips and the savestates, 4,000 to 6,000 (both estimates).

| | Estimate | Of |
|---|---|---|
| ALMs | 18,000 to 21,500 | 46,800: 38 to 46 % |
| M20K | 82 to 97 | 358: 23 to 27 % |
| DSP | 35 to 45 | 188 |

**A first fit below about 17,000 ALMs means logic was probably swept away**, not good luck. The total alone does not prove the opposite: read the fit report by entity, and see that
under `emu|console` the Z80, the VDP, both sound chips, and beside it `savestate`, are there with a believable size. Timing should be easy at 23.4 ns.

## Faults known in the framework at 152b982

From the audit of 2026-12-24. They are being fixed centrally; nothing is patched here.

| Item | This core |
|---|---|
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: read the timing, SDC and IP messages by hand (below) |
| C5: nobody checks the SDRAM pins' I/O registers | applies: a step of its own after the first fit (below) |
| C8, C10, C11, C23, C26, C27, C31: `vsync_adjust=2` tears until it is in phase, refused modes, HDMI settings, LEDs inverted, link and PLL recovery | common to all cores |
| C4: macros and SDC of the DE10 project | checked: there are none |
| C15: LBA, count and direction must hold from request to ack | met: `savestate.sv` moves `blk` only after `sd_ack` has fallen and `slot_r` only when idle; the count is constant. The rule is for the OCRAM sector slot, which this core does not build |
| C9: 1080p above 60 Hz | not touched: 59.52 Hz |
| C12, C29, C30: sector and mount slots over OCRAM or LW | not built |
| C7, C14, C21: `arcade_video`, `screen_rotate`, `video_cleaner`, `sd_card` | not used |
| C13, C25, C28, C32: core DDR, fabric LPDDR4, a core's framebuffer | not used |
| C20: clocks from the core's own SDC | none are created |
| C22, C24: ADC, UART | not used |

## Risks

1. The SDRAM phase. Only a board can settle it; the window should be several ns wide.
2. Quartus Prime Pro reading something its own way, without an error. In the first synthesis report look for: undriven or implicit nets (accept no 16788, 16746 or 16749), the BIOS contents,
   latches, and in the power-up report `ready_r`, `noise_lfsr_r` and the tone flip-flops of `sn76489_audio`, which have no reset.
3. The pixel `case` in `vdp18_ctrl` has negative choices (`num_pix_spr_v`): see that no branch is reported as unreachable.

## Owed before the first build

Nothing of the core's own. Of the framework's benches, those not listed under "Checks that were run" have not been run on this tree; its framework files are 152b982's, unchanged.
`tb/de25/top.sh`, `de10_same.sh` and `de10_same_faults.sh` are for the Template only (the last two need its base commit): `coleco_lint.sh` and `coleco_same.py` do their work here.
Then a build with `de25/tools/build.sh`, and `port-check.py --post`.

## After the first fit, before any board run

1. **The SDRAM pins' I/O registers**, before the phase sweep. The fitter only warns when it cannot place one, no tool reads it, and the phase would then change from build to build.
   In the fit report's pin tables all 16 `SDRAM_DQ` rows must show an input, an output and an output enable register, and every driven `SDRAM_A`, `SDRAM_BA`, `SDRAM_DQMH`, `SDRAM_DQML`,
   `SDRAM_nRAS`, `SDRAM_nCAS` and `SDRAM_nWE` an output register. `SDRAM_CLK`, `SDRAM_CKE` and `SDRAM_nCS` have none by design.
   One `dq_oe` drives 16 pins, and `SDRAM_A[12:11]` also drive the two mask pins, so the fitter has to duplicate those registers. The NES port has the same form.
2. Timing met in the final `sta.rpt`, no unconstrained clock, and no critical warning from an SDC file. Do not trust the script's exit code alone.
3. The core PLL's frequency and phase as asked for: 42.666667 MHz, 19400 ps.
4. The points under "Risks" 2 and 3, and the size by entity.

## Checks that were run

The tools must be on PATH (GHDL, Verilator, yosys with slang, Icarus 12 or `DE25_TB_IMAGE`). The first four take 5 s, 30 s, 8 minutes and 75 s.

| Check | Result |
|---|---|
| `tb/de25/coleco_ghdl.sh` | passed: 24 VHDL files analysed, `cv_console` elaborated |
| `tb/de25/coleco_lint.sh` | passed: `de25_top` with this core's macros, 0 errors; GHDL's netlist has no warning and no latch; no implicit, undriven or doubly driven net of `emu`; the five kinds of narrowed connection are upstream's and named in the script. 6 planted faults seen, each as its own kind |
| `tb/de25/coleco_lock.sh` | passed: the ten VHDL copies in lockstep with upstream's originals, BIOS and random programs, 34.8 million clocks, 24 savestate loads, no output differs (upstream has the `ready_x` repair, and WZ is compared swapped). 9 planted faults seen |
| `tb/de25/coleco_sdram.sh` | passed: strict chip model, 8 runs of 12000 reads, worst ready after edge 16, longest refresh gap 8.2 us; 11 planted faults caught. `sweep`: the window above |
| `tb/de25/coleco_same.py` | passed: `ColecoVision.sv` without the macro is `af4d36f`'s, 631 lines |
| `tb/de25/coleco_vhdl.py` | passed: 10 copies |
| `de25/tools/port-check.py --pre ColecoVision_DE25` | passed, 0 findings; also with the newer script of the framework's next version, which reads `de25/de10_revision` |
| `de25/tools/lint-a5.sh --strict` | passed, 30 listed, all in the framework; with the fetched baseline the 59 HPS and EMIF pin lines are the baseline's. Without a baseline it needs `--allow-missing` |
| `tb/de25/static.sh` | passed: 12632 checks with the baseline, 10712 without |
| the framework's `manifest.sh`, `powerup.sh`, `parity.sh`, `si5332.sh`, `hdmi.sh`, `same16754.sh` | passed on this tree (`same16754.sh` needs Icarus 12) |
| framework files against `152b982` | the same |

Not simulated: `savestate.sv`, `savestate_keys.sv` and the video chain (upstream's text, unchanged), and the core together with the framework.

## Board test plan

1. The SDRAM phase, first (after the I/O register check above): a RAM tester around this controller, 15500 to 22000 ps; then the middle of the window into `de25/core_mhz`.
2. Donkey Kong and Zaxxon; a MegaCart of 128 KB or more (page switching); the largest image to hand, 1 MB if there is one.
3. A Super Game Module title (32 KB RAM and the AY chip); "RAM Size" 1 KB, 8 KB and SGM.
4. An SG-1000 game, and one that needs the RAM at 2000-3FFF.
5. Both sound chips by ear: noise and all three tones. Silence points at the DAC tables or the power-up values above.
6. Keypads from the pad and the keyboard, both players; "Purple Tr" and "Blue Tr". There is no spinner to test: upstream ties its inputs (`ctrl_p7`, `ctrl_p9`) to 1 on both boards.
7. Border on and off, hq2x, scanlines, `vsync_adjust=2`.
8. Savestates in slots 1 and 8; one made on a DE10-Nano; one of another game, which must be refused; load after half a minute in the BIOS screen.
9. Reset, a second cartridge without a reset, ten downloads of the same image compared by behaviour.

## Framework requests

- `lint-a5.sh` rule (1) does not see an initial value inside an always block when the variable has a typedef'd type (`state_t state = STATE_STARTUP;` in `rtl/sdram.sv`). That is the most dangerous form.
- `Template_DE25.qsf` sets `MISTER_LW_EVT`, which no host serves; new ports copy it.
- The benches' `de25_pll_core` stub has one output. Every core with an SDRAM needs two; each port now replaces the stub in its own script.

## Upstream's, for the record

Not reported anywhere. The first five are handled under `MISTER_DE25` or in the copies.

- `cv_console.vhd` saves WZ (MEMPTR) low byte first and loads it high byte first. After a load the undocumented flag bits 3 and 5 of the next `BIT n,(HL)` can be wrong. The file format is right, so old states load correctly here.
- `sn76489_audio.vhd`: a reset while a write to the sound chip begins hangs the console until the core is loaded again. `ready_r` falls at once, the state machine moves only at the next sound clock;
  if the reset ends the write in between, `ready_r` stays 0 in the idle state and the CPU waits for ever; nothing resets `ready_r`, so by reading a second reset does not help. Simulated (`coleco_lock.sh`): 8 of the 24 clocks before a write is taken do this to upstream's text, none to the copy.
- `rtl/sdram.sv`: the refresh interval is for 100 MHz; the double refresh leaves a data read 1 clock to spare, and can make the first fetch after a savestate load up to 3 clocks late.
- The download has no `ioctl_wait` and relies on a slow host.
- `HDMI_BLACKOUT` and `HDMI_BOB_DEINT` are not assigned.
- `SDRAM_CLK` is `~clk_sys` through the fabric, not a DDR output register.

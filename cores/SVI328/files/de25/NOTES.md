# Spectravideo SVI-318 / SVI-328 on the DE25-Nano

Status: **ported, elaborated and simulated; built (3ffb38e: 18,526 ALMs, setup slack +0.278 ns). Run on a board as `de25-svi328-20261225`: starts.** See "Checks that were run".
Figures say where they come from: *traced* (followed by hand in the source), *simulated*, *computed*, *estimate*.

Upstream base: `b61a72f` (release 20261118). Framework: Template_MiSTer `de25-framework-ddr` at `152b982`, copied unchanged in one commit. The revision is `SVI328_DE25`.
Missing against the DE10-Nano: `vsync_adjust` 1 and 2 with the PAL picture in the
standard 1080p50 mode, until framework fixes C8 and C9 ("Low lag in PAL"); disk speed ("Disks and tape saving"); and what the board or the framework does not offer to any core:
analog video, direct video, S/PDIF and ALSA, and the host's `hdmi_audio_96k`, `dvi_mode` and `hdmi_limited` settings (`de25/README.md`, section 10).

## Framework update, 2026-12-25

`sys/`, `sys/de25/`, `de25/` and the framework's benches are now `de25-framework` at `dddef12`, in one commit; where these notes name `152b982`, they tell the history.
`hps_io` has a new input there, `save_idle` (DE25 only). It stays open: the host reads "not known" (`docs/DE25.md`, SAVE_STAT). C22 (the ADC) is in it: `SVI_TAPE_ADC` is set, and the menu has its row "Tape Input" back.
Run again on this framework, with the results the tables below give: `svi_ghdl.sh`, `svi_lint.sh`, `svi_units.sh`, `svi_sdram.sh`, `svi_lock.sh` (runs, run with `adc`, faults), `svi_same.py`, `port-check.py --pre` and `lint-a5.sh --strict --allow-missing`.

## The DE10 text

Five upstream sources changed: `Svi328.sv`, `rtl/tape_overlay.sv`, `rtl/sv801/wd1793.sv`, `rtl/sv806/sv806.sv`, `rtl/sv806/um6845r.v`. Without `MISTER_DE25` each is upstream's, byte for byte: `tb/de25/svi_same.py` shows it
without a simulator. Everything else is in new files. VHDL has no preprocessor, so five VHDL files have a copy in `de25/rtl/*_a5.vhd`; `tb/de25/svi_vhdl.py` holds every edit,
makes the copies (`--write`) and checks them. `sys/` is the framework's: 16 of its files differ from the ones upstream had.

The DE10 revision is `SVI328` (`SVI328.qsf`; `de25/de10_revision` names it for the framework's port-check). It sets no active `VERILOG_MACRO` and lists no SDC of the core, nor does `files.qip`. So there is nothing to carry over.
`ALLOW_POWER_UP_DONT_CARE` is ON there and OFF here, as in every DE25 project.

## Clocks

| Clock | Use | DE10-Nano asks for | Here | Error |
|---|---|---|---|---|
| `clk_sys` | everything, by clock enables | 42.954545 MHz | 42.954545 (50 MHz x 189 / 4 / 55) | +0.011 ppm |
| `clk_sdram` | the `SDRAM_CLK` pin only | `clk_sys` inverted in the fabric | the same, 19400 ps late | +0.011 ppm |

- One fixed IOPLL on BF23's 50 MHz. The trimmable V16 input feeds the HDMI pixel clock only. No cascade, no retuning: PAL and NTSC are line counts in the VDP (313 and 262 lines).
- Every ratio is exact, because all rates are enables: Z80 /12 (3.579545 MHz) or /3 in tape turbo, VDP /4 and /8, PSG and disk controller /24, SV-806 12 MHz from an accumulator.
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`, the ones another core has fitted with.

## SDRAM

It holds the tape image and the cartridge image, from which `svi_megarom` copies pages. **All CPU memory is block RAM, so the SDRAM's latency cannot change the machine.**
`de25/rtl/sdram_a5.sv` is the ColecoVision port's file (upstream's `rtl/sdram.sv` is the same in both cores); only four comments differ. T = 23.28 ns, CAS latency 2, single accesses with auto precharge, one at a time.
Limits are the slowest figures seen for this family of 1.8 V parts; check them against the exact part's sheet.

| Rule | Here (traced) | Limit used |
|---|---|---|
| ACTIVE to READ or WRITE | 3 T = 69.8 ns | 18 ns |
| READ or WRITE to the next ACTIVE or REFRESH | 5 T = 116 ns or more | write recovery + tRP, 33 ns |
| ACTIVE to REFRESH; to ACTIVE | 8 T = 186 ns; 9 T, or more | 60 ns |
| REFRESH to ACTIVE | 8 T = 186 ns | 80 ns |
| a command to a bank whose precharge is pending | cannot happen: accesses do not overlap | |
| start-up | 282 us, PRECHARGE ALL, 8 refreshes, mode register 0x220, 8 T apart, BA 0 | 200 us, 2 refreshes |
| refresh | one per 328 clocks: 8192 in 62.6 ms | 64 ms |

**What changed against `rtl/sdram.sv`:** the state variable had its initial value inside the always block, which Quartus Prime Pro would apply on every clock, so the controller would never leave its start-up
and every download would hang, the BASIC ROM too; the refresh interval (upstream's is for 100 MHz: here all rows would take 149 ms); one refresh at a time; registers at the data pins.

**Who reads, and by when** (`rtl/svi_sdram_arb.sv`, one byte at a time):
- `ready` on a read comes one clock later than upstream's, in the same clock as the word, which is then held. (Upstream raises `ready` a clock before its word.)
  The arbiter takes the word in the clock after `ready` (`WAIT`, `TAKE`), so it is right with both. A read of a new word costs 12 clocks in place of 11.
- MegaROM: a 16 KB page takes about 3 to 4 ms of the 125 ms before it is shown.
- Tape: up to 17 reads, some 10 us, at the start of a block. Upstream has the same gap.

**Capture phase.** Data is taken 3 T after READ leaves. Upstream's 180 degrees (11.6 ns) should fail here. Carrying over the window another core measured on this board, the lower edge is at 15.3 to 16.8 ns
and the upper near 21.8 ns (computed). **Start: 19400 ps** (`de25/core_mhz`); sweep 15500 to 21500 on the board. If the phase is wrong, tapes and cartridges over 64 KB fail;
BASIC, smaller cartridges and disks still work, so it is easy to tell apart.

## Download

`MISTER_OCRAM_FIO` sends a byte every `GAP` + 2 = 7 clocks. Upstream's `ioctl_wait = ~sdram_rdy` is fast enough. Traced: with the strobe up after edge 0, `ioctl_wr` is up after 2, `ready` down after 3, and the lane
(`sys/lw_lane.sv`, state `S_ACK`) looks up to edge 5. The wait also covers the SDRAM's start-up. The BASIC ROM and `boot1.rom` go to block RAM and never wait. The units that watch a tape's bytes go by
(`svi_tape_hint`, `svi_tape_status`, `svi_megarom`) take each byte in one clock (traced). The serial link remains as the fallback: leave the FIO macros out.

## Block RAM

| RAM | Shape | M20K (estimate) | Form |
|---|---|---|---|
| CPU memory, the whole mapper space | 256K x 8 | 128 | `spram` in `de25/rtl/svi_ram_a5.sv` |
| VRAM | 16K x 8 | 8 | the same |
| MegaROM pages | 32K x 8 | 16 | inferred, unchanged |
| Sector buffers, two drives | 2K x 8 each | 2 | `wd1793_dpram` in `de25/rtl/wd1793_dpram_a5.sv` |
| SV-806 display RAM | 2K x 8 | 2 | two copies, in `sv806.sv` |
| SV-806 character ROM, tape save buffer | 4K x 8, 1K x 8 | 3 | inferred, unchanged |

- **`spram` keeps the DE10's new data on a write.** The framework's block gives an undefined word there, and the Z80 wrapper loads `DI_Reg` in write cycles too (`t80sv_all.sv`, `g_pa`, T3). Nine registers of bypass settle it.
- **SV-806 display RAM:** the CPU may write the cell the CRTC is reading, and both ports must then read the old byte. Two arrays written together, each read once, give exactly that; one true dual-port block would not.
- **`wd1793_dpram_a5.sv` is written for every core with this module** (CoCo2, CoCo3, SAM-Coupe, Oric, SharpX1, SharpMZ, FM-7): upstream's name and ports around the framework's `a5_tdp`. Put upstream's module under
  `` `ifndef MISTER_DE25 ``: it writes one array from two `always_ff` blocks.

## Disks and tape saving

Three images (Disk A, Disk B, Tape save), single sectors of 512 bytes, written as well as read. They travel over the serial link. The controller waits for a sector without a time limit
(`wd1793.sv`, `STATE_WAIT_READ_2` and `STATE_WAIT_WRITE_2`), so the link's speed changes loading times and nothing else. A sector takes about 1.4 ms there (computed), longer than on the DE10-Nano.
**Needs framework: a lane for written blocks.** It will sit behind the same `sd_*` ports, so nothing here has to change.

**The block address is held** from the request to the end of its acknowledge (`lba_h` in `wd1793.sv`). Upstream's `sd_lba` follows the side latch, which any `OUT 38h` can change while a sector is on its way.
Traced: `sd_block` is set one controller tick (24 clocks) before the request rises, so the held address is the right one. `tape_rec.sv` already has its address in a register.

## Tape input

The board has an ADC, a TLA2518 (tape on J5 pin 2), which `sys/ltc2308.sv` reads behind the DE10's ports (`docs/DE25-ADC.md`). `SVI_TAPE_ADC` is set and `Svi328.sv` has upstream's `ltc2308_tape`, the only driver of `ADC_BUS`.
Without it the `Tape input` row is out of the menu, bit 15 of the status reads 0 (a settings file from a DE10-Nano may have it set, and would mute the tape file), and the signal is a silent tape. When the fix is in:

3. Do step 9 of the board test plan, and update the README.

## The VHDL copies

| File | Edit | Why |
|---|---|---|
| `cv_console`, `vdp18_core` | `entity work.X` for `work.X` (13) | Quartus Prime Pro is stricter; not shown that it refuses the short form |
| `cv_console` | the two `ls74` of the M1 wait state are one process on `clk_i` with an enable | they were clocked by the CPU's enable, and one preset the other: an unconstrained clock |
| `cv_console` | expressions in port maps have signals; `jt49_bus`'s port names are spelled as in the Verilog; four signals nobody drives or reads are gone | safer at the language boundary; no change in logic |
| `cv_console`, `vdp18_ctrl`, `cv_por` | `pragma translate_off` regions gone | nothing depends on how Pro reads the pragma |
| `vdp18_hor_vert` | the line counter is loaded by the clock during reset | PAL or NTSC decides its first value at run time, and this device has no asynchronous load of a signal |

- *M1 wait.* The new process changes `WAIT_n` one `clk_sys` later. The CPU looks at it only with `CEN_n`, two clocks or more after `CEN_p` even in turbo (`t80sv_all.sv`, `g_pa`). Simulated beside upstream's two flip-flops: 133,310 looks, no difference.
- *Line counter.* Only the clock in which it enters reset differs. `cfg`, which selects PAL, is latched during the same reset, so the value on release is the same. Simulated beside upstream's: 12 million clocks with resets of 1, 2 and 1000 clocks.

`rtl/bram.vhd`, `rtl/74ls74.vhd`, `rtl/sdram.sv` and `rtl/pll*` are replaced. `rtl/YM2149.sv` and `rtl/sn76489/` are in upstream's `files.qip`, but nothing uses them; they are left out.

## Other edits

- 65 names in `Svi328.sv` (27), `wd1793.sv` (28) and `um6845r.v` (10) were used before their declaration. Pro makes such a name an undriven 1-bit net without an error. They are declared at the top; `de25/tools/fwdref_scan.py` finds none left.
  By hand: the names that reach `sdram`, `video_mixer` and `video_freak` through `.*` are all declared above them.
- `RESET` passes through `de25_rst_sync`: it takes effect at once and ends in step with `clk_sys`.
- A read on its way to the SDRAM keeps its address when a download starts (`sdram_dl_a`; "Upstream's").
- `CONF_STR` field 1 carries `SYS_LW_CAPS`.
- `tape_overlay.sv`: three `always_ff` blocks are plain `always` here. An `initial` block writes the same registers, which the standard forbids beside `always_ff`; Pro might refuse it. No change in logic.

## Links and macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link, picture and sound, `vsync_adjust=2` |
| `MISTER_LW_PAD` | the two joysticks |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the menu, and ROM, cartridge and tape downloads |
| `SVI_TAPE_ADC` | the tape input from the board's ADC, "Tape input" |

Keyboard, disks, tape saving and the "Tape ready" message use the serial link. Not used: `MISTER_LW_EVT` (no host serves it), `MISTER_FB`, `MISTER_DE25_DDRAM2*` (the core uses no DDR), `MISTER_DE25_UP`.
`SVI328_DE25.sdc` holds one line: the PLL's `locked` into a synchroniser is a false path.

## Size, estimated

No fit report or published figure of the DE10-Nano build was found. The shell is 11,700 to 13,200 ALMs; one Z80, one VDP, one PSG, one PPI, two disk controllers, a 6845 card, the tape units and the video helpers add 5,000 to 8,000.

| | Estimate | Of |
|---|---|---|
| ALMs | 16,700 to 21,200 | 46,800: 36 to 45 % |
| M20K | 213 to 228 | 358: 60 to 64 % |
| DSP | 35 to 45, none in the core | 188 |

**A first fit below about 16,000 ALMs means logic was swept away**, not good luck; fewer than 150 M20K under `emu` means a RAM went missing. Timing should be easy at 23.3 ns.
The path to read first: the 128 blocks of the CPU memory, their multiplexer, and the CPU's data bus.

## Faults known in the framework at 152b982

From the audit of 2026-12-24. They are being fixed centrally; nothing is patched here.

| Item | This core |
|---|---|
| C22: ADC | "Tape input" above |
| C15: LBA, count and direction must hold from request to ack | met, see "Disks" |
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: read the timing, SDC and IP messages by hand (below) |
| C5: nobody checks the SDRAM pins' I/O registers | applies: a step of its own after the first fit (below) |
| C8 and C9: `vsync_adjust=2` before it is in step; the 148.5 MHz limit | "Low lag in PAL" below |
| C10, C11, C23, C26, C27, C31: refused modes, HDMI settings, LEDs inverted, link and PLL recovery | common to all cores |
| C4: macros and SDC of the DE10 project | checked: there are none |
| C7, C14, C21; C12, C29, C30; C13, C25, C28, C32; C20; C24 | not touched: no such module, no sector or mount slot, no DDR, no clock of its own, no serial port |

### Low lag in PAL

With `vsync_adjust` 1 or 2 the host first asks for the pixel clock that fits the core's frame rate; with 2 the loop then trims what is left, within about 2,000 ppm. So what counts is
whether that clock is at most 148.5 MHz (C9). All computed; the last column is the distance to the nearest setting the PLL can make, or to the clock it keeps.

| Picture | 1080p, line of 2200 | 1080p50, line of 2640 | 720p, line of 1650 or 1980 |
|---|---|---|---|
| PAL, 50.159 Hz (the default) | 124.143 MHz, within 200 ppm | **148.972 MHz, refused; 3,180 ppm away** | 62.1 or 74.5 MHz, within 200 ppm |
| SV-806, 50.07 Hz (12 MHz, 756 x 317) | 123.930 MHz, within 200 ppm | 148.716 MHz, refused; 1,450 ppm away | 62.0 or 74.4 MHz, within 200 ppm |
| NTSC, 59.923 Hz | 148.309 MHz, within 200 ppm | not a 60 Hz mode | 74.2 or 89.0 MHz, within 200 ppm |

- **PAL in standard 1080p50:** the clock stays at 148.5 MHz. The low-lag loop is too far away to lock, and the framework goes to one buffer all the same, so the picture tears for as long as it runs.
  With `vsync_adjust=1` it drops a frame about every 6 s, as with 0. Way round: 0; 720p; or a custom mode with a line of 2631 clocks or fewer in place of 2640.
- **Everywhere else** 2 can lock, but may tear for many seconds first (C8). The SV-806 picture in 1080p50 has little trim to spare, so it takes the longest.
- The cure is in the framework and the host (C8: three buffers until in step; C9: a shorter line). Nothing to change in the core.

## Risks

1. The SDRAM phase. Only a board can settle it; the window should be several ns wide.
2. Quartus Prime Pro reading something its own way, without an error. In the first synthesis report look for undriven or implicit nets (accept no 16788, 16746 or 16749 in a core file), latches, and in the
   power-up report `state` of `sdram`, `wait_n_s`, `m1_wait_q` and `por_cnt_q`.
3. The mixed-language edges: `cv_console` (VHDL) holds `t80sv_T80pa`, `jt49_bus` and `jt8255` (Verilog) as components. See in the report that all three are there with their ports connected.
4. The benches are simulations of the source, not of the netlist: what Pro makes of it shows in its reports only.

## Before the first build

Nothing of the core's own is owed. After a change, run these again (tools on PATH: verilator 5, iverilog 12, ghdl, yosys with slang, a C++ compiler):

```
sh tb/de25/svi_ghdl.sh                     # GHDL: analysis, elaboration and synthesis of the VHDL list, latches refused
sh tb/de25/svi_lint.sh                     # de25_top with this core's macros: Verilator, slang, and yosys' driver and loop check of emu
sh tb/de25/svi_units.sh                    # the RAM forms, the M1 wait and the line counter beside upstream's text
sh tb/de25/svi_sdram.sh                    # strict chip model, downloads at GAP 4 to 7, tape and page reads, 10 planted faults
sh tb/de25/svi_sdram.sh sweep              # the simulated phase window
sh tb/de25/svi_lock.sh runs 200 1 2 3      # the whole machine, upstream's text beside the port's, 200 million clocks a seed
sh tb/de25/svi_lock.sh faults              # 13 planted faults, each must be seen
```

Then a build with `de25/tools/build.sh`, and `port-check.py --post`.

## After the first fit, before any board run

1. **The SDRAM pins' I/O registers**, before the phase sweep: in the fit report's pin tables all 16 `SDRAM_DQ` rows must show an input, an output and an output enable register, and every driven address, bank, mask and
   command pin an output register. `SDRAM_CLK`, `SDRAM_CKE` and `SDRAM_nCS` have none by design. Without them the phase changes from build to build.
2. Timing met in the final `sta.rpt`, no unconstrained clock, and no critical warning from an SDC file. Do not trust the script's exit code alone.
3. The core PLL's frequency and phase as asked for: 42.954545 MHz, 19400 ps.
4. The points under "Risks" 2 and 3, and the size by entity.

## Checks that were run

| Check | Result |
|---|---|
| `tb/de25/svi_same.py` | passed: the five changed sources without the macro are `b61a72f`'s |
| `tb/de25/svi_vhdl.py` | passed: 5 copies |
| `de25/tools/port-check.py --pre SVI328_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | passed, 30 listed: 28 in the framework, no `.pin` file and no fit report here |
| `tb/de25/static.sh` | passed: 12632 checks, with the HPS baseline |
| `tb/de25/svi_ghdl.sh` | passed: 18 files, no latch, no warning but the three Verilog modules that GHDL does not see |
| `tb/de25/svi_lint.sh` | passed: no error; no implicit, undriven or doubly driven net, no loop, no unexplained narrowing in the core; 7 planted faults named. The project has `SVI_TAPE_ADC` and the framework's `ltc2308.sv` |
| `tb/de25/svi_units.sh` | passed: 200,000 clocks of the RAMs, the M1 wait, the line counter; a RAM without the bypass is seen |
| `tb/de25/svi_sdram.sh` | passed: 8 runs, 2 controls, 10 planted faults. Longest gap between refreshes 8.2 us |
| `tb/de25/svi_sdram.sh sweep` | 19400 ps lies in all three assumed windows: 18000-23000 (and up), 16000-21000, 14000-20000 |
| `tb/de25/svi_lock.sh` | passed: 8 seeds of 200 million clocks (1,900 PAL frames in all) and one with `adc`, no difference; 13 planted faults seen |
| the framework's `run.sh`, `f2h_ocram`, `lp4b S L D G`, `ddr_ll T`, `pclk` (6 benches), `si5332`, `hdmi`, `same16754`, `manifest`, `powerup`, `parity` | passed, but for the lint arm `V` of `run.sh`: Verilator 5.053 warns PROCASSINIT on the framework's unchanged text, and the arm wants silence |
| `de25/tools/fwdref_scan.py` over the Verilog list | none in the core (65 before the port). Four in three framework files: `gamma_corr`, `hq2x`, `scandoubler` |
| framework files against `152b982` | the same |
| Python scans: names nobody declares, initial values inside always blocks, SystemVerilog keywords in `.v` files | none in the core |

**What the lockstep covers** (`svi_lock.sh`): `emu` whole, both texts, on one host; a random Z80 program of our own in the BASIC ROM's place that uses the VDP, PSG, PPI, keyboard, all memory banks,
cartridge and megaROM, disks (read, change, write), the tape player and recorder and the 80-column card, with resets, new cartridges, tapes and settings meanwhile. Compared on every clock: CPU bus, memories, picture, sound, sector requests, tape, LEDs.
Not covered: the real SDRAM controller (a stand-in in both; its own bench has it), `hps_io` and the framework, real software.
Upstream's block address does move under an open request there; the port's stays (the reason for `lba_h`).

## Board test plan

The tester supplies the ROMs, tapes and disks.

1. The SDRAM phase, first (after the I/O register check above): a RAM tester around this controller, 15500 to 21500 ps; then the middle of the window into `de25/core_mhz`.
2. The BASIC prompt in PAL and in NTSC, border on and off; `boot1.rom` present and absent; SVI-318 model and Standard memory.
3. A 32 KB cartridge, and Eject. A cartridge over 64 KB, watching its pages change for some minutes.
4. Tapes at 4x and at Normal, times against `docs/CASSETTE_STATUS.md`: Mr. Do! (`CLOAD`, `RUN`), Kung Fu Master (`BLOAD"CAS:",R`; its menu draws while the tape plays), Robocop. The counter and the total time of the overlay.
5. `CSAVE` into a blank file, then load it again.
6. Disk BASIC and CP/M from `.dsk`, on copies, with writes to both drives; two-sided disks.
7. 80 columns: Display on Auto, `WIDTH 40` and `WIDTH 80`; fast scrolling text, for wrong characters.
8. `vsync_adjust` 0, 1 and 2, in NTSC at 1080p60 and in PAL at 720p50 and 1080p50. Until C8 and C9 are fixed, 2 in PAL at 1080p50 is expected to tear without end: record it, and try the 2631-clock line.
   Sound, joystick swap, hq2x, scanlines; a settings file from a DE10-Nano with Tape input on ADC (a tape file must still load).
9. `Tape input = ADC`: a cassette player on J5 pin 2 and pin 10 (ground).

## Framework requests

- A lane for written blocks, above.
- `docs/DE25-ADC.md`, where the ADC work lists the cores, should say for SVI328: set `SVI_TAPE_ADC` and list `sys/ltc2308.sv`.
- `lint-a5.sh` rule (1) does not see an initial value inside an always block when the variable has a typedef'd type (`state_t state = STATE_STARTUP;` in `rtl/sdram.sv`).
- `sys/gamma_corr.sv`, `sys/hq2x.sv` and `sys/scandoubler.v` use registers above their declaration. They have built like that in other cores; the build's own list of allowed names does not hold them.
- An `a5_spram_sz` that returns the written word, as `altsyncram`'s NEW_DATA does; a two-output `de25_pll_core` in the benches' stubs.

## Upstream's, for the record

Not reported anywhere. All are handled under `MISTER_DE25` or in the copies.

- `rtl/sdram.sv`: the refresh interval is for 100 MHz while the clock is 42.95 MHz, so all rows take about 149 ms.
- `Svi328.sv`: a tape download that starts while a megaROM byte is being fetched switches the SDRAM's address under that read, so one byte of the hidden page can be wrong until the page is next loaded.
- `wd1793.sv`: `sd_lba` can move while a request is open.
- `sv801.sv`, `wd1793.sv`: the controller looks at the CPU's strobes every 24 clocks. With the CPU at four times the speed (motor on, tape not ended, `Tape speed` 4x) an `OUT` or `IN` is over sooner,
  so commands and data get lost. Seen in simulation, the same in both texts, and left as it is: software that uses the disk with the tape motor on is not known.
- `cv_console.vhd`: the M1 wait flip-flops use a clock enable as a clock.
- `tape_overlay.sv`: `initial` blocks write registers of `always_ff` blocks, which the standard forbids.
- `SDRAM_CLK` is `~clk_sys` through the fabric, not a DDR output register.

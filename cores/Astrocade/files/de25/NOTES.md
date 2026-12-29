# Bally Astrocade on the DE25-Nano: port notes

**Status, 2026-12-29: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano (starts, sound, keypad on a keyboard).** Size: 15,836 / 46,800 ( 34 % ) ALMs, 79 / 358 ( 22 % )
M20K blocks. The framework is Template_MiSTer 424dffe. Many games ask for a number first: use the number keys of a keyboard, or map the pad's buttons to them.
Everything below was written before the first build. Where it says "not built", "not run on a board" or "152b982", it describes that time.

Before the first build, 2026-12-24: Status: ported, elaborated and simulated, **not built, not run on a board**. No Quartus has run on this branch ("Checks"). The base is upstream's 5173e50. The framework is the Template's
`de25-framework` branch at 152b982, in one commit of its own.

The core's own DE10-Nano files are upstream's; `sys/` is not (next section). Verilog changes are under `` `ifdef MISTER_DE25 ``. VHDL has no preprocessor, so its changes
are copies in `de25/rtl/` that only the DE25 build lists. `tb/de25/astrocade_src.sh` proves both, for everything outside `sys/`.

## The DE10-Nano build

The DE10 project is `Astrocade.qsf`, revision `Astrocade` (`de25/de10_revision`). It sets no macro and lists no SDC of the core's, so there is nothing to carry over.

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

| Output | Use | DE10 asks | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: the console, the host link | 14.318180 MHz | 14.318182 MHz | +0.127 ppm |
| `outclk_1` | `CLK_VIDEO`: the video mixer | 57.272720 MHz | 57.272727 MHz | +0.127 ppm |

- 50 MHz x 63 = 3150 MHz, divided by 220 and 55 (`de25/tools/pll-search.py`; the IP may choose other counters with the same
  result). Against the true NTSC multiple the error is 0. If the IP generator refuses this VCO, M 126, N 5, C 88 and 22 gives
  the same clocks from 1260 MHz. Every other set is 92 ppm off or worse.
- The reference is the 50 MHz board clock (BF23), never the trimmable V16 input. No reconfiguration: the core is NTSC only.
- **Keep both outputs on one PLL.** The picture, the syncs and `status` go from `clk_sys` to `CLK_VIDEO` without
  synchronisers. That is correct while the ratio is exactly 1:4: `de25_lw.sdc` puts all clocks under `emu` in one group, so
  they are timed as related.
- `ENA` is `clk_sys`/2 (7.159 MHz), the CPU runs at 1.790 MHz. A line is 454 `ENA` ticks and a frame 526 lines (counters 0 to 453
  and 0 to 525, `rtl/bally_data.vhd:132-133`), so a field is 59.958 Hz. This is upstream's timing, kept.
- `emu` does not use `locked`, as on the DE10. The CPU is in reset while the host downloads the BIOS.
- PLLs: 4 of 11, at the Template's sites.

## Memory

The core uses no SDRAM, no DDR and has no saves, so neither memory's timing matters. The unused SDRAM pins are driven: chip 0
deselected, CKE low. Upstream floats them, which this board's shell must not see (`SDRAM_nCS2` is `~SDRAM_nCS`).

| RAM | Where | Size | M20K (estimate) |
|---|---|---|---|
| Screen and spare RAM | `rtl/bally_rams.vhd:106-133` | 14 x 2K x 8 | 14 |
| Cartridge, BIOS | `Astrocade.sv`, `rom` and `bios` | 2 x 8K x 8 | 8 |

- `de25/rtl/bram_a5.vhd` has `rtl/bram.vhd`'s `spram` and `dpram` on the framework's `a5_spram_sz`. **Do not list
  `de25/rtl/ram_a5.vhd`**: its `dpram` has the same name and other generics and ports.
- `dpram` is a single-port RAM: both instances leave port B open. `q_b` is 0.
- `spram`'s `enable` does nothing, as upstream (`BYPASS`, `rtl/bram.vhd:39`). Do not "repair" it: it would move the read data.

### The word read while writing

The DE10's RAM shows the new word in a clock that writes. An Agilex 5 single-port M20K shows an undefined one. **Nothing
samples it**, by this trace (all lines `rtl/bally_data.vhd`; `ENA` ticks are two `clk_sys` clocks apart):

| `ENA` tick | What happens |
|---|---|
| n | `cpu_ena` rises (`ena_cnt` was 2, :350) |
| n+1 | the CPU, whose clock enable is `ENA and cpu_ena`, and `ram_ip_reg` (:986) sample RAM data; `cpu_ena_t1` and `pix_load` rise (:995, :359) |
| n+2 | the video shifter samples (:734-735, needs `pix_load`); `datwr` rises (:996) |
| n+2 to n+3 | the RAM writes on both `clk_sys` edges; the address moves only on `ENA` ticks |
| n+3 | `datwr` falls. The undefined word is on the output here, and no register samples RAM data at this tick |
| half a tick later | an ordinary read replaces it |
| n+4 or later | the next `cpu_ena`, so the next sample is at n+5 or later |

Horizontal drive restarts `ena_cnt` (:343) for three ticks. That can only delay the next `cpu_ena`: a restart early enough to
come before it also stops `ena_cnt` from reaching 2. The cartridge and BIOS RAMs are written only with the CPU in reset.
`tb/de25/astrocade_core.sh` confirms it in simulation (1,000,000 clocks, low resolution): every pin is the same with the undefined word, and still the
same with the word undefined for 4 `clk_sys` clocks after the write. At 5 clocks the picture and the bus change, so the margin is two `ENA` ticks.

## Host links

| Macro | Why |
|---|---|
| `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board's floor: the link, the picture, `vsync_adjust=2` |
| `MISTER_LW_PAD` | four pads, eight sticks and four paddles |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO` | the OSD's rows and the two downloads over the mailbox, as the released cores have it |
| `MISTER_OCRAM_FIO_GAP=4` | the default. The core never raises `ioctl_wait`: a byte is in the RAM two clocks after its strobe |

Keyboard (as the keypad) and the status word stay on the serial link. `MISTER_LW_EVT`, which the Template sets, is left out: no host uses it and it costs
about 150 ALMs. Not on this board: analog video and the user port. The
core has no menu option for either, so nothing is hidden. "Scandoubler Fx" also works on HDMI and stays.

## What was changed for Quartus Prime Pro

| Where | Change | Why |
|---|---|---|
| `Astrocade.sv` | 27 nets declared at the top | used before their declaration, 19 of them in port connections: Pro would make 1-bit nets of them (16746, 16788) |
| `Astrocade.sv` | `pd0` to `pd3` are `logic` | wires assigned in `always_comb` (13386) |
| `Astrocade.sv` | `O_EXP_DATA` open, `I_EXP_DATA` 0xFF | upstream has them swapped: a constant on an output. No effect, `I_EXP_OE_L` is 1 |
| `Astrocade.sv` | `rom` and `bios`: the inputs upstream leaves open are connected to `dpram`'s VHDL defaults | a Verilog instance then does not depend on how the tool treats VHDL port defaults: with `cs_a` low the CPU would read only 0xFF |
| `Astrocade.sv` | one of two identical SD pin lines, and six nets nobody drives or reads, left out | two drivers; 16788 |
| `de25/rtl/T80_a5.vhd` | line 614: `x"7"` written as nine bits | 4 bits ANDed with 9 (13825). Expected to be the same value: Quartus 17 paired from the right on a similar SNES line. Not measured here, see "Owed" |
| `T80_a5.vhd`, `T80s_a5.vhd` | `entity work.X` for `work.X` | the VHDL form of a direct instantiation |
| `de25/rtl/bally_io_a5.vhd` | line 437 | 1 bit ANDed with 4 (13825), see below |

`ALLOW_POWER_UP_DONT_CARE` is off (the DE10 project has it on). Several registers have no initial value and no reset (`tone_gen_op`,
`master_cnt`, `r_hi_res`, `r_int_ena_mode`): with it off they start at 0.

## Noise volume: measure before a release

`rtl/bally_io.vhd:437` is `vol(3) := (noise_gen(7 downto 7) and r_snd(7)(7 downto 4));`, one bit ANDed with four. Quartus Prime Pro refuses
it, so the DE25 needs a line of its own. The rule for ports is to build what Quartus 17 builds, not what the console does.

- **What the DE10 builds is not measured for this line.** The nearest measurement is SNES's `CART_ADDR and ROM_MASK(22 downto 0)`, also with the
  shorter operand on the left: Quartus 17.0.2 paired the bits from the right and tied the extra result bit to 0.
- **This port builds that form**: `vol(3) := "000" & (noise_gen(7) and r_snd(7)(4));`. Noise then plays at volume 0 or 1 of 15.
- **If the measurement shows that the DE10 keeps all four bits, this line is wrong** and noise is far too quiet on the DE25. The line is then
  `if (noise_gen(7) = '1') then vol(3) := r_snd(7)(7 downto 4); end if;`, the form the three tones have (lines 424-426).
- That second line is also what the console does, by the patent text quoted above the source line. If the DE10 does drop the bits, using it is a
  fix the owner may choose, best together with upstream. It is audible in every game with noise. The sum cannot overflow: 4 x 15 fits its six bits.
- Change it in `bally_io_a5.vhd` and in the list in `tb/de25/astrocade_src.sh` together.

## Size (estimate)

No fit report of the DE10 build was found. ALMs: about 13K for the shell with the mailbox (12.9K to 13.2K in the SNES and NES fits), 2K to 3K for
the console, 1K to 1.5K for the video mixer, the scandoubler filters and the crop unit, up to 1K for `hps_io`: **16K to 19K of 46,800**. M20K: 22 for the core, **70 to 80 of
358** in all. DSP: about 35 of 188, the shell's; the core has no multiplier. The tightest clock should be the shell's HDMI clock: `clk_sys` has
69.8 ns a period and `CLK_VIDEO` 17.5 ns.

## Checks

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre Astrocade_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict` (with the vendor baseline in place; last run without it, `--allow-missing`) | passed; its 30 listed lines are framework files and the checks that need a fit |
| `sh tb/de25/static.sh` | passed, 12,632 checks with the vendor baseline, 10,712 without |
| `tb/de25/astrocade_src.sh` | passed. DE10 text unchanged; VHDL copies equal but for six lines; every net of `Astrocade.sv` and `Astrocade_input.sv` declared above its use and driven; every DE10 file listed or replaced. It caught each of 14 planted faults |
| SDRAM controller against a chip model | does not apply: the core has no SDRAM |
| `tb/de25/astrocade_top.sh F` | passed. `de25_top` elaborates with this project's macros: no error, implicit or doubly driven net; `emu` with all its instances, the VHDL included, has 0 undriven or conflicting nets; 6 of 6 planted faults seen, two of them width errors |
| `tb/de25/astrocade_core.sh` | passed: 1,000,000 clocks (two frames of 526 lines), planted fault seen |
| Quartus | **not run** |

The width warnings left in `Astrocade.sv` are upstream's: `scale` and `ar` used as truth values (5), and 8 widenings or port connections, three of them where `hps_io`'s wider
output is cut to the bits the core uses (`ioctl_addr`, `ioctl_index`, `status`). In `sys/`, 50 uses above a declaration are framework text, allowed by file and name in the script. `hps_io`'s 33 open inputs are allowed by name; they read 0, as on the DE10.
The bench does not cover the high-resolution mode, the downloads or the link.

`lint-a5.sh --strict` does not see a net used before its declaration in a port connection (it passed on the unported file).
`astrocade_src.sh` and `astrocade_top.sh` do.

## Owed

Before the first build: `de25/tools/fetch-baseline.sh` and `de25/tools/lint-a5.sh --strict` without `--allow-missing`. After any change: all the scripts
above, with GHDL, Icarus, Verilator 5 and yosys with slang on `PATH`.

Owed before a release, not before a build: Quartus 17.0.2 on a test entity that holds only `rtl/bally_io.vhd:437`, and one with
`rtl/T80/T80.vhd:614`. Read both truth tables from the netlist. The second is expected to be `ioq and "000000111"`.

After the first synthesis, read:
- `Astrocade_DE25.fwdref.txt`. No line should name `Astrocade.sv`. If Quartus reports 16788 for VHDL signals that nobody drives or reads, they are
  `mc0`, `mc1`, `rom0_dout`, `rom1_dout` (`bally.vhd`), `io_wait_t1`, `io_wait_t2` (`bally_addr.vhd`) and `sg_neg_sync` (`bally_data.vhd`): harmless, and
  they go in `de25/tools/fwdref16788.allow`.
- the RAM summary: 16 M20K RAMs under `emu|bally`, `emu|rom` and `emu|bios`, 360,448 bits.
- the PLL's report: "Able to implement PLL with user settings".

## Risks

1. **Quartus Prime Pro has not read the VHDL**; GHDL has, with its relaxed rules. Sign: an analysis error in the first minutes.
2. **The noise volume** follows a measurement of a similar line, not of this one. If the DE10 keeps all four bits, noise is much too quiet here. Answer: the
   Quartus 17.0.2 truth table, before a release.
3. **The PLL's VCO of 3150 MHz** is near the top of the range. Answer: the second counter set above.
4. **The sample point of the pixel clock** (`pix` in `Astrocade.sv` divides by 16 and is never reset) depends on start-up, on both boards. A
   line is 227 of its periods, so it is constant in a session; at worst the picture sits one pixel aside.

## Framework fixes that touch this core

Being made in the framework, not here: `vsync_adjust=2` before it is in phase, refused video modes and the HDMI chip's picture settings, and the inverted
LEDs. The other known faults do not reach this core: it has no `arcade_video`, no SDC clock of its own, no sector slot, no DDR client and no tape input.

## Framework requests

- `lint-a5.sh`: report nets used before their declaration in port connections, and nets assigned in an `always` block. Its strict pass on an
  unported file is misleading.
- `ram_a5.vhd`: a form for the other common `bram.vhd` (`clock`, `enable_a`, `cs_a`, `mem_init_file`), which several cores by the same authors carry.

## Upstream bugs found (nobody was contacted)

Line numbers are those of 5173e50.

1. `rtl/bally_io.vhd:437`: the noise volume, above. The widths do not match, and the DE10 probably keeps one volume bit of four. Not fixed on this board either.
2. `Astrocade.sv:238-240`: `reset` clears `clk_cpu_ct` at once, so `ENA` is 0 during the whole reset. The reset branches in
   `rtl/bally_io.vhd:166-169` and `:446`, which wait for `ENA`, never run: the preset 0x47 is never loaded, and sound registers survive a reset. The syncs
   stop during a reset too. The same on both boards; not changed.
3. `Astrocade.sv:281-282`: `O_EXP_DATA` and `I_EXP_DATA` are swapped. No effect today.
4. `rtl/bally_data.vhd:132-133`: `H_LEN` is 453 and `V_LEN` 525 for counters that start at 0, so a line has 454 clocks (its comment says 455) and a frame 526
   lines. Perhaps meant; not changed.

## Board test plan

1. No cartridge: the BIOS menu's picture, colours and position on HDMI. Gunfight, Checkmate, Calculator and Scribbling start from the keypad, on the
   keyboard and on a pad.
2. An 8 KB cartridge (The Incredible Wizard, Galactic Invasion), then a smaller one. Load a second cartridge while the first runs; Reset from the menu.
3. Paddles: Clowns or Brickyard with "Native Paddle", then each of the four stick settings. "Swap Joysticks". Four players if four pads are there.
4. Sound: the three tones and vibrato against a DE10 recording. Then noise (shots and explosions in The Incredible Wizard): its loudness must
   match the DE10's. Compare with a recording of a console too, for the owner's option above.
5. Magic writes: fast games with many moving objects show no stray pixels (collisions and XOR drawing use the RAM trace above).
6. Every Scandoubler Fx, "Vertical Crop" at 1080p, the four Scale settings, both aspect ratios.
7. `vsync_adjust=2` with the 59.958 Hz picture. An hour without a drop of the picture or the sound.

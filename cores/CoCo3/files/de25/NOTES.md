# TRS-80 Color Computer 3 on the DE25-Nano

Status: **ported, built (007cf49: 21,425 ALMs, setup slack +0.279 ns), starts on a board. Elaborated, and simulated part by part and as a whole machine**: see "Checks that were run".
Figures say where they come from: *simulated*, *traced* (followed by hand in the source), *model* (a small Python model of the schedule, written by hand from the source), *computed*, *estimate*.

Upstream base: `8b8cf72` (release 20260927). Framework: Template_MiSTer `de25-framework` at `dddef12` (first `152b982`), each copied in one commit. The revision is `CoCo3_DE25`.
Missing against the DE10-Nano: the UART until the framework has it ("The serial port"), RS-232 on the user port (the board has none), and what the board or the framework does not offer to any core:
analog video, direct video, S/PDIF and ALSA, and the host's `hdmi_audio_96k`, `dvi_mode` and `hdmi_limited` settings (`de25/README.md`, section 10).

## The DE10 text

Fifteen upstream sources changed. Without `MISTER_DE25` each has upstream's text (`tb/de25/coco3_same.py`, no simulator needed; the only bytes that may differ are a missing newline at the end of a file).
Everything else is in new files. VHDL has no preprocessor, so `rtl/OVO.vhd` has a copy, `de25/rtl/OVO_a5.vhd`; `tb/de25/coco3_vhdl.py` holds its edits, writes it (`--write`) and checks it.

`sys/` is the framework's, with one exception: **`sys/build_id.tcl` stays upstream's**, because it also counts `build_id_num.v`, which the DE10 build uses. The DE25 build does not run it.
**A DE10 build of this branch is not expected to work as it stands.** The framework's `sys_top.v` connects five `LFB_*` ports of `emu`, and upstream's `CoCo3.sv` has its own port list without them. Build the DE10-Nano from upstream's branch.

The DE10 revision is `CoCo3` (`CoCo3.qsf`). It sets no active `VERILOG_MACRO`, and `files.qip` lists one SDC, `rtl/CoCo3FPGA.sdc` (`de25/sdc_disposition`). `CoCo3FPGA.sdc` in the root is in no project.
`ALLOW_POWER_UP_DONT_CARE` is ON there and OFF here, as in every DE25 project.

## Clocks

| Clock | Use | DE10-Nano asks for | Here | Error |
|---|---|---|---|---|
| `CLK_114` | SDRAM controller, line fetch | 114.545454 MHz | 114.545455 (50 MHz x 252 / 5 / 22) | under 0.01 ppm |
| `CLK_57` = `clk_sys` | the CPU and all else not named here, mostly on its falling edge | 57.272727 MHz | 57.272727 (/ 44) | the same |
| `CLK_14` | the cold-boot and Easter-egg sequencer `EE_Cold_Bt`, whose output resets the core; on its falling edge the two detectors behind `mpi_reset` and `mem_reset` | 14.318181 MHz | 14.318182 (/ 176) | about 0.06 ppm |
| `CLK_50M` | the real-time clock `rtc.sv`; the PLL's reference | 50 MHz | BF23's 50 MHz | none |
| SDRAM clock | the `SDRAM_CLK` pin only | `CLK_114` inverted by a DDR output register | `CLK_114`, 6000 ps late | the same |

- One fixed IOPLL on BF23's 50 MHz. The trimmable V16 input feeds the HDMI pixel clock only. No cascade, no retuning. Upstream's `CLK_28` has no user and is 0.
- **Do not remove or cut `CLK_14`.** It is a clock of the same PLL as `clk_sys`, and its paths into `clk_sys` stay timed: `N_RESET` reaches the asynchronous clear of `coco3fpga.sv`'s reset counter through `COCO_RESET_N`, `mpi_reset` and `mem_reset` go to `AMW`'s trigger.
- `CLK_50M` and the PLL's clocks are asynchronous groups (`de25/de25_lw.sdc`). Into `rtc.sv` the toggle has a synchroniser and the time behind it is settled; its outputs go to `clk_sys` without one, as upstream, so a program can in principle read the time while it changes.
- Every other rate is an enable or a count of these clocks, as upstream, so every ratio is exact.
- Upstream leaves `locked` unused. Here the PLL and the shell's `RESET` hold the core (`reset_sys`, released on `clk_sys`) and the SDRAM controller.
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`, the ones another core has fitted with.
- **Half-period paths.** The CPU and most registers use `clk_sys`'s falling edge, the framework its rising one, and the SDRAM side runs at twice the rate. Paths between them have 8.73 ns. No exception relaxes any.

### Signals used as clocks

| Upstream's clock | Here |
|---|---|
| the pixel clock `PIX_CLK_ORG`, a register at a quarter of `clk_sys` | `PIX_CE` from `Mister_Video.v`: high before the `clk_sys` edge on which the pixel clock rises |
| `img_mounted[5:0]` in `fdc.sv` and `sdc_top.sv` | the end of the pulse, detected on `clk_sys`. `hps_io` keeps the size and the read-only flag after it (traced) |
| `NMISample2` in `mc6809glb.v` | "The NMI latch" |
| `CLK_14`, also read as data by `coco3fpga.sv` | there a divider by 4 on `clk_sys`; `CLK_14` itself stays a clock ("Clocks") |
| `RESET_N`, which `rtl/CoCo3FPGA.sdc` calls a clock | it only clears registers |

The clear of the disk controllers' halt bit was the output of a multiplexer, which can glitch when the drive changes. It is now a mask that acts at once and a clear at the next edge.

### The NMI latch

Upstream clocks it with the falling edge of `NMISample2`, clears it from `NMIClear`, and reads `NMIMask` on the way. The clock and the data come from registers that change on the same edge of `MASTER`.
Here it is on `MASTER`: it is set on the edge on which `NMISample2` falls, from the values `NMIMask` and `NMIClear` take on that edge, which is what upstream's text says in a simulator. The clear still acts at once.
On a real DE10-Nano the mask could be read before or after it changes, by a race; that matters only in the cycle in which the program first loads S. `tb/de25/coco3_units.sh` compares both forms.

The latch starts at 1 here. Upstream gives it no initial value; it has an asynchronous preset, which Cyclone V builds as an inverted clear, so it powers up at 1 there too. A simulator starts it at 0, and upstream's
text then takes an NMI before the program's first instruction: `coco3_lock.sh` sets the 1 in its copy of the DE10 text for that reason.

## SDRAM

It holds all of the machine's memory (512K, 2M or 16M) and gives the picture its lines, so its schedule is part of the machine's speed. The core addresses 32 MB, all of it in chip 0. The CPU asks in fixed slots, and a missed slot is CPU time lost.
`de25/rtl/sdram2_a5.sv` is `rtl/sdram/sdram2.sv` with the times below. T = 8.73 ns, CAS latency 3, burst 2, single writes, auto precharge. Limits: the IS42VM16320G-6, 1.8 V; check them against the exact part's sheet.

| Rule | Upstream | Here (traced) | Limit |
|---|---|---|---|
| ACTIVE to READ or WRITE | 3 T = 26 ns | the same | tRCD 18 ns |
| ACTIVE to the next ACTIVE | 6 T = 52 ns | 8 T = 69.8 ns | tRC 60 ns |
| READ with auto precharge to ACTIVE | 3 T | 5 T = 43.7 ns: 2 T of burst, 3 T = 26 ns of precharge | tRP 18 ns |
| WRITE with auto precharge to ACTIVE | 3 T = 26 ns | 5 T = 43.7 ns | tWR 15 + tRP 18 ns |
| REFRESH to ACTIVE | 8 T = 70 ns | 10 T = 87 ns | tRFC 80 ns |
| refresh interval | about 1790 T | 780 T; while the core runs never over 880 T (traced); **872 T in reset** (simulated) | 895 T: 8192 in 64 ms |
| start-up | 105 us, 2 refreshes | 200.5 us of NOP, PRECHARGE ALL, 8 refreshes 12 T apart, mode register 0x231 with BA 0 | 200 us, 8 |

**The gate.** Eight clocks an access and twice the refreshes would cost the CPU slots: 0.9 % of its cycles at 7.16 MHz (simulated). So the controller starts neither a video read nor a refresh
when the CPU's next slot is one `clk_sys` away or less and the CPU can still take it (`cpu_soon`, from `slot_end` in `coco3fpga.sv`). A refresh ignores the gate from 870 T on.
A refresh is issued in the clock in which the controller decides on it. Upstream spends one more; with that clock the CPU was 1 T late for its slot after a refresh and lost up to 0.5 % of its cycles at 7.16 MHz.
The simulation found this; the earlier model had said the opposite.
While `RESET_N` is low `CLK`, `hold` and `end_hold` are 0, so the gate stays shut and every refresh waits for that limit: 872 T, 7.61 us of the 7.81 allowed. That is the time in which the memory must survive a menu reset.
It is left so: the limit holds by count, not by chance, and `RESET_N` in the gate would add a wide asynchronous net to a path into `CLK_114`.
Simulated (`tb/de25/coco3_sdram.sh`), 60 lines, against the same controller with upstream's schedule:

| CPU speed | CPU cycles, no cache hits | 40 % cache hits |
|---|---|---|
| 9.54 MHz | 20,192 against 19,962 (+1.2 %) | 24,697 against 24,502 (+0.8 %) |
| 7.16 MHz | 26,802 against 25,364 (+5.7 %) | 27,036 against 26,254 (+3.0 %) |
| 3.58, 2.86 and 1.79 MHz | equal | equal |

The last word of a line's fetch arrives at most 2,618 clocks after its start (at 7.16 MHz), of the 7,296 in a line. The CPU is faster than on the DE10-Nano only in the turbo modes, where upstream's CPU loses slots to the picture:
at 7.16 MHz it gets 98 % of its nominal cycles here and 93 % there. **For the owner:** accepted because nothing is slower; a turbo program timed by its loops can run up to 5.7 % faster than on a DE10-Nano.

**Capture phase.** Upstream's 180 degrees is 4,365 ps and belongs to another chip and board. **Start: 6000 ps** (`de25/core_mhz`), the value Minimig runs with on this board at nearly this clock.
Computed window: P above T - 2.5 - x and below 2 T - 5.5 - x, with x, the round trip on the board, about 5 ns. That is **about 1200 to 7000 ps, with its middle near 4100**; at 6000 a read has about 1 ns to spare. x is inferred, not measured, so the start stays at the value a board has confirmed.
Simulated with a strict chip model, in steps of 500 ps (`coco3_sdram.sh sweep`): 1500 to 7000 with the round trip assumed above, 3500 to 8500 and beyond with a shorter one, up to 4500 with a longer one.
**Only 3500 to 4500 works in all three; 6000 fails if the round trip is about 2 ns longer than assumed.** That is a reason to sweep before anything else, not a measurement.
**Sweep 1000 to 7500 ps** in steps of 500 with a RAM tester around this controller, before the first image of the core. Both failing edges must be seen, or the range be widened; then put the middle into `de25/core_mhz`.
The tester does not exist yet: "Owed before the first board run".

The menu's reset no longer reaches the controller: upstream restarts it, and the chip is not refreshed meanwhile.

## Block RAM

| RAM | Shape | M20K (estimate) | Form |
|---|---|---|---|
| Cartridge ROM | 128K x 8 | 64 | upstream's, inferred |
| Cassette image, `COCO_SRAM` | 64K x 8 | 32 | `de25/rtl/coco3_ram_a5.sv` |
| CoCo3 ROM, disk ROM | 32K x 8, 8K x 8 | 20 | upstream's, inferred |
| Font | 4K x 8 | 2 | upstream's, read on `clk_sys` |
| Line buffer, `COCO_VID_RAM_BUF` | 512 x 16 | 1 | `coco3_ram_a5.sv` |
| 256-colour table | 256 x 16 | 1 | `coco_vdac_a5`, with `rtl/VDAC.mif` |
| Sector buffers | 2K x 8 x 6, 512 x 8 x 2 | 8 | `wd1793_dpram`; `sdc_dpram`, `cass_dpram` |

- **Cassette image.** Upstream reads it without a clock, which would be 524,288 registers here. The read is on the falling edge of its clock, so the word is there half a period after the address; the reader looks much later (traced).
- **Line buffer.** The same, read on `clk_sys`'s rising edge. The address changes on the falling edge and the word is used four clocks later (traced).
- **Font, colour table.** They were read on the pixel clock. The font is read on every `clk_sys` edge, the table with `PIX_CE` through two registers, which gives upstream's delay in pixels.
- `de25/rtl/wd1793_dpram_a5.sv` is the SVI328 port's file, word for word.

### The overlay

`OVO.vhd` ran on the pixel clock. The copy runs on `clk_sys` with `i_ce`. Its character slice, whose bounds move with the pixel, is written as five single bits; that is the same function.

## The colour bits

At every pixel upstream loads four bits a colour with `<=`, and then repeats some of them with `=` (`coco3fpga.sv:3950-3953`: `RED_ORG[4] = RED_ORG[6]` and three more). By the language the `<=` value wins, and the four lines do nothing.
A tool that let the last line win would give these bits the **previous** pixel's upper bit, and the 256-colour and palette modes would be coarser.
**This port builds the language's meaning.** The macro `COCO3_RGB_TEXT_ORDER` builds the other one. What Quartus 17 makes of it is not known: one synthesis of upstream's project settles it, and matters because the DE10-Nano's picture is the reference.
The board test compares both; nothing else depends on it.

## Disks

Seven images: two hard disks (SDC), four floppies, one cassette to save to. All are written as well as read, in single blocks of 512 bytes, over the serial link: about 1.4 ms a block (computed).
The hard disks and the floppies wait for their block without a time limit (traced), so there the link changes loading times and nothing else.

**`CSAVE` has a deadline.** The tape's bits come in real time. When its 512-byte buffer is full, `Cassette_Write.sv` holds further writes until the acknowledge has fallen: the next byte waits, and the one after it is **lost without an error** if the hold is still up.
From request to the end of the acknowledge there are about two tape bytes: 6.7 ms if they are all ones (2400 Hz), about 10 ms for mixed data (computed). The link takes 1.4 ms of it, and Main's polling and its file write come on top; their worst case is not known.
The limit is upstream's and the same on the DE10-Nano, whose link is faster. So for `CSAVE` the framework's lane is more than speed, and board test 8 checks it byte for byte.
If the margin is too small before the lane exists: let the buffer keep filling during the transfer, with a second half in the same M20K, under `MISTER_DE25`. Not done now, because it would be new text that no simulator has seen, for a fault nobody has seen.

**Needs framework: `MISTER_OCRAM_DISK`, a lane for written blocks.** It will sit behind the same `sd_*` ports. The acknowledge must stay high and low for at least 6 `clk_sys` each: `wd1793.sv` looks at it every sixth clock.

**The block address holds** from the request to the end of its acknowledge (`sd_lba_h` in `CoCo3.sv`). Upstream computes it from the live track, side and sector, and `sdc_top.sv` switches two slots by a register.
The address is final when the request rises (traced: `wd1793.sv`, `sdc.sv`, `Cassette_Write.sv`), so the held one is the right one. The count is constant.

## The serial port

**Needs framework: `MISTER_DE25_UART`.** The framework at 152b982 ties the host's UART idle. The 6551, the bit-banger port, DriveWire and all six `UART_*` connections are as upstream wrote them.
Until the macro is set, the `UART19200...` field and the `Swap MiSTer Uart` row are out of the menu. When the framework has the lane: uncomment `MISTER_DE25_UART=1` in `CoCo3_DE25.qsf`, run the checks and `coco3_lint.sh uart` again, do step 9 of the board test plan, and update the README.

`UART_INPUT` (status bit 30) is 0 here: 1 selects the user port, which this board does not have, and a settings file from a DE10-Nano may have it set. The menu row is hidden.

## Other edits

- 138 names were used before their declaration. Pro makes such a name an undriven 1-bit net without an error. They are declared earlier now; `de25/tools/fwdref_scan.py` finds none left. Eight `localparam` of `EE_Cold_Bt.v` changed places.
- 43 nets written by an always block are registers, 16 registers driven by an instance are nets, and vectors with two drivers are split (`RED_ORG` and its two brothers, `Font_ROM_Mach_Shft`, `BUF_HBORDER`, `a0_delay`).
- `$FF8F` reads back what was written to it. The GPIO pins behind it are not connected in upstream's project either, and that is what unconnected buffers read.
- The clock setting's toggle (`RTC[64]`) passes two registers before it is used (`rtc.sv`).
- `CONF_STR` field 1 carries `SYS_LW_CAPS`.
- `de25/tools/fwdref_scan.py` and `fwdref_fix.py` come from other ports, with one repair ("Framework requests").

## Links and macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link, picture and sound, `vsync_adjust=2` |
| `MISTER_LW_PAD` | joysticks, digital and analog |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the menu, and ROM, cartridge, tape and font downloads. Each target takes a byte in one clock, so any gap is right |
| off: `MISTER_DE25_UART` | until the framework has the lane |
| off: `COCO3_RGB_TEXT_ORDER` | "The colour bits" |

Keyboard, mouse, disks and the clock use the serial link. `MISTER_LW_KBM` cannot be used with this core's `PS2DIV`. Not used: `MISTER_LW_EVT` (no host serves it), `MISTER_FB`, `MISTER_DE25_DDRAM2*` (the core uses no DDR), `MISTER_DE25_UP`.
`CoCo3_DE25.sdc` holds two false paths, each to the first register of a synchroniser: the SDRAM controller's `init`, and the clock setting's toggle.

## Size, estimated

No fit report of the DE10-Nano build was found. The shell is 11,700 to 13,200 ALMs.

| | Estimate | Of |
|---|---|---|
| ALMs | 19,700 to 28,200 (the core 8,000 to 15,000); the UART later adds some 300 | 46,800: 42 to 60 % |
| M20K | about 197: core 128, shell 61, video mixer 8 | 358: 55 % |
| DSP | under 40, almost all the shell's | 188 |

**A first fit below about 17,000 ALMs means logic was swept away**, not good luck; fewer than 110 M20K under `emu` means a RAM went missing. Far more registers than 40,000 means a RAM was built from them.

## Faults known in the framework at 152b982 (the import of dddef12 fixes most of them)

From the audit of 2026-12-24. They are being fixed centrally; nothing is patched here.

| Item | This core |
|---|---|
| C15: LBA, count and direction must hold from request to ack | met, see "Disks" |
| C24: serial port | "The serial port" above |
| C4: macros and SDC of the DE10 project | checked: no macro, one SDC, dropped with its reason |
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: read the timing, SDC and IP messages by hand (below) |
| C5: nobody checks the SDRAM pins' I/O registers | applies: a step of its own after the first fit (below) |
| C10, C11, C23, C26, C27, C31: refused modes, HDMI settings, LEDs inverted, link and PLL recovery | common to all cores |
| C7, C13, C14, C20, C21, C22 | not touched: no such module, no sector or mount slot, no DDR, no ADC (cassettes come from files on the DE10-Nano too) |

## Risks

1. **The SDRAM phase.** Only a board can settle it. All of the machine's memory is there: a wrong phase means no boot, or random crashes.
2. **Timing at 114.5 MHz**, and the half-period paths: the CPU's address into the SDRAM request, the line fetch's address, and block RAMs read on an inverted clock. Expect these at the top of the first timing report.
3. `RESET_N` clears thousands of registers asynchronously. Its recovery to the falling edge has 8.73 ns.
4. **The gate depends on `CLK` and `SWITCH_L` in time for a `CLK_114` edge**; it must stay a direct path, for a register would open it one clock late.
5. The colour bits ("The colour bits").
6. Quartus Prime Pro reading something its own way, without an error. In the first synthesis report look for undriven or implicit nets (accept no 16788, 16746 or 16749 in a core file), latches, and the power-up values of
   the controller's `state`, `refresh_count` and `command`. `rtl/VDAC.mif` must be found: without it only the 256-colour modes are wrong.
7. The CPU's 7.16 MHz mode is up to 5.7 % faster than on the DE10-Nano ("The gate").

## Owed before the first build

Nothing of the core's own checks. After any change run these again, in this order; the tools (GHDL, Verilator 5, yosys with slang, Icarus 12) must be on PATH:

```
sh tb/de25/coco3_ghdl.sh                   # the VHDL list; the overlay beside upstream's text, 2 planted faults
sh tb/de25/coco3_lint.sh                   # de25_top with this core and its macros; also `uart`, and `F` for 9 planted faults
sh tb/de25/coco3_units.sh                  # NMI latch, halt bits and RAMs beside upstream's text, 5 planted faults
sh tb/de25/coco3_sdram.sh                  # strict chip model at five speeds, 11 planted faults; `sweep` for the phases
sh tb/de25/coco3_lock.sh                   # the whole machine, DE10 text against DE25 text; `F` for 8 planted faults
```

Not `tb/de25/all.sh`: it also runs benches that need the Template's own core and history. `tb/de25/de10_same.sh` compares the framework's shared files with the Template's history, which this repository does not have: it is owed there, not here.
Then a build with `de25/tools/build.sh`, and `port-check.py --post`. The framework's faults below should be fixed first where they are named "applies".

## Owed before the first board run

**An SDRAM tester with `de25/rtl/sdram2_a5.sv` in it does not exist** and is not in this repository. It must have this core's PLL counters and sites and CAS latency, or its window is not this core's: write and read back all 32 MB through the CPU port, single bytes on both lanes,
with the video port reading at the same time; show an error count; one build for each phase. Until then the core itself can stand in, one build a phase, with steps 2 and 3 of the test plan: slower, and it finds the edges less sharply.

## After the first fit, before any board run

1. **The SDRAM pins' I/O registers**, before the phase sweep: in the fit report's pin tables all 16 `SDRAM_DQ` rows must show an input, an output and an output enable register, and every address, bank, mask and
   command pin an output register. `SDRAM_CLK`, `SDRAM_CKE` and `SDRAM_nCS` have none by design. Without them the phase changes from build to build.
2. Timing met in the final `sta.rpt`, no unconstrained clock, and no critical warning from an SDC file. Do not trust the script's exit code alone.
3. The core PLL's four frequencies and the phase as asked for.
4. The points under "Risks" 2, 3 and 6, and the size by entity.

## Checks that were run

2026-12-25, after the import of dddef12: the text checks, port-check, lint-a5 and static.sh (17918 checks) pass. Run again and passed: `coco3_lint.sh`, its `uart` and `F`, `coco3_ghdl.sh`, `coco3_units.sh`, `coco3_sdram.sh`, `coco3_lock.sh` (8 seeds) and its `F`. Not repeated: the SDRAM `sweep`, whose files did not change. The rest below is from 2026-12-24.

| Check | Result |
|---|---|
| `coco3_lint.sh`, and with `uart` | passed: Verilator, slang and yosys on `de25_top` with this core's macros. In the core no implicit, undriven or doubly driven net, no name used before its declaration, no latch, no combinational loop (in gates). 90 messages allowed by file and name with a reason each (`coco3_lint.allow`) |
| `coco3_lint.sh F` | passed: 9 planted faults named |
| `coco3_ghdl.sh` | passed: 6 files; the overlay's copy equals upstream's text in 888,000 comparisons |
| `coco3_units.sh` | passed: 5 controls differ |
| `coco3_sdram.sh`, `sweep` | passed: no timing violation at any speed, CPU cycles at least upstream's, 11 planted faults caught; phases above |
| `coco3_lock.sh` | passed: 8 seeds of 28 fields; every output, the memory port and the CPU's bus equal in every clock. Together 13.7 million CPU cycles, 445 sectors read, 194 written, 427 NMIs, 45,600 IRQs |
| `coco3_lock.sh F` | passed: 8 planted faults seen |
| `coco3_same.py`, `coco3_text.py` (also `uart`), `coco3_vhdl.py` | passed: the 15 changed sources without the macro are `8b8cf72`'s |
| `de25/tools/port-check.py --pre CoCo3_DE25` | passed, 0 findings; the same with the newer checker of the framework's tools branch |
| `de25/tools/lint-a5.sh --strict`, also `--allow-missing` | passed, 30 listed, all in the framework or for the missing fit report |
| `tb/de25/static.sh` | passed: 12632 checks, the HPS pins among them |
| the framework's benches | `parity`, `f2h_ocram`, `hdmi`, `same16754` passed; `run.sh` arms C53_50 and C53_100 (the ones nearest this `clk_sys`, short) passed. Its arm V fails: Verilator 5.053 has a new style warning, PROCASSINIT, about `sys/lw_cdc.sv`; the text is 152b982's. `si5332` and `run_ddr` had no failure when 21 minutes ran out, so no verdict. The other arms of `run.sh` were not finished. They test the framework's files, which are unchanged |

`coco3_lock.sh` runs `coco3fpga.sv` and all below it on random 6809 programs of our own, with keyboard, mouse, joysticks, sector transfers to six drives, sound, the font and the debug overlay. The DE10 text is this tree's with the macro off. It says nothing about `CoCo3.sv` itself
(the cassette's RAM is in `coco3_units.sh`), about the SDRAM controller (`coco3_sdram.sh`), or about programs people use: no ROM was available.

## Board test plan

The tester supplies the ROMs, tapes and disks.

1. The SDRAM phase, first (after the I/O register check above): the RAM tester around this controller, 1000 to 7500 ps, both failing edges seen.
2. Boot to Extended BASIC with 512K, 2M and 16M; `boot1.rom` present and absent; the menu's reset, twenty times, with a program in memory that must survive.
3. A long memory test at each CPU speed, with `HSCREEN 2` on. A counting loop in BASIC, timed at each speed against the DE10-Nano.
4. `WIDTH 32`, `40` and `80`, `HSCREEN 1` to `4`, `PMODE 4` with artifact colours in both phases, a 256-colour picture. Compare colours with the DE10-Nano ("The colour bits").
5. The debug overlay on and off: characters in their place, no shimmer.
6. Floppies: `DIR`, `COPY` between two drives, `DSKINI` on a copy; a double-sided disk. `DISK BASIC` errors after a drive change point at the halt bit or the NMI latch.
7. An SDC hard disk image: boot, write, read back. NitrOS-9 from floppy and from SDC, on 2M.
8. A cartridge that starts by itself; a cassette `CLOAD` and `CLOADM`. `CSAVE` a program of 16 KB or more, load it back, and compare it byte for byte; then the saved file against one from a DE10-Nano. Repeat with the menu opened during the save.
9. With `MISTER_DE25_UART`: DriveWire at each speed.
10. Joysticks, digital and analog, swapped; mouse; keyboard with fast typing; the clock; a settings file from a DE10-Nano with the user port selected.

## Licence of the 6809

`rtl/mc6809glb/mc6809glb.v` is Greg Miller's MC6809 (copyright 2016; https://github.com/cavnex/mc6809). The file names no licence; the author's project offers it under the standard BSD licence
(`documentation/LICENSE.md` there). The notice has to go with the source and with the binaries: `LICENSES/mc6809-BSD.txt` in [MiSTer-de25-ports](https://github.com/mcfbytes/MiSTer-de25-ports) and `NOTICE-mc6809.txt` in the release.

## Framework requests

- `MISTER_DE25_UART` (with C24), and `MISTER_OCRAM_DISK`, both above.
- **`fwdref_scan.py` in the other ports has a fault.** It removes `/* */` comments before `//` ones, so a line of `//****` opens a comment and hides hundreds of lines. Three early names of this core were missed that way. The copy here removes both in one pass; ports that used the old one should be scanned again.
- `docs/DE25.md`: a word for cores with their own `emu` port list, whose DE10 build breaks on the framework's `sys_top.v` (`LFB_*`).
- A four-output `de25_pll_core` and an `altera_syncram` in the benches' stubs.

## Upstream's, for the record

Not reported anywhere. All are handled under `MISTER_DE25` where they touch this board.

- `rtl/sdram/sdram2.sv`: ACTIVE to ACTIVE in 52 ns, precharge after a write, REFRESH to ACTIVE in 70 ns, a refresh every 1790 clocks where 895 are allowed (`cycles_per_refresh<<1`), 105 us and two refreshes at the start; `state` has its initial value inside the always block.
- `CoCo3.sv`: the menu's reset stops the refresh; the PLL's `locked` is unused; the labels of `P2OU` read the wrong way round against `coco3fpga.sv:703`.
- `coco3fpga.sv:3950-3953`: `=` and `<=` on the same bits.
- `fdc.sv`: `double_sided[3]` is never set, so the fourth drive is always single sided (kept as it is).
- `mc6809glb.v`: the NMI latch reads its mask while the mask changes. `rtc.sv`: the setting's toggle has no synchroniser. `fdc.sv`, `sdc_top.sv`: an asynchronous clear from a multiplexer.
- `CoCo3.qsf`: SignalTap is left on.

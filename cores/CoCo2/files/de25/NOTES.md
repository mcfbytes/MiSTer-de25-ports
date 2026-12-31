# Color Computer 2 and Dragon 32/64 on the DE25-Nano

Status: **ported, elaborated and simulated beside upstream's text; built (a55507b: 18,726 ALMs, setup slack +0.149 ns), starts on a board.** "Checks that were run" has the results.
Figures say where they come from: *simulated*, *traced* (followed by hand in the source), *computed*, *estimate*.

Upstream base: `976a83b`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged in one commit, with one exception: `sys/build_id.tcl` stays upstream's, because it also writes
the `build_id_num.v` that the menu shows on the DE10-Nano. The DE25 build does not run it. The revision is `CoCo2_DE25`.
Missing against the DE10-Nano: what the board or the framework does not offer to any core:
analog video, direct video, S/PDIF and ALSA, and three of the host's HDMI settings (`de25/README.md`, section 10).

## The DE10 text

Ten upstream sources changed: `CoCo2.sv`, and in `rtl/` `dragoncoco.sv`, `fdc.sv`, `wd1793.sv`, `Cassette_Write.sv`, `acia.sv`, `cassette.v`, `pia6520.v`, `mc6809i.v`, `cassetteoverlay/overlay.v`.
Without `MISTER_DE25` each is upstream's, byte for byte (`tb/de25/coco_same.py`, no simulator); `wd1793.sv` alone gained the line end its last line lacked.
VHDL has no preprocessor, so two VHDL files have a copy in `de25/rtl/`; `tb/de25/coco_vhdl.py` holds every edit, makes the copies (`--write`) and checks them.

The DE10 revision is `CoCo2` (`CoCo2.qsf`). It sets no active `VERILOG_MACRO` and lists no SDC of the core, so there is nothing to carry over. `USE_OVERLAY` is defined in `CoCo2.sv` itself, so the debug overlay is in both builds.

**The DE10-Nano build needs one more step from whoever merges this branch.** The framework's `sys/sys_top.v` connects ports (`HDMI_BLACKOUT`, `HDMI_BOB_DEINT` and others) that upstream's `emu` port list does not have.
So the DE10-Nano revision is not expected to build from this branch (read, not tried); upstream's branch builds it. `sys/emu_ports.vh` on both boards, as several other ports have it, solves it.
That changes the DE10 text, so it is the owner's choice and not done here.

## Clocks

| Clock | Use | DE10-Nano asks for | Here | Error |
|---|---|---|---|---|
| `clk_sys` | everything, both edges, `CLK_VIDEO` | 57.272727 MHz | 57.272727 (50 MHz x 63 / 55) | +0.005 ppm of the rounded figure |
| `CLK_50M` | the ADC's reader (`COCO2_DE25_ADC`) | 50 MHz | the shell's | |

- One fixed IOPLL on BF23's 50 MHz: M 63, N 1, C 55, VCO 3150 MHz. The trimmable V16 input feeds the HDMI pixel clock only. No cascade, no retuning.
- All rates are enables from the SAM: one CPU cycle is 16 steps, 0.895 or 1.79 MHz. The picture is 464 x 263 at 7.159 MHz, 58.67 Hz on all three machines (computed).
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`, the ones another core has fitted with.
- `de25/sdc_disposition` has no line: no SDC upstream, and none added. The PLL's `locked` is not used.

## Memory

**The SDRAM is not used.** On the DE10-Nano it holds only the cassette image, and `ioctl_addr` has 16 bits, so never more than 64 KB. Here that image is 32 blocks of M20K, and the SDRAM pins idle with `CKE` low.
What the player sees of the controller is kept (`CoCo2.sv`, `tape_ram`): a byte is fetched on the rise of `sdram_rd`, held until the next fetch, and reads 0 above 64 KB. The byte is there 2 to 3 clocks after `sdram_rd` rises,
and `cassette.v` takes it one period of Q later, 32 or 64 clocks. Simulated against upstream's controller and a chip model: the same tape sound. The DDR is not used either.

Two differences, both without weight. The new byte reaches the overlay's level meter some clocks earlier or later than upstream's, so one pixel of the meter can differ at a byte's change; and
from the load of a tape to its first fetch (the half second after `Motor on`) the meter stands at an old byte, not the same one on both boards.
And if a tape file is loaded while the machine plays, a byte asked for in that moment comes from the tape's address; upstream reads at the download's. The player is rewound at that point in both.

### Block RAM

| RAM | Shape | M20K (estimate) | Form |
|---|---|---|---|
| Main RAM | 64K x 8 | 32 | `a5_tdp`; port A only writes, as nothing read it |
| Cassette image | 64K x 8 | 32 | `dpram_1r1w` |
| CoCo 2, Dragon 32, Dragon 64, disk ROMs | 16K, 16K, 32K, 24K x 8 | 44 | `dpram_1r1w` |
| Cartridge | 16K x 8 | 8 | `dpram_1r1w`, with the hold outside the RAM |
| Sector buffers, four drives | 2K x 8 each | 4 | `wd1793_dpram` in `de25/rtl/wd1793_dpram_a5.sv`, the SVI-328 port's file word for word |
| EDSK table, drive 0 | 1992 x 54 | 6 | inferred, unchanged |
| Cassette save buffer | 512 x 8 | 1 | `cass_dpram` in `de25/rtl/coco_ram_a5.sv` |
| Character ROM; overlay font and screen | 2K x 8 each | 3 | `sprom` in `coco_ram_a5.vhd`; `coco_hexram_a5` |
| VDG line buffer | 512 x 8 | 1 | `dpram_1r1w` inside `mc6847pace.vhd` |
| Video mixer: gamma table, hq2x line buffers | 768 x 8; 380 x 24 twice, 760 x 96 | 8 | the framework's, inferred |

About 132 in the machine and 8 in the mixer: about 140 under `emu`.

- **Read during write.** While the CPU writes the main RAM, the video port has the same address. That word only reaches `ram_dout`, which the CPU ignores in a write cycle; the VDG takes its byte at another address. So an undefined word there is harmless (simulated: `coco_lock.sh run ... garbage` puts a wrong byte there).
- **Contents.** The character ROM is a VHDL constant made from `rtl/mc6847_ntsc.hex`; the overlay's two files are `de25/rtl/coco_*.hex`, upstream's bytes with zeros to 2,048. `coco_vhdl.py` compares them all.
  The two `.hex` files are named from the project directory: look for them in the first synthesis report.
- **Cartridge.** Without a cartridge the last byte must stay, as upstream's clock enable does it. A register beside the RAM holds it.
- `de25/rtl/ram_a5.vhd` is not listed: it has an entity `dpram` with other generics.

## The FDC's $FF40

Upstream clocks the drive, motor and density registers with the fall of `FF40_CLK`, a decoded signal, and clears HALT enable asynchronously with INTRQ. Here they load on `CLK` with an enable.

- `FF40_CLK` is high for the one clock of `WR_CK_ENA` (`mc6883.vhd`, step 14); E falls at step 15 and the address moves after that. The edge of `CLK` that ends the pulse sees the same data and enable, at the same instant (traced).
- `HALT_EN = halt_en_q & ~selected_INTRQ` gives the clear at once, and the register follows at the next edge. INTRQ changes on the falling edge and lasts at least one controller tick, so no clear is missed.
  A write that selects a drive whose INTRQ is up gives 0 in both forms. `coco_units.sh` and `coco_lock.sh` compare the two texts at every clock edge: no difference.

Upstream calls the rest of this file "very nasty code" that depends on the CPU's timing. Nothing else in it changed but declarations.

## Disks and cassette saving

Four drives and the cassette save, single blocks of 512 bytes, read and written, over the serial link. The disk controllers wait for a block without a time limit, so the link's speed changes loading times and nothing else.
**Needs framework: a lane for written blocks.** It will sit behind the same `sd_*` ports. Such a lane must keep the ack up, and down, for six ticks of the controller: 42 clocks on a CoCo, 234 on a Dragon.
It must also stand `sd_rd` and `sd_wr` of one drive up together. A Force Interrupt leaves an unserved request up, and a command of the other kind raises its own 1,024 ticks later; one ack then clears both, as upstream.

**The block address is held while a request is open** (`lba_h` in `wd1793.sv`). Upstream's `sd_lba` follows the side bit of $FF40, which a program can write while a block is on its way. The hold opens again in the state that raises
the next request, and for a mount, because a Force Interrupt can leave a request open while the next command starts; the simpler rule "never while a request is open" would then keep the old number. (The SVI-328 port has the simpler rule. Worth a look there.)

**Saving to cassette has a deadline**, on the DE10-Nano too: while a block goes out one byte can wait and a second is lost, about 6.7 ms with all-ones data (computed). A block takes about 1.4 ms on the serial link (computed) plus the host's answer time, which is not known. Test long saves.

## Tape input

The reader is `sys/ltc2308.sv`, which speaks the board's TLA2518 behind the DE10's ports (`docs/DE25-ADC.md`). Tape signal: J5 pin 2, ground pin 10, **never above 3.4 V**. `COCO2_DE25_ADC` in `CoCo2_DE25.qsf` switches it on, and `de25/files_de25.qip` lists the file. It has been simulated, never tried on a board.
Without the macro the `Tape Input` row is out of the menu, bit 12 of the status reads 0 and the machine's cassette sound (`AUDIO ON`, `rtl/dac.sv`) is silent: for a build without the ADC only.
`ltc2308` is the only driver of `ADC_BUS`.

The 512-sample average keeps its length; its 6,144 registers are one M20K used as a ring.

## The VHDL copies

| File | Edit | Why |
|---|---|---|
| `mc6883_a5.vhd` | the last arm of two conditional assignments (`s_ty0`, `s_ty1`) has no condition | the conditions cover every binary input, but a tool may see a latch: GHDL does, and refuses upstream's text |
| `OVO_a5.vhd` | a slice whose bounds move is a loop over five bits | GHDL refuses the slice, Quartus Prime Pro is not known to; the result is the same |

`mc6847pace.vhd` and `ttl_74LS138.vhd` are used as they are. **Do not set VHDL-2008**: `mc6847pace.vhd` and `mc6883.vhd` have plain shared variables, which it refuses. Two of them are written and read at one edge in different processes;
they change only at the start of a line, outside the picture, so either order gives the same picture (traced).

## Other edits

- 79 names were used before their declaration; Quartus Prime Pro makes such a name an undriven net without an error. 25 nets were assigned in always blocks and 16 registers driven by instances, which it refuses. `tb/de25/coco_text.py` counts them with the macro off, and finds none with it on.
- `RESET` passes through `de25_rst_sync`, and the cartridge download's part of `reset` through a register: `reset` is an asynchronous clear in the machine.
- `CONF_STR` field 1 carries `SYS_LW_CAPS`.
- Not listed, because nothing uses them: `CPU09`, `ps2.v`, `uart_rx.v`, `ram.v`, `rom_chrrom.v`.

## Links and macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link, picture and sound, `vsync_adjust=2` |
| `MISTER_LW_PAD` | joysticks, digital and analog |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the menu, and the downloads: ROMs, cartridge, tape. All go to block RAM, a byte per clock if need be, so `ioctl_wait` is 0 |
| `COCO2_DE25_ADC` | the tape input from the ADC |

Keyboard, disks and cassette saving use the serial link. Not used: `MISTER_LW_EVT` (no host serves it), `MISTER_FB`, `MISTER_DE25_DDRAM2*`, `MISTER_DE25_UP`.
The host must send all four boot files (`boot0.rom` to `boot3.rom`); a missing one shows the core's own "NO ROM" text.

## Size, estimated

No fit report or published figure of the DE10-Nano build was found. The shell is 11,700 to 13,200 ALMs; the 6809, four disk controllers and the rest add 7,000 to 10,000.

| | Estimate | Of |
|---|---|---|
| ALMs | 18,700 to 23,200 | 46,800: 40 to 50 % |
| M20K | 186, of them 140 under `emu` | 358: 52 % |
| DSP | 35, none in the core | 188 |
| PLLs | 4 | 11 |

## Timing

The memories' output registers load on the rising edge at SAM step 14, and the CPU takes them on a falling edge after E falls. The tool sees half a clock, 8.7 ns; the real time is 2.5 clocks at double speed and 4.5 at normal.
No exception is set. If the first fit fails there, a setup multicycle of 3 with hold 2 is true from exactly `ram_dout`, `rom8_dout2`, `romC_dout2`, `pia_dout2`, `pia1_dout2` and `rom8_64_1_2` to the CPU's registers, and from no others.

The other direction is half a clock to the tool as well: the 6809's registers move on the falling edge, and its address and write data are combinational (`mc6809i.v`, `ADDR = addr_nxt`).
They reach port A of the main RAM and the read addresses of the system ROMs, the disk ROM and the cartridge on the next rising edge, 8.7 ns. Read this group in the first timing report too.
The real time is long: the address moves half a clock after E falls, E rises eight SAM steps later (16 clocks at double speed), the RAM writes only while E is high, and the ROM bytes are taken at step 14 (traced).
**No exception has been worked out for it**, and the one above does not cover it. Derive one only if the fit fails there, for the RAM's write port and the ROMs' addresses separately;
`cart_en_d`, which loads on every clock, must stay out.

## Faults known in the framework at 152b982

Written for 152b982 and still useful for reading the first build; `dddef12`, which this port has since 2026-12-25, brings the central fixes (`docs/DE25.md`).

From the audit of 2026-12-24. They are being fixed centrally; nothing is patched here.

| Item | This core |
|---|---|
| C22: ADC | in `dddef12`, "Tape input" above |
| C15: LBA, count and direction must hold from request to ack | met, see "Disks"; counts are constant. After a Force Interrupt `sd_rd` and `sd_wr` of one drive can be up together, as upstream |
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: read the timing, SDC and IP messages by hand |
| C5: SDRAM pins' I/O registers | no matter, the SDRAM is idle |
| C8: `vsync_adjust=2` | 58.67 Hz is some 22,000 ppm from a 60 Hz mode, far outside the trim: it does not lock |
| C10, C11, C23, C26: refused modes, HDMI settings, LEDs, link recovery | common to all cores |
| C4: macros and SDC of the DE10 project | checked: there are none |
| C7, C13, C14, C20, C21 | not touched: no such module, no DDR, no SDC of its own |

## Risks

1. The simulations read the VHDL through GHDL and the Verilog through Verilator and slang, not through Quartus Prime Pro, and the RAMs as inferred text, not as its M20K.
2. Quartus Prime Pro reading something its own way, without an error. In the first synthesis report accept no Warning 16788, 16746 or 16749 in a core file and no latch, and look at the RAM summary: about 140 blocks under `emu` (132 without the video mixer), contents in three of them.
3. The half-clock paths from the memories to the CPU and back ("Timing").
4. The CPU's address is combinational and its data comes back through the chip selects. There is no loop, bit by bit, even with the data input made from the address (`coco_lint.sh`, yosys); a tool that looks at whole words may still name the shared ALU.
5. The cassette save's deadline on the serial link.

## Checks that were run

On 2026-12-24, on the files of the commit that holds this text. "Passed" means the script's own PASS line. Tools: Verilator 5.053, GHDL, yosys with slang, Icarus Verilog.

| Check | Result |
|---|---|
| `coco_ghdl.sh` | passed: the five VHDL files, analysed and elaborated |
| `coco_lint.sh` | passed: `de25_top` with this core's macros and its real VHDL. No late, undriven, doubly driven, cut or implicit net, no latch and no loop in the core. The 69 allowances (`coco_lint.allow`) are upstream's own widths and open pins, a few open ports of the RAM forms, and the framework's text; each has its reason. Six planted faults named |
| `coco_lint.sh`, 2026-12-25 on framework `dddef12` | passed with the ADC on, `sys/ltc2308.sv` included, six planted faults named |
| `coco_units.sh` | passed: RAM forms, $FF40 and the block address, two planted faults |
| `coco_lock.sh` | passed: 12 runs of 60 to 300 million clocks (about 1 to 5 seconds of the machine), three or more on each of the three machines, two with a wrong byte put into the VDG's undefined read and two with the ADC's ring. 0 differences |
| `coco_lock.sh faults` | passed: 17 of 17 planted faults seen |
| `coco_same.py`, `coco_decl.py`, `coco_vhdl.py`, `coco_text.py`, also with `adc` | passed: the DE10 text is `976a83b`'s; moved declarations kept width, sign and start value; the copies hold |
| `port-check.py --pre CoCo2_DE25`; `lint-a5.sh --strict` with the HPS baseline; `static.sh` | passed: 0 findings; 30 listed; 12632 checks |
| `manifest.sh`, `powerup.sh` | passed; manifest.sh without its step on a real build |
| the framework's `parity`, `run`, `f2h_ocram`, `hdmi`, `same16754`, `si5332`, `run_ddr` and `pclk` benches | passed, but for one arm: `run.sh`'s 31 simulated arms pass and its arm V fails, because this Verilator has a newer warning, PROCASSINIT (a register with a start value that a process also writes), in `sys/lw_cdc.sv` and other framework files; no other message. `pclk` without `vadj` and `vadj_SLOW` |
| framework files against `152b982` | the same, but for `sys/build_id.tcl` and the three files every core fills in (`files_de25.qip`, `pll.sv`, `sdc_disposition`) |

**What the lockstep is.** `coco_lock.sh` builds `emu` twice, upstream's text and the port's, and runs both on one clock with one host. After every clock edge it compares the CPU's bus, resets, interrupts, HALT, $FF40, picture, sound,
sector requests and written blocks, keyboard and tape. The 6809 program (`coco_lock_rom.py`) is our own: it reads and writes at random in every range, drives PIAs, SAM, the four disk controllers (HALT with NMI, and polled), and saves cassette blocks through the DAC.
Resets, machine and cartridge changes, a second tape, keys and joysticks come at random. Each run must reach a minimum of every kind of activity.
It does not use the real ROMs, it shortens the cassette's three time constants, and it replaces `hps_io`, the PLL and the ADC by stand-ins.

Found by these checks: no fault in the port's RTL. In the scripts: `coco_units.sh` could not see its own planted INTRQ fault (it looked after one clock edge only), and `coco_lint.sh` read the VHDL as empty boxes and could not see late or doubly driven nets.

## Owed

- On `dddef12` the units, lint and lockstep benches were run again (2026-12-25); the framework's own benches were not repeated here.
- The framework's `pclk.sh vadj vadj_SLOW` (about 40 minutes each) were not repeated here; its files are the framework's own, unchanged.
- The first build with `de25/tools/build.sh`, then `port-check.py --post`; then the board.
- **Do not run `tb/de25/all.sh` here: it cannot pass.** `top.sh` builds the Template's own core, and `de10_same.sh` and `de10_same_faults.sh` compare with a Template commit this repository does not have. `coco_lint.sh` and `coco_same.py` stand in for them.
  `lp4b.sh` and `ddr_ll.sh` test the second memory, which this core does not use.

## Board test plan

The tester supplies the ROMs, tapes and disks.

1. CoCo 2, Dragon 32 and Dragon 64 each reach BASIC; switching between them; a missing boot file shows the text.
2. Colours and artifacts of PMODE 4 in both phases, semigraphics, overscan, hq2x, scanlines.
3. A cartridge starts by itself, and is gone after switching the slot to Disk.
4. `CLOADM` and `EXEC` of a tape, Stop & Rewind, the tape overlay and its meter; a tape near 64 KB.
5. `CSAVE` of a long program to a mounted file, several times, then load it again.
6. Disks, on copies: `DIR`, load, save and read back on drives 0 to 3; a two-sided image; an EDSK image on drive 0; NitrOS-9 on the CoCo and the Dragon 64.
7. The double-speed poke, with a steady picture and a running program.
8. Joysticks, analog and digital, and swapped; sound from the DAC and the single bit; the frame rate, 58.67 Hz.
9. A cassette player on the board's analog input, loaded from with `Tape Input` on ADC, and heard with `MOTOR ON:AUDIO ON` with it on File.

## Licence of the 6809

`rtl/mc6809i.v` is Greg Miller's MC6809 (copyright 2016; https://github.com/cavnex/mc6809). The file names no licence; the author's project offers it under the standard BSD licence
(`documentation/LICENSE.md` there). The notice has to go with the source and with the binaries: `LICENSES/mc6809-BSD.txt` in [MiSTer-de25-ports](https://github.com/mcfbytes/MiSTer-de25-ports) and `NOTICE-mc6809.txt` in the release.

## Framework requests

- A lane for written blocks, above.
- `sys/emu_ports.vh` for both boards, or a note on how a core branch keeps its DE10-Nano build ("The DE10 text").
- A two-port RAM with contents in `de25/rtl/ram_a5.sv`; this port wrote its own.
- `lint-a5.sh` rule (1) does not see an initial value inside an always block when the variable has a typedef'd type (upstream's `rtl/sdram.sv`, not used here).

## Upstream's, for the record

Not reported anywhere.

- `Cassette_Write.sv` takes every slot's `sd_buff_wr` without looking at its own ack, so a disk read overwrites the cassette save buffer. Kept as it is.
- A tape file over 64 KB wraps onto its own start. Kept as it is.
- `rtl/sdram.sv`: the refresh interval is for 100 MHz, 3.5 times too long at 57.27 MHz; a refresh can follow a write after two clocks.
- `CoCo2.sv`: `gamma_bus` is connected twice, the SDRAM pins are driven twice, `HDMI_FREEZE` has no driver.
- `mc6809i.v`: after power-up the CPU takes an NMI before any program has set the stack (seen in simulation; the real 6809 waits for the first load of S). The same in the port; what it does with the real ROMs was not looked at.
- `wd1793.sv`: `sd_lba` can move while a request is open. `fdc.sv`: a decoded signal is used as a clock.

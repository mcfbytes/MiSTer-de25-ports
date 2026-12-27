# ZX80 and ZX81 on the DE25-Nano: port notes

Status: **ported, elaborated and simulated; built (0e92fff: 16,289 ALMs, setup slack +0.163 ns), starts on a board.**
In simulation the real ROM boots as ZX81 and ZX80 and loads files, and the DE25 text and upstream's agree at every clock (section "Checks").
Sizes and timing are estimates.

Base: upstream 9b24af6 (release 20260603). Framework: Template_MiSTer `de25-framework` at dddef12, unchanged, in one commit.
The revision is `ZX81_DE25`; the DE10-Nano's is `ZX81` (`ZX81.qsf`). It names no `VERILOG_MACRO` and no `SDC_FILE`, and `files.qip` names no
`SDC_FILE`, so nothing had to be carried over. With `MISTER_DE25` off, every core file is upstream's token for token (`tb/de25/zx81_text.py`).

## What is different from the DE10-Nano

| Item | State |
|---|---|
| Cassette input | there, through this board's own ADC (next section) |
| Analog and direct video | not on this board. "Scandoubler Fx" acts on the HDMI picture and stays |
| All else | the same: both machines, all memory sizes, CHR$128/UDG, QS CHRS, CHROMA81, turbo modes, sound, joysticks, file loading |

No menu line needs hiding. The core never used the user port, the second SDRAM or the serial port.

## Cassette input

The core reads a real tape through `ltc2308_tape`, as upstream. The reader is `sys/ltc2308.sv`, which speaks the board's TLA2518 behind the DE10's ports (`docs/DE25-ADC.md`). Tape signal: J5 pin 2, ground pin 10, **never above 3.4 V**.
`ZX81_TAPE_ADC` in `ZX81_DE25.qsf` switches it on, and `de25/files_de25.qip` lists the file. Without the macro the tape input reads 0. `.p` and `.o` files do not use this path:
the loader replaces the ROM's load routine. The reader has been simulated in the framework, never tried on a board.

## Clocks

One PLL from the 50 MHz board clock at BF23, never retuned. Nothing takes the trimmable V16 input.

| Clock | Use | DE10 asks for | DE25 | Error |
|---|---|---|---|---|
| `clk_sys` | the machine, `hps_io`, `CLK_VIDEO` | 52.000000 MHz | 52.000000 MHz (M 52, N 1, C 50) | 0 ppm |

- The enables are made on the falling edge, as upstream (`ZX81.sv`, `counter`): CPU 3.25 MHz (6.5 and 26 MHz in the turbo modes "x2" and "x8"), pixel 6.5 MHz, sound 1.625 MHz.
  A path from them to a rising-edge register has 9.6 ns; the rest has 19.2 ns. `ce_cpu_p` reaches the enables of the whole T80, so read that path first in
  the timing report. If it misses, make the same values on the rising edge half a clock earlier, and show in `zx81_boot.sh` that the hash does not change.
- "Video frequency" 50 or 60 Hz changes no clock: the ROM reads one bit and draws more or fewer blank lines. A line is 207 counts of 3.25 MHz.
  That gives 310 lines, 50.65 Hz, or 262 lines, 59.93 Hz (calculated; the line counts are the ROM's documented ones), on both boards.
- `pll_ddr` is at `IOPLL_X121_Y6_N846` (the NES port's site); the Template has it beside the SDRAM pads.

## Memories

**SDRAM and DDR: not used by the core.** So there is no controller, phase or latency question, and no SDRAM bench to run. Upstream floats the SDRAM pins; here
they are wired to two chips, so they are driven to idle levels with CKE low, and only DQ floats.

**Block RAM**, all on `clk_sys`, read data one clock after the address:

| RAM (`ZX81.sv`) | Size | Port A | Port B | M20K |
|---|---|---|---|---|
| `ram` | 64K x 8 | CPU and picture | | 32 |
| `rom`, from `rtl/zx8x.mif` | 12K x 8 | read | a loaded ROM | 6 |
| `chroma81` | 16K x 8 | CPU and picture | the `.col` file | 8 |
| `qschrs` | 1K x 8 | CPU and picture | the `.chr` file | 1 |
| `tape_ram`, inferred | 16K x 8 | read | the tape file | 8 |
| Total, calculated | | | | 55 |

`de25/rtl/dpram_a5.sv` is `rtl/dpram.v`'s module on the framework's `ram_a5.sv`. Its bench is `tb/de25/dpram_a5.sh`. It is this core's own:
TSConf has the same `dpram.v` but its own wrapper, `tsconf_dpram_a5.sv`, and the files named `dpram_a5.sv` in other ports are other modules, so a fix made here reaches none of them.

- Without a `MEM_INIT_FILE` it is `a5_tdp`: a port reads its own new data, as upstream's `NEW_DATA`. If one port writes the word the other reads in the same clock, the read is undefined, as upstream's `DONT_CARE`.
- With a `MEM_INIT_FILE`, one port writes and the other reads, because M20K has no form with contents and two writing ports. `INIT_WR`, a last parameter upstream does not have,
  names the writing port: "B" here, "A" for a RAM that is filled on port A. The writing port's `q` is 0. `numwords` is the file's depth, so 12,288 words take 6 blocks and not 8. A write past the depth is dropped.
- Jupiter Ace's `dpram` has other parameters in another order, so it has its own wrapper.
- `ram_a5.vhd` is not listed: its entity is also named `dpram`.

In this core the ports collide only while a file is being loaded: port B writes nothing at other times. The CPU never uses its own write's read data: read data is taken four clocks after an address change even at "x8"
(`T80pa.vhd`: the address changes at the start of T1, data is taken from the start of T3, a T state is at least two clocks). The `.mif` has all 12,288 bytes, no gap and no overlap (script).

## Quartus Prime Pro

| Trap | Where | Here |
|---|---|---|
| names used before their declaration (Warnings 16746, 16788) | 53: `ZX81.sv` 51, `ym2149.sv` 2 | declared first. 16 of them are wires with a value, which become an `assign` where upstream declares them |
| initial value inside an `always` block, applied on every clock (16754) | 7: `counter`, `turbo`, `set_m0`, `qs_set`, `old_tapeloader` twice, and `old_reset` in `keyboard.sv` | the first four at module scope; the other three without a value, which powers up as 0 too |
| a `wire` assigned in `always_comb` (13386) | `cpu_din`, `io_dout`, `mem_out`, `ram_a`, and `i`, `g`, `r`, `b` | `logic` |
| `altsyncram`, `altera_pll` | `dpram.v`, `rtl/pll` | `dpram_a5.sv`, `de25/rtl/pll.sv` |
| an array whose contents are only its initial value | `tape_loader_patch`: 5 of 7 bytes are never written | constants, and two registers for the bytes that change |
| blocking and non-blocking writes to one register | `ch81_dat` | non-blocking; the later writes in the block still win |
| two drivers | `ADC_BUS`: `'Z` and the tape reader | one: `'Z`, or the reader with `ZX81_TAPE_ADC` |
| inputs left open | `T80pa` 3, `ym2149` 4, `ram` and `rom` ports, `pll` and `ltc2308_tape` reset | tied to 0, which is what they read as |
| VHDL `and` of 9 bits and 4 (13825); an instance without `entity`; an expression in a port map | `T80.vhd` 1 and 3, `T80pa.vhd` 1 and 1 | the two copies below |

Left as upstream has them the first three rows are silent: with a stuck `counter` no clock enable ever comes, and the picture stays black.

**VHDL copies.** `de25/rtl/T80_a5.vhd`, `T80pa_a5.vhd` and the script that makes and checks them, `tb/de25/t80_vhdl.py`, are the Jupiter Ace port's, unchanged:
the five VHDL originals are byte for byte the same in both cores.

**The load patch, traced by hand.** A tape is loaded when the CPU fetches 0347 (ZX81) or 0207 (ZX80) with a file waiting. The seven bytes that then stand in for
the ROM are `xor a; nop; jr nc,-3; jp 0207` (ZX80: `jp 0203`). Bytes 1 and 5 are set on the same edge that raises `tapeloader`, so the CPU never sees them without a value. When the file has been copied byte 1
becomes `scf` and the loop ends. The CPU reads no byte past the seventh. A refresh address may lie past it (upstream then reads outside the array, here FF), but nothing takes that byte: `DI_Reg` takes data only at T3 of an access,
and a character needs `nopgen_store`, which stays 0 while the fetches are below 8000.

**Power-up, traced by hand.** The core ignores `RESET` on both boards. `zx81` starts at 0 and `~status[4]` is 1, so `timeout` is loaded on the first clock and holds `reset` for 1,000,000 clocks (19 ms).
The rise of `reset` also marks every key as up in `keyboard.sv`; without it all keys would read as pressed. When Main has sent the saved options, a changed machine or memory size starts the same reset again.

**Checked by reading, no change needed.** Three `casex` without `default` (`io_dout`, `ram_a`, the colours) cover every value of their inputs, so no latch. No combinational loop: `nopgen` depends on `mem_out`, which depends on
registers and RAM outputs only. No FIFO, gated clock, loop over 5,000 or asynchronous RAM. `ym2149.sv` gives an array of wires its values where it is declared; that is legal, but look for it in the first synthesis report.
`ALLOW_POWER_UP_DONT_CARE` is OFF, where upstream has ON.

`tape_ram`'s write address is cut to 14 bits here. Files larger than 16 KB do not work on either board: `tape_size` has 14 bits too.

## Host links

| Use | Path |
|---|---|
| ROM, `.p`, `.o`, and the `.col` and `.chr` files Main sends after a tape | the serial link: 16 KB at most, a byte is taken every clock, `ioctl_wait` is not used |
| Keyboard, status | the serial link |
| Pads | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, the link, the picture, the HDMI clock's trim |
| `MISTER_LW_PAD`, `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the lanes above |
| not `MISTER_OCRAM_FIO` | the files are small. It could follow later with a gap of 5 |
| not `MISTER_LW_EVT` | no host serves it |
| not `MISTER_LW_KBM` | provisional; keys stay on the serial link |

Main knows the `.col` and `.chr` feature by the core's name, `ZX81`, and the file entry's number is part of their index. So the name stays, and no menu line may be added above "Load tape".
There are no disks, saves, clock or serial port.

## Size, estimated

No fit report of this core is at hand for either board. The shell is 11,700 to 13,200 ALMs in the finished ports' fits.

| | Core | With the shell | Of |
|---|---|---|---|
| ALMs | 2,500 to 3,500 | 14,200 to 16,700 | 46,800 |
| M20K | 55, and 5 to 8 for the video lines | 106 to 113 | 358 |
| DSP | 0 | 35 | 188 |

The total says little: the shell is most of it. Read the `emu` rows of the fit's per-entity table. `cpu` must hold about 1,000 ALMs or more.

## Checks

Run on this branch on 2026-12-24, all passing. These need no simulator:

All of them passed again on 2026-12-25, on framework `dddef12`.

| Check | Result |
|---|---|
| `python3 -B tb/de25/zx81_text.py` | 3 changed files equal upstream's with the macro off. In the DE25 text, with every `.*` written out and with and without `ZX81_TAPE_ADC`, no name is undeclared, used early, never written or driven twice, and every port exists and every input is connected. 71 nets have upstream's expression. Without the macro it finds upstream's 53 early names. Six of seven planted faults were caught; the seventh, `patch5` not set in the ZX81 branch, is not visible in the text |
| `python3 -B tb/de25/t80_vhdl.py` | both copies are upstream's text with 4 edits each |
| `python3 -I -B de25/tools/port-check.py --pre ZX81_DE25` | 0 findings |
| `de25/tools/lint-a5.sh --strict` | pass, with the fetched baseline in place, in a scratch copy; 73 files, no finding in the core |
| `tb/de25/static.sh` | 0 failures: 12,632 checks with the fetched `de25/baseline_hps.tcl` in place (scratch copy); 10,712 in a clean checkout, where the `emif_hps_*` pins are not checked |
| Minimig's `fwdref_scan.py` over the core's Verilog | 0 |
| `python3 -I tb/de25/zx81_de10.py OUT` | writes the boot bench's DE10 text. By script: no name used early is left, and against upstream's text only `wire x = ...` became a declaration and an `assign`, and five `wire` became `logic` |
| the instances followed down from `emu` and from `de25_top` over `zx81_top.sh`'s file lists | every module is defined once; `T80pa` and `ascal` come from GHDL |
| `python3 -I tb/de25/zx81_files.py OUT` | writes the boot bench's ROM and files; `zx8x.mif` gives 12,288 bytes |

### Elaboration and simulation

All passing for the present files. The tools must be on `PATH`: GHDL, Verilator 5, yosys with slang, Icarus Verilog.

| Command | Result |
|---|---|
| `sh tb/de25/dpram_a5.sh` | the RAM wrapper against a model of upstream's RAM, both `INIT_WR` values: 1,078,339 checks, 0 errors. Both planted faults seen: a late read, a write past the depth |
| `sh tb/de25/zx81_vhdl.sh OUT` | the five VHDL files analysed and the T80 written as a netlist. The next two call it |
| `sh tb/de25/zx81_top.sh` | elaborates `de25_top` with this core's macros and files, the tape reader included. No finding outside `zx81_top.allow`, which gives file, name and reason of each: inputs left open and widths filled with zeros, as upstream, and framework text. No net of the core is undriven, implicit or doubly driven, no width cuts a value, no logic loop, the T80 included |
| `sh tb/de25/zx81_top.sh F` | 12 planted faults, each named for its own reason |
| `sh tb/de25/zx81_boot.sh` | the real ROM, 323,049,299 clocks (6 s) for each text: the ZX81's K cursor after 150 frames, 310 lines a frame; `.p`, `.col` and `.chr` files with LOAD ""; a program that reads back the ROM's sum, the sound chip, the low RAM and the CHROMA81 and QS CHRS memories; then the ZX80 and an `.o` file. The hash of the buses, picture and sound is the same for the DE10 text and the DE25 text at all 308 points, which covers every clock. Two planted faults are seen: a stuck `counter` gives no cursor, a wrong byte in the load patch loads nothing |

`zx81_boot.sh` takes about 8 minutes for each of its four arms; `ARMS=de25` and so on runs one at a time, and the last call gives the verdict. `BOOT=n` shortens the wait for a cursor (200 frames), for a quick look only. It needs the ROMs
of `rtl/zx8x.mif`, so it runs on one's own machine only; the other scripts do not read that file.

What the boot bench does not cover: 60 Hz, the turbo modes, 1K, 32K and 48K, HQ2x and the CRT options, the joysticks, a ROM loaded by Main, and patch byte 5 as a planted fault.
Both builds use the T80 of `de25/rtl/`, and both use the DE25 form of the shared video files in `sys/`: Verilator reads the DE10 form of
`video_mixer.sv` (nets declared inside a generate block) as a black picture, as Quartus Prime Pro would. So it says nothing about those copies' edits.

Corrected on the way, all in the scripts, none in the core: the bench waited 50 frames for a cursor that needs 150, compared the tape with the size of the
`.chr` file, and had the black picture just named; the elaboration switched off the message for an input left open, and neither saw two assigns of a net nor loops.

There is no SDRAM controller, so no SDRAM bench is owed. `sys/` is the framework commit's, blob for blob, so its own checks (`tb/de25/all.sh`) stand for it;
`tb/de25/top.sh` and `de10_same.sh` need the Template's repository and are not for this one (`zx81_text.py` takes the second's place).

### Read after the first synthesis and fit

- No Warning 16788 from a core file (`ZX81_DE25.fwdref.txt`), and none added to `de25/tools/fwdref16788.allow`.
- The RAM summary: five RAMs under `emu`, 55 M20K, none built from registers (276007), `tape_ram` included, and `rom` with `rtl/zx8x.mif`. An empty ROM builds without an
  error and shows no picture. If the form is refused: an inferred array with `(* ram_init_file = "rtl/zx8x.mif" *)`.
- `de25_pll_core` at exactly 52 MHz.
- `ZX81_DE25.powerup.txt` must not list `por`, `timeout`, `zx81`, `mem_size`, `counter`, `tapeloader` or `keys`.
- The timing report itself, not only the script's exit code (C1, C2 below), and `ce_cpu_p` in it.

## Risks

1. The ROM's contents, above: no finished port has built this RAM form with a `.mif` between two powers of two yet.
2. This T80 has not been through Quartus Prime Pro in our ports. The two copies cover what reading found.
3. The half-clock enable paths, above.
4. Something Quartus Prime Pro reads in a way that Verilator, slang and yosys do not.

## Known framework faults that touch this core

Written for 152b982 and still useful for reading the first build; `dddef12`, which this port has since 2026-12-25, brings the central fixes (`docs/DE25.md`).

Being fixed in the framework, not here. Do not take these for faults of the port. The numbers are the framework audit's.

| | What to expect, and what to do |
|---|---|
| C22 | in `dddef12`: cassette input is on |
| C1, C2, C18 | `build.sh` can end with exit 0 on a build that missed timing or dropped a constraint, and can sign an old image. Read the timing report by hand |
| C4 | `port-check.py` does not read the DE10 `.qsf`. Read by hand here: no SDC, no macro |
| C8 | `vsync_adjust=2` cannot follow the 50 Hz machine: 50.65 Hz is 13,000 ppm from a 50 Hz mode and the trim has 2,000. It would tear for good. At 60 Hz (59.93 Hz, 1,250 ppm) it settles slowly. Use 0 or 1 |
| C9 | no HDMI pixel clock above 148.5 MHz. With `vsync_adjust=1` the 50 Hz machine needs 150.4 MHz at 1080p50 and is refused. 720p50 (75.2 MHz) and the 60 Hz machine at 1080p60 (148.3 MHz) fit |
| C10 | a refused mode still changes the timing, so the screen may go dark in the C9 case |
| C11 | HDR, brightness, contrast, saturation, hue and game mode settings do nothing |
| C23 | the board's LEDs are inverted; `LED_USER` shows a loaded tape |

The others do not apply: no clock made by a register, no SDC of the core, no sector slot, DDR client, `sd_card` or serial port, and none of
`arcade_video`, `screen_rotate` and `video_cleaner`.

## Framework requests

- A Verilog `dpram` with `DATAWIDTH`, `ADDRWIDTH`, `NUMWORDS` and `MEM_INIT_FILE` in `ram_a5.sv`, and there `numwords` for the two-port form with contents, would replace `dpram_a5.sv` here, and TSConf's wrapper where the old word is not needed.

## Upstream's, for the record

Not reported anywhere. All are the same on the DE10-Nano, and none is changed here.

- `ym2149.sv`, tone generators: `ymreg[7][i]` with `i` from 1 to 3, where the tone-disable bits are 0 to 2. A channel with period 0 looks at its neighbour's bit.
- `tape_size` has 14 bits, so a file of exactly 16,384 bytes counts as empty.
- The menu's "NoWait", "x2" and "x8" do nothing until 128 frames in SLOW mode have passed after a reset (`slow_mode`), about 2.5 s; that is upstream's intent.
  On the ZX80 they never do anything: `NMIlatch` stays 0 there.
- `rtl/keyboard.sv` carries a "non-commercial use only" notice beside a GPL top file. For the owner to look at, on both boards.

A DE10 build from this branch takes the framework's newer `sys/` files. Treat it as a `sys` update and test it as one.

## Board test plan

The image goes to `_Computer/`; files go to `games/ZX81/`.

| What | With |
|---|---|
| Starts | the K cursor at the bottom left as ZX81 and as ZX80, and after switching the model in the menu |
| Keyboard | a line of BASIC with shifted symbols, the cursor keys, backspace; ghosting on and off; "Recreated ZX" if one is at hand |
| Picture | 50 and 60 Hz, inverse, black border, aspect, scale, crop, HQ2x and CRT options; ten minutes at 720p50 with `vsync_adjust` 0 and 1 |
| Memory | each RAM size (`PRINT PEEK 16388+256*PEEK 16389`), low RAM on and off |
| Files | `.p` on the ZX81 and `.o` on the ZX80; a second file without a reset; Reset, which must close the tape; a replacement ROM |
| Modes | SLOW and FAST; NoWait, x2, x8, which take effect about 128 frames (2.5 s) after a reset, and on the ZX81 only |
| Characters | a game with a hi-res picture, one that uses UDG or CHR$128, one with a `.chr` file and F1 |
| Colour | a CHROMA81 game with its `.col` file |
| Sound | a ZON X-81 game, each stereo setting |
| Joystick | Cursor, Sinclair, ZX81 and ZXpand games |
| Cassette | a real tape on J5 pin 2, never above 3.4 V |

A black screen points at the clock enables or the ROM's contents. A machine that boots but never finishes LOAD points at the load patch. Keys that all read as pressed point at `keyboard.sv`'s reset.

# Jupiter Ace on the DE25-Nano: port notes

Status: **ported, elaborated and simulated (2026-12-24), built (4dc0095: 15,090 ALMs, setup slack +0.169 ns), starts on a board.**
Sizes are estimates. What a tool has shown is under "Checks".

Base: upstream 7873bda (release 20260603). Framework: Template_MiSTer `de25-framework` at dddef12, unchanged, in one commit.
The revision is `Jupiter_DE25`; the DE10-Nano's is `Jupiter` (`Jupiter.qsf`). It names no `VERILOG_MACRO` and no `SDC_FILE`, and
`files.qip` names no `SDC_FILE`, so nothing had to be carried over. With `MISTER_DE25` off, every core file is upstream's token for token
(`tb/de25/jupiter_text.py`).

## What is different from the DE10-Nano

Nothing in the machine, the menu or the controls. The board has no analog or direct video output. "Scandoubler Fx" and "Scale" act
on the HDMI picture and stay. No menu line needs hiding.

## Clocks

One PLL from the 50 MHz board clock at BF23, never retuned. Nothing takes the trimmable V16 input.

| Clock | Use | DE10 asks for | DE25 | Error |
|---|---|---|---|---|
| `clk_sys` | the machine, `hps_io`, `CLK_VIDEO` | 52.000000 MHz | 52.000000 MHz (M 52, N 1, C 50) | 0 ppm |

- `ce_pix` (6.5 MHz) and `ce_cpu` (3.25 MHz normal, 6.5 MHz "x2", every clock "x4") are made on the falling edge, as upstream. A path from
  them to a rising-edge register has 9.6 ns; the rest has 19.2 ns. `ce_cpu` reaches the enables of the whole T80, so read that path first in the timing report.
  If it misses, change that block's `negedge` to `posedge`: `jupiter_boot.sh` (arm `rise`) shows the machine equal at every clock.
- `T80pa` takes two clocks for a T state, so "x4" is 26 MHz, eight times normal. It is so on the DE10 too. Kept.
- The picture is 416 x 312 pixels: 15,625 Hz and 50.08 Hz, on both boards.
- `pll_ddr` is at `IOPLL_X121_Y6_N846` (the NES port's site); the Template has it beside the SDRAM pads.

## Memories

**SDRAM and DDR: not used by the core.** So there is no controller, phase or latency question. Upstream floats the SDRAM pins; here they
are wired to two chips, so they are driven to idle levels with CKE low, and only DQ floats.

**Block RAM**, all on `clk_sys`, read data one clock after the address:

| RAM (`rtl/ace.sv`) | Size | Port A | Port B (picture) | M10K, DE10 | M20K |
|---|---|---|---|---|---|
| `sram`, screen | 1K x 8 | read, write | read | 1 | 1 |
| `cram`, characters | 1K x 8 | write | read | 1 | 1 |
| `uram` | 1K x 8 | read, write | | 1 | 1 |
| `xram` | 16K x 8 | read, write | | 16 | 8 |
| `eram` | 32K x 8 | read, write | | 32 | 16 |
| `rom`, from `rtl/ace.mif` | 8K x 8 | read | | 8 | 4 |
| Total, calculated | | | | 59 | 31 |

`de25/rtl/jupiter_ram_a5.sv` is `rtl/dpram.v`'s module on the framework's `ram_a5.sv`: `a5_spram_sz` for the ROM, `a5_tdp` for the rest.

- The module's parameters keep upstream's order. `ace.sv` sets `ADDRWIDTH` by position, and other cores' `dpram` has `DATAWIDTH` first.
- `ram_a5.vhd` is not listed: its entity is also named `dpram`.
- A port's own new data is never used. `WR_n` rises at the end of T3, one clock before the next address even at the fastest speed
  (`T80pa.vhd`, `TState = "011"`), and read data is taken four clocks after an address change.
- If the CPU writes the screen byte that the picture reads in the same clock, that read is undefined on both boards (upstream says
  `DONT_CARE`). At worst one character cell is wrong on one line for one frame.
- M20K starts at 0, as M10K did. The bundled `.mif` has all 8192 bytes, no gap and no overlap (script).

## Quartus Prime Pro

| Trap | Where | Here |
|---|---|---|
| names used before their declaration (Warnings 16746, 16788) | 22: `Jupiter.sv` 7 (four of them, the syncs and blanks, only through `.*` on `ace`), `ace.sv` 11 (the CPU's buses), `video.v` 4 | declared first; `reset` gets an `assign` where upstream declares it |
| initial value inside an `always` block, applied on every clock (16754) | `cnt`, `status`, `timeout` in `Jupiter.sv`; `old_reset` in `keyboard.v` | no initial value. The three are set by the edge that starts a download, before their first use; `old_reset` powers up as 0 |
| `altsyncram`, `altera_pll` | `dpram.v`, `rtl/pll` | `jupiter_ram_a5.sv`, `de25/rtl/pll.sv` |
| inputs left open | `T80pa` 4, `dpram` 25, `pll` 1 | tied: `CEN_n`, `NMI_n`, `BUSRQ_n` to 1 as the VHDL defaults, the rest to 0 |
| a net with no driver | `int_n` in `ace.sv`, which nothing reads | not declared |
| VHDL `and` of 9 bits and 4 (13825); an instance without `entity`; an expression in a port map | `T80.vhd` 1 and 3, `T80pa.vhd` 1 and 1 | the two copies below |

Left as upstream has them the first two are silent: the CPU is swept away, or every snapshot loads as garbage.

**VHDL copies.** `de25/rtl/T80_a5.vhd` and `T80pa_a5.vhd` are upstream's files with the edits that `tb/de25/t80_vhdl.py` holds, makes and checks.
Nothing in them is this core's own. ZX81, SAM-Coupe and TI-99_4A have byte-identical originals and can take the script and both files unchanged.
Quartus 17 pairs the `and` from the right and clears bits 8 to 4, which `"000000" & ioq(2 downto 0)` spells out.
It decides the parity flag after the block input and output instructions (INI, OTIR and the like). With this reading all 512 flag
bytes of 256 OUTI and 256 INI are the ones the Z80's documents give (`jupiter_boot.sh`).

No latch, gated clock, FIFO, loop over 5,000 or asynchronous RAM. The T80's register file is built from registers, as on the DE10: its
snapshot port loads it whole. `ALLOW_POWER_UP_DONT_CARE` is OFF, where upstream has ON.

## Host links

| Use | Path |
|---|---|
| `.ace` files (a few KB) | the serial link. The loader holds `ioctl_wait` for 57.7 ms at the start and while it writes a run; the link's wait has no timeout |
| Keyboard, status | the serial link |
| Pads | `MISTER_LW_PAD`, for the link's traffic only: the menu offers "Fire", but upstream connects no pad to the machine |
| OSD | `MISTER_OCRAM_OSD` |

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, the link, the picture, the HDMI clock's trim |
| `MISTER_LW_PAD`, `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the lanes above |
| not `MISTER_OCRAM_FIO` | the files are tiny and paced by `ioctl_wait`. It could follow later with a gap of 5: the wait rises one clock after the byte (`Jupiter.sv`, state 2) |
| not `MISTER_LW_EVT` | no host serves it |
| not `MISTER_LW_KBM` | provisional; keys stay on the serial link |

There are no disks, saves, serial port, tape input or ADC in this core.

**Power-up.** `RESET` is held for 20 ms after the release (`sys_top_de25.sv`, `INIT_HOLD`), long after the PLL locks, so `keyboard.v` sees `reset`
rise and marks every key as up. Without that edge every key would read as pressed.

## Size, estimated

No fit report of this core is at hand for either board. The shell is 11,700 to 13,200 ALMs in the finished ports' fits.

| | Core | With the shell | Of |
|---|---|---|---|
| ALMs | 1,800 to 2,800 | 13,500 to 16,000 | 46,800 |
| M20K | 31, and 5 to 8 for the video lines | 82 to 89 | 358 |
| DSP | 0 | 35 | 188 |

The total says little: the shell is most of it. Read the `emu|ace` row of the fit's per-entity table. `cpu` must hold about 1,000 ALMs or more.

## Checks

Run on this branch on 2026-12-24, all passing; `jupiter_text.py`, `jupiter_top.sh` with and without `F`, `SNAP=1 jupiter_boot.sh` and the static checks again on 2026-12-25, on framework `dddef12`:

| Check | Result |
|---|---|
| `python3 -B tb/de25/jupiter_text.py` | 4 changed files equal upstream's with the macro off. In the DE25 text, with every `.*` written out, no name is undeclared, used early, undriven or driven twice, and every port exists and every input is connected. Without the macro it finds upstream's 22 early names |
| `python3 -B tb/de25/t80_vhdl.py` | both copies are upstream's text with 4 edits each |
| `python3 -I -B de25/tools/port-check.py --pre Jupiter_DE25` | 0 findings, also with the coming version that reads `de25/de10_revision` |
| `de25/tools/lint-a5.sh --strict --allow-missing` | pass; 29 listed, all framework text or the absent baseline |
| `tb/de25/static.sh` | 10,712 checks, 0 failures |
| Minimig port's `de25/tools/fwdref_scan.py --defs Jupiter_DE25.qsf FILES`, FILES being all 70 Verilog files of the build (`qfiles.py`) | 0 in the core; 35 hits, all in the framework's `sys/` files |
| `tb/de25/jupiter_vhdl.sh OUT` | GHDL analyses the five VHDL files and writes the T80 as a netlist. The next two call it |
| `tb/de25/jupiter_top.sh` | `de25_top` elaborates with this core's macros and files: no implicit, undriven, multiply driven or cut net of the core is unexplained. Each allowance is a line with its reason in `jupiter_top.allow` |
| `tb/de25/jupiter_top.sh F` | 12 of 12 planted faults named |
| `SNAP=1 tb/de25/jupiter_boot.sh` | `emu` in the DE10 text and the DE25 text, 37,087,792 clocks each: four loads of made-up `.ace` files, the last at x4. Registers, screen, sound, keyboard and block-I/O flags right, both builds equal at every clock. Enables on the rising edge: equal too. A planted fault in the loader fails every file; one in the tape output is seen by the hash |
| `tb/de25/jupiter_boot.sh` (real ROM, on this PC, one arm a call with `ARMS=`) | the ROM starts, VLIST is typed and listed, then the same loads: 140,921,392 clocks each, 0 failures, both builds equal at every clock |

What these do not cover: both builds of the boot bench use the T80 copies of `de25/rtl/`, since GHDL refuses upstream's; `hps_io` is a
stand-in; HQ2x, the CRT effects and speed x2 are not simulated. No fault was found in the core's own text, so no RTL changed.

There is no SDRAM controller, so no SDRAM bench is owed. `sys/` is the framework commit's, blob for blob, so its own checks stand for it;
`tb/de25/top.sh` and `de10_same.sh` need the Template's repository and are not for this one (`jupiter_text.py` takes the second's place).

### Read after the first synthesis and fit

- No Warning 16788 from a core file (`Jupiter_DE25.fwdref.txt`), and none added to `de25/tools/fwdref16788.allow`.
- The RAM summary: six RAMs under `emu|ace`, 31 M20K, none built from registers (276007), and `rom` with `rtl/ace.mif`. An empty ROM builds without an
  error and shows a black screen. If the `.mif` is refused: an inferred array with `(* ram_init_file = "rtl/ace.mif" *)`.
- `de25_pll_core` at exactly 52 MHz.
- `Jupiter_DE25.powerup.txt` must not list `por`, `ioctl_wait`, `loader_reset` or `regset`.
- The timing report itself, not only the script's exit code (C1, C2 below).

## Risks

1. The ROM's contents, above: no finished port has used `a5_spram_sz` with a `.mif` yet.
2. This T80 has not been through Quartus Prime Pro in our ports. The two copies cover what reading found.
3. The half-clock enable paths, above.
4. Something Quartus Prime Pro reads in a way that Verilator, slang, yosys and GHDL do not.

## Known framework faults that touch this core

Written for 152b982 and still useful for reading the first build; `dddef12`, which this port has since 2026-12-25, brings the central fixes (`docs/DE25.md`).

Being fixed in the framework, not here. Do not take these for faults of the port. The numbers are the framework audit's.

| | What to expect, and what to do |
|---|---|
| C1, C2, C18 | `build.sh` can end with exit 0 on a build that missed timing or dropped a constraint, and can sign an old image. Read the timing report by hand |
| C4 | `port-check.py` does not read the DE10 `.qsf`. Read by hand here: no SDC, no macro |
| C8 | `vsync_adjust=2` shows a tear until the output is in phase. At a 50 Hz mode the core needs +1,602 ppm of the trim's 2,000, so it may take long |
| C9 | no HDMI pixel clock above 148.5 MHz. 1080p50 with its standard 2640 x 1125 total would need 148.74 MHz and is refused with `vsync_adjust=1`. A total of 2632 x 1125 (148.29 MHz) or 720p50 (74.37 MHz) fits |
| C10 | a refused mode still changes the timing, so the screen may go dark in the C9 case |
| C11 | HDR, brightness, contrast, saturation, hue and game mode settings do nothing |
| C23 | the board's LEDs are inverted; `LED_USER` shows a download |

The others do not apply: no clock made by a register, no SDC of the core, no sector slot, DDR client, `sd_card`, ADC or serial port, and none of
`arcade_video`, `screen_rotate` and `video_cleaner`. `clk_sys` is never switched, and `keyboard.v` samples the key toggle on every 52 MHz clock.

## Framework requests

None is needed. `scandoubler.v` leaves `mono` of `hq2x` open, and this core reads it (`HALF_DEPTH` 1): an open input is 0, which is right,
but `.mono(1'b0)` would say so. A Verilog `dpram` with `ADDRWIDTH`, `DATAWIDTH`, `NUMWORDS` and `MEM_INIT_FILE` in `ram_a5.sv` would save this core's wrapper.

## Upstream's, for the record

Not reported anywhere. All are the same on the DE10-Nano, and none is changed here.

- The menu's "x4" runs the CPU at eight times normal speed (above).
- `J,Fire` is offered, but `joya` and `joyb` go nowhere.
- The EAR input is a constant (`ace.sv`, `io_dout`), so tapes cannot be loaded; snapshots are the only way in.
- `cram` can be read by the CPU only as FF: its port A output is not connected.

## Board test plan

The image goes to `_Computer/`; `.ace` files go to `games/Jupiter/`.

| What | With |
|---|---|
| Starts | the cursor at the bottom left; `VLIST` lists the words |
| Keyboard | both shifts, the cursor keys, backspace, and the symbol keys `, . ; ' / - = [ ]` |
| Sound | `100 100 BEEP` |
| CPU speed | normal, x2 and x4, changed while a program runs |
| Snapshots | several `.ace` games; two in a row; one after a menu Reset; one loaded at x4 |
| Characters | a game that redefines them |
| Picture | the aspect, scale, HQ2x and CRT options; ten minutes at 720p50 with `vsync_adjust` 0 and 1. 2 waits for the fix of C8 |

A machine that boots but fails on every snapshot points at the loader's initial values. Keys that do nothing, or all pressed at once, point at `keyboard.v`'s reset.
A black screen points at the ROM's contents or a swept CPU.

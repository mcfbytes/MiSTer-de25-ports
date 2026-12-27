# C128 on the DE25-Nano: port notes

Status: ported, **built (468e1ed: 39,441 ALMs, setup slack +0.519 ns), starts on a board**. `de25_top` elaborates with this core and the core's own benches pass ("Checks"). The
machine as a whole, the drives and the VDC's logic have not been simulated.
The framework is the Template's `de25-framework` branch at dddef12, in one commit of its own. The base is upstream's cbc0aa4 (2026-12-23).

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file that only the DE25 build
lists. `tb/de25/c128_de10_same.py` proves it: the same tokens with the macro off, and not one base line changed or removed.

The core shares much with the C64 port (`C64_MiSTer`, branch `de25`): `rtl/sdram.v`, the SID, the OPL, the clock and mouse files and
`de25/rtl/pll.sv` are its text, copied whole. A fix in one belongs in both.

RS232 through the HPS and tape input through the ADC came with the framework at dddef12 ("Needs framework"); both are on, neither has been tried on a board.
**The first thing to try in Quartus is the clock plan alone** ("Risks", 1).

## The DE10-Nano build

The DE10 project is `C128.qsf`. It sets no macro. `C128_debug.qsf` is upstream's debug build; its macros are not carried over.

The framework commit replaces files of upstream's `sys/` with a newer Template version plus the framework's guarded blocks, so **treat a DE10
release from this branch as a `sys` update and test it as one**. One thing would break it: the framework's `sys/emu_ports.vh` has no
`CLK3_50M`, which `c128.sv` gives to its VDC PLL on the DE10. Quartus Standard makes an undriven net of the name, and the VDC then has no
clock. Do not build the DE10 project from this branch before the framework's port list has it ("Framework requests").

## Clocks

| Clock | Use | DE10 PAL / NTSC MHz | DE25 PAL / NTSC MHz | Error |
|---|---|---|---|---|
| `clk_sys` | the machine, the drives | 31.527955 / 32.727268 | 31.527778 / 32.727273 | -5.6 / +0.15 ppm |
| `clk64` | SDRAM controller | 63.055910 / 65.454536 | 63.055556 / 65.454545 | the same |
| SDRAM clock | the pin only | `clk64` inverted | `clk64` at 11.8 ns / 11.3 ns | the same |
| `clk_vdc` | the VDC | 32.000000 | 32.000000 | 0 |
| `CLK_VIDEO`, `DDRAM_CLK` | picture, all DDR traffic | VIC-II shown: 2 x `clk_sys`; VDC shown: 64 | the same | as its source |
| `clk48` | the OPL only | 47.291933 / 49.090902 | 47.291667 / 47.291667 | -5.6 ppm / see below |

- PAL and `clk48`: 50 MHz x 227 / 4, divided by 45, 90 and 60 (`de25/core_mhz`, `pll|pll_core`). NTSC: x 288 / 5, by 44 and 88 (`de25/vid_mhz`,
  `pll|pll_vid`). VDC: x 64, by 50 and 100 (`de25/vid_alt_mhz`, `pll_vdc|pll_vdc_i`).
- All from the 50 MHz board clock at BF23. No core clock takes the trimmable V16 input. The ratios 2 : 1 are exact, as upstream.
- If -5.6 ppm is not wanted: `de25/core_up` with `178 5 71 83 1 33 66 33@11800ps 44` gives +0.03 ppm for one more PLL.
- **The OPL clock stays at the PAL rate in both regions (owner's decision, open).** The core tells the OPL 47291931 Hz whatever the region, so
  on the DE10 the expander plays 3.8 % sharp in NTSC. A real one had its own crystal. Here it is right in both, and a fifth selector is not
  needed. In NTSC `clk48` is then unrelated to `clk_sys`, hence the crossings in `c64_opl_a5.sv`.

### The PAL/NTSC switch

The DE10 rewrites its PLL while the machine is in reset. No IOPLL here can do that from the core, so `de25/rtl/pll.sv` has both PLLs running and
three glitch-free selectors without a clock enable (`de25/ip_core/mm_clkmux.ip`), moved by one select:

1. The option changes: `quiesce` stops new DDR requests and `locked` falls, so the core goes into reset and the loader stops at once.
2. The SDRAM controller's `init` follows 128 clocks later (`mem_on`), after the slot of a request already taken.
3. The select moves only when the controller is `parked` (no bank open) and the DDR arbiter is `idle`.
4. 127 clocks of 50 MHz, all three clocks seen running, 127 more; then `locked` rises and the core comes out of reset after its usual 3 ms.

- The SDRAM keeps its contents: 230 us without refresh of 64 ms allowed.
- `idle` is `iec_ddram_arbiter`'s own state (`iec_ddram.sv`): it has no reset and counts a read to its last word, so no word is left owed. A
  request that `video_side_by_side`'s reset drops leaves it through `COMMAND` back to `CHOOSE`.
- A download running across a switch loses no byte: `ioctl_wait` is high and no slot takes a request while `mem_open` is low (`c64_clksw.sh`,
  6 runs of 8 switches).
- `c157x_track` keeps unsaved tracks through a reset on purpose, here as on the DE10.

### The video clock

The DE10 makes `CLK_VIDEO` in a fractional PLL of its own, rewrites it at each change of picture and steps its phase for ever, because it drifts
against the source. Here it is chosen from the source's own PLL, so the phase is constant and `video_switch.sv`'s reconfiguration, drift counter and
phase steps have no counterpart. `pll_video` (`de25/rtl/pll_c128.sv`) is the fourth selector: `clk64` (already the region's) or the VDC's 64 MHz.

- `video_sync.ce` changes every 4 clocks of `CLK_VIDEO`; the change is seen one clock after its launch, and `vidout` is taken 2 clocks after
  the data changed, the middle of the 4-clock eye. A blanking edge on an odd `clk_sys` meets the sample's own edge, so **these paths stay timed**.
- `locked` falls for 128 clocks of 50 MHz at each change, which restarts `video_switch`'s state machine as the DE10's lock loss does.
- `DDRAM_CLK` is the same net. A glitch-free selector only stretches it, so a 40/80 change does not stop the DDR users.
- `clk_vdc` has no gate: `pll_vdc` holds its PLL in reset until `CLK_50M` has run, so it has no edge before the release.

### PLL sites

`pll_ddr` X1_Y3_N346, `pll_pix` X106_Y53_N346, `pll_audio` X63_Y0_N0, `pll_core` X63_Y0_N91, `pll_vid` X106_Y2_N346: Minimig's layout without the fabric memory.
`pll_vdc_i` X121_Y31_N846. Six of 11, and the HPS memory's. The NTSC and VDC PLLs take `PLL_REFCLK`: at those sites a PLL on `CLK_50M` never
locked in another core. `make-ip.sh` also writes `de25_clkmux`, a selector with ENABLE, for `vid_alt_mhz`: not listed, because it did not
place beside this layout in Minimig.

### SDC

`c128.sdc` names Cyclone V clocks. `C128_DE25.sdc` stands for it:

| `c128.sdc` | Here |
|---|---|
| Core, video and VDC PLLs asynchronous | PAL and NTSC logically exclusive; `CLK_VIDEO` timed against its own source; VDC against the machine: 24 ns at most and no hold check, so a value held behind a flag is bounded, not cut. The VDC's and its picture's reset pass two flops first (`vdcReset_s`, `rst_vdc`): upstream's go straight into many flops, which can leave reset on different clocks and skip the erase of the VDC's RAM |
| - | `clk48` asynchronous to both machine families; 5 ns skew on the Gray pointers of the OPL's and the pixel FIFO |
| `set_false_path -to {emu\|fpga64\|vdc\|*}` | **not carried over**: it also cuts the VDC's own 32 MHz logic, which the DE10 build therefore never times. Here it is timed at 31.25 ns |
| False paths from `reset`, `reset_t80`, and from and to the keyboard | not carried over: they are timed. If one fails in the first fit, read it before cutting it |

Every pattern that matches nothing prints a critical warning: read them. The core makes no clock of its own.

## Macros and settings

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link, its picture and the DDR port |
| `MISTER_LW_PAD` | the pads and paddles, by the lightweight bridge |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=5` | the OSD and all downloads, by the mailbox. `ioctl_wait` rises 1 clock after `ioctl_wr`; 2 are allowed |
| `MISTER_DE25_UART`, `C128_DE25_UART`, `C128_DE25_ADC` | RS232 to Linux, `/dev/ttyS1` (docs/DE25-UART.md), and tape input from the board's ADC (docs/DE25-ADC.md) |

Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_LW_KBM` (keyboard and mouse stay on the serial link in the first build), the sector and mount
slots (read only, one block; here the disks are written, up to 53 blocks at a time), `MISTER_FB`, `MISTER_DE25_DDRAM2`, `MISTER_DUAL_SDRAM`.

- `ALLOW_POWER_UP_DONT_CARE` is OFF; `C128.qsf` has it ON. Many counters here have a power-up value and no reset.
- No `VHDL_INPUT_VERSION`, as in `C128.qsf`. Expressions as port actuals are accepted that way: the SNES port ships with them.
- `SEARCH_PATH rtl/opl3`: `opl3seq.sv` reads its two tables by bare name. **Check their contents in the first RAM summary.**

## Memory plan

### SDRAM (`rtl/sdram.v`, the C64 port's file)

RAM, ROMs, cartridge, tape, REU and GeoRAM, as on the DE10. One request in each slot of 8 `clk64`: ACTIVE at 1, READ or WRITE with auto precharge
at 3, the byte in the pins' register at 6, used at 8.

| Figure, at the shorter NTSC period | Controller | Chip |
|---|---|---|
| tRCD | 30.6 ns (2 clocks) | 18 |
| ACTIVE or REFRESH to the next | 122 ns | 60, 80 |
| WRITE to the next ACTIVE | 92 ns | 33 to 49 |
| A refresh every | 3.9 to 4.1 us, in reset, pause and downloads too | 7.8 |

Every reader takes the byte at 8, as on the DE10: VIC, 8502 and Z80 at all turbo speeds, REU, loader read-back, drive ROM copy, tape. What differs
from the DE10's text: the command register's power-up value (NOP: at 0 the chip's first clock, which can come before the first of `clk64`,
would be a LOAD MODE), the start-up (1790 frames of NOP, PRECHARGE ALL, 8 refreshes, LOAD MODE; upstream waits 4 us and refreshes never),
registered data and output enable, the bank driven again with READ and WRITE, `de25_sdram_clk` in place of `altddio_out`, and `init` taken only
between accesses.

**Phase.** 11.8 ns PAL and 11.3 ns NTSC are computed, not measured, from another core's controller with the same 3 clocks from READ to capture:
8.0 ns failed there and 9.5 to 14.5 ns ran clean at 62.5 MHz. The DE10's half clock (7.9 ns) is too early here. Sweep 8.8, 9.8, 11.3, 12.8 and
13.8 ns in **both** regions. In `c64_sdram.sh sweep` 10.5 to 12.5 ns pass in both regions at three assumed board delays. If no phase works there is one spare clock: capture at edge 7.

### DDR

| User | Bytes | Deadline | On this board (calculated) |
|---|---|---|---|
| 1541/1571 images, written by Main | 0x30000000 and 0x30200000, 2 MB each | a step of the head | a 7.7 KB track in 31 bursts: 30 to 40 us, about 20 on the DE10 |
| Track shadows for saves | 0x30800000 and 0x30C00000 | none | 960 single writes, about 70 us against 50 |
| Side-by-side picture | 0x30400000, 512 KB | a 64-word line in 91 us, 27 on the DE10 | a few us; the scaler's worst first word on record took 28.5 us |

The DE10 fetches a side-by-side line 1,792 clocks before its panel starts: 28.4 us in PAL, 27.4 in NTSC. That is less than the worst wait on record
here, so `video_side_by_side.sv` keeps two lines under the macro and fetches the next one while one is shown: 5,824 clocks in PAL (92.4 us), 5,952 in
NTSC (90.9 us). Each half carries the number of the line it holds, so a line that is still late is black, as on the DE10, and never another line's.
The timing never moves. The picture is read one line earlier than on the DE10; both displays run free of each other, so only the place where the frame
buffer tears moves, by one line. The two lines take the block RAM that one took. All three readers take data on `ddr_ready` alone.

### Block RAM (`de25/rtl/`)

| Original | Here |
|---|---|
| `vdcram` | one port, **and the output holds without `rd`**: `vdc_ramiface` stores it at the end of every column, whatever the column did |
| `iecdrv_rom` | a write port and a read port, 2 clocks; the first stage holds while `rden_b` is low |
| `iecdrv_trackmem` | `a5_tdp` and an output register, 2 clocks. Both ports are on `clk_sys`, so one clock is enough |
| `iecdrv_mem`, `fdc1772_dpram`, `spram`, `opl3_mem`, `opl3_fifo` | the C64 port's |
| `scfifo` in `c1530.vhd` | the VIC20 port's `c1530_a5.vhd` and `snes_fifo_a5.sv` |
| `dcfifo`, 80 bits, for the VDC's pixels | `c128_fifo`: `opl3_fifo`'s text with its sizes as parameters and `wrfull` |

- `iecdrv_mem` reads an undefined byte if the other port writes it on the same clock. No user does.
- The row and attribute buffers of the VDC are read without a clock and passed as array ports: about 2,700 registers, as upstream has them.
- The bridges' 32 x 64 buffers and the video line buffers are inferred, one writer and one reader each. Read the RAM summary.
- `sid_tables.sv` has a `mode` choice between table and register. If the RAM summary shows no ROMs there, they became logic.

## Host links

| Traffic | Carrier |
|---|---|
| ROMs, PRG, CRT, REU, TAP, filters | OCRAM mailbox |
| OSD | OCRAM mailbox |
| Pads, paddles | lightweight bridge |
| Disk blocks both ways, EasyFlash save, keyboard, mouse, clock | serial link |

- The 1581's block number was made without a register from values its CPU can change while a request waits. It is now held from the request to the end
  of the ack (`c1581_fdc1772.v`). The 1541/1571's is a register already.
- `iec_drive.sv` picks block number, count and data by `img_hd`, which a mount changes: the choice now stands still while a request or its ack is up.
- With "Reset & Run PRG" off, nothing upstream holds a PRG while its first pass over the BASIC pointers (about 630 `clk_sys`, 20 us) uses
  `ioctl_load_addr`: a byte 2 that comes in that time is lost, and the program lands at a wrong address. The serial link is mostly too slow for it,
  the mailbox is not. `ioctl_wait` now holds for `inj_meminit` too.
- **A PRG holds `ioctl_wait` until the machine has booted**, some seconds, as on the DE10. The mailbox serves nothing else meanwhile, the OSD
  included. Main must allow for it, or send that index over the serial link. Test early.
- **Main must translate its writes of the disk images** to the CPU addresses 0xB0000000 and 0xB0200000. If it does not, the drive falls back to
  block reads over the link and still works, more slowly: **the fault hides itself**. Check the DDR path explicitly.

## Not on this board

There is no user port. External IEC, external RS232 and the SNAC joystick are not in the OSD, and their bits are held at 0, because a settings
file from a DE10 may have them set. `USER_OUT` stays driven. There is no analog video.

## Needs framework

| Part | What the core keeps | How to switch it on |
|---|---|---|
| Done: the serial lane to `UART_*`. It needs the kernel's part, which is not merged | all of UP9600, VIC-1011 and the modem lines | `MISTER_DE25_UART=1` and `C128_DE25_UART=1`: options 43 and 51 and CONF_STR's `UART9600:2400` field |
| Done: `sys/ltc2308.sv`. **Check the open input on a board before a release:** a pickup above 64 mV makes the ADC "active" for a second or two, and it then replaces a TAP file | the tape input `ltc2308_tape` and its use at the cassette port | `C128_DE25_ADC=1`, with the file in the list |
| A disk lane for writes, 53 blocks and two slots | the request logic, unchanged | the lane's macro. Until then the serial link carries them |

### Framework requests

1. The disk lane above. CTS and DSR idle at 1 since dddef12, "not asserted".
2. `CLK3_50M` in `sys/emu_ports.vh`: this core's DE10 build uses it.
3. The selector IP without ENABLE as an option of `make-ip.sh`; a copy is in `de25/ip_core/`.
4. In `ram_a5.sv` or beside it: a dual-clock show-ahead FIFO, and a RAM whose output holds without read enable.
5. At 1080p50 a PAL picture (50.12 Hz) needs a pixel clock of 148.87 MHz, over the shell's limit of 148.5, so the lock is refused and a frame
   is dropped about every 8 s. The VDC's rate is set by software and may be refused too.

## Quartus Prime Pro

- **Used before declaration: about 310 names.** Pro makes a 1-bit net of its own, silently. Each declaration moved to the top of its
  module under the macro. `tb/de25/c128_fwdref.py` finds none left.
- **Values set in an `always` block's declarations: 27 lines.** Pro sets them again on every clock: no 80-column picture, no drive clock, a drive
  ROM loading for ever. All moved to the module.
- **An asynchronous clear from a comparison** (`tap_reset`): it is the clear of the tape player and its FIFO, and upstream makes it from a 25-bit
  subtraction and from the player's own error, which it clears itself. Both come from registers here, as in the VIC20 port.
  `c128_tape.sh`: the same pulses as the DE10's text, for three TAP versions, a stop, an end and an empty FIFO; only at the last do the
  outputs differ, for three clocks.
- Functions called from more than one place in a file share their arguments unless they are `automatic`; four are, under the macro
  (`cartridge.sv`, `c157x_fdc1772.sv`), and the two of `sid_filter.sv`. yosys showed the others as logic loops and double drivers.
- The 1581's T65 left five inputs open that have a default in VHDL only: connected under the macro.
- Nets assigned in `always` (47 names), registers that only an instance's port drives (the VDC), `always` without an event list (2), blocking and
  nonblocking on one variable (1), and the SID's and the OPL's as in the C64 port.

### Constant bits

`build.sh` stops in its reports step, after the fit, on any Warning 16788 that `de25/tools/fwdref16788.allow` does not list. An accumulator whose
steps share a factor of two has a low bit that never moves, and Pro reports that bit so (seen in the Minimig and Template builds).

| Accumulator | Here |
|---|---|
| `sum` of the drive clock, `c128.sv` | its three numbers halved under the macro: the same enable on every clock |
| `sum` of the TOD divider, `fpga64_sid_iec` | halved in the VHDL copy, the same way |
| `spin_up_counter` (`floppy.v`, multiples of 8 or 16) | text kept, listed in the allow file under the names Pro is expected to print |

If the first build still stops there, read the name it prints, add it with its reason, and run `sh de25/tools/build.sh --from reports`:
the fit is kept.

### VHDL

VHDL has no preprocessor, so `cpu_z80`, `fpga64_rgbcolor`, `rgbicolor`, `mmu8722`, `fpga64_buslogic` and `fpga64_sid_iec` are copies in
`de25/rtl/`. `tb/de25/c128_vhdl.py` holds their edits: `entity` in an instance, 27 `case` statements that get an `others` arm (no simulated value
changes; the colour tables and the MMU's `rBank` get a value before the case too, or the arm would make a latch), **the MMU's bank**: upstream writes
`"00" & reg_cr(7 downto 6) and cpuMask`, which is four bits `and` two and an error in `numeric_std`; here the bank's two bits are masked and the
upper two are 0, `ext_in_l`/`ext_in_r` associated whole, the TOD divider's halved numbers and the VDC's reset. It also checks `c1530_a5.vhd` and
`spram_a5.vhd` against upstream's files; in the former the FIFO stands before the player that names it. Run it with `--write` after an upstream change. `T80_MCode.vhd`'s seven `case` statements
without `others` are over `bit_vector` and name every value.

## Size (estimate, no build)

| | DE25 | of |
|---|---|---|
| ALMs | 38K to 44K, the shell's 11.7K to 13.2K included | 46,800 (81 to 94 %) |
| M20K | 205 to 225 | 358 |
| DSP | 45 to 60 | 188 |
| IOPLL | 7, or 8 with the cascade | 11 |

From the size of upstream's release file and the parts list: a weak measure. If tight: `CONF_STR_BRAM(1)`, then `MISTER_DISABLE_ADAPTIVE`.
A first fit far below 36K means swept logic; far above 44K, a RAM built from registers.

## Seed and the skew bounds

Build 3 (48e71d0, seed 1) met setup and hold, but missed `set_max_skew` 5.000 ns on four Gray pointer buses, by up to 0.192 ns
(`dual_video` `vfr_lwgray`; three of `ddr_axi4`'s port 1). The cause was the analysis, not the fit: `CLK_VIDEO` is `clk64` or the VDC's
64 MHz, and a bit launched by one was compared with a bit launched by the other. `C128_DE25.sdc` now declares the two exclusive: the
same fit has 0.83 ns of skew at worst. Only the selector's own synchronisers cross between them (checked with `get_timing_paths`).
The bounds stay as they are. `SEED 2` was set before the cause was known and is not needed for them.
That image still started on the board (BASIC 7.0, keyboard).

## Risks

1. **Four selectors.** Three without an enable are proven in Minimig; no fit with four is recorded, and the video one is chained behind `clk64`'s.
   Build a clock-only probe first. If they do not place: (a) one selector with four inputs (PAL, NTSC and VDC 64 MHz) for `CLK_VIDEO`; (b)
   `clk_sys` as `clk64` / 2 in a register on a global net, which needs setup from `clk_sys` to `clk64` in 15.3 ns. If neither works, the live
   PAL/NTSC or 40/80 switch is lost, and that stops the port.
2. **Hold from `clk_sys` to `CLK_VIDEO` and to `clk64`**: these pass different selectors, and `CLK_VIDEO` passes one more. Read the margins in the
   first fit, not only that they pass.
3. Quartus has not read it. Dead parts in an image that boots to BASIC are the likeliest first fault: read the 16788, 16746 and 16754
   lists, the RAM summary and the SDC's critical warnings after the first synthesis.
4. At 81 to 94 % full, timing will be the work. The bus decoder's path to the SDRAM address has one `clk64`.
5. The SDRAM phase is computed.
6. The VDC's own logic was never timed on the DE10: expect to see its paths for the first time.
7. The host items above: DDR addresses, which hide their fault, and the long PRG wait.

## Upstream findings (written up only)

- The SDRAM start-up waits 4 us, has no refresh, and its comment says 1 ms.
- `opl3.sv`: both OPL timers count `clk_sys` but divide by `OPLCLK`, so timer 1 runs at 8,333 Hz in place of 12,500. Left as it is.
- The OPL plays 3.8 % sharp in NTSC ("Clocks").
- `c128.sdc` cuts every path that ends in the VDC, its own logic included ("SDC").
- With "Reset & Run PRG" off, a PRG's third byte can come while the pointers are written, and is lost ("Host links").
- The VDC's reset enters its clock without a synchroniser ("SDC").
- `mmu8722.vhd`: `crBank` is made of operands of 4 and 2 bits ("VHDL"). That Quartus Standard zero-extends the shorter one is an assumption.
- `tap_reset` drives asynchronous clears from a comparison ("Quartus Prime Pro").
- The 1581's block number, and the choice between the drives' requests, can change while a request waits ("Host links").

## Checks

Run on 2026-12-24, all passed after the last edit.

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre C128_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict`, with the baseline fetched | PASS, 30 listed, none in the core (no fit report yet) |
| `sh tb/de25/static.sh` | PASS, 12632 checks with the baseline there, 10712 without |
| `tb/de25/c128_de10_same.py` | PASSED, 144 checks: the DE10 text is upstream's |
| `tb/de25/c128_fwdref.py` | PASSED, 0 forward references in 56 files |
| `tb/de25/c128_vhdl.py` | PASSED, 8 copies |
| `tb/de25/c64_opl_mem.py` | PASSED, 4096 words |
| `tb/de25/powerup.sh`, `tb/de25/manifest.sh` (Python and shell only) | PASS: 11 cases; manifest |
| Framework files against dddef12, by hash | equal, but for the files named under "Owed" |
| The halved drive and TOD dividers against upstream's numbers, in Python, 2 million clocks each | the same enable on every clock |
| `tb/de25/c128_elab.sh` | PASSED. Verilator on `de25_top`: 0 failures, 28 allowed by file and name; slang and yosys on `emu`: 0 failures |
| `tb/de25/c128_elab.sh faults` | 6 of 6 caught: no and late declaration, no and two drivers, a narrow net, an open input |
| `tb/de25/c128_decl.py` | PASSED, 1658 nets have the width, sign and depth they have on the DE10 |
| `tb/de25/c64_sdram.sh`; `... sweep` | PASSED, 6 runs, 8 of 8 faults; 10.5 to 12.5 ns pass everywhere |
| `tb/de25/c64_clksw.sh` | PASSED, 6 runs of 8 switches, 5 of 5 faults |
| `tb/de25/c128_ram.sh ram` | PASSED, 3 runs, 6 of 6 faults |
| `tb/de25/c128_ram.sh video` | PASSED, 3 runs of 8 changes, 3 of 3 faults |
| `tb/de25/c128_ram.sh ddr` | PASSED, 3 runs of 60 holds and speed changes, 2 of 2 faults |
| `tb/de25/c128_ram.sh sbs` | PASSED, 3 runs, 3 of 3 faults: no black line with reads that wait 38 us |
| `tb/de25/c128_tape.sh` | PASSED, 3 runs, 3 of 3 faults |
| Quartus, board | Quartus and the board: see the status at the top; anything else named here: not run |

`c128_elab.sh` also counts 315 width findings that lose no bit or stand in a line of upstream's; `c128_decl.py` shows that those widths did not change.
It reads `vdc_video.sv` as Quartus does: upstream's `` `ifdef VERILATOR `` there cuts the line buffers to one byte.

## Owed before the first build

- `sh de25/tools/fetch-baseline.sh` in the clone that builds (its result is git-ignored).
- A clock-only probe in Quartus: the six PLLs at their sites and the four selectors, to see that they place ("Risks", 1). No script here.

`sh de25/tools/build.sh` comes after all of them. No bench loads a PRG with "Reset & Run PRG" off through `c128.sv`: that is board test 8.

The framework's own files are dddef12's byte for byte, apart from the three each core writes (`de25/files_de25.qip`, `de25/rtl/pll.sv`,
`de25/sdc_disposition`) and the lines added to `de25/tools/fwdref16788.allow`. So its benches add nothing here. If one is wanted, these need
neither the Template's sources nor its history: `run.sh`, `lp4b.sh`, `ddr_ll.sh`, `pclk.sh`, `si5332.sh`, `hdmi.sh`, `same16754.sh`, `f2h_ocram.sh` and `parity.sh` in `tb/de25/`.

**Not for this repository:** `tb/static.sh`, `tb/offstate.sh`, `tb/run.sh`, and in `tb/de25/` `top.sh`, `de10_same.sh`, `de10_same_faults.sh` and
`all.sh`. They read `Template.sv` or compare with commits of the Template's repository (d6324f2, fcdd6ff), which this one does not have, so they fail
whatever the port is like. Run them in the Template at dddef12. `tb/de25/c128_de10_same.py` is this core's proof of the DE10 text.

## Board test

1. The phase sweep in both regions, with the core running and a RAM test.
2. C128 BASIC in 40 and 80 columns; 40/80 switched while a program runs and a disk loads, twenty times; side by side for some minutes with
   disk traffic: any black VDC line is a late one, so count them.
3. PAL and NTSC, a switch while a program runs, twenty switches in a row.
4. CP/M (Z80, 1571 MFM G71), GO64, "Pure C64".
5. D64, D71, D81, G64 with copy protection; write, reset, read back; two drives; JiffyDOS and the parallel cable. Prove that the DDR path is used.
6. 2 MHz mode, turbo at 2x to 4x, the Z80's 2x.
7. VDC: a 64 KB demo, interlace, each palette, the raster position of a VDC demo.
8. EasyFlash with save, internal function ROM, C128 and C64 cartridges, a PRG by "Reset & Run" with the OSD opened during the wait; a PRG
   with "Reset & Run PRG" off, twice in a row so that the file is cached, then LIST.
9. REU at 512 KB, 2 MB and 16 MB, GeoRAM. TAP: play, counter, sound.
10. 6581 and 8580, two SIDs, custom filters, DigiMax; the OPL in both regions, with the pitch against a reference.
11. Pads, 1351 mouse, paddles, caps lock, pause with the OSD, the clock.
12. A settings file from a DE10 with SNAC, External IEC and RS232 set: the pads and drives must still work.
13. 720p60, 1080p60 and 1080p50 with each picture and region; `vsync_adjust=2`.

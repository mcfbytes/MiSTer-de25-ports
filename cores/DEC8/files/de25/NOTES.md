# DEC8 on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 27,132 ALMs, 204 M20K blocks. Games that started and showed the right picture: Last Mission, Gondomania, SRD - Super Real Darwin, Cobra-Command. Sound is there. Coin and start work on a pad in Gondomania, Super Real Darwin and Cobra-Command; in Last Mission the coin works, Start was not clear. High scores were saved and read back with Gondomania. Nothing else was checked on the board. M20K figures under "RAMs" are estimates.

The core is by **Meathax** (`meathax/meatsauce`, folder `cores/DEC8`): Last Mission, Gondomania, Super Real Darwin and the other Data East 8-bit boards that `rtl/d8_board.sv` lists. The parts by Jose Tejada
(jt03, jtopl, jt5205, jt8051, jt65c02, bac06), Greg Miller (mc6809i) and others keep their authors' names and headers.

Base: `dde60c0`, upstream's folder unchanged at `00383ea`. Framework: Template_MiSTer `5c409db`, copied unchanged in one commit. Project: `DEC8_DE25`; the DE10 project is `Arcade-DEC8.qsf`. Marks: READ (in the
source), CALCULATED, SIMULATED, EST.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check. The core's own DE10 text is upstream's,
token for token (`dec8_de10_same.sh`), but for the high score fix below (branch `upstream-fixes`).

## Upstream's own `sys/`

Compared with the copies in upstream's other cores and with the framework (READ). Nothing was carried over:

| File | Difference | On this board |
|---|---|---|
| `sys_top.v` | comments; the output geometry is Main's, as in every Template | another top level (`sys/de25/`) |
| `i2s.v` | word select and data leave on the other edge of the master clock | the framework's `i2s.v` is used, as in the cores that already play on this board; the change would be the framework's to make |
| `pll_hdmi.v` | the start value, 74.25 MHz | not in this build |
| `yc_out.sv`, `ascal.vhd`, `hps_io.sv` | an older Template | the first is not in this build; the framework's own files replace the others |

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: everything, the SDRAM controller, `CLK_VIDEO` and `DDRAM_CLK` too | 48 MHz | 48 MHz | 0 ppm |
| `outclk_1` | the SDRAM's clock pin only | 192 MHz, drives nothing | 48 MHz at 7000 ps | 0 ppm |

- The DE10 sends `clk_sys` inverted to the SDRAM (10.4 ns) through an `altddio_out`; here the PLL output goes through the framework's `de25_sdram_clk`.
- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. The CPU, 8051, 6502, sound and pixel enables are upstream's, from this one clock.
- `locked` and `RESET` go through two flops into `clk_sys` (`DEC8_DE25.sdc` has the false path to the first). The SDRAM is ready 44 clocks (0.9 us) later than on the DE10: two flops and six refreshes. The machine is not
  released then but at a fixed place of the raster, after the download, so nothing in the game moves (READ).

## SDRAM

The board has two IS42VM16320G-6 at 1.8 V. The controller's own steps (CL3, burst 2, single writes, 48 MHz) meet the chip, so no wait was added:

| Limit | Chip | Controller |
|---|---|---|
| tRCD | 18 ns | 2 clocks, 41.7 ns |
| ACTIVE to ACTIVE of one bank (tRC) | 60 ns | 6 clocks, 125 ns |
| READ or WRITE with auto precharge to the next ACTIVE | 2 clocks + 18 ns; 15 + 18 ns | 4 clocks, 83.3 ns |
| **tRFC** | 80 ns | 4 clocks, 83.3 ns: 3.3 ns to spare |
| Refresh | 7.81 us on average | 350 clocks, 7.29 us, and the end of the job under way |
| Start-up | 200 us, 8 refreshes | 416 us; upstream makes 2 refreshes, **here 8** |

`SDRAM_nCS` is always low, so `SDRAM_nCS2`, its inverse, never selects the second chip.

### Read window and phase

The DE10 takes the pads on the falling edge 3.5 clocks after a READ and uses the word at 4. Here the clock pin is 7 ns after `clk_sys` and the pads are taken on the rising edge at 3 clocks; the word is still used at 4, so
no answer comes later or earlier. `dq_in` and `dq_out` have their own `always` blocks without a reset or an enable: only then do they fit in the I/O cells.

`tb/de25/dec8_sdram.sh` sweeps every whole nanosecond against a strict model (tAC 5.5, tOH 1.8, setup 1.5, hold 1.0 ns) at two sets of pad delays seen in fits of other cores on this board (clock-out plus data-in 0.2 and
4.2 ns; commands 0 and 1.1 ns after the clock pin). 

| Clock out + data in, command skew | Phases that pass (SIMULATED) |
|---|---|
| 0.2 ns, 0 | 2 to 15 ns |
| 4.2 ns, 1.1 ns | 3 to 11 ns |

7 ns is the middle of the common window.

`DEC8_DE25.sdc` constrains the pins with this chip's figures: input 6.5 and 1.8 ns, output 2.0 and -1.5 ns on 34 pins (address, bank, data, nRAS, nCAS, nWE). DQML, DQMH, CKE and nCS are constants. The board's traces are in
them as 0 to 0.5 ns each way, an **estimate**. In the first build all 34 outputs, the data inputs and their enables have their registers in the pads. If a build fails there, change `de25/core_mhz` alone.

### Multicycle paths

Upstream gives the 6809s, the 8051 and the sprite marks two clocks. This build gives them **one**, the stricter rule, and meets it.

## DDR

One user, `rtl/d8_screen_rotate.sv`: it writes the picture, one word for a pixel, and never reads. It holds a write until the port takes it, so it needs no change for this board's port. If its queue runs over, it drops that
frame, keeps showing the last whole one and lights the user LED.

- With HQ2x it writes every second clock (42 ns) in a line; the plain port takes one in some 72 ns (the framework's figure). So `MISTER_DE25_DDRAM_LL` is set.
- The queue holds 1024 words here, 256 on the DE10: two HQ2x lines, or four plain ones, of a port that stands still. How long this board's port can really stay busy has not been measured.

## RAMs

| RAM | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| Sound program 64 KB, 8051 program 4 KB, work RAM | none | 40 |
| **8051 microcode, 32768 x 48, read without a clock** | read on the edge that loads its address; the first 20,480 words only | 50 |
| **6502 microcode, 4096 x 42, read without a clock** | the same way, all words | 10 |
| Video RAMs (`d8_dpram`, an `altsyncram`: one write, two reads) | two copies | 28 |
| The 8051's 128 bytes | one address for each port | 1 |
| Rotation queue, 1024 x 62 | above | 4 |
| Scores (`dpram_hs`, two write ports), credits' text, CPU caches, line buffers, sound tables | below | 30 |

- **Microcode.** The word is read from the same next address that the address register gets, so `ucode_data` is alike on every clock. The 8051's words past 20,480 are all zero, and `de25/rtl/jt8051_a5.hex` equals the first
  20,480 of `jt8051.uc` (compared by a script). `dec8_ram.sh` runs both CPUs beside their DE10 text.
- `d8_dpram`: the renderer reads the old word while the CPU writes it, as in upstream's text for Verilator. The CPU's own answer during its write is the old byte; the DE10's RAM gives the new one. Nothing looks at it (READ).
- `dpram_hs`: a write to the word the other port reads goes round the RAM, so that port reads the **new** byte where the DE10 reads the old one, for that one read. Nothing in the module looks at it (READ).
- `d8_fifo` is read without a clock and small: it stays in flops, as its own text says.
- `credits/tools/generate.py` writes the DE10's file only. After a new run, write `de25/rtl/credits_rom.sv` anew; `dec8_ram.sh` shows it if that was forgotten.

## Other changes in the text, all under `MISTER_DE25`

- Names used above their declaration are declared first (`pause`, `ph`, `pwr_rst_n`, `ret_kind`, `ram_addr`, `op_result_hd`, the rotation's registers and others). Quartus Prime Pro takes the early use as an error.
- `hiscore.v` mixed `=` and `<=` for three registers in one block. They take `<=`; nothing reads them after the assignment.
- Start values inside an `always` block (`d8_screen_rotate.sv`) are gone; the reset sets the same values.

## Menu

"CRT Adjust" and its three settings are out and held off: they re-time the lines for an analog screen, which this board does not have. A value saved on a DE10 does not act. "Scandoubler Fx" and "Scaling" stay: the
framebuffer is taken after the effects.

## ROMs, from the released MRA files

Compared with `Last Mission.mra`, `Gondomania.mra` and `SRD - Super Real Darwin.mra`, `rbf` `Arcade-DEC8` (READ). The core takes them unchanged:

| Index | Contents |
|---|---|
| 1 | the machine: 00, 01, 02; bit 2 is the Super Real Darwin bootleg without the 8051 |
| 0 | the image, byte by byte through `hps_io`: programs up to 0x088000, graphics from 0x100000 |
| 3 | the scores' table, 24 or 32 bytes |
| 4 | the saved scores, 63, 72 or 73 bytes |
| 254 | the DIP switches |

The same core serves MRAs of ten boards. This port looked closely at the three above only; the others share the RTL.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO` | the mailbox, OSD rows, downloads |
| `MISTER_OCRAM_FIO_GAP=7` | `ioctl_wait` rises one clock after an odd byte's strobe; the player looks for it until 4 clocks after (CALCULATED). `dec8_emu.sh` loads through the real player at this gap |
| `MISTER_FB`, `MISTER_DE25_DDRAM_LL` | rotation |

One more line in the qsf, `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller: a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.

## Size and timing

Quartus Prime Pro 26.3.0, the commit before this line, whole image:

| | Used | Device |
|---|---|---|
| ALMs | 27,132 | 46,800 (58 %) |
| M20K | 204 | 358 (57 %) |
| DSP blocks | 42 | 188 |

| Clock | Setup slack | Hold slack |
|---|---|---|
| the core, 48 MHz, every path at one clock | 3.016 ns | 0.028 ns |
| `SDRAM_CLK` | 4.114 ns | 9.239 ns |
| the worst of the whole image (both in the framework) | 0.163 ns, `hdmi_tx_clk` | 0.000 ns, `clk_bf23` |

No RAM of the core went into registers against its form (276007, 276009, 276012), and no net of the core is without a driver.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre DEC8_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/dec8_de10_same.sh` | passed, 199 checks |
| `tb/de25/dec8_top.sh` | passed: `de25_top` elaborates with this project's macros and files; no name used early, no undriven or doubly driven net, no loop. 8 controls seen |
| `tb/de25/dec8_sdram.sh 12000` | passed: strict chip, lockstep with the DE10 text at two pad delays, phase sweep, 9 planted faults seen |
| `tb/de25/dec8_ram.sh` | passed: video RAM, the 8051 and the 6502 with their microcode (2,967 and 2,496 words run), scores and credits beside their DE10 text, 8 planted faults seen |
| `tb/de25/dec8_rotate.sh` | passed: every shown frame whole with a write each 29 or 42 ns and one stall in each frame: 6,000 clocks (125 us) plain, 1,500 (31 us) with HQ2x. The plain port loses with HQ2x, as does the DE10's queue. 3 planted faults seen |
| `tb/de25/dec8_emu.sh`, and with `--full` | passed: machines 0, 1 and 2 turned, 0 with CW and HQ2x, 1 as it is with CRT 25% and flipped, among them no saved file, a mask and a reset during a compare: alike on every clock, one wrong ROM word seen. `--full` (before the high score fix, not run again): 0x208000 bytes loaded at gap 7, every byte right in both banks, then 20 frames |
| Quartus | built, timing met, all steps of `build.sh` done |
| A board, a real game | **not run** |

`dec8_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player at the build's gap. The image is made up (`dec8_prog.py`): noise for the graphics and small programs for the 6809s, the 8051
and the 6502. Built with this board's macros and as the DE10 text, the CPU buses, SDRAM requests, picture, sound and the framebuffer's words are compared for 20 frames. For this comparison alone the DE25 build makes two
start-up refreshes, as the DE10 does, so that the later ones fall on the same clocks; `--full` runs the unchanged build. Not simulated: real ROM sets, the other seven machines, the credits' picture, DDR times of this board.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

## Risks and the first board test

1. SDRAM: tRFC has 3.3 ns to spare. If a game does not start or its graphics are wrong, try builds at 5 and 9 ns first.
2. Last Mission, Gondomania and Super Real Darwin, each with sound beside a DE10; Gondomania's rotary by buttons, spinner and right stick.
3. The picture turned both ways and as it is, with and without HQ2x. The user LED must stay off after the load: on, it says that the rotation's queue ran over.
4. Settings saved, the core loaded again; the credits; the pause. High scores: play one, open the menu, load the core again, look for it.

## Upstream's fault, fixed for both boards

**High scores were never restored or saved** (READ and SIMULATED; not tried on a board). Main sets `status[0]` before it sends the MRA's parts and clears it after the last (`user_io.cpp`). In reset, `hiscore.v` skipped the code that
follows downloads: `configured` stayed 0, nothing was restored, no save was asked for. That code now runs in reset too; a reset still stops every operation of the module.

`dec8_emu.sh` sends the parts in Main's order. It checks the table's header, mask and number of entries, the restored bytes, the file read back, a start without a file and a reset during a compare.

Left as it is: with a table that asks for two writes (`WRITE_REPEATCOUNT` 2) the simulated restore put wrong bytes in the work RAM. The MRAs of this core read here all ask for one.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

The folder has no licence file. Counted from the first 6000 characters of each of the core's own files in this board's list, with the `.vh` and microcode files they read:

| Licence named in the file | Files |
|---|---|
| GPL 3 or later | 104 |
| GPL 2 or later (`rtl/d8_screen_rotate.sv`) | 1 |
| MIT (`credits/rtl/credits_overlay.sv`) | 1 |
| none | 19 |

Files that name none: `Arcade-DEC8.sv`; `rtl/d8_adpcm.sv`, `d8_bac06.sv`, `d8_board.sv`, `d8_dpram.sv`, `d8_fifo.sv`, `d8_inputs.sv`, `d8_mcu.sv`, `d8_rotary.sv`, `d8_snapram.sv`, `d8_snd.sv`, `d8_sys.sv`, `d8_video.sv`;
`rtl/d8_mc6809i.v` (Greg Miller's mc6809i, copyright 2016; BSD licence in the author's project, see below); and parts of Jotego's cores, which are GPL 3 or later as a whole: `jt8051.vh`, `jt8051.uc` with the copy
`de25/rtl/jt8051_a5.hex`, `65c02.vh`, `deco222.uc`. The DE10's list adds Altera's `pll.v` and `pll/pll_0002.v`, and `credits/generated/credits_rom.sv`, which names none. 

`rtl/d8_mc6809i.v` is Greg Miller's MC6809 (copyright 2016; https://github.com/cavnex/mc6809). The file names no licence; the author's project offers it under the standard BSD licence
(`documentation/LICENSE.md` there). The notice has to go with the source and with the binaries: `LICENSES/mc6809-BSD.txt` in [MiSTer-de25-ports](https://github.com/mcfbytes/MiSTer-de25-ports) and `NOTICE-mc6809.txt` in the release.

## Framework requests

None.

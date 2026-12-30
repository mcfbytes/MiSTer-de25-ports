# SearchAndRescue on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 21,923 ALMs, 198 M20K blocks. Games that started and showed the right picture: SAR - Search And Rescue (Twin Stick), SAR - Search And Rescue (Japan version 3) (Twin Stick), SAR - Search And Rescue (US) (Twin Stick). Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an estimate.

Base: `a986193`, upstream's `cores/SearchAndRescue` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `SearchAndRescue_DE25`; the DE10 project is `snk68.qsf`. The core plays SAR - Search And Rescue. Marks: READ (in the source), CALCULATED, SIMULATED, EST.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check. Upstream's copy differed in
`arcade_video.v`, `i2s.v`, `scanlines.v`, `sys.qip`, `sys_top.v` and `yc_out.sv`. Of these differences (READ) one changes what this board shows, the sixth scandoubler effect "CRT 100%"
(every second line black). Upstream has it as a case of its `scanlines.v`, with a third bit on `arcade_video`'s `VGA_SL`; here `de25/rtl/snk_black_lines.sv` does it at the end of `emu`'s picture. **A DE10 build
from this branch shows "CRT 100%" as no lines at all until that case is carried into it.** The rest is older framework text, start values of the I2S sender, or analog video, which this board does not have.
The core's own DE10 text is unchanged, token for token (`searchandrescue_de10_same.sh`).

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: everything, `CLK_VIDEO`, `DDRAM_CLK`, the SDRAM controller | 72 MHz | 72 MHz | 0 ppm |
| `outclk_1` | the SDRAM's clock pin only | 72 MHz at -4513 ps | 72 MHz at 6000 ps | 0 ppm |
| `outclk_2` | the registers that take the SDRAM's data from the pads | 72 MHz at 5555 ps | 72 MHz at 7000 ps | 0 ppm |

All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. `locked` goes through two flops into `clk_sys`.

### One clock

Upstream has this core on one clock already: the CPUs, the pixels and the sound chips run on `clk_sys` with enables (`rtl/clocking/`, `cpu_phase_recovery.sv`). Nothing was converted. The constraints of its three SDC files are in
`SearchAndRescue_DE25.sdc` as far as this board has their subject.

The core starts two clocks later than on the DE10 (the PLL's lock is synchronised; upstream resets the SDRAM controller with the raw signal).

## SDRAM

The chip is an IS42VM16320G-6 at 1.8 V. `de25/rtl/snk_sdram_a5.sv` is `rtl/mem/sdram.vhd` in SystemVerilog, with the same `ack`, `valid` and `q` **on every clock** after the start-up (SIMULATED, lockstep). One clock is 13.89 ns.

| Limit | Chip | Controller |
|---|---|---|
| tCK at CL2 | 10 ns | 13.9 ns |
| tRCD | 18 ns | 2 clocks, 27.8 ns |
| ACTIVE to ACTIVE (tRC) | 60 ns | 7 clocks, 97.2 ns |
| last word of a WRITE to the next ACTIVE (tWR + tRP) | 33 ns | 4 clocks, 55.6 ns |
| tRFC | 80 ns | 6 clocks, 83.3 ns; **upstream 5 clocks, 69.4 ns** |
| Refresh, longest gap | 7.81 us | 7.75 us SIMULATED in the whole core |
| Start-up | 200 us, 8 refreshes | 200 us, 8 refreshes; upstream makes 2 |

- **tRFC.** Upstream's 5 clocks are too short for this chip. The sixth clock costs the core nothing: the REFRESH command leaves one clock before the state machine enters its refresh state, because one clock earlier it is
  already certain that it will. The bench plants upstream's timing as a fault, and the chip model refuses it.
- Every pin has its own register, without reset or enable. `ALLOW_SYNCH_CTRL_USAGE OFF` stands on the controller, because a synchronous clear on a register in a pad stops the fitter.
- **The second chip** (`SDRAM_nCS2` is the inverse of `SDRAM_nCS`): the select is always low, so the second chip never gets a command.

### Phase

Fits of other cores on this board show 1.5 to 4.3 ns for clock-out plus data-in, and commands between 3.1 ns before and 0.9 ns after the clock. `tb/de25/snk_sdram.sh` sweeps every whole nanosecond at the four corners of that:

| Clock | Passes at all corners (SIMULATED) | Taken |
|---|---|---|
| `SDRAM_CLK`, the sample always 1 ns after it | 3 to 9 ns | 6 ns |
| the sample, `SDRAM_CLK` at 6 ns | 5 to 9 ns | 7 ns |

`SearchAndRescue_DE25.sdc` constrains the pins with this chip's figures, so the timing report covers both phases. The 0 to 0.5 ns each way for the traces are an **estimate**: nothing gives their lengths.
A board trial is owed, with 5 and 7 ns for `SDRAM_CLK` and the sample 1 ns after it; change `de25/core_mhz` alone. In the first fit report, look that `dq_in`, `dq_out`, `dq_oe`, `a_out`, `ba_out` and `cmd` sit in the pads.

## DDR

One user: the framework's `screen_rotate`, which writes the turned picture and never reads, so this board's slow reads do not matter. The ROM load does not go through the DDR.
Through HQ2x a turned pixel has some 42 ns; the framework's normal port needs 72 ns a write and loses pixels (SIMULATED), so `MISTER_DE25_DDRAM_LL` is set. `tb/de25/snk_rotate.sh` runs plain, HQ2x and doubled pictures, both ways round, with a port that stalls.

## RAMs

Agilex 5 has no true dual-port block RAM that this text could use as it is. `de25/rtl/snk_ram_a5.sv` has one shape, one write port and one read port, and two pairs made of it: a CPU's port beside a reader, and two writers that never write in one clock.

| RAM | Shape | M20K (EST) |
|---|---|---|
| Work RAM, 2 x 8K x 8 | two copies: the CPU and the score module, both write | 16 |
| Sprite RAM, 2 x 16K x 8 | two copies: the CPU's side and the sprite engine's | 32 |
| Text RAM, palette, 4 x 2K x 8 | two copies each | 8 |
| Text ROM, 2 x 32K x 8 | one write, one read port | 32 |
| Sound ROM 64K x 8, sound RAM 2K x 8 | one copy | 33 |
| Line buffers, 2 x 1K x 16 | one copy | 2 |
| Caches, 512 x 16 and 512 x 32 | one copy; the tags and valid bits are read at once and stay registers or MLABs, as on the DE10 | 2 |

**The work RAM has two writers.** The one block RAM port takes one write a clock. The score module writes only while the CPU stands still, so both never write in one clock; `snk_emu.sh` checks that on every clock, with a score file loaded. `dpram_hs` in `hiscore.v`
has two write ports too: a write to the word the other port reads goes round the RAM, so that port reads the **new** word where the DE10 reads the old one, for that one read. No state of the module looks at it (READ).

The read-during-write rules are those of `rtl/mem/dual_port_ram.vhd` (new word on its own port, old word on the other); `tb/de25/snk_ram.sh` compares them. `segment.vhd` (and `download_buffer.vhd`) are in `de25/rtl/snk_rom_a5.sv` as SystemVerilog, compared the same way.

## Other changes in the text, all under `MISTER_DE25`

- `emu`'s port list is `sys/emu_ports.vh`; `altddio_out` is `de25_sdram_clk`.
- Names used above their declaration are declared at the top of the module. Quartus Prime Pro would make a net of its own of them.
- `fx68k.sv` declares `Irc` as `logic`: only a submodule's port drives it, and Quartus Prime Pro refuses a `reg` there (Error 13458).
- Nets that upstream reads without a driver have the 0 that Quartus 17 gives them: `ioctl_wait`.
- `T80pa` has no port `Stop`; upstream names it in the instance. The line is out here.
- An `always @*` with `<=` that only copies buttons is a list of `assign`.
- Address slices that were wider than the port are cut to the port's width, as the DE10's tool does.
- `hiscore.v` mixed `=` and `<=` for three registers in one block. They all take `<=`; nothing reads them after the assignment, so the values are the same.

## Menu

Out, because they only drive an analog screen: "Video Mode" (it chooses the Y/C carrier), "Video Signal", and the four sync position and width entries. The sync offsets are held at 0, so a value saved on a DE10 does not act. All else is upstream's.

## ROM loads

The MRA of the released twin-stick build, in its order (index 254 is not in it: the host sends the switches by itself):

| Index | Length | Contents | Goes to |
|---|---|---|---|
| 1 | 1 | `00`, the board | `pcb` |
| 0 | 0x400000 | the image below | |
| 3 | 32 | the score module's header and two blocks (0x0437B6, 80 bytes; 0x040118, 3 bytes) | `hiscore` |
| 4 | 83 | saved scores, both ways | `hiscore` |
| 254 | 2 | switches `ff ff` | `sw` |

| Offset in index 0 | Contents | Goes to |
|---|---|---|
| 0x000000 to 0x07FFFF | 68000 program, 4 ROMs, big end first | SDRAM; the CPU's second ROM window is 0x040000 |
| 0x080000 to 0x08FFFF | sound CPU | SDRAM and block RAM |
| 0x090000 to 0x09FFFF | FF | SDRAM |
| 0x0A0000 to 0x0BFFFF | samples | SDRAM |
| 0x0C0000 to 0x0CFFFF | text | SDRAM and block RAM |
| 0x0D0000 to 0x0FFFFF | FF | SDRAM |
| 0x100000 to 0x3FFFFF | sprites and tiles, 6 ROMs of 16 bits, two side by side | SDRAM |

READ: the core's decoding agrees with the MRA. The length is in the MRA's own comment; the ROM files were not opened. The loads are SIMULATED with a made-up image, not with this one.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads; the gap is checked against the slowest SDRAM write, next section |
| `MISTER_DE25_DDRAM_LL` | the turned picture through HQ2x, see "DDR" |
| `MISTER_FB` | the turned picture |
| `PAUSE_OUTPUT_DIM` | upstream's: `pause.v` dims the picture |

Not set: `MISTER_ENABLE_YC` (analog), `MISTER_LW_EVT` (no host uses it). `VERILOG_CONSTANT_LOOP_LIMIT` is raised because the loops that fill a RAM run up to 65,536 times and Quartus Prime Pro stops at 5,000.

## Size (EST)

| | Core | Whole image | Device |
|---|---|---|---|
| ALMs | 9,000 | 20,000 | 46,800 |
| M20K | 125 | about 170 | 358 |

The core's M20K are counted from the RAM table; the ALMs are a guess from cores of the same kind. Much more than that means that a RAM went into registers: search the synthesis report for 276007, 276009 and 276012.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre SearchAndRescue_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` | passed; it lists 30 items for a reader, all of the framework or of the missing fit |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/searchandrescue_de10_same.sh` | passed, 108 checks |
| elaboration of `de25_top`, use before declaration, drivers | passed, 0 findings in the core's files |
| `tb/de25/snk_top.sh` | passed: Verilator, slang and yosys over `de25_top` with this project's macros and files; 9 controls seen |
| `tb/de25/snk_sdram.sh` | passed: a strict chip, 30,000 requests at each of four corners in two patterns, lockstep with `sdram.vhd`; both sweeps; 10 planted faults seen |
| `tb/de25/snk_ram.sh` | passed: RAMs, segments, download buffer, black lines beside the DE10's text; 9 planted faults seen |
| `tb/de25/snk_rotate.sh` | passed: nothing lost, at most 82 of 512 waiting; a slow port and a planted fault seen |
| `tb/de25/snk_emu.sh` | passed, see below; 7 planted faults seen (`--faults`) |
| `tb/de25/snk_emu.sh --full` | passed: the whole image, every byte right in the SDRAM and in block RAM, then 7 frames; this board's text alone |
| Quartus, a board, a real game | **not run** |

`snk_emu.sh` runs the real `emu` with the real `hps_io` behind the framework's download player and a strict SDRAM model: the board number, the ROM, then a small 68000 program and a small Z80 program that use both ROMs, work, sprite, text and palette RAM, the inputs,
interrupts, the FM chip and the samples. A score entry and a score file are loaded, and the program reads the restored scores. It is built with this board's macros and as the DE10 text, with the VHDL parts as netlists. **Both CPUs' buses, the SDRAM port, the sound, the picture's counters and colours were alike
on every clock** (a running signature, written out every 200,000 clocks), in three runs: plain; with the turned picture, HQ2x and pauses; with "CRT 100%" and pauses. One wrong program word, and each of the planted faults, changes it.
The pictures at `emu`'s own `VGA_*` pins and the turned picture's writes are counted on this board's build, not compared: the DE10 text has no queue there and loses half of the writes at the bench's DDR port.
The comparison sends the first 16 KB of the image through `hps_io` and finds the rest in its place; `--full` sends all of it to this board's build and checks every byte in the SDRAM and in block RAM.

**Download pace.** One transfer of four bytes must be in the SDRAM before the next four come. The word waits at most for a refresh and a read; the bench sends at `MISTER_OCRAM_FIO_GAP=7` and finds every byte right.

Not simulated: a real ROM set, the keyboard, the upload of the scores, the LS-30 stick and the aim's feel, the DDR times of this board.

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

## Risks and the first board test

1. SDRAM: if the game does not start or its graphics are wrong, try 5 and 7 ns for `SDRAM_CLK` (the sample 1 ns later) before anything else.
2. Timing at 72 MHz: the fit decides. The path from the tag comparison of a cache into the 68000's data is the longest I expect (READ).
3. The game beside a DE10: speed, sound, samples; a pause with the OSD.
4. The picture turned, with HQ2x and with each "CRT" effect: look for missing dots.
5. High scores saved and read back (the MRA keeps them in 83 bytes). Settings saved, the core loaded again.

## Upstream's own faults, kept as they are

None found that this port had to work around, other than the short tRFC ("SDRAM"), which upstream's DE10 build has.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Counted by reading the core's listed files, the files they include and the CPU's two microcode files; the framework in `sys/` is not counted.

| Licence named in the file | Files |
|---|---|
| BSD (T80) | 5 |
| GPL-2.0-or-later | 3 |
| GPL-3.0-or-later | 47 |
| MIT | 2 |
| none | 9 |

Files that name none:

- `rtl/fx86k/fx68k.sv`
- `rtl/fx86k/fx68kAlu.sv`
- `rtl/fx86k/uaddrPla.sv`
- `rtl/video_timing.v`
- `rtl/mem/rom_controller.v`
- `rtl/chip_select.v`
- `build_id.v`
- `rtl/fx86k/nanorom.mem`
- `rtl/fx86k/microrom.mem`

- The `fx68k` files name their author, Jorge Cwik, and no licence; upstream's project of that name has its licence in a separate file, which is not in this folder (I did not check it).
- `build_id.v` is a generated date.
- The three generated PLL files in `rtl/pll/` are not used on this board (Altera's text).
- Three files of the `jt7759` have the word License misspelt in their notice; they are counted with the GPL-3.0-or-later that they name.
- The folder has no licence file from upstream.
- `rtl/chip_select.v`, `rtl/video_timing.v` and `rtl/mem/rom_controller.v` come without a notice in a core whose top file is GPL-2.0-or-later.

## Framework requests

- A third bit on `arcade_video`'s `VGA_SL` with a "black" case in `scanlines.v`: several of these cores have a "CRT 100%" entry and must carry it on their own.

# Mad Motor on the DE25-Nano: port notes

The core is by **Meathax** (`github.com/meathax/meatsauce`, folder `cores/MadMotor`), with parts by the authors named under "Licences". This branch adds the DE25-Nano build; everything new is under
`MISTER_DE25`, in `de25/` or in `tb/de25/`.

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 31,140 ALMs, 291 M20K blocks. Games that started and showed the right picture: Mad Motor (prototype). Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an estimate.

Base: `3b697cc`, upstream's `cores/MadMotor` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one commit. Project: `MadMotor_DE25`; the DE10 project is `MadMotor.qsf`.
Marks: READ (in the source), CALCULATED, SIMULATED, EST.

The core also holds a second game, **Bandit**, chosen by index 1. Upstream has released no MRA file of it. Its boards are in the build and in the benches.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check. The core's own DE10 text is unchanged, token for
token (`madmotor_de10_same.sh`). `files.qip` names `rtl/pll.qip`, which upstream's folder does not hold; no module of it is used, and this board's list does not name it.

## Upstream's changes in `sys/`

Ten files had changes of upstream's own: `ascal.vhd`, `ddr_svc.sv`, `hps_io.sv`, `mcp23009.sv`, `osd.v`, `pll_hdmi_adj.vhd`, `shadowmask.sv`, `sys_top.sdc`, `sys_top.v` and `sysmem.sv`. All of them are synchronisers and mailboxes between the
DE10 shell's clocks, start values, and the constraints for these. None is a function of the core, so none is carried over: this board has its own shell. **A DE10 build of this branch lacks them**; decide about them before a DE10 release.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk` | `clk_sys`: CPUs, video, sound, `hps_io`, the SDRAM controller, `CLK_VIDEO`, `DDRAM_CLK` | 60 MHz | 60 MHz | 0 |
| `outclk_1` | the SDRAM's clock pin and the register on its data | `clk_sys` turned over in an `altddio_out`: 8333 ps | 60 MHz at 8333 ps | 0 |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. Every CPU, sound and pixel clock is upstream's enable on `clk_sys`.
- The sound goes to `CLK_AUDIO` through upstream's own mailbox, one word at a time. `de25_lw.sdc` declares the two clocks asynchronous.
- `locked` and RESET go through two flops into `clk_sys`, with a false path to the first.

## SDRAM

One IS42VM16320G-6 at 1.8 V, behind JTFRAME's controller at 60 MHz (16.67 ns a clock). One clock is shorter than tRCD and tRP, but above 48 MHz upstream builds the controller's `HF` form, which waits two. No wait was added:

| Limit | Chip | Controller |
|---|---|---|
| tCK at CL2 | 10 ns or more | 16.67 ns |
| tRCD, tRP | 18 ns | 2 clocks, 33.3 ns |
| tRFC | 80 ns | met on every command (SIMULATED) |
| Refresh | 8192 in 64 ms: 7.8125 us each | asked for each 7.5 us; longest gap 7.92 us, 1029 in 6 ms where 768 are needed (SIMULATED) |
| Start-up | 100 us and 2 refreshes | 166 us (CALCULATED: 10,000 clocks) |

- The word is taken from the pads by a register on the SDRAM's clock, in the I/O cell. Upstream takes it on the falling edge of `clk_sys`, which is the same moment. No answer comes later than on the DE10.
- The data bus has an enable of its own in place of a register that holds Z.
- **A fault of the `HF` form, repaired for this board only.** When an overdue refresh asks for help, a bank may begin a read in the same clock. jotego/jtcores repaired this in `cb38d5f2f`; the same three conditions are here under `MISTER_DE25`.
  This core asks for one word group at a time and never came into it in the bench: upstream's bank passes there too.
- **A loader's write in the clock of a forced refresh** waits here; in upstream's text it is acknowledged and lost. This core's loader waits for each word, so it can hardly meet it.
- `SDRAM_nCS` is low all the time and the framework makes `SDRAM_nCS2` its inverse: the second chip is never selected.
- `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller: a synchronous clear on a register in an SDRAM pad stops the fitter with an internal error.

### Phase

`tb/de25/madmotor_sdram.sh` sweeps each whole nanosecond against a strict model of the chip (tAC 8, tOH 1.8, setup 1.5, hold 1.0 ns). The round trip is the clock's way out plus the data's way in:

| Round trip of the pads | Clean | Wrong words |
|---|---|---|
| 0.2, 4.2 and 6.5 ns | 2 to 16 ns, 8.333 among them | 0 and 1 ns |

At 8333 ps the round trip may be 0.2 to 8.6 ns; 9.1 ns fails.

8333 ps is the DE10's own value. The round trip of other cores' fits on this board is some 4 ns. `MadMotor_DE25.sdc` constrains the 16 data inputs (9.0 and 1.8 ns) and 38 outputs (2.0 and -1.5 ns). The board's traces are in them as 0 to
0.5 ns each way, an **estimate**. A fit that meets timing is no proof of the phase; a board is. If the picture has wrong tiles, change `de25/core_mhz` alone.

## DDR

Two users, never at once: upstream's `madmotor_ddr_rom_spool` hands the port over.

- **The ROM.** The released MRA file loads through the DDR (`address="0x30000000"`): the host writes the image there and says only its length. The spool then reads it, eight bytes at a time, and feeds the loader. Nothing waits for it but the start
  of the game. It takes the length when the download begins, before this framework's `hps_io` adds one to it at the end, and accepts 0x2B0000 alone (READ, and SIMULATED with the real `hps_io`).
- **The turned picture**, upstream's own `madmotor_framebuffer_rotation`. It takes the pixels before the scandoubler, one each 167 ns, and has a queue of 64. The framework's normal port takes a write in some 72 ns, so
  `MISTER_DE25_DDRAM_LL` is **not** set. `madmotor_emu.sh` runs it with a port that also goes away for 2 us in every 20: no frame is dropped.

## RAMs

| RAM | Change under `MISTER_DE25` | M20K (EST) |
|---|---|---|
| Sound program 64 KB, two sample ROMs 128 KB each | none | 160 |
| Work RAM, tile, palette and sprite RAMs (`madmotor_dual_ram`), sprite line buffer (`jtframe_dual_ram`) | `de25/rtl/jtframe_de25_dual_ram.v`: a write lands one clock late and is forwarded meanwhile | 42 |
| Resampler's coefficients, CRT Adjust, tile line buffers | `ramstyle` M20K | 14 |
| Sound RAM, the 8751's program, microcode | none | 14 |

`de25/jtframe_ram_check.tcl` stops the build after synthesis if one of the two-port RAMs became registers. `tb/de25/madmotor_ram.sh` compares each text with the DE10's on every clock.

- **A port that writes** gets the new word here, and the old one in upstream's text. The CPU does not look at it: `madmotor_emu.sh` ran the machine with each of the two words. The picture, the sound and the number of the CPU's loops were the same; only the RAMs' own outputs were not.
- The palette's reading port has a clock enable. While it is off, this board's form shows a word that the CPU writes at that place, the DE10's holds the old one. The picture is taken one clock after the enable, when both are alike.

## Other changes in the text, all under `MISTER_DE25`

- `fx68k`: `Irc` is a `logic` (13458).
- `madmotor_hps_io` passes the whole link (384 bits) on, not the DE10's 46.
- Inputs declared `tri0` are `wire`: Quartus Prime Pro's support for it was not checked, and all of them are connected.
- `files_de25.qip` leaves out 7 files of upstream's list that no module of this core uses on this board.

## Menu

- "CRT V-Shift" is out and its value 0: it moves only the sync pulse, and this board has no analog video.
- "CRT Adjust", "CRT H-Size" and "CRT H-Position" stay: they change the HDMI picture.

## ROMs

Compared with the one released MRA file, `Mad Motor (prototype).mra`. Index 0 is **0x2B0000 bytes** in both; the parts were added up by script:

| Byte | Contents | Where the core puts it (READ in `madmotor_rom_loader.sv`) |
|---|---|---|
| 0x000000 | 68000 program, 512 KB, high byte first, its bits mixed | SDRAM bank 0 |
| 0x080000 | characters, 128 KB | bank 1 |
| 0x0A0000 | tiles, 256 KB | bank 1 |
| 0x0E0000 | tiles, 512 KB | bank 2 |
| 0x160000 | sprites, 1 MB | bank 3 |
| 0x260000 | sound program, 64 KB | block RAM |
| 0x270000, 0x290000 | samples, 128 KB each | block RAM |

- The MRA file also writes 28 patches into the program. They are upstream's.
- DIP switches: index 254, two bytes, `7F,4F`; the core starts with the same.
- Index 1, one byte: 1 chooses Bandit. The released file does not send it. Bandit's image is 0x2B1000 bytes with its 8751's program at the end, and comes over the link only: the spool refuses that length.
- There is no save file.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads. The loader raises `ioctl_wait` in time at this gap: `madmotor_emu.sh --full` loads the whole image and compares every byte |
| `MISTER_FB` | the turned picture |

`MISTER_LW_EVT` is not set: no host uses it.

## Size (EST)

| | Core | Whole image | Device |
|---|---|---|---|
| ALMs | 18,000 | 30,000 | 46,800 |
| M20K | 230 | 300 | 358 |

This is the fullest of the group in M20K, by the three sound ROMs. Tens of thousands of ALMs more than here means that a RAM went into registers: search the synthesis report for 276007, 276009 and 276012.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre MadMotor_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed; it lists that there is no fit report |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/madmotor_de10_same.sh` | passed, 322 checks |
| elaboration of `emu` with slang | 0 findings in the core's files |
| `tb/de25/madmotor_top.sh` | passed; 8 planted faults seen |
| `tb/de25/madmotor_sdram.sh` | passed: 6 ms with cancelled reads, pads, phases; 7 planted faults seen |
| `tb/de25/madmotor_ram.sh` | passed: 762,149 words compared; 2 planted faults seen |
| `tb/de25/madmotor_emu.sh` | passed: 6 runs of 9 frames: Mad Motor as it is, 90 degrees CW, 180 degrees and with CRT Adjust, Bandit as it is and at 180 degrees; every signature alike; a wrong ROM word seen |
| `tb/de25/madmotor_emu.sh --full` | passed: the 0x2B0000 bytes over the link at gap 7, then by the DDR (352,256 reads), every byte compared each time; then 5 frames |
| Quartus, a board, a real game | **not run** |

`madmotor_emu.sh` runs the real `emu` with the real `hps_io`. Its short runs put a made-up image straight into the SDRAM and the sound ROMs, with small programs for the 68000 and the sound CPU (and, for Bandit, its 6502 and 8751). It is built with
this board's macros and as the DE10 text, and compares the 68000's bus, the ROM requests, the sound chips' writes, the picture at `emu`'s `VGA_*` pins, the sound and the DDR writes on every clock. The DE10 build takes copies of the RAMs with the new word
on a writing port, of the controller with its tri-state's enable apart, and of the files with `tri0` inputs with plain ones: Verilator gives these a 0 where the parent drives a 1.
Between two pixel enables the colours are not compared (see "RAMs").

The scripts need Verilator 5, Icarus Verilog, GHDL and yosys with slang on the PATH, and write to `DE25_TB_OUT`.

Not simulated: a real ROM set, the turn of 90 degrees CCW, Bandit's image over the link, DDR times of this board.

## Risks and the first board test

1. The game starts from the released MRA file: its image goes through the DDR. If the screen stays black, load it over the link (take `address` out of a copy of the MRA file).
2. Tiles and sprites whole in all scenes: the SDRAM phase. Try 7 and 10 ns before anything else.
3. "Rotation" at 90 and 180 degrees, "CRT Adjust" on.
4. M20K: see "Size".

## Upstream's own faults

- The two of the SDRAM controller, above: repaired for this board only.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Counted by reading the notice in each of the 156 source files that this board's list names. The folder has no licence file of its own; `COPYING.GPL3` came with the framework.

| Licence named in the file | Files |
|---|---|
| GPL-3.0-or-later | 126 |
| GPL-3.0 | 1 |
| GPL-2.0-or-later | 2 |
| "GPL", no version (`madmotor_video_mixer.sv`, from MiSTer's framework) | 1 |
| none | 26 |

Files that name none: `MadMotor.sv`, `rtl/madmotor_controls.sv`, `rtl/madmotor_rom_loader.sv`, `rtl/framework/madmotor_gamma_corr.sv`, `rtl/fx68k/fx68k.sv`, `rtl/fx68k/fx68kAlu.sv`, `rtl/fx68k/uaddrPla.sv`, the 7 files of `rtl/audio/huc6280/`,
`rtl/audio/madmotor_ikaopm.v` (it says that the IKAOPM files are BSD, two clauses) and the 11 IKAOPM files of `donors/Arcade-Deco16_Mister/rtl/ikaopm/`, which do not say it themselves. Nor do the data files: `fx68k`'s two, the filter's coefficients,
the microcode of the 6502 and the 8751, `65c02.vh`, `jt8051.vh` and `madmotor_mxc06_parser.vh`. The `fx68k` files name their author, Jorge Cwik, and no licence. 

## Framework requests

None.

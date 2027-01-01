# Game Boy on the DE25-Nano: port notes

First Quartus build (2026-12-25, text of 4149f17): 27,320 ALMs (58 %), 244 M20K, 38 DSP. Timing met: worst setup
+0.278 ns on `hdmi_tx_clk`, worst hold 0.000 ns. Core clocks: +6.630 ns at 67.1 MHz, +3.555 ns at 33.55 MHz.

The framework is now Template_MiSTer `de25-framework-next` 206dc07 plus the `OSD_STATUS` commit. The text below was written
before that import and this build: its sizes are estimates, and what it says 152b982 lacks or gets wrong is from before the import.

Status: ported, **built. Run on a board as `de25-gameboy-20261225`: starts, with sound and controls.** The framework
is the Template's `de25-framework` branch at 152b982, in one commit of its own. The base is upstream's f6796f3. The DE10 project
is `Gameboy.qsf` (`de25/de10_revision`): it sets no macro and has one constraint file, `Gameboy.sdc`.

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 ``, or behind a macro of
`rtl/mappers/mapper_bus.vh` that gives upstream's text without it, or in a file only the DE25 build lists
(`tb/de25/gb_de10_same.sh` proves it).

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_ram`: SDRAM controller, `CLK_VIDEO` | 67.108864 MHz | 67.108861 MHz | -0.048 ppm |
| `outclk_1` | `clk_sys`: the console, `DDRAM_CLK` | 33.554432 MHz | 33.554430 MHz | -0.048 ppm |
| `outclk_2` | `SDRAM_CLK` | `clk_ram` inverted at the pin (180 degrees) | 67.108861 MHz at 11000 ps (265.7 degrees) | -0.048 ppm |

- `de25/core_up` holds the line: `pll_up` makes 50 MHz x 282 / 5 / 79 = 35.696203 MHz, and the core's PLL takes it x 47 = 1677.72
  MHz, divided by 25, 50 and 25 (`de25/tools/pll-search.py --up`). Integer mode, no reconfiguration, nothing trimmed.
- **Why a cascade.** One PLL from 50 MHz comes no closer than 67.111111 MHz, +33.5 ppm: 2.9 seconds a day in a cartridge's
  clock and 59.7295 in place of 59.7275 frames a second. The released PSX core uses the same cascade. If it gives trouble,
  the one-PLL line for `de25/core_mhz` is `67.111111 33.555556 67.111111@11000ps`; remove `de25/core_up`, `MISTER_DE25_UP`
  and the two `pll_up` lines of the qsf, and give `de25/rtl/pll.sv` the form of `docs/DE25.md`.
- One set of clocks for all modes. The CPU speeds, fast forward and pause are clock enables (`speedcontrol.vhd`).
- PLLs: 5 of 11. `pll_audio`, `pll_up` and the core's PLL take the three sites of bank 2A (a cascade needs both its ends there),
  `pll_ddr` is at `IOPLL_X121_Y6_N846`, away from the SDRAM pads, as in the NES port.

## Memory plan

- **SDRAM** (one of the board's two 64 MB chips, 32 MB of it used): cartridge ROM in bank 0, cartridge RAM in bank 1, as on the DE10.
- **DDR**: savestates (`0x3E000000`, 4 x 256 KB) and rewind (`0x38000000`, 32 MB), as on the DE10. The machine is stopped during
  every transfer, so the slower DDR of this board does not reach it: a load takes an estimated 2 to 6 ms longer.
  `MISTER_DE25_DDRAM2` is not needed.
- **Block RAM**: all the rest, table below.

### SDRAM

`rtl/sdram.sv` runs one access in 8 clocks here, 7 on the DE10. What differs under `MISTER_DE25`:

1. **ACTIVE to READ is two clocks** (29.8 ns). One clock is 14.9 ns and the chip wants about 18.
2. **Pins.** The data out and its enable are registers loaded on every clock; `de25_sdram_clk` replaces `altddio_out`.
3. **Start-up.** Upstream waits 3 us and sends no refresh before LOAD MODE: it leans on the core that ran before it. Here
   `locked` passes two flops, then come 244 us of wait, PRECHARGE, ten AUTO REFRESHes and LOAD MODE.
4. **The save gate** (`de25/rtl/gb_a5_save_gate.sv`). The CPU has a fixed time for its data and no way to wait, and a save-file
   access that starts just before the CPU's read delays it. The core starts a read in every CPU cycle, so the gate lets a save
   access start only 6 to 9 `clk_sys` after one, where it is over before the next. The save's own wait holds the host.
5. **Initial values** at module scope: in the always block Quartus Prime Pro would reload them on every clock.
6. **The pause's refresh is registered** on `clk_sys`'s rising edge (`sdram_refresh` in `Gameboy.sv`). `speedcontrol` changes it on the falling edge,
   and an access queued behind a refresh that starts there would end in the middle of a `clk_sys` period ("Constraints").

**Fast forward.** `speedcontrol` stops the machine for three `clk_sys` at each cartridge access in fast forward. At double speed that is not enough
for a write to cartridge RAM: a read, the write and the next opcode's read follow each other in 8-clock accesses, and the last one comes too
late. `de25/rtl/speedcontrol_a5.vhd` stops one `clk_sys` more at such a write and at no other access. Only fast forward uses that pause: normal play
is not touched. The console sees no difference, only the wall clock does (0.1 % in the test program).

**Margins.** `tb/de25/gb_core.sh` hands the core the SDRAM's answer later and later until the machine does something else. In
`clk_ram` clocks (14.9 ns):

| Mode | DE10 timing | This port |
|---|---|---|
| normal speed | 14 or more | 14 or more |
| double speed | 8 | 6 |
| normal speed, save file being read back to back | 14 or more | 14 or more |
| double speed, the same | 5 | 6 |
| fast forward, normal speed | 6 | 5 |
| fast forward, double speed | 2 | 1 |

The program writes cartridge RAM in consecutive machine cycles too (`LD (nn),SP`, `PUSH`, `CALL` with the stack there), the hardest case of the last row.
A margin of 1 is what the constraints below need: the data then have two `clk_ram` to reach the console's registers. With the DE10's
`speedcontrol` the last row fails with no margin at all (the bench's `fault` arm).

**Clock phase.** The controller takes the data three clocks after the READ, like the NES and N64 controllers. What counts is how long before
that capture `SDRAM_CLK` rises. On the board N64's was clean from 6.5 down to 1.5 ns and failed at 8 ns; NES's was clean at all it tried, 5.8 to
4.4 ns. Here 6.5 to 1.5 ns is 8400 to 13400 ps, and the start value, 11000 ps, is the middle. The DE10's 180 degrees (7451 ps) is outside.
It is an estimate from other cores: a tester with this controller must sweep it (8000 to 14000 ps).

**Refresh** is upstream's: in every CPU cycle that reads the same word again, and by `speedcontrol` in a pause. The test program
gets about 360 a millisecond at normal speed; the chip needs 128. A program that never reads a word twice would starve it, on both boards.

### Block RAM (`de25/rtl/gb_ram_a5.sv`)

| RAM | Shape | Form | M20K (EST) |
|---|---|---|---|
| frame buffer (`lcd.v`) | 65536 x 15 | inferred, upstream's text | 48-64 |
| colour table | 32768 x 24, .mif, loadable | one write port, one read port, two clocks | 48 |
| last frame, for blending | 23040 x 15 | inferred, upstream's text | 18 |
| work RAM | 32768 x 8 | two ports, one clock, enable with hold | 16 |
| video RAM | 2 x 8192 x 8 | same | 8 |
| SGB tiles | 4096 x 16 | one write port, one read port, two clocks | 4 |
| boot ROMs | 4096 x 8, .mif, loaded 16 bits wide | word written as two bytes | 2 |
| SGB maps, palettes, attributes | 78 Kbit | inferred, upstream's text | 5 |
| zero page, OAM, MBC7 and TAMA save RAM | 5 x 128 x 8 | two ports, one clock | 5 |

- **Gated clocks.** Upstream clocks the CPU side of work, video and zero-page RAM with `clk_sys & ce_cpu`. Two clocks on a RAM with two
  write ports do not exist in this family. Here the port runs on `clk_sys`, `ce_cpu` enables the write, and the read data are held
  between enables, so the output is the same at every moment (`tb/de25/gb_ram.sh` compares both on both clock edges).
- **Same clock, same word:** a port that writes reads its new data, as on the DE10. The other port's answer is open on the DE10 too.
- **Boot ROM words** are two bytes, low byte first, written in two clocks. A download strobe comes every 5 clocks or later.
- **The .mif paths** are written from the project's directory (`rtl/lcd_color_lut.mif`, `BootROMs/cgb_boot.mif`). Look for them in the first
  synthesis report: a missing one is a white or dead picture and no error.

## What Quartus Prime Pro needed

- **`savetypes` in `gb_savestates.vhd`** (Warning 16788): elements 0 to 3, the RAMs' sizes, have an initial value and no driver. Pro uses the
  values: in the first build `maxcount` keeps bits 5, 7 and 14, which only those elements set, and loses exactly the bits that no size has.
- **Names used above their declaration** (175): Pro makes an undriven net of them (16788). The declarations stand higher under the macro.
- **Tri-state buses** between the 16 mappers and between the extra sprites' stores: there are none inside this device. Each driver has
  its own net, idle 0 (read data idle `FF`), joined with OR (AND) (`tb/de25/gb_bus.sh`). Two extra sprites' stores never answer
  together where a pixel is drawn: upstream skips a sprite whose X is already stored. They can at X 0, left of the screen (a store whose fetch
  was cut short gets X 0). `gb_bus.sh` checks both on 6,000 lines of `sprites.v`.
- **Nets assigned in always blocks**, **initial values inside always blocks** (16754), an **always with no event**: under the macro.
- **VHDL**: `gbc_snd.vhd` asks `'high` of a signal that has no such attribute; the copy `de25/rtl/gbc_snd_a5.vhd` has the number (100).
  `speedcontrol_a5.vhd` is the other copy. `tb/de25/gb_vhdl_copies.diff` is all they differ by. Of 115 `case` statements 8 have no `others`,
  and these cover every value of a `bit_vector` or an enumeration. No `std_logic` generic is set from Verilog.

## Host links and macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, the bridge, picture, DDR and audio, the trimmed pixel clock |
| `MISTER_LW_PAD` | pads on the bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the OSD by the mailbox |
| `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | downloads by the mailbox: ROMs up to 8 MB. `ioctl_wait` rises one clock after a word, inside the lane's rule |
| `MISTER_DE25_UP` | the clock cascade |

Not set: `MISTER_LW_OSD` (the host refuses it on this board), `MISTER_LW_EVT` and `MISTER_OCRAM_EVT` (no host uses them), the sector and mount slots
(next paragraph), `MISTER_DE25_DDRAM2`, `MISTER_DUAL_SDRAM` (stops the build).

**The save file stays on the serial link for now**: 1 to 128 KB, up to 190 ms of link time a pass. The core reads and writes it in SDRAM and holds the host
with `ioctl_wait`. The mailbox's mount slots do not look at that signal, so on them this core would load and store damaged saves. A planned lane that
obeys it (`MISTER_OCRAM_DISK`) can take the save with no change here: the block number and direction already hold from request to acknowledge.

**Not on this board:** the link cable (user port) and analog video. `serial_ena` and `analog_wide` are 0 and their two menu lines are not
there. WorkBoy, the infrared keyboard and the MegaDuck laptop are inside the core and stay.

## Constraints

`Gameboy_DE25.sdc` in place of `Gameboy.sdc`:

- SDRAM read data (`ch0_dout`, `ch1_dout`) to `clk_sys`'s rising edge: two `clk_ram`. An access takes 8 clocks and starts on the `clk_ram` edge between
  two `clk_sys` edges, because every request is a register of `clk_sys`'s rising edge. So the data change on a `clk_sys` edge and the next one is two clocks
  away. This needs the registered refresh (`sdram_refresh`): without it a cartridge RAM word of a savestate can have one clock. `gb_sdram.sh` (arm
  `pause`) and `gb_core.sh` (every arm, `ss` among them) check it, and both see the fault without the register. Upstream gives two clocks to
  every `clk_ram` register, the busy flags among them, which have one. Here only the data have it.
- **Upstream's two clocks for every path from the PPU (`gb|video`) are not given here**, because they are not always there. In fast forward `ce` and `ce_n`,
  and at double speed the CPU's enable, follow the PPU's by one `clk_sys` (29.8 ns); the interrupt flags (`gb.v`, `if_r`) load on the falling edge, half
  a clock later. This family should make both. If the first fit misses timing on such a path only, look at the path before relaxing it.
- `locked` to the first of its two flops: false path.
- Requests (`clk_sys` to `clk_ram`) have one `clk_ram`, 14.9 ns, as on the DE10.

## Size

There is no fit report of the DE10 build in the repository. The 2-player build holds two machines in the DE10's 41,910 ALMs with its shell,
which bounds one machine. No tool has confirmed these numbers.

| | Estimate | Device | |
|---|---|---|---|
| ALMs | 24,000 to 32,000: core 12,000 to 18,000, shell and mailbox 12,000 to 13,500 (fits of other ports) | 46,800 | 51 to 68 % |
| M20K | 210 to 230: core about 160, shell and video mixer the rest | 358 | 59 to 64 % |
| DSP | about 35, nearly all the shell's | 188 | 19 % |
| PLLs | 5 | 11 | |

A first fit far below 22,000 ALMs means logic was swept: look for undriven nets.

## The 2-player build (Gameboy2P)

Not ported: it is not cheap. It is not a revision in this tree but a branch (`origin/Gameboy2P`, 7391b95) that left master in 2021. 69 files differ,
with an older `sys/`, no `sys/emu_ports.vh`, its own `lcd.v`, `cart.v`, `speedcontrol.vhd` and another SDRAM controller. It should be a port of its own from
that branch:

- the same clocks (`de25/core_up`, `de25/rtl/pll.sv`), macros and sites;
- its controller already has two clocks from ACTIVE to READ, in a fixed 8-state cycle in step with the CPUs, and serves two ROM ports; it needs the
  pin registers, `de25_sdram_clk`, the start-up sequence and its own margin bench;
- cartridge RAM is in block RAM, 2 x 128 KB: about 128 M20K for it, 90 for the rest of both machines, 50 for the shell, so about 270 of 358 (EST);
- no savestates, DDR, SGB or fast forward;
- from this port it can take: the RAM forms, the clock-enable form of the gated clocks, the mapper buses, `cheatcodes.sv`, `megaswizzle.sv`.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Gameboy_DE25` | passed, 0 findings, with 152b982's tool and with the framework's coming one (it reads `de25/de10_revision`) |
| `lint-a5.sh --strict` | PASS, 30 listed, none in the core |
| `tb/de25/static.sh` | PASS, 12632 checks |
| `tb/de25/gb_de10_same.sh` | PASSED, 82 checks, no allowlisted delta; the two VHDL copies differ only by `gb_vhdl_copies.diff` |
| `tb/de25/gb_top.sh` | PASS: `de25_top` with the qsf's macros and file list. Verilator: 0 errors, no implicit net, no open input but upstream's. slang: no name of the core's above its declaration. yosys: no undriven, doubly driven or looping net in `emu` but the 8 savestate bits below; 2 planted faults seen |
| `tb/de25/gb_bus.sh` | PASSED: old and new buses equal on 23 million (mappers) and 6 million (extra sprites) bits; never two extra sprites at one drawn pixel; 4 planted faults caught |
| `tb/de25/gb_ram.sh` | PASSED: 1.05 million compares against a model of the DE10's `altsyncram`, on both clock edges, 0 wrong; 4 planted faults caught |
| `tb/de25/gb_sdram.sh` | PASSED: strict chip model (tRCD 18, tRP 18, tRC 60, tRFC 80 ns, setup, hold), phases 9080, 10000, 11000, 12000 and 13400 ps: 0 violations, 0 wrong; the same with the machine paused, `refresh` running and savestate accesses; the read data change on `clk_sys` edges only; 11 planted faults caught |
| `tb/de25/gb_core.sh` | PASSED: the whole `emu`. CPU writes, DMA writes, sound and frames equal to the DE10 timing's, tick for tick, on a DMG, a GBC and a double-speed cartridge, with save-file traffic and in fast forward; savestate and load; read data never off a `clk_sys` edge (162 times in a savestate without the registered refresh); margins above |
| `tb/de25/gb_core.sh boot` | PASSED: the real boot ROM (from its .mif) runs to its end and starts the cartridge, 1.4 s of machine time, 83 frames (port only, not compared with the DE10 timing) |
| SGB, tint, rewind, cheats, special mappers, WorkBoy, laptop in the whole-core bench | not run |
| The framework's own benches (`tb/de25/all.sh`) | not run here: its files are unchanged from 152b982 |
| Quartus synthesis, fit, timing; any board | not run |

`lint-a5.sh` and `static.sh` need the vendor baseline (`de25/tools/fetch-baseline.sh`). `gb_top.sh` and `gb_core.sh` need GHDL 7, the one of the
oss-cad-suite: put its `bin` first on `PATH`. GHDL 5.0 writes Verilog that slang refuses, and the scripts stop with a message. `gb_core.sh` plays the host at `hps_io`'s ports: the
links themselves are the framework's and are not in it. Its cartridge is a program of our own (`tb/de25/gb_mkrom.py`).

## The first build

- **`build.sh` will stop in its reports step on Warning 16788** for upstream's spare savestate bits, which nothing drives and which are saved as 0: bits 41 to 39,
  29, 9 and 8 of `SS_Timer_BACK` (`timer.v`) and bits 2 and 1 of `SS_Video1_BACK` (`video.v`). Put the names it prints in `de25/tools/fwdref16788.allow`
  and go on with `--from reports`. Any other name there is a fault.
- Look for the two .mif files, the RAM forms (no RAM made of registers) and the I/O registers of `SDRAM_DQ` in the reports.

## Risks

1. **SDRAM clock phase** with this controller: an estimate. Sign: wrong bytes, crashes in the first seconds. Answer: the sweep.
2. **Request paths** from the CPU through the mapper to the controller, one `clk_ram`. Sign: setup failures ending in `emu|sdram`. A register there
   costs one clock of the margins above, which the table can pay except in fast forward at double speed: `slow_wr` must then cover every access.
3. **Swept logic**: the design had 175 undriven-net traps. The elaboration finds none left. Read the synthesis report's warnings anyway.
4. **The two .mif files**, above.
5. **Refresh** depends on the program, on both boards.

## Board test plan

1. The SDRAM tester with this controller, phases 8000 to 14000 ps, then `de25/core_up` at the middle of the clean window.
2. A DMG game, a GBC game at normal speed, a GBC double-speed game with HBlank DMA; each also in fast forward.
3. A cartridge-RAM game with autosave: open the OSD during play at double speed (the save gate). Compare the .sav with a DE10's.
4. An MBC3 or HuC3 clock game: a day's drift against a clock.
5. An SGB game with its border; a custom border, palette, colour table and boot ROM from the menu.
6. Savestate save, load and rewind, in double speed too; a savestate file from a DE10.
7. MBC1 multicart, MBC2, MBC7 (tilt, EEPROM), camera, TAMA, MMM01, Sachen, Rocket, MegaDuck and laptop, WorkBoy, as far as cartridges are at hand.
8. The Mooneye and Blargg test programs, against a DE10 side by side.

## Framework

Faults known in 152b982 that touch this core, all being mended in the framework:

- **Clock groups are made before a core's own SDC is read** (C20): this SDC creates no clock, so nothing escapes them.
- **`ddr_ll` keeps BUSY high while it delivers** (C13): `rtl/ddram.sv` takes read data only while BUSY is low. It asks for one word at a time and this build uses the
  normal DDR port, where one word at a time never raises BUSY. Do not set a `_LL` macro here before that fix.
- Not touched: `arcade_video`, `screen_rotate`, `video_cleaner`, `sd_card`, the ADC, `direct_video` (the core does not read it).

Requests, none blocking: `dpram` in `de25/rtl/ram_a5.vhd` with the common `(addr_width, data_width, mem_init_file)` form, a clock enable that
holds the output (for gated clocks), init files, mixed widths and a two-clock form with one write port; and the save lane above.

## Upstream bugs found (nobody was contacted)

1. `rtl/video.v`, line 99 of upstream's text: `eReg_SavestateV` for `SS_Video1` has `upper` 60, but bits 61 and 62 (`dma_written`, `dma_trigger`) are also handed to
   it. They are not saved and load as 0: a savestate taken just as an OAM DMA starts loses that DMA. Kept as it is: it does not concern this board.
2. `rtl/sdram.sv`: 14.9 ns from ACTIVE to READ, no wait and no refresh at start-up.
3. `rtl/sdram.sv` under a save: a save access can push a CPU read at double speed closer to too late (margin 8 clocks without a save, 5 with).
4. `Gameboy.sdc`: the two-clock exception covers `ch0_busy` and `ch1_busy`, which have one, and the paths from the PPU that have one or a half (above). The read data
   have one too when a savestate takes a cartridge RAM word: a DE10 access takes 7 clocks, so its data change between two `clk_sys` edges.

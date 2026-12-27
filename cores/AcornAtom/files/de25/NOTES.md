# Acorn Atom on the DE25-Nano: port notes

Status: **ported, elaborated and simulated; built (401eff8: 27,946 ALMs, setup slack +0.521 ns), starts on a board.** What ran is under "Checks". Sizes, clocks'
timing and Quartus' own behaviour are still estimates.

The framework's fixes C21 (`sys/sd_card.sv`) and C22 (the ADC) are in this branch since 2026-12-25; the first build waits for nothing more.

Upstream base: `83e2048`, DE10-Nano revision `AcornAtom`. Framework: Template_MiSTer `de25-framework-ddr` at `152b982`, copied
unchanged in one commit. The revision here is `AcornAtom_DE25`.

## Framework update, 2026-12-25

`sys/`, `sys/de25/`, `de25/` and the framework's benches are now `de25-framework` at `dddef12`, in one commit; where these notes name `152b982`, they tell the history.
`hps_io` has a new input there, `save_idle` (DE25 only). It stays open: the host reads "not known" (`docs/DE25.md`, SAVE_STAT). C21 (`sys/sd_card.sv`) and C22 (the ADC) are in it: `ATOM_TAPE_ADC` is set, and nothing holds the first build any more.
Run again on this framework, with the results the tables below give: `atom_elab.sh` with its faults, `atom_ram.sh`, `atom_tape.sh 30 F`, `atom_lock.sh 8 160000000 F`, @BOOT@the text checks, `port-check.py --pre` and `lint-a5.sh --strict --allow-missing` (no error left).

## What is different from the DE10-Nano

| Feature | Here |
|---|---|
| Both BASICs, the four CPU speeds, SID, tape files, VHD with the AtoMMC, GODIL modes, mouse, keyboards, joysticks, HQ2x and CRT effects | kept |
| Cassette input | from the board's ADC, another chip than the DE10's ("Cassette input") |
| VHD access | correct, but slower: about 1.4 ms for a 512-byte sector, 0.27 ms on the DE10-Nano (computed). The framework's planned disk lane is the remedy |
| A real SD card on an I/O board | the board has no socket. Without a VHD the Atom sees no card |
| Analog video | the board has none |

### Cassette input

The board has an ADC, a TLA2518. `sys/ltc2308.sv` reads it behind the DE10's ports (`docs/DE25-ADC.md`: the header, the wiring, 3.4 V at most). `AcornAtom.sv` has upstream's
`ltc2308_tape` under `ATOM_TAPE_ADC`, which the project sets. Without the macro the signal is 0, as for a silent tape.
A tape file always wins over the ADC, on both boards. `ltc2308_tape` is the only driver of `ADC_BUS` in the core.

Step 9 of the board test plan tries it.

## Clocks

| Clock | Use | Wanted | Here | Error |
|---|---|---|---|---|
| `clk_32` = `clk_sys` | 6502, AVR, SID, tape, SD card, `hps_io` | 32 MHz | 32.000000 MHz | 0 |
| `clk_42` = `CLK_VIDEO` | 6847, VGA80x40, tape overlay, video mixer | 42.954545 MHz | 42.95454545 MHz | +0.011 ppm of upstream's figure, 0 of 945/22 MHz |

- `clk_32`: 50 MHz x 64 / 1 / 100, `de25/core_mhz`. `clk_42`: 50 MHz x 189 / 4 / 55, `de25/vid_mhz` (`de25/tools/pll-search.py`). After the first `--ipgen-only`
  check that the IP reached the second: the next set of counters is 75 ppm off.
- One VCO cannot make both (the best pair is 645 ppm off), so there are two PLLs, as upstream. `pll_cpu` has the Template's form and site, `pll` has MemTest's second PLL's. Both run on
  BF23's 50 MHz. The trimmable V16 input drives the HDMI pixel clock only.
- Upstream's `pll` had two more outputs (31.5 and 16 MHz) that nothing used. They are gone.
- No other port has run these `clk_42` counters at this site. Ways out: 189 / 5 / 44, or the site `IOPLL_X63_Y0_N84`.
- **SDC.** `AcornAtom_DE25.sdc` makes the two clocks asynchronous, as `AcornAtom.sdc` does. Without it the shell's file puts all of the core's clocks in one group and
  the crossings are timed as related. It raises a critical warning if it finds no clock.
- **Crossings** are the DE10's, unchanged: the video RAM; two flops for the video RAM bank, VGA80x40 and the mouse pointer; a handshake for the tape overlay; no
  synchroniser for the 6847's mode bits, the palette and the character set; one flop for the 6847's frame sync into the 8255.
- The AVR's two memories run on the inverted clock, so their paths have 15.6 ns each way. Read them first in the timing report.
- **Reset.** `RESET` is made on the link's clock. It passes the framework's `de25_rst_sync`: on at once, off on the third edge of `clk_sys` after it falls.
- The picture is 455 x 262 at 7.159 MHz, 60.05 Hz, on both boards.

## Memories

SDRAM and DDR: **not used**, so there is no controller, no phase to sweep and no latency question. The SDRAM pins get an idle level
(clock and CKE low, commands high), because the shell inverts `SDRAM_nCS` for the second chip and `'Z` would not give it one.

| Block RAM | Shape | M20K, estimated |
|---|---|---|
| Main memory, every ROM and RAM bank, contents `roms/ATOM192k.mif` | 192K x 8 | 96 |
| Tape image | 128K x 8 | 64 |
| CSW inflater's window | 32K x 8 | 16 |
| Video RAM, two banks, two copies of each | 4 x 8K x 8 | 16 |
| AVR program and data | 10K x 16, 4K x 8 | 12 |
| Tape file table, inflater tables, SID filter table, SD buffer, pointer images, others | | 14-17 |

- **Main memory.** The DE10's RAM returns the new byte on a write. A one-port M20K does not promise that, and the T65 wants the written byte back on `DI` (rtl/T65/T65.vhd:113).
  The CPU does sample it from a RAM edge that was a write, at all four speeds. So `spram` in `AcornAtom.sv` keeps the last write and returns it.
- **Video RAM.** The CPU reads and writes on one clock, the 6847 reads on the other. Agilex 5 has no such RAM. `VideoRam_a5.vhd` holds two copies written together: `a5_spram_sz` with the same
  write bypass for the CPU, `a5_dpram_difclk` for the 6847. Both reads still take one clock. A 6847 read that meets a write is undefined, as on the DE10. Port B's write inputs are not used: both instances hold `web` at 0.
  This is the framework's shared form for a CPU port with a second-clock reader; other cores can copy the file.
- **Tape image and CSW window** are block RAM by attribute, `no_rw_check`: a copy takes three clocks a byte, so a byte just written is in the RAM before it is read back (rtl/gunzip.sv:372-381).
- **Tape file table** (`ftab`, 16 x 223): upstream's one write sits in a task that is expanded at three places, and three write ports would make it 3,568 registers. Under `MISTER_DE25` the task sets a flag, and one
  statement at the end of the same clocked block writes the table. It is the same clock with the same values, because everything in the word and the address is a register that the block changes with `<=` only.
- **AVR data RAM**: a write returns old data, which nobody reads.

## Host links

| Traffic | Path |
|---|---|
| Tape (`F1`, index 1 or 65) and ROM (`F0`, `boot0.rom`) downloads | `MISTER_OCRAM_FIO` |
| Pads | `MISTER_LW_PAD` |
| OSD rows | `MISTER_OCRAM_OSD` |
| VHD sectors, keyboard, mouse, status, info messages | the serial link |

- `MISTER_OCRAM_FIO_GAP=5`. `ioctl_wait` rises one clock after the byte that fills the inflater's FIFO to two (rtl/gunzip.sv:48). The limit is GAP - 3 = 2, and two more bytes would fit. The wait is
  short: the inflater needs a few clocks a byte.
- Index bits 7 and 6 say which extension of `UEFCSW` matched. The core reads bits 5 to 0 only for the tape and all eight for the ROM, so the tier must pass them. A `.csw` is the test.
- **The VHD waits for `MISTER_OCRAM_DISK`**, in the making. The sector slot only reads and this image is written. The core's `sd_*` ports are untouched, so the tier should be one line in the project. `sd_lba` holds from
  the request to the end of the answer since the framework's `7e0db53` (C15; `docs/DE25.md`, site T). Before it, a CMD18 stopped by a CMD12 while a prefetch was up gave the next command wrong data, on the serial link too. Whether the AtoMMC firmware sends CMD18 was not settled.
- `MISTER_LW_EVT` is out, as in every core so far; `MISTER_LW_KBM` too. The DE10 project sets no macro, so there is none to carry over.

## Quartus Prime Pro

| Trap | Where | What was done |
|---|---|---|
| Used before declaration | 23 names in `AcornAtom.sv`: `clk_sys`, `reset`, `r`, `g`, `b`, `sid_audio`, `scale` and others | declared first |
| The same, through `.*` | `scandoubler`, into `video_mixer` | the same. No sweep of port connections shows this one |
| Initial value inside `always` | `timeout`, the SD activity light | moved out (Warning 16754) |
| Cyclone V RAM | `spram` in `AcornAtom.sv` | the framework's `a5_spram_sz` |
| | `sys/sd_card.sv` | the framework's, with fix C21 |
| Nets nobody drives or reads | `clk_sel` | left out |
| Two drivers | `ADC_BUS` | one: `'Z`, or the tape reader with `ATOM_TAPE_ADC` |
| Undriven nets that decide what the AVR does, `'Z` inside the chip, a RAM on two clocks, ports connected bit by bit | four VHDL files | copies, below |

- Set no `VHDL_INPUT_VERSION`: `mc6847`, `PointerRamBlack` and `PointerRamWhite` have plain shared variables, which VHDL-2008 forbids. The DE10 project sets none either.
- `rtl/ram_a5.vhd` is not listed: its entity `spram` has the name of the core's own module.
- Two actuals in `AtomFpga_Core` were expressions (`we => (sid_cs and not_cpu_R_W_n)`, `reset => not ext_reset_n`). VHDL-93 forbids that and GHDL refuses it, so the copy has a signal for each.
- Undriven bits that stay as upstream has them, because nothing reads them: the upper halves of the T65's `ABC`, `X` and `Y`, and bit 5 of the 6847's `lookup`.

### VHDL

VHDL has no `` `ifdef ``, so four files have copies in `de25/rtl/`, held to upstream's text by `tb/de25/atom_vhdl.py`. The entity names are upstream's.

- **`AVR8_a5.vhd`**, the AtoMMC's controller. Upstream leaves nets open that decide what it does, and Quartus 17 makes them 0. The copy says so: interrupt lines 8, 9, 14 and 15, bus slots 4, 5 and 8 with their enables, and the SPI
  slave's two pins. Unused pins are 0, not `'Z'`.
  The JTAG programmer is gone, because nobody drives its four pins. The half on `TCK` never gets a clock and `TRSTn` = 0 holds its state machines in reset, so `ProgEnable` and every start signal stay 0. The half on the
  AVR's own clock (OCDProgcp2.vhd) runs, but gets no start: it never writes the program memory, and passes the program counter through as the program address (line 312). The copy has those lines instead. If the address
  came from anywhere else, the firmware would not run and the Atom would have no disk.
- **`mc6847_a5.vhd`**: `cvbs_char_d_o` had no driver; it reaches only the output `cvbs`, which is open.
- **`AtomFpga_Core_a5.vhd`**: whole vectors on the ports of the T65 and the AVR that upstream connects in slices or bit by bit, no expression as an actual, and no upper half of `i8255_pc_data`, which had no driver. The logic is the same.
- **`VideoRam_a5.vhd`**: "Memories".

Not in the build: `rtl/pll*`, `JTAG_OCD_Prg/`, `Timer_Counter` and `SynchronizerLatch` (both only in `generate` blocks that are off), `BusMastCompPack` (used by nothing).

## The DE10-Nano side

`AcornAtom.sv`, `rtl/atom_tape.sv` and `rtl/csw_in.sv` are the only DE10 sources that changed, each under `MISTER_DE25`. `sys/` is a newer version than upstream's, so a DE10-Nano build from this
branch is a `sys` update and needs its own test.

## Size, estimated

No fit report of the DE10 build was found.

| | Core | With the shell | Of |
|---|---|---|---|
| ALMs | 9,000-14,000 | 20,700-27,200 (44-58 %) | 46,800 |
| M20K | about 220, and 8 in the video mixer | 275-293 (77-82 %) | 358 |
| DSP | 6-9 | 41-44 | 188 |
| IOPLL | 2 | 5 | 11 |

A first fit with fewer than 16,000 ALMs means that something was swept away. If block RAM gets tight, the main memory packed five bytes to a word takes 77 blocks in place of 96, for a longer write path.

## Checks

Run on 2026-12-24 with GHDL 7.0-dev, Verilator 5.053, yosys with slang and Icarus 12. `sys/sd_card.sv` came from the framework's branch with fix C21 (`de25-fix-shared`) where a row says so.

| Check | Result |
|---|---|
| `de25/tools/port-check.py --pre AcornAtom_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | PASS on `dddef12`, no error |
| `tb/de25/static.sh` | passed, 12,632 checks |
| `tb/de25/atom_de10_same.py` | passed: the three changed Verilog files give upstream's tokens under every macro set |
| `tb/de25/atom_vhdl.py` | passed: the four copies are upstream's text and the listed edits |
| `tb/de25/atom_elab.sh`, C21 | passed: `de25_top` with this project's macros and files. No implicit, undriven, doubly driven or late declared net, no latch, no narrow port that `atom_elab.allow` does not explain |
| `tb/de25/atom_elab.sh F`, C21 | passed: 12 planted faults, each named |
| `tb/de25/atom_ram.sh` | passed: 200,000 reads on the video RAM's CPU port and 268,183 on the other; 200,000 on the main memory's; 4 planted faults seen |
| `tb/de25/atom_tape.sh 30 F` | passed: the deck, the inflater and the CSW reader in step with upstream's text on 30 random tapes in 4 formats, 590 files; 4 planted faults seen |
| `tb/de25/atom_boot.sh`, C21 | passed: see below |
| `tb/de25/atom_lock.sh 8 160000000 F`, C21 | passed: 8 seeds, 28 million CPU cycles together, bus, picture and sound the same; 5 planted faults seen |
| Quartus, any board | Quartus and the board: see the status at the top; anything else named here: not run |

- `atom_boot.sh` builds upstream's own Verilator harness twice, once from upstream's text and once from the DE25's, and runs both with the real ROMs and the real AtoMMC firmware. Every CPU cycle, the sound and the
  picture must be the same, and where upstream has a golden picture both must match it. The scenarios that ran:

  | Scenario | Upstream's golden picture | CPU cycles, all the same |
  |---|---|---|
  | start (`boot`) | matched | 999,383 |
  | BBC model, second character set | none | 2,497,993 |
  | VGA80x40 from its ROM, 4 MHz | matched | 21,956,258 |
  | the two video banks, 4 MHz | matched | 26,643,220 |
  | graphics with the border, 8 MHz | matched | 57,270,200 |
  | a SID voice, 4 MHz | none | 26,643,220 |
  | a VHD of our own: `SAVE` and `LOAD` through the AtoMMC, 4 MHz | none, read by eye | 20,648,779 |
  | a gzipped UEF: F11, `LOAD"ONE"` at 8x, `RUN` | none, read by eye | 20,228,619 |

- The video banks, border, SID and tape rows ran before the correction in the next line and were not repeated; the other four ran again after it.
- GHDL's netlist returns the old byte when a RAM made of a VHDL shared variable is written, where the VHDL and the DE10-Nano return the new one. Both scripts put that right in upstream's `VideoRam.vhd`. Upstream's own simulator has the same error.
- `atom_lock.sh` is the same comparison without anybody's ROM: random 6502 programs of ours, a random AVR program for the firmware, at the four speeds, in both models. It needs no ROM image. The run on record also had random character ROMs.
- `atom_boot.sh fault` takes a bit from the AVR's program counter; the comparison sees it.
- The harness stands in for `AcornAtom.sv`, so the top's own wiring is covered by the elaboration only. It has two clocks with the hardware's ratio, but no synchroniser failures.
- `atom_de10_same.py` evaluates the `` `ifdef `` lines itself, with `MISTER_DE25` undefined. The framework's own `de10_same.sh` compares the framework's files with a commit this repository does not have.
- `atom_elab.sh` judges a width inside an expression only on the DE25's own lines: the standard fixes its meaning, and `atom_de10_same.py` holds the rest to upstream's text. Every port connection is judged.
- The machine's netlist is a black box for yosys, which needs 8 minutes with it. GHDL refuses a second driver there and names each open signal.

## Owed before the first build

1. Done: the framework has C21 and C22, and its checks and `atom_elab.sh` ran again.

There is no SDRAM bench to run: the core has no SDRAM controller.

## In the first build

- Accept no Warning 16788, 16746 or 16749 in the core, no latch and no combinational loop.
- **Contents.** `ATOM192k.mif` in the main memory; the AVR's program (without it there is no disk, and nothing says so); the SID's table of 2,048 words and `divmul` (their `initial` blocks use `<=`); both pointer images.
- The RAM summary agrees with the table above. Watch `lens` in the two inflaters: it has five write statements, and as registers it is 2,048 flip-flops in each. The cure is one write with a chosen address and data, as `ftab` in
  `rtl/atom_tape.sv` has it. `ftab` itself must be a RAM there too, not 3,568 registers.
- `gunzip.sv` has a loop bounded by a function's argument, constant at each call. If it is refused, count to 15 with an `if`.
- `tape_overlay.sv` includes `tape_font.vh` by its bare name. If it is not found, add `SEARCH_PATH rtl` to the project.
- `<rev>.powerup.txt` lists nothing of the core. Both core PLLs have their frequencies. No path between `clk_32` and `clk_42` is timed.
- Paths to read: the AVR and its memories; the overlay from its counters through the font into the mixer (23.3 ns); the 497-bit compare in `tape_status` (31 ns).

## Risks

1. **The AtoMMC does not start**: its firmware is lost from the ROM, or Quartus Prime Pro reads the AVR's old VHDL differently. Sign: no F9 menu and no answer to `*CAT`, while tape files load.
2. Quartus Prime Pro refuses more of the AVR's VHDL than was found by reading. Small edits, each in a copy.
3. The video PLL's counters are refused at their site ("Clocks").
4. Sector time. It makes loads longer, not wrong: the 6502 and the AVR wait for the card.
5. `keyboard`, `godil_vga80` and `sid6581` are Verilog modules under VHDL. `sid6581` has ports with capitals (`ce_1MHz`, `clk_DAC`), spelled alike on both sides.

## Framework requests

| Fix | What it means here |
|---|---|
| C21, `sys/sd_card.sv` for Agilex 5 | in the framework now |
| C22, the ADC | in the framework now |
| `MISTER_OCRAM_DISK`, with C15 | sectors as fast as on the DE10-Nano |
| C9, the pixel clock limit at 1080p | the picture runs at 60.054 Hz. Standard 1080p totals would need 148.635 MHz, above the 148.5 MHz limit, so a frame is dropped or repeated about every 18 s. 2196 x 1125 would fit |
| C8, `vsync_adjust=2` tears | do not judge the core by it before the fix |
| C10, C11, C23 (a refused mode, the picture settings, inverted LEDs) and the build script's items | as in every core |
| New: a lint rule for a name that reaches an instance through `.*` before its declaration | `scandoubler` here |
| New: `de25_pll_vid` in `tb/de25/de25_stubs.sv` | `atom_models.sv` has one of its own |
| New: new-data-on-write as an option of `a5_spram_sz` | the same few lines are here twice |

C7, C14, C12, C13, C20 and C24 do not apply (no `arcade_video`, `video_cleaner` or `screen_rotate`, no sector slot, no DDR, no clock made in an SDC, no serial port).

## Upstream's, for the record

Nobody was contacted. The behaviour is the same here.

- `verilator/`: GHDL's netlist of `VideoRam.vhd` returns the old byte on a write ("Checks").
- `AVR8.vhd`: the open nets above. `mc6847.vhd`: `cvbs_char_d_o` has no driver.
- `ADC_BUS` has two drivers.
- `gunzip.sv`, `csw_in.sv`: a plain RLE CSW whose first pulse is 31 samples long is refused with "Tape format not supported". Such a CSW is copied by the second inflater with `raw` = 0, and that takes a first byte of &1F
  for the start of a gzip stream, then finds no &8B and reports an error. The cure is a "copy" input on `gunzip` that `csw_in` sets with `z_start` and that goes straight to `M_PASS`.
- `break_keys.sv` counts its times for the old 31.5 MHz clock: 150 ms are 147.7 ms at 32 MHz.
- The 6847's frame sync enters the CPU side through one flop.
- The README gives 59.94 Hz. 262 lines give 60.05 Hz.

## Board test plan

Use a copy of the VHD. The [Atom Software Archive](https://github.com/hoglet67/AtomSoftwareArchive/releases) has the programs.

1. `ACORN ATOM` and its prompt; `PRINT 1+1`; colours, sound, every key in the four layouts.
2. Atom and BBC BASIC; the four CPU speeds from the OSD and with F1 to F4.
3. The archive's VHD: `*CAT`, the F9 menu, several games. Time a load beside a DE10-Nano.
4. SAVE and LOAD of a program on the VHD, then the same after a new start of the core.
5. Tapes: a UEF, a gzipped UEF and a CSW, at 8x and Normal, F11 first, with the overlay on. A file over 128 KB must say "Tape too large". Move in the OSD and use the pads while a tape downloads.
6. `boot0.rom` at the start, then Load ROM with another image.
7. GODIL: `?#BFFF=6`, then `VGA80` (interlaced, both fields in the right order); Atomic Windows with the mouse; Bad Apple for the two video banks.
8. SID music at 1 MHz and at 8 MHz; the speaker, SID and tape switches. Character sets, background, border, HQ2x and the three CRT effects. Joysticks in games marked JS.
9. A cassette player on the ADC input, no tape file loaded, `LOAD` beside a DE10-Nano.
10. Load the core and the Menu in turn ten times: it must start every time.

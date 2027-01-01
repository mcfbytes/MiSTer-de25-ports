# Odyssey2 and Videopac+ on the DE25-Nano

First Quartus build (2026-12-25, text of 966714c): 36,213 ALMs (77 %), 167 M20K, 37 DSP. Timing met: worst setup
+0.027 ns on `hdmi_tx_clk`, worst hold 0.000 ns. Core clocks: +10.6 ns or better on the four console clocks.

The framework is now Template_MiSTer `de25-framework-next` 206dc07 plus the `OSD_STATUS` commit. The text below was written
before that import and this build: its sizes are estimates, and what it says 152b982 lacks or gets wrong is from before the import.

Status: **ported and built. Run on a board as `de25-odyssey2-20261225`: starts.** The whole design elaborates, and the core's own
benches for the RAM, the change of console and the loader pass ("Checks"). No console has been simulated running. The rest was read from the
sources, computed by scripts, or estimated, and says which.

Upstream base: `3ea6a61`, DE10 revision `Odyssey2.qsf`: it sets no macro (all are commented out), and its one SDC is in `files.qip` and in `de25/sdc_disposition`.
`Odyssey2_Q13.qsf` is upstream's second DE10 project, for Quartus 13.1; nothing was taken from it. Framework: Template_MiSTer `de25-framework-ddr` at `152b982`, copied unchanged in one commit.
The revision is `Odyssey2_DE25`; `de25/de10_revision` names the DE10's for the framework's newer `port-check.py`. The DE10 text is upstream's: `tb/de25/o2_de10_same.sh`.

## What is different from the DE10-Nano

| Feature | Here |
|---|---|
| All six consoles, The Voice, Sid's speech ROM, C7010, C7420 with tape, savestates, Numstick, G7200 mode, font files | kept |
| One PLL that is rewritten for each console | four fixed PLLs and a glitch-free selector ("Clocks") |
| `rtl/common/o2_bram_dp.sv`, an M10K `altsyncram` | `de25/rtl/o2_bram_dp_a5.sv`: same module and ports, inferred M20K |
| SDRAM pins at 'Z | driven idle: CKE low, no command. An output left at 'Z does not float on this board's top level |
| `LED_USER` | also 1 while `clk_sys` waits for its PLL (for what the LED shows, see "Framework faults", C23) |
| `ioctl_wait` | up from the end of a cartridge file until the loader has rewritten the socket ("The loader"); upstream ties it to 0 |

Nothing is left out. The core does not use what this board lacks (user port, ADC, second SDRAM, analog video), so no menu line is hidden.

## Clocks

`clk_sys` is the core's only clock. Every other rate in the core is an enable derived from it.

| Console | DE10-Nano | Here | Against the DE10 | From |
|---|---|---|---|---|
| Odyssey2, Odyssey3 | 42.954528 | 42.954545 | +0.4 ppm | 50 MHz x 189 / 4 / 55 (`de25/vid_mhz`) |
| G7000, G7400 | 35.468952 | 35.468750 | -5.7 ppm | 50 MHz x 227 / 4 / 80 (`de25/vid_alt_mhz`) |
| Jopac | 35.625000 | 35.625000 | 0 | 50 MHz x 57 / 80 (`de25/vid_alt2_mhz`) |
| C52 | 35.624000 | 35.624000 | 0 | 50 MHz x 61 / 125 = 24.4 MHz, x 73 / 50 (`de25/core_up`) |

- Odyssey2 is 0.0 ppm from 12 x 3.579545 MHz. The PAL figure is one frame in about an hour, inside a crystal's own tolerance.
- **Owner's decision: which console gets the cascade.** The framework offers one per project. The DE10 is the reference:

  | Cascade for | G7000, G7400 | C52 |
  |---|---|---|
  | C52 (as built: `61 1 125 73 1 50`) | -5.7 ppm | 0 |
  | G7000, G7400 (`35 1 169 298 1 87`) | 0.0 ppm | +28.1 ppm, on the Jopac's PLL |

  The first keeps the largest error small, the second favours the two more common consoles. Rule 1 asks for neither error. Both can go below
  1 ppm if the framework allows two PLLs behind `pll_up`: request 4.
- All four come from BF23's 50 MHz. The trimmable V16 input drives the HDMI pixel clock only.
- C52 and Jopac differ by 28 ppm. They keep a PLL each, because the DE10 build tells them apart.

| PLL | Site | Reference |
|---|---|---|
| `pll_up` | `IOPLL_X63_Y0_N84` | BF23 |
| `pll_core` (C52) | `IOPLL_X63_Y0_N91` | `pll_up`: both ends of a cascade must be at IO96B sites |
| `pll_vid` (Odyssey2) | `IOPLL_X106_Y2_N346` | `PLL_REFCLK` |
| `pll_vid_alt` (G7000) | `IOPLL_X121_Y31_N846` | `PLL_REFCLK` |
| `pll_vid_alt2` (Jopac) | `IOPLL_X121_Y6_N846` | `PLL_REFCLK` |
| `pll_ddr`, `pll_pix`, `pll_audio` | `X1_Y3_N346`, `X106_Y53_N346`, `X63_Y0_N0` | as in the finished ports |

Eight PLLs and the HPS memory's: 9 of 11. The N64 port has fitted with 9.

**Change of console** (`de25/rtl/pll.sv`), on `CLK_50M`, in the order of upstream's `cfg_block`: the wanted console is stable; `cfg_ready`
falls; 8 cycles; `cfg_model` moves; wait until the wanted PLL is locked; move the select; 32 cycles; then 2^17 cycles (2.6 ms) of lock before
`cfg_ready` rises. `clk_ok` in `Odyssey2.sv` is upstream's text, so the console cold-starts as on the DE10.
- All PLLs run all the time. The selector can only leave a clock that runs, and here it only goes to one that runs, so `clk_sys` never stops:
  it pauses for a few cycles. On the DE10 the same moment is a loss of lock.
- The select is two bits, and may be read half changed for one cycle. The selector's own flops allow that: an input is let through only after every other is off.
- A change can come while the host talks to the core (Auto picks the console at the end of a cartridge load). The mailbox and register crossings
  are toggles, two-flop synchronisers and Gray pointers without a timeout (read, not simulated). The Minimig port switches `clk_sys` the same way.

**Will the selector fit?** Not shown for these four inputs together. What the finished ports' fit reports and notes say:
- The framework documents that `IOPLL_X121_Y6_N846` and `IOPLL_X106_Y2_N346` (bank 6F) reach one clock gate between them, so two **gated** PLL outputs
  there do not fit (Error 175001). Here both feed the selector and neither has a gate of its own: the glitch-free selector is soft logic, with one
  gate behind it (Minimig's build notes). N64, PSX and Minimig use both sites too, X121_Y6 without a gate and X106_Y2 into a selector.
- N64's fitted image has `de25_clkmux4` fed from X63_Y0_N0, X121_Y31 and X106_Y2; its one gate went to `CLKGATE_X0_Y51_N104`. New here: X121_Y6 and the
  cascaded PLL at X63_Y0_N91 as inputs, and a fourth input.
- One selector with an enable fits beside the shell. Minimig's second did not (Errors 175001, 175006, 24403, 23276), and all fitted once made without `ENABLE`.

**So the first Quartus step is a fit of the clocks alone** (periphery placement decides it). If it stops, in this order:
1. `pll_ddr` to `IOPLL_X121_Y6_N846` (where NES and SNES have it) and `pll_vid_alt2` to `IOPLL_X1_Y3_N346`: only one bank 6F site then feeds the selector. But
   `pll_ddr` does have a gate, so this trades one use of bank 6F for another. NES's fit put that gate at `CLKGATE_X60_Y51_N151`, outside the shared one.
2. If the error names the selector's own gate or its `ENABLE`: a selector made without `ENABLE` (request 2). `rel` in `de25/rtl/pll.sv` must then hold
   `clk_sys` back until the release in another way.
3. Request 4's layout, which leaves X121_Y6 to `pll_audio`, as N64 has it.
4. C52 on the Jopac's PLL, no cascade: +28 ppm (25 frames in 5 hours). Less exact than the DE10-Nano, so the owner's decision, not a default.

## Memories

**SDRAM:** not used. **HPS DDR:** savestates only, four 1 MB slots from 0x3E000000, single 64-bit accesses, one at a time, with the console stopped.
Slower DDR reads only lengthen the save or load. After a save the header is read straight back; `ddr_axi4` holds a read until earlier overlapping
writes are answered (read, not simulated). `MISTER_DE25_DDRAM2` is not set.

**Block RAM:** every memory is `o2_bram_dp`. About 105 M20K for the core (computed from depth and width):

| Memory | M20K |
|---|---|
| C7420: four TMS4416, two 8K ROMs, its cartridge | 41 |
| The Voice: SP0256 ROM, two 16K speech ROMs | 17 |
| Four 8048s: ROM, RAM, and four 6810 | 12 |
| Cartridge | 8 |
| Six 2128 | 6 |
| C7010 | 6 |
| Five BIOS images, two EF9341 character ROMs, four VDC character sets | 13 |
| Model table, tape buffer | 2 |

- Contents come from the `.mem` files that upstream's simulation uses. A script compared each with its `.mif`: the same words. Two are shorter than their RAM
  (`data6.mem`, `model_table.mem`); the missing words are 0 in the `.mif` and never read.
- **An empty ROM fails without an error.** Read every initial content in the first synthesis report. The paths are relative to the project folder.
- Reading a word in the clock in which the other port writes it is undefined on both boards.
- The RAMs with no file are zeroed in a loop of up to 16,384 steps, hence `VERILOG_CONSTANT_LOOP_LIMIT`.

## Transport

| Data | Path |
|---|---|
| Cartridge, XROM, font (16 KB at most) | `MISTER_OCRAM_FIO`, `GAP=5`. `o2_load` takes a byte every clock; `ioctl_wait` is up only between files |
| Tape image, 512-byte blocks | the serial link: small and slow |
| Pads and both analog sticks | `MISTER_LW_PAD` |
| Status written back, menu mask, messages | the serial link. `MISTER_LW_EVT` is not set: no host serves it |
| OSD | `MISTER_OCRAM_OSD` |
| Keyboard | the serial link |

The reason for each macro is beside it in `Odyssey2_DE25.qsf`.

## The loader

Upstream's `o2_load` looks at `ioctl_download` only when idle. After a cartridge it looks up the CRC and rewrites the socket, for up to about 41,000
clocks (1.2 ms on a PAL console) for a 12 KB image. A second file that starts in that time loses its first bytes, and a cartridge then gets a wrong CRC and
size, so Auto can choose the wrong board and console. The faster download lane makes that likelier, so it is fixed here under `MISTER_DE25`:
`o2_load.wait_o` is up in every state from `S_LOOKUP` to `S_COPY` and drives `ioctl_wait`.
- Why no download can start under it (read in `sys/`; the bench's host model assumes it): `hps_io` raises `ioctl_download` when a frame of two link words ends. The mailbox's player
  strobes the first word, the command, and goes on only after `GAP` cycles without a wait (`sys/lw_lane.sv`, `lw_link_seq`). The serial link withholds
  its acknowledge in the same way (`sys/de25/sys_top_de25.sv`, `io_ack`). The wait is up one clock after `ioctl_download` falls, inside the `GAP` of the word that ended it.
- It cannot stay up: every path from `S_LOOKUP` counts `row` or `dst` down to `S_IDLE`. It is never up while a file's bytes arrive.
- The cost: other ring traffic, such as the menu's rows, waits the same 1.2 ms once per cartridge.

## Savestates between the two boards

A state carries `SS_LAYOUT`, a hash that `rtl/savestate/ss_layout.svh` computes at build time, and is refused if it differs. Worked out from the sources
by a script it is **75C25268**. Both builds must arrive at that value; if Quartus Prime Pro computes another one, states do not move between the
boards. slang computes 75C25268 too when it elaborates the design. Look for it in the first synthesis report, or in a saved state: the second 64-bit word is
`4F325353` (high) and the layout (low).

## Quartus Prime Pro

A script read all 93 files in list order: no name is used before its declaration, none is undeclared, no net has two drivers, no port is left out or misspelled
inside the core. (Planted faults were found.) There are no latches, no internal tri-states, no division by a variable, and no other Cyclone V primitive.
The only initial values inside an `always` block were `step` and `settle` in `Odyssey2.sv`, which `de25/rtl/pll.sv` replaces.
**Accept no Warning 16746, 16749, 16754, 16788 or 13410 in the core in the first build.** Two tools have since read the whole design (`tb/de25/o2_elab.sh`): Verilator finds
no combinational loop, latch, undriven, multiply driven or implicit net, open input or truncated width in the core, except two tests of the 3-bit
`osd_scale` for not zero and 23 inputs of `hps_io` that upstream leaves open too (`o2_elab.allow`); slang finds no name used early and no double driver there.
- Verilator 5.053 stops at `ttl_74ls74.sv` ("SS_BITS isn't const"). That is the tool's fault: slang accepts the file, and Verilator does too when the
  module stands alone. The script gives Verilator a copy with the constant's value, 2; slang reads the original.
- slang reports 69 names used before their declaration in the framework's `sys/` (`hps_io.sv`, `ddr_axi4.sv`, `hq2x.sv` and others), none in the core.
  They are the framework's text; `o2_elab.allow` lists each file and name.

## Size, estimated

There is no fit report of the DE10 build to compare with. The estimate rests on the size of upstream's compressed image, which is a weak guide.

| | Estimate | Of |
|---|---|---|
| ALMs | 28,000 to 35,000 | 46,800: 60 to 75 % |
| M20K | 165 to 175 | 358: under 50 % |
| DSP | about 35, all the framework's | 188 |
| IOPLL | 9 | 11 |

The bulk is four video chips, four 8048s, a Z80 and an NSC800, the SP0256, and the savestates' shadow registers. If it does not fit, no console may be dropped:
lower the framework's cost first. A synthesis alone answers the question. Timing is not expected to be hard: 42.95 MHz at most.

## Risks

1. A selector fed by these four sites has not been fitted; the known limit is bank 6F's one clock gate (Error 175001). See "Will the selector fit?": the
   evidence, and the layouts to try. A fit of the clocks alone comes first.
2. The size estimate is wrong.
3. RAM contents that do not arrive, and `SS_LAYOUT`.
4. The pause of `clk_sys` while the host is in a transfer.
5. No console has been simulated as a whole on this board's files; only the parts that differ from the DE10 have.

## Framework requests

1. **`port-check.py --pre` cannot read this core, and `build.sh` stops there.** `files.qip` lists `sys/sys.qip` itself, and line 1 of that file is
   `QIP_FILE [join [list ... pll_q<version> ... .qip] {}]`, a form `qfiles.py` refuses. Wanted: leave out `sys/sys.qip` when reading the DE10 file list. The line cannot be moved here
   without changing the DE10 build's text. The framework's tools branch (`6d23df1`) has the fix: with its `de25/tools` in a scratch copy of this tree
   the check passes with 0 findings.
2. The four-input selector without `vid_alt2_mhz`, and an option to make it without `ENABLE`.
3. An initial-content file in the framework's two-port RAM.

4. **Two cascades.** `pll_audio` at `IOPLL_X121_Y6_N846` on `clk_br` without `DDRAM2` too (today only `DE25_LP4B_PINS` gives it that reference), and a second PLL behind
   `pll_up`. With `pll_up` at 50 x 75 / 2 / 62 = 30.241935 MHz, x 95 / 81 gives the G7000 -0.4 ppm and x 139 / 2 / 59 the C52 -0.7 ppm. These are computed; whether one upstream
   may feed two PLLs is not known. The three IO96B sites of bank 2A would hold the three PLLs, and the Odyssey2's and Jopac's stay at X106_Y2 and X121_Y31.

## Framework faults that touch this core

Known in `152b982` and being fixed centrally; nothing is patched here. Numbers are the framework audit's.

| | What it means here |
|---|---|
| C1 | `build.sh` can end with exit 0 after missed timing, above all with `--from reports`. **Read the timing verdict in the final `sta.rpt` yourself** |
| C2 | SDC failures are only critical warnings. `Odyssey2_DE25.sdc` reports a clock or register it cannot find that way: **search the final `sta.rpt` for `Odyssey2_DE25.sdc:` and `de25_lw.sdc:`; there must be none** |
| C6 | A clock the IP cannot make is replaced by the nearest one. Compare the four rates in the fit report with "Clocks" |
| C8 | `vsync_adjust=2` can tear for a long time while it pulls into phase. Board test 12 is judged after the fix, or with that in mind |
| C9 | At 1080p a picture faster than 60.000 Hz drops a frame now and then. Only if board test 2 measures such a rate |
| C23 | The LEDs are inverted: today the user LED is lit when `LED_USER` is 0. Board test 1 |
| C26 | With `clk_sys` stopped the host cannot stop the mailbox. Here `clk_sys` stops only if the PLL in use loses its clock or stays unlocked at a start |

Not touched: C7, C14, C21 (none of those modules is used), C13 (no `DDRAM2`), C15 (no sector slot), C22 (no tape input through an ADC: tapes are image files).
C20: the core's SDC creates no clock.

## Upstream's, for the record

Not reported anywhere.

- `o2_load` loses the first bytes of a file that starts within about 1.2 ms after a cartridge. Fixed on this board only ("The loader"). For upstream: the same
  `wait_o` driving `ioctl_wait` without the macro.
- Numstick's times run about 20 % long on the PAL consoles (upstream's own comment says so). Unchanged here.
- `Odyssey2.sv`: initial values declared inside an `always` block. Quartus Standard takes them, Quartus Prime Pro ignores them. That block is replaced here.

## Checks

| Check | Result |
|---|---|
| Framework files against `152b982`, blob by blob | the same |
| `tb/de25/o2_de10_same.sh` | passed: 11,546 tokens of `Odyssey2.sv`, `o2_load.sv` and `o2_system.sv`; a planted change in each is seen |
| `de25/tools/port-check.py --pre Odyssey2_DE25` | **fails** with the tool of `152b982`, 1 finding: `sys/sys.qip` line 1 (framework request 1). Passed, 0 findings, with the tools of `6d23df1` in a scratch copy |
| `de25/tools/lint-a5.sh --strict` | passed with `--allow-missing` in this tree; without it on a scratch copy with the board baseline fetched for another port |
| `tb/de25/static.sh` | passed: 10,712 checks here, without the HPS memory pins; 12,632 on the scratch copy with the baseline |
| `tb/de25/o2_elab.sh` | passed: `de25_top`, 11 macros, 156 files, Verilator 5.053 and slang 12; 2 width lines, 23 open `hps_io` inputs (upstream's text) and 36 names of `sys/` allowed; 8 of 8 planted faults seen. yosys `check` on `emu`, run by hand: 0 problems |
| `tb/de25/o2_ram.sh` | passed: about 181,000 reads each of an empty RAM and of one with a `.mem` file, 0 wrong; 3 of 3 planted faults caught |
| `tb/de25/o2_clksw.sh` | passed: 44 settled consoles, 0 wrong, 0 short pulses, at most 84 ns without an edge; 3 of 3 planted faults caught. The PLLs and the selector are models |
| `tb/de25/o2_load.sh` | passed: 8 gaps from 0 to 100,000 clocks, a cartridge and a font each; 3 of 3 planted faults caught, one of them upstream's text |
| Declarations, drivers and ports, by script | nothing found |
| `.mem` against `.mif`, by script | the same |

The simulators were Icarus 12 (`DE25_TB_IMAGE`) and Verilator 5.053. The scripts needed two corrections: the substitution above, and a declaration in
`o2_clksw_tb.sv` that Icarus 12 refuses. The core needed none.

## Owed before the first build

1. The framework's fix for request 1 in this tree, then `python3 -I de25/tools/port-check.py --pre Odyssey2_DE25`
2. `de25/tools/fetch-baseline.sh`, then `sh de25/tools/lint-a5.sh --strict` and `sh tb/de25/static.sh`
3. A fit of the clocks alone in Quartus: "Will the selector fit?"
4. Not written: a download that runs across a change of console, through the mailbox, and a savestate held across one

Not owed here: `tb/static.sh`, `tb/offstate.sh` and `tb/de25/de10_same.sh` run only in the framework repository. They need its `Template.sv` or its history and
fail in this one for that reason. The DE10 side of `sys/` rests on the blob comparison with `152b982` above.

After the first synthesis: ROM contents, `SS_LAYOUT`, the warnings named above, and the size.

## Board test plan

1. Picture, sound and menu with no cartridge. Then the user LED. `LED_USER` is 0 once `clk_sys` has its clock: with the framework's inverted LEDs (C23) the LED is then
   **lit**, and dark while the clock waits; after the fix it is the other way round. Do not judge the clock by the LED alone: test 2 does.
2. `clk_sys` measured for each console, or the frame rate in the video information: about 60 Hz for Odyssey2 and Odyssey3, about 50 Hz for the others.
3. Each console chosen by hand, twenty times back and forth, with the menu open. The menu must stay usable throughout.
4. System on Auto: load an Odyssey2 cartridge, then a G7000 one, then a Videopac+ one, and again. The console changes during the load. Reload the same cartridge quickly.
5. A font file straight after a cartridge, and a `boot.rom` with a core start from the menu (the loader's wait).
6. Odyssey2: K.C. Munchkin!, Pick Axe Pete!, Quest for the Rings. G7000: Killer Bees!, Turtles. C52: one of the same.
7. Videopac+ graphics on G7400, Jopac and Odyssey3: the "+" versions, such as Killer Bees+.
8. The Voice: a Voice title such as K.C.'s Krazy Chase!, and Sid the Spellbinder for its own speech ROM.
9. C7010 chess: a game of some moves on the G7000 and the G7400. C7420: BASIC, CSAVE into a BAS image, CLOAD from it and from a WAV image.
10. Savestates: save and load on each console, all four slots, by keyboard and by pad; one with The Voice speaking, one with the C7420; a state saved on a
    DE10-Nano loaded here and the other way round.
11. Numstick with both sticks, the keyboard on each console, joystick swap, the G7200 monitor mode, the scandoubler effects.
12. An hour of play with the HDMI clock trimmed (`vsync_adjust=2`): no dropped or repeated frame.

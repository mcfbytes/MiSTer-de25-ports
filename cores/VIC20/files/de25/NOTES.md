# VIC-20 on the DE25-Nano

Status: **ported, elaborated and simulated in parts; built (8c199fd: 19,104 ALMs, setup slack +0.495 ns), starts on a board.** Sizes and board delays are estimates. What ran and
what it showed is listed under "Checks"; claims about the RTL that no check there covers come from reading it.

Upstream base: `4386b36`. Framework: Template_MiSTer `de25-framework` at `dddef12` (first `152b982`), each copied unchanged in one commit. The revision is `VIC20_DE25`, from
the DE10 revision `VIC20` (`VIC20_Q13` is not used). The DE10 project has no SDC of its own and sets no active macro.

**One thing to watch in the first build:** `build.sh` stops on any Warning 16788 whose net is not in `de25/tools/fwdref16788.allow`. The two likely sources in this core are
taken out (see "The Verilog"). A third may show: `rtl/t65/T65.vhd` declares `ABC`, `X` and `Y` with 16 bits and never drives the upper 8, which nothing reads. Only a synthesis tells.

## What is different from the DE10-Nano

**Not on this board,** because it has no user port. The options are hidden here and held off, so a setting saved on a DE10-Nano cannot switch them on:

| Feature | OSD lines left out |
|---|---|
| SNAC joystick and its autofire | `O[32]`, `O[34:33]` |
| External IEC (a real drive or printer) | `OL` |

**Tape input** comes from the board's own ADC through the framework's `sys/ltc2308.sv` (`docs/DE25-ADC.md`; header J5), with `VIC20_TAPE_ADC` set. As on the DE10-Nano, a change on that input
takes the place of a TAP file for one to two seconds. Whether an open input stays quiet on this board is not known: check it before a release.
The board also has no analog video, direct video or S/PDIF. Everything else is kept: both TV modes, two 1541 drives with write, TAP versions 0 to 2, Megacart with battery RAM,
every RAM expansion, CRT and CTx cartridges, loadable ROMs, joysticks, paddles, keyboard and every video option.

| Subject | Here |
|---|---|
| PAL and NTSC clocks | two fixed PLLs and three selectors, in place of one PLL that is rewritten |
| Megacart in SDRAM | a full start-up with refreshes; the word is taken inside the chip's hold time; no slot is cut short |
| Megacart download | each byte holds the link until it is written; upstream does not wait |
| Tape image in DDR | another DDR client, which loses no request while the port is busy |
| Bytes sent during a change of TV mode | wait |

## Licences of the original's files

- `m6561.vhd`, `vic20.vhd`, `vic20_clocks.vhd` (MikeJ and Wolfgang Scherr): "any commercial use is forbidden as well" and "This code must be run on
  Replay hardware only."
- `ram_conf_*.vhd` (Wolfgang Scherr): "This code is only allowed to be used on: - Replay hardware (from fpgaarcade.com)", and a synthesized
  form must come with the source code.

The copies of these files in `de25/rtl` stand under the same terms. The original project ships the same files.

## Clocks

| Clock | DE10 (from its K word) | Here | Difference | 50 MHz x M / (N x C) |
|---|---|---|---|---|
| PAL `clk_sys`, SDRAM clock | 35.468944 MHz | 35.468750 | -5.47 ppm | 227 / (4 x 80), VCO 2837.5 |
| PAL `CLK_VIDEO` | 70.937888 | 70.937500 | -5.47 ppm | 227 / (4 x 40) |
| NTSC `clk_sys`, SDRAM clock | 32.727259 | 32.727273 | +0.4 ppm | 288 / (5 x 88), VCO 2880 |
| NTSC `CLK_VIDEO` | 65.454518 | 65.454545 | +0.4 ppm | 288 / (5 x 44) |

- 5.5 ppm is well below the tolerance of either board's crystal. If less is wanted, the framework's cascade gives PAL within 0.003 ppm: `core_up`, `47 1 230 243 1 70 35 70`.
- CPU, video, sound and drives run on enables counted from `clk_sys`, so all their ratios are the DE10's. The drive's constants stay the DE10's for that reason, all three divided by 4: 4000000 against 8867236 or 8181815.
- `v20_en` and `ce_c1541` are registers on the falling edge of `clk_sys`, as upstream: half-cycle paths of 14.1 ns.
- Both core PLLs take BF23. The trimmable V16 input drives the HDMI pixel clock only.

**Sites** (`VIC20_DE25.qsf`): PAL `IOPLL_X63_Y0_N91`; NTSC `IOPLL_X106_Y2_N346`, an HVIO site, so on `PLL_REFCLK` and `PLL_REFRST`; `pll_pix` `IOPLL_X106_Y53_N346`;
`pll_ddr` `IOPLL_X1_Y3_N346`; `pll_audio` `IOPLL_X63_Y0_N0`. The Minimig port has a fit with the first four and three selectors. Its `pll_audio` site (X121_Y6_N846) is an HVIO site and
can lock only in a build with the fabric's own memory, where `sys_top_de25.sv` feeds that PLL from `PLL_REFCLK`; without that memory it gets `CLK_50M`. This exact set has not been fitted.

**Change of TV mode** (`de25/rtl/pll.sv`, written so that other PAL and NTSC cores can take it). On `CLK_50M`: the mode bit reads the same twice and its PLL has locked;
`quiesce` rises and `locked` falls; the state machine waits for `parked` and `ddr_idle`; 0.6 us; the select moves; 2.6 us; all three clocks are seen running; 2.6 us; `locked` rises; 2.6 us; `quiesce` falls.
- The machine and both drives are reset (`tv_reset`), as on the DE10, until the SDRAM's start-up is over: about 0.4 ms.
- The Megacart's registers are not reset by it, as on the DE10, and its contents stay: every bank is closed, and the start-up refreshes and writes nothing.
- `ddr_idle`: the tape reader starts no read while `quiesce` is up, so a tape loses no byte.

## Memories

| Memory | Where |
|---|---|
| Megacart ROM and RAM | the board's SDRAM, chip 0, below 8 MB |
| Tape image | DDR, through the framework's port. 8 bytes a read, about one read in 1.6 ms: latency does not matter, no `MISTER_DE25_DDRAM2` |
| Everything else | block RAM |

| Block RAM | M20K, estimated |
|---|---|
| Main RAM and colour RAM | 4 |
| Expansion RAM and cartridge, 5 x 8 KB | 20 |
| Character ROM, BASIC, four kernals | 22 |
| Megacart battery RAM | 4 |
| 1541 ROMs, 2 x 16 KB | 16 |
| 1541 RAM, two track buffers, tape FIFO | 11 |
| **Core** | **about 77 of 358** |

### SDRAM (`rtl/sdram.sv`, under `MISTER_DE25`)

8-bit accesses, CL2, burst 1, auto precharge, one access in a slot of 8 clocks that starts with the CPU's phase 2. T = 28.19 ns (PAL), 30.56 ns (NTSC).
The needs are the figures the other ports use for this chip family.

| Rule | Needs | PAL, the shorter clock |
|---|---|---|
| ACTIVE to READ or WRITE | 18 ns | 3T = 85 |
| ACTIVE to REFRESH or ACTIVE | 60 ns | 8T = 226 |
| REFRESH to any command | 80 ns | 8T = 226 |
| Start-up | 200 us, PRECHARGE, 2 REFRESH, mode | about 400 us, PRECHARGE, 8 REFRESH, mode |
| Refresh | one in 7.8 us | three or four in 0.9 us |

- **In play it is the DE10's controller clock for clock**: the same commands, and `data` loads at the same edge. The CPU takes the byte 7 clocks later.
- **The word is taken one clock earlier.** Upstream samples the pins 3T after READ, with the chip on the inverted clock: 11.6 ns (PAL) after the chip's guaranteed hold time, less the
  round trip. That works on the DE10 only because the bus keeps its level. Here an input register that runs on every clock takes it one clock before, and `data` loads from that register.
- **No slot is cut.** The DE10 restarts its slot on each rise of the CPU's phase. The VIC's reset moves that phase, so a slot could end in the middle: a bank left open, or a command 2T after a REFRESH.
  Here a slot always ends, and the controller joins the new phase at its end. The CPU stays in reset for 4096 enables after that, so it sees no difference.
- **Phase.** Setup margin is 10.2 ns less the round trip d (PAL) or 12.6 less d (NTSC); hold margin 12.5 ns plus d. `core_mhz` and `vid_mhz` start at 10000 ps. Sweep 6000 to 14000 on the board, both modes.
  In simulation, with three sets of assumed board delays, 2000 to 13000 ps pass in every case (PAL up to 13000, NTSC up to 16000 with the slowest set).
- The pins' registers have no clock enable and feed nothing in the fabric, so that they fit in the I/O cells. `SDRAM_BA` loads on every clock from `a`, which changes only as a slot starts,
  so the pins move on the DE10's clock. `parked` counts from the slot's state, not from the pins.

**Megacart download.** Upstream raises `ioctl_wait` only for tapes and starts a slot at every byte. With the OCRAM lane's pace every byte would be wrong. Here a byte sets a counter of 16:
the write request is up for 8 clocks, so exactly one slot start sees it, and 8 more let it end; `ioctl_wait` is up all the time. One byte takes 17 clocks or more, 2 MB about 1.2 s.
A change of TV mode raises `ioctl_wait` too, but a byte may be in its window already or arrive a few clocks later. So the controller restarts (`sdram_stop`) only once it is `parked`, which waits for the window
to end; the clocks move only after that. At power-on, or if the lock is lost by itself, it restarts at once.

## The VHDL copies

VHDL has no conditional text. `tb/de25/vic20_vhdl_same.py` holds every edit and checks each copy against its original; `--write` makes them again.

| Copy | Changes | Why |
|---|---|---|
| `vic20_a5` | `entity` in six instances; whole vectors for the keyboard's sliced ports; named signals for expressions in port maps | such forms may be refused or misread by Quartus Prime Pro |
| `ram_conf_*_a5` (4) | the same | the same |
| `c1530_a5` | `tap_fifo` is `snes_fifo_a5` and an output register, in place of `scfifo` | no such megafunction for this device |
| `c1530_a5` | `tap_fifo` stands before `c1530` | `entity work.tap_fifo` used it before it was analysed: an error in GHDL |

`vic20_ram_a5.vhd` has `gen_dpram` and `gen_rom` on the framework's RAMs. The VIC20's floating bus reads the last word a RAM gave, so `gen_dpram` holds it in a register between two enables, as `altsyncram`
does. Without that register on port A the machine benches still pass (tried): the machine's own bus register hides it. It stays, because it is `gen_dpram`'s contract. In `c1530_a5` the first word of an empty FIFO shows one clock later than with `scfifo`; the reader fills the FIFO before the motor runs.
Set no `VHDL_INPUT_VERSION`: the DE10 project sets none. T65 is the core's own, unchanged.

## The Verilog

- 105 names were used before their declaration. In Quartus Prime Pro such a name can be a net of its own, with a warning only. Each file has one block of declarations at its top, upstream's under `ifndef`.
- Pro reports a register bit that can never change as a net without a driver (Warning 16788), as it did for an accumulator in the Minimig port. The drive's `sum` stepped in fours, so its two low bits were such bits;
  the constants divided by 4 give the same `ce_c1541` on every clock. `ltc2308`'s own `sum` has constant low bits too; Atari7800's build has the same module and reported none.
- 14 registers had an initial value inside an `always` block, which Pro applies on every clock. Two would have been fatal: `sum` (no clock for the drives) and `div` (no enable for the machine).
- `c1541_multi`'s `N` and `NDR` size its ports and were declared after them: they are in the parameter list here.
- `sd_rd[0]` and `sd_wr[0]` were nets assigned in an `always` block, `par_data_o` and `nibble_out` too.
- Inputs left open are connected: T65 `BCD_en`, `c1541_multi`'s parallel port and `pause`, the unused write port of five drive RAMs, `c1530`, `video_cleaner`.
- `tap_reset` drives asynchronous clears from a 25-bit comparison. The comparison is a register here. The whole signal is not: `c1530` sees the autoplay pulse on one edge only, and a clock more of clear would lose it.
- `de25/rtl/iecdrv_misc_a5.sv` has the drives' RAMs. The track buffer is written in bits on one side: read, merge, write back. The 1541 writes a bit about every 33 clocks.
- `de25/rtl/ddram_a5.sv` is the MSX port's `ddram.sv`, unchanged.
- Left out because nothing instantiates them: `iec_drive.sv`, the 1581 files, `generic_rom.vhd`.

## Transport

| Data | Path |
|---|---|
| Programs, cartridges, tapes, ROMs, Megacart | `MISTER_OCRAM_FIO`, `GAP=5`. `ioctl_wait` is up one clock after `ioctl_wr`; the tier allows two |
| Disks 8 and 9 (slots 1, 2), battery RAM (slot 0) | the serial link: 32 blocks of 256 bytes a request, read and write |
| Joysticks, paddles | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Keyboard | the serial link |

- Block number, count and direction hold from request to ack: `c1541_track.sv` changes them only after ack falls, slot 0's are constant.
  For the lane's author: a reset of a drive takes its request back without an ack, and the next one has another block number.
- The drive sees no sync while a track loads. If a track takes longer here than on the DE10, each head step does. Measure it.

## Macros

The reason for each is beside it in `VIC20_DE25.qsf`. Set: `MISTER_DE25`, `MISTER_LW`, `_LW_PAD`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`, `MISTER_OCRAM`,
`_OCRAM_OSD`, `_OCRAM_FIO`, `_OCRAM_FIO_GAP=5`. Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_DE25_DDRAM2`, `MISTER_OCRAM_EVT`, `MISTER_OCRAM_SECTOR_SLOT`, `MISTER_OCRAM_DIAG`, `MISTER_DUAL_SDRAM`. The core's own `VIC20_TAPE_ADC` is set.

## Size, estimated

No fit report of the DE10 build was found, so there is nothing to scale from but the size of its image.

| | Estimate | Of |
|---|---|---|
| ALMs | 19,000 to 22,000 (the core 6,000 to 9,000) | 46,800: 40 to 48 % |
| M20K | 125 to 165 (the core about 77) | 358: 35 to 46 % |
| DSP | none in the core; the shell's about 35 to 41 | 188 |
| IOPLL | 5 | 11 |

Much fewer ALMs than that means something was removed: look for a missing drive or a RAM without contents.

## Risks

1. No bench runs `VIC20.sv` as a whole, the 1541 logic with a disk, or a real program. Its byte window, tape gating and reset flops are copied into the SDRAM and clock benches.
2. The change of TV mode with three selectors. The same scheme runs on a board in the Minimig port; this text is simulated only.
3. The SDRAM phase is calculated. Only the Megacart needs the SDRAM.
4. Quartus Prime Pro reading some VHDL or a `.mif` differently. In the first synthesis report look for any Warning 16788, 16746, 16749 or 16754, any latch, RAM built from registers, and each ROM's contents.
5. Track load time over the serial link.
6. `mc_soft_reset` (`megacart.v`) toggles a bit on every clock until the CPU's write ends through three asynchronous clears in one clock. Two toggles would undo the change of bank. The same on the DE10; read that path in the fit.

## Faults known in the framework at `152b982` (the import of dddef12 fixes most of them)

From the audit of 2026-12-24. They are being fixed centrally; nothing is patched here.

| Item | This core |
|---|---|
| C7: `video_cleaner` never finds the polarity of a sync | used; fixed in the framework this branch carries |
| C22, P3: the ADC is not connected, `ADC_BUS[2]` has no driver | used; fixed in the framework, and the tape input is on |
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: "After the first fit" |
| C5: nobody checks the SDRAM pins' I/O registers | applies, and the calculated phase rests on them |
| C8, C10, C11, C23, C26, C27: `vsync_adjust=2`, refused modes, HDMI settings, LEDs, mailbox recovery | common to all cores |
| C13: the DDR port | a tape read takes its data whatever BUSY is; the `_LL` tier is not set |
| C15: the block number holds from request to ack | met |
| S1: `MISTER_LW_EVT` | not set |
| C4, C9, C12, C14, C20, C21, C24 | not used: no SDC or macros in the DE10 project, below 60.1 Hz, no sector slot, `screen_rotate`, clock of its own, `sd_card` or UART |

### After the first fit, by hand

1. The timing report: timing met, hold included between `clk_sys` and `CLK_VIDEO`, and no critical warning from `VIC20_DE25.sdc` ("no register", "3 expected") or a framework SDC file.
2. The IP generation log and the fit report: the four frequencies above, and phases near 10000 ps.
3. The fit report's I/O tables: every `SDRAM_DQ` row shows an input, an output and an enable register, every address and command pin an output register.
4. The image's HPS IO hash, and that image and reports come from the same compile: run `build.sh` whole, not with `--from reports`.

## Framework requests

1. A disk lane for this drive: 32 blocks of 256 bytes a request, read and write, on slots 0, 1 and 2. The seam is `hps_io`'s `sd_*` ports in `VIC20.sv`, which are upstream's.
2. Optional: the clock selector without `ENABLE` from `make-ip.sh`. This core carries its own `de25/ip_core/core_clkmux.ip`.

## The DE10 build from this branch

The core's DE10 text is upstream's, but `sys/` is the framework's. Whether `VIC20.qpf` still builds from this branch has not been tried; build the DE10 image from upstream.

## Upstream's, for the record

Not reported anywhere. The first five are changed for this board only; the others are as they were, so both boards behave alike.

- `rtl/ddram.sv`: `we` and `rd` last one clock and are looked at only while `DDRAM_BUSY` is low. A request in a busy clock is lost, and read data in a busy clock hangs the tape.
- `VIC20.sv`: a Megacart download raises no `ioctl_wait`, and a byte 10 clocks after the last sends ACTIVE 2T after a REFRESH.
- `rtl/sdram.sv`: the start-up waits about 7 us and sends no refresh, its first slot can send a REFRESH, the word is taken after the chip's hold time, and the VIC's reset can cut a slot.
- `VIC20.sv`: `tap_reset` drives asynchronous clears from a comparison.
- `VIC20.sv`: `.rom_addr` of `c1541_multi` gets 14 bits for 15.
- `README.md` says `boot.rom` holds the ROMs. The core takes them at index 6 only ("Load Kernal"), and a `boot.rom` is sent with index 0, so that way looks dead on both boards. Read, not tried.

## Checks

2026-12-25, after the import of dddef12: the text checks, port-check, lint-a5 and static.sh (17918 checks) pass. Run again and passed, with the ADC's tape input on: `vic20_top.sh` and its `F`, `vic20_sdram.sh`, `vic20_clksw.sh`, `vic20_iecram.sh`, `vic20_vhdl.sh` `gen_dpram`, `c1530`, `faults` and passes 0 to 3 and 8 to 11 of the whole VIC20. Passes 4 to 7 and 12 to 15 were not repeated: none of their files changed. The rest below is from 2026-12-24.

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre VIC20_DE25` | passed, 0 findings; also with the newer script of the framework's branch `de25-fix-tools` (it reads `de25/de10_revision`) |
| `sh de25/tools/lint-a5.sh --strict` | PASS with dddef12, whose `sys/video_cleaner.sv` has the fix it failed on before |
| `sh tb/de25/static.sh` | PASS, 10712 checks |
| `python3 -I tb/de25/vic20_de10_same.py` | PASSED: 18 macro sets over 8 Verilog files give upstream's text with `MISTER_DE25` undefined |
| `python3 -I tb/de25/vic20_vhdl_same.py` | PASSED: 6 copies, 48 edits |
| A text search for names used before their declaration, over the build's Verilog | none in the core |
| A text search for inputs left open, over the core's instances | none but `hps_io`'s unused ones and the drives' RAMs, whose text reads them as 0 |
| `sys/`, `docs/` and the rest of the framework against `152b982` | unchanged but for `de25/files_de25.qip`, `de25/rtl/pll.sv`, `de25/sdc_disposition` and `de25/de10_revision`, the per-core files |
| A text search for accumulators whose steps share a power of two, over the core's files | `sum` in `VIC20.sv` only, now cured |
| `tb/de25/vic20_top.sh` | PASSED: `de25_top` with this core's macros and 78 Verilog files, no error in Verilator; in the core no undriven or doubly driven net, no use before declaration (slang, yosys) and no width or open pin that is not allowed by name with its reason. `vic20_top.sh F`: 9 planted faults, each named. Also PASSED with the fixed framework files of the lint line above |
| `tb/de25/vic20_sdram.sh` | PASSED: both TV modes, two sets of board delays; 192,000 clocks a run in lockstep with upstream's text, 7,000 reads, cut slots, 6,000 downloaded bytes, 40 stops; 9 planted faults caught. `sweep`: see "SDRAM" |
| `tb/de25/vic20_clksw.sh` | PASSED: five NTSC start phases, 57 changes each, no short pulse, no byte lost in 36 positions; 4 planted faults caught |
| `tb/de25/vic20_iecram.sh` | PASSED: 200,000 clocks in lockstep with upstream's; 1 planted fault caught |
| `tb/de25/vic20_vhdl.sh` | PASSED: 17 files analysed, 4 entities synthesised without a latch; `gen_dpram` 60,000 clocks, `c1530` 12 million clocks (TAP 0, 1, 2), the whole `VIC20` in 16 parts, 134 million clocks, in lockstep with upstream's. `faults`: 10 planted faults caught |
| Quartus, a board | Quartus and the board: see the status at the top; anything else named here: not run |

- The benches' RAMs in the VHDL lockstep are models (`vic20_vhdl_models.vhd`), not `altera_syncram`. The VHDL benches run in GHDL 7, the Verilog ones in Icarus 12.
- The whole-`VIC20` bench runs two programs of our own (a keyboard, joystick and picture loop; a random walk over the whole map) and random ROMs in passes 4 to 7. In those passes few I/O addresses are reached.
- Upstream's SDRAM text breaks tRFC of the strict chip about 400 times in a run where the VIC's reset cuts a slot or bytes come fast; the text here never does.
- The repository holds Commodore's ROMs as `.mif`. No check reads them. Where the tree is copied to another machine for a run, random bytes stand in for them.

## Owed before the first build

`sh de25/tools/lint-a5.sh --strict` again, without `--allow-missing`, after `de25/tools/fetch-baseline.sh`. To repeat the simulations (from the project root; Icarus 12, GHDL, Verilator 5 and yosys with
slang on the PATH; `VIC20_UP` names a directory with upstream's text where there is no git history):

    tb/de25/vic20_top.sh ; tb/de25/vic20_top.sh F                1 and 5 minutes
    tb/de25/vic20_sdram.sh ; tb/de25/vic20_sdram.sh sweep        4 and 7
    tb/de25/vic20_clksw.sh ; tb/de25/vic20_iecram.sh             10, under 1
    tb/de25/vic20_vhdl.sh OUT gen_dpram ; ... c1530 ; ... faults    1, 2, 12
    tb/de25/vic20_vhdl.sh OUT vic20:N:N                          6 for each N from 0 to 15

The framework's `tb/de25/de10_same.sh` and `tb/offstate.sh` compare with commits of the Template's own repository, which this one does not have.

## Board test plan

| What | With |
|---|---|
| BASIC | PAL and NTSC, from power-on and by switching twenty times while a program runs |
| Megacart | the multicart image: every bank plays, its soft reset returns to the menu, battery RAM is saved, reloaded and survives a change of TV mode; a change of TV mode while the image loads; phase swept 6 to 14 ns in both modes; ten minutes idle on a warm board |
| Cartridges | Omega Race and Gorf (multi-part CRT), a headerless one as `.CTA`, "Cart is writable" |
| Programs | an unexpanded one, one for 3 KB, one for 8 KB or more; BASIC pointers right after the load (`LIST`, `RUN`) |
| Drives | D64 and G64 on #8 and #9: directory, load, save, format, copy from one to the other; a fast loader; JiffyDOS with its 1541 ROM |
| Track load | time of `LOAD` of a long file against the DE10 |
| Tapes | TAP versions 0, 1 and 2, autoplay on and off, a long tape to its end, rewind, a change of TV mode while it is stopped |
| Floating bus | a demo that needs exact timing, compared with the DE10 |
| Input | joystick, both paddles and "Swap paddles", keyboard with RESTORE, Ctrl+F11 and Ctrl+Alt+Alt |
| Picture and sound | HQ2x, scanlines, crop, screen centre, wide, aspect; the sound against the DE10 |
| Settings from a DE10 | one saved with SNAC and external IEC on: the joystick and the drives must work |

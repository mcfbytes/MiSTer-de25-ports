# Intellivision on the DE25-Nano

Status: **ported, elaborated and simulated; built (73b5895: 18,220 ALMs, setup slack +0.522 ns), starts on a board.** Every size, timing and phase figure below is calculated or estimated.
What was simulated, and with what result, is under "Checks"; any other claim about the RTL comes from reading it.

Upstream base: `808bbcb`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged (first `152b982`). The revision is `Intv_DE25`, from the DE10 revision `Intv`, which has
no SDC of its own and sets no macro.

## What is different from the DE10-Nano

No feature of the core is left out: Intellivoice, ECS, JLP with its flash save, Intellicart, CFG mapping, every map, both regions, four pads and every OSD option.
The board itself has no analog video, no direct video, no S/PDIF and no user port; the core has no OSD option for any of them.

| Subject | Here |
|---|---|
| NTSC and PAL clocks | two fixed PLLs and a selector, in place of one PLL that is rewritten |
| SDRAM refresh | at the chip's rate; upstream's constant is for a 100 MHz clock |
| SDRAM clock | a PLL output at its own phase for each region, in place of the inverted clock |
| Bytes sent during a change of region | wait; on the DE10 they are lost |
| The console's RAM between cartridges | always cleared in full; on the DE10 only as far as the first byte leaves time |
| JLP flash sector number | holds while a request is up |

## Clocks

One clock, `clk_sys` = `CLK_VIDEO`, 12 times the machine's clock. CPU, sound, voice and pixels are clock enables from it.

| Clock | DE10 | Here | Against the DE10 | 50 MHz x M / (N x C) |
|---|---|---|---|---|
| NTSC | 42.954540 MHz | 42.954545 MHz | +0.13 ppm (exactly 12 x 315/88 MHz) | 189 / (4 x 55), VCO 2362.5 |
| PAL | 48 MHz | 48 MHz | 0 | 48 / (1 x 50), VCO 2400 |
| SDRAM clock, NTSC | `clk_sys` inverted | `clk_sys`, 18600 ps late | | same VCO |
| SDRAM clock, PAL | `clk_sys` inverted | `clk_sys`, 16200 ps late | | same VCO |

- `de25/core_mhz` is the NTSC pair, `de25/vid_mhz` the PAL pair. One VCO cannot make both regions (about 590 ppm off at best).
- Both PLLs take BF23. The trimmable V16 input drives the HDMI pixel clock only.

**Sites** (`Intv_DE25.qsf`): NTSC `IOPLL_X63_Y0_N91`; PAL `IOPLL_X106_Y2_N346`, an HVIO site, so on `PLL_REFCLK` and `PLL_REFRST`; `pll_ddr`
`IOPLL_X1_Y3_N346`; `pll_audio` `IOPLL_X63_Y0_N0`; `pll_pix` `IOPLL_X106_Y53_N346`. The Minimig port has a fit with these sites and three
selectors, but with `pll_audio` elsewhere; this exact set has not been fitted.

**Change of region** (`de25/rtl/pll.sv`). The DE10 relocks its PLL: `locked` falls, the core restarts from EXEC and the cartridge stays in SDRAM.
The same happens here. On `CLK_50M`: the region bit reads the same twice and its PLL has locked; `locked` falls; 2.5 us; the select moves; 2.5 us;
both outputs are seen running; 2.5 us; `locked` rises. `intv.sv` takes `locked` into `clk_sys` through two flops (upstream reads it raw).
While `poreset` is up `cart_a5.vhd` holds `sdram_init`, so the controller sends only NOPs when the clocks change; its normal start-up follows.
As on the DE10, a change in the middle of the boot ROMs clears the "loaded" flags and no cartridge loads until the core is started again.

## Memories

| Memory | Where |
|---|---|
| Cartridge, CFG file, converted cartridge | the board's SDRAM, 16 bits, one access at a time |
| Everything else (system RAM, boot ROMs, JLP RAM, tables) | block RAM |
| DDR | not used by the core, on either board; so no `MISTER_DE25_DDRAM2` |

### SDRAM (`rtl/intv/sdram.sv`, under `MISTER_DE25`)

CL2, burst 1, auto precharge. T = 23.28 ns (NTSC), 20.83 ns (PAL). The needs are the figures the other ports use for this chip family.

| Rule | Needs | PAL, the shorter clock |
|---|---|---|
| ACTIVE to READ or WRITE | 18 ns | 2T = 41.7 |
| ACTIVE to ACTIVE, read / write | 60 ns | 8T = 167 / 6T = 125 or more |
| WRITE to REFRESH | 33 ns | 3T = 62.5 (2T upstream) |
| REFRESH to ACTIVE | 80 ns | 8T = 167 |
| Start-up | 200 us, PRECHARGE, 2 REFRESH, mode | 252 us (NTSC 281), all there |
| Refresh | 8192 rows in 64 ms: 7.81 us each | 6.7 us; NTSC 7.5 us |

- **Refresh.** Upstream's 780 at 43 to 48 MHz gives each row a refresh in 133 to 300 ms, against the sheet's 64. Here the constant is 160. Most
  refreshes follow an access and end before the next one, at the parser's speed too. A forced one can hold a read for about 9 clocks, as on the DE10, only more often.
- **Read latency is the DE10's.** The console has no wait state, so late data is wrong data. From the CPU's address the data arrives after 14 clocks;
  it is used after 95, or 31 while the CFG parser runs.
- **Pin registers.** The input register runs on every clock and the output register loads on every clock, so both can sit in the I/O cells. The word is
  passed on in its first clock and held after, at upstream's clock.
- **Phase.** A word is taken 3T after READ leaves. It must still be there: phase >= T - tOH - the round trip. And the chip must not see the next
  command: phase below about T - 2 ns. With the round trip seen in another port on this board (4 to 5.5 ns):

| Region | Lower edge | Upper edge | Start | Sweep |
|---|---|---|---|---|
| NTSC | 15300 to 16800 ps | about 21300 | 18600 | 15000 to 21500 |
| PAL | 12800 to 14300 ps | about 18800 | 16200 | 12500 to 19000 |

The strict chip model (`tb/de25/intv_sdram.sh sweep`, 14 phases, three spreads of assumed delays, 3.5 to 6.5 ns of round trip) passes at every spread from
18000 to 20500 ps NTSC and from 15500 to 18600 ps PAL. The starting phases are inside, nearer the lower edge: 600 and 700 ps from it, 1900 and 2400 from the upper.

The DE10's half period (11600 and 10400 ps) is below both windows, so it should fail here. The phases are calculated; a board sweep decides.

## The VHDL copies

VHDL has no conditional text, so five files have a copy in `de25/rtl/`. `tb/de25/intv_vhdl_same.py` holds every edit and checks each copy against
the original; `--write` makes them again.

| Copy | Changes | Why |
|---|---|---|
| `base_pack_a5` | the `--pragma synthesis_off` halves of `v_or` and `v_and`; helpers only the trace used | nothing rests on Quartus Prime Pro honouring that pragma |
| `cp1610_a5` | the simulation trace, its file and signals | the same |
| `ivoice_a5` | four slices with variable bounds are shifts; five clocked `x <= y WHEN rising_edge` are processes; a string for the trace; `divi` is a `uint9`, as the signal on it | such slices may be refused; block RAM inference; VHDL-93 wants the same range on a port and its signal, and GHDL refuses upstream's `natural` |
| `jlp_a5` | three shared-variable RAMs are the framework's `dpram`; `sd_lba` is loaded in the first clock of a request and holds | the true dual-port form that maps to M20K; below |
| `cart_a5` | below | |

`cart_a5`:
- The two pragma blocks shorten the clear of the cartridge area for simulation. If they were ever built, 7 KB of 2 MB would be cleared, with no message. They are gone.
- `icart_map` was written in two processes. It has one write port now. The two writes never meet: one belongs to the download of the address table, the other to a running CPU.
- `rmap_mem` was a shared variable with two writers. It has one write port, the download first. The download's clear covers every zone after any earlier CPU write.
- `icart_acc` holds 4-bit vectors, not integers, and its reads are ordinary processes.
- `sdram_init` is up during `poreset`.
- **The clear of the console's RAM always ends.** Upstream clears it (`clear`, `stic.vhd`) only from the start of a download to its first byte. One pass is 5040 addresses at two
  clocks each, 235 us (PAL 210), and the system RAM comes last, so a quick host would leave the last game's RAM. Here the two `_CLR` states wait until `clear` has been up for
  10240 clocks (238 us, PAL 213) from the start of the download; `ioctl_wait` is up by then. A slower host sees upstream's timing exactly. A CFG file's download has no such wait: the RAM was cleared with
  the BIN file, and the parser uses the RAM afterwards anyway.
- `clear` must not stay up while the cartridge area is cleared. With ECS off its writes to $4040-$47FF go to the cartridge (`stic.vhd`, the last `ELSE`), and in CFG mode they
  would set mapping attributes that the area's clear has just reset. So the two follow each other.
- As upstream's, one RAM address gets the halted CPU's data word instead of 0 when `clear` falls (`dwi`, `stic.vhd:525`): after the shortest clear, one in the scratch RAM near $014F.

`jlp_a5`: upstream computes `sd_lba` from the row register on every clock of a request, and the CPU can write that register ($8026) meanwhile. A program that does so
gets the sector it asked for here, and either one on the DE10.

A port of `jlp`'s RAMs now reads the new word of its own write where one of them read the old word. Nothing takes that value.
All other VHDL (`intv`, `stic`, `snd` and the packages) is upstream's file. `intv.vhd` names the SystemVerilog module `sdram` through a component, as on
the DE10; if Quartus Prime Pro refuses that it says so. Set no `VHDL_INPUT_VERSION`: the DE10 project sets none, and the text is written for the tool's default.

`intv.sv` under the macro: the framework's port list, names declared before use, `poreset` as a register (upstream assigns a net in an `always` block),
no second driver on the SDRAM pins, no `pll_cfg`, and `video_mixer`'s `HDMI_FREEZE` input tied to 0 (upstream leaves it open).

## Transport

| Data | Path |
|---|---|
| Boot ROMs, cartridges, CFG files | `MISTER_OCRAM_FIO`, `GAP=5`. `ioctl_wait` is up one clock after `ioctl_wr`; the tier allows two |
| JLP flash (`.sav`) | the serial link: one drive, 512-byte sectors |
| Pads, sticks | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Status written back (ECS and JLP set by a CFG file) | the serial link, command `0x29` |
| Keyboard (ECS, pad keys) | the serial link |

- **The first byte of a cartridge holds `ioctl_wait` for about 0.39 s** (PAL 0.35 s) while 2 MB of SDRAM is cleared, as on the DE10. The download player has no
  timeout and serves nothing else meanwhile. How long Main waits is not known here: check it before a release. The way out is to leave
  `MISTER_OCRAM_FIO` out; do not shorten the clear.
- **All four boot ROMs are needed**, `boot3.rom` (ECS) too, or no cartridge loads. That is upstream's behaviour. Main must send them in order, one at a time.

## Macros

The reason for each is beside it in `Intv_DE25.qsf`. Set: `MISTER_DE25`, `MISTER_LW`, `_LW_PAD`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`, `MISTER_OCRAM`,
`_OCRAM_OSD`, `_OCRAM_FIO`, `_OCRAM_FIO_GAP=5`. Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_DE25_DDRAM2`, `MISTER_OCRAM_EVT`, `MISTER_OCRAM_SECTOR_SLOT`, `MISTER_OCRAM_DIAG`, `MISTER_DUAL_SDRAM`.

## Size, estimated

No fit report of the DE10 build was found, so there is nothing to scale from.

| | Estimate | Of |
|---|---|---|
| ALMs | 16,000 to 22,000 | 46,800: 35 to 47 % |
| M20K | 100 to 110 (the core about 48) | 358: about 30 % |
| DSP | 41 to 47 (the core 6 to 12) | 188 |
| IOPLL | 5 | 11 |

## Risks

1. The SDRAM phase: calculated, one value for each region.
2. Quartus Prime Pro refusing or reading some VHDL differently. In the first synthesis report look for RAM built from registers, any Warning 16788, 16746, 16749 or 16754, and any latch.
3. Main's patience during the 0.4 s clear.
4. The PAL PLL at an HVIO site with two selectors: fitted in another core, not in this one. The two selectors may differ by up to about 1 ns, which is part of the SDRAM phase.
5. The simulations use GHDL's and Icarus' reading of the text, not Quartus Prime Pro's, and assumed board delays for the SDRAM.

## The framework audit's points

From the audit of 2026-12-24, against `152b982`; `dddef12` has the framework's fixes. Nothing is patched here. `hps_io`'s input `save_idle` (new in `dddef12`) stays open: it reads 0, "not known" to the host (docs/DE25.md).

| Item | This core |
|---|---|
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: "After the first fit" |
| C5: nobody checks the SDRAM pins' I/O registers | applies, and the calculated phase rests on them: "After the first fit" |
| C8, C10, C11, C23, C26, C27: `vsync_adjust=2` tears until it is in phase, refused modes, HDMI settings, LEDs inverted, mailbox recovery | common to all cores |
| C15: the sector number holds from request to ack | met since `jlp_a5.vhd` holds it; count and direction are constant during a request. The core does not build the OCRAM sector slot |
| S1: `MISTER_LW_EVT` costs 125 to 183 ALMs for nothing | not set |
| C4: SDC files and macros of the DE10 project | checked: none |
| C9: 1080p above 60 Hz | not touched: 59.92 Hz and 49.92 Hz |
| C20: clocks made by the core's own SDC | none are made |
| C7, C12 to C14, C21, C22, C24, C25, C28 to C30, C32 | not used: the video modules, sector slot, DDR, `sd_card`, ADC, UART and framebuffer named there |

### After the first fit, by hand

1. The timing report: timing met, and no critical warning from `Intv_DE25.sdc` or a framework SDC file ("constraint is not applied", "clocks, 2 expected").
2. The IP generation log and the fit report: 42.954545 and 48 MHz, and phases near 18600 and 16200 ps (a small difference is normal; note the actual ones).
3. The fit report's I/O tables: every `SDRAM_DQ` row shows an input, an output and an enable register, every address and command pin an output register.
4. The image's HPS IO hash, and that image and reports come from the same compile: run `build.sh` whole, not with `--from reports`.

## Framework requests

1. Done in `dddef12`: `port-check.py` skips `sys/sys.qip` in the DE10 list.
2. Optional: the clock selector without `ENABLE` from `make-ip.sh`. This core carries its own `de25/ip_core/intv_clkmux.ip`.

## The DE10 build from this branch

The core's DE10 text is upstream's, but the framework's `sys/sys_top.v` connects `LFB_*` ports that upstream's own `emu` port list does not have. So do not expect `Intv.qpf` to build
from this branch; build the DE10 image from upstream. To have both from one tree, `intv.sv` would include `sys/emu_ports.vh` on both boards: the owner's decision.

## Upstream's, for the record

Not reported anywhere. The first five are changed for this board only; the others are kept as they are, so both boards behave alike.

- `rtl/intv/sdram.sv`: the refresh constant is for 100 MHz.
- `intv.sv`: the SDRAM pins have two drivers, one of them `'Z`.
- `intv.sv`: `poreset` is a wire assigned in an `always` block.
- `cart.vhd`, state `sDOWN`: the clear of the console's RAM stops at a download's first byte, finished or not.
- `jlp.vhd`, states `sWRITE`, `sREAD`, `sERASE`: `sd_lba` follows the row register while a request is up.
- `cart.vhd:943`: the download writes the Intellicart identity map at `idx`, the address the halted CPU last had, and not at `icart_map_da`. One entry gets a wrong value.
- `cart.vhd:957`: a bank-switch write goes to entries 0 to 31, which are map 0's, and not to 480 to 511, which Intellicart uses. It is also gated by the
  enable bits of the register's own zone (`cart.vhd:369`, `972`). Seen in simulation: bank writes made with an Intellicart file loaded change what a raw
  cartridge on map 0 reads afterwards (`tb/de25/intv_vhdl.sh`, bench `icart`: the planted fault that stops them shows there, and not before). Intellicart bank switching looks inoperative on both boards.
- `intv.vhd`: `clkdiv` runs past its end when the parser starts in mid count, and comes back only by the wrap of its 6 bits. Harmless in hardware; a simulator stops.
- `cp1610.vhd:371` reads `sdbd`, which is not in the process's sensitivity list: a simulator and the hardware can differ there.

## Checks

All of them ran again on 2026-12-25 with the framework at `dddef12`.

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre Intv_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | PASS, 30 listed: 28 initial values in the framework's `sys/`, no fetched baseline, no fit report |
| `sh tb/de25/static.sh` | PASS, 10712 checks |
| `python3 -I tb/de25/intv_de10_same.py` | PASSED: `intv.sv` and `sdram.sv` give upstream's text under all 6 macro sets with `MISTER_DE25` undefined |
| `python3 -I tb/de25/intv_vhdl_same.py` | PASSED: 5 copies, 56 edits |
| `sys/`, `docs/` and the rest of the framework against `dddef12` | unchanged but for `de25/files_de25.qip`, `de25/rtl/pll.sv` and `de25/sdc_disposition`, the per-core files |
| `tb/de25/intv_top.sh faults`: `de25_top` with this core's macros and files, in Verilator, slang and yosys | PASSED, 11 planted faults caught. What is allowed is named in the script, by file and name: 48 in the core (open inputs of `hps_io`, vectors tested for zero, unused outputs), 50 uses before declaration in `sys/` |
| `tb/de25/intv_sdram.sh`: the controller on a strict chip, both regions, two spreads of delays | PASSED, 4 runs, 9 planted faults caught. A read takes 6 clocks, as upstream's; 14 at most behind a refresh (upstream 13). Longest gap between refreshes 7.52 us NTSC, 6.73 us PAL |
| `tb/de25/intv_sdram.sh sweep` | see "Phase" |
| `tb/de25/intv_clksw.sh`: 21 changes of region with a game reading, five phases between the PLLs | PASSED, 2 planted faults caught: no wrong word, no short clock pulse, no command within 1 us of a change |
| `tb/de25/intv_vhdl.sh OUT jlp faults` | PASSED, 1,013,200 clocks in lockstep with upstream's text, 3 planted faults caught, the held sector number among them |
| `tb/de25/intv_vhdl.sh OUT ivoice faults` | PASSED, 13,109,729 clocks, 3 faults caught; speech from the ROM and from the FIFO |
| `tb/de25/intv_vhdl.sh OUT raw faults` | PASSED, 11,105,110 clocks, 1 fault caught; 2964 cartridge reads on three maps |
| `tb/de25/intv_vhdl.sh OUT icart faults` | PASSED, 8,710,030 clocks, 1 fault caught; 1223 Intellicart and 1000 raw reads, 1760 clocks with a bank write |
| `tb/de25/intv_vhdl.sh OUT cfg faults` | PASSED, 10,816,935 clocks, 1 fault caught; the parser reads the file and maps it: 22,154 reads by it, 4864 attribute writes, 2249 reads through the new map |
| `tb/de25/intv_vhdl.sh OUT clear`: a cartridge whose first byte comes at once | PASSED: no word is left in the console's RAM here; upstream's text leaves 41 and 86 |
| Quartus, a board | Quartus and the board: see the status at the top; anything else named here: not run |

`raw`, `icart` and `cfg` run the whole `intv_core`, with a small CP1610 program that reads and writes at random in every range, against upstream's text, on every
output and on a sum over every SDRAM access. In these benches both texts clear 7 KB of the cartridge area and not 2 MB, and the SDRAM controller is a stand-in.

## Owed before the first build

1. `sh de25/tools/lint-a5.sh --strict` again, without `--allow-missing`, after `de25/tools/fetch-baseline.sh`
2. Done: `port-check.py --pre Intv_DE25` passes since the framework has the fix

The benches need GHDL, Verilator, yosys with slang, and Icarus 12 (or its container in `DE25_TB_IMAGE`). Where there is no git history, `INTV_UP` names a directory with upstream's `rtl/`.
The framework's `tb/de25/de10_same.sh` and `tb/offstate.sh` compare with commits of the Template's own repository, which this one does not have.
They cannot run here, and `sys/` is that revision's, byte for byte.

## Board test plan

First an SDRAM tester around this controller, with the phase swept in both regions. Then:

| What | With |
|---|---|
| Raw cartridge, map by checksum | Astrosmash, Night Stalker, Advanced Dungeons & Dragons; picture, sound, both pads |
| Cartridge RAM | USCF Chess (map 4), Triple Challenge (map 9) |
| Intellivoice | B-17 Bomber, Bomb Squad, Space Spartans, Tron Solar Sailer |
| ECS | the ECS BASIC with a keyboard; World Series Major League Baseball, with voice and ECS |
| Intellicart file | a `.rom` or `.int` homebrew |
| BIN and CFG | a paged homebrew: the parser sets the map, and ECS or JLP in the OSD follows the file |
| JLP | a homebrew that saves to flash: save, power off, load |
| RAM between games | the same ECS title twice in a row, then another title, each from a file the host has already read; then the same with ECS off |
| Region | NTSC to PAL and back twenty times with a cartridge loaded: it restarts each time and the cartridge is intact. PAL saved as the default, then a cold start |
| Refresh | a title left alone for ten minutes, both regions, on a warm board |
| Picture options | crop, scale, HQ2x, pause in the OSD |
| Boot ROMs | `boot.rom` in one file, then `boot0` to `boot3`; without `boot3.rom` nothing loads, as on the DE10 |

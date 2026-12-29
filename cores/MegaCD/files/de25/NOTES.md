# The Mega CD core on the DE25-Nano: port notes

**Status, 2026-12-29: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano (starts, sound, controls).** Size: 31,663 / 46,800 ( 68 % ) ALMs, 295 / 358 ( 82 % )
M20K blocks. The framework is Template_MiSTer 424dffe.
Everything below was written before the first build. Where it says "not built", "not run on a board" or "152b982", it describes that time.

Before the first build, 2026-12-24: Status on 2026-12-24: **ported, not built, not run on a board.** Quartus has not seen this tree. Every result below
comes from a simulator, an elaborator or a script, and says which. "Not run" is written where something was not run.

- Upstream base: a3a3da8. DE10 revision: `MegaCD.qsf` (Quartus 17.0.2). `MegaCD_Q13.qsf` is upstream's older one.
- Framework: Template `de25-framework` at 152b982, copied unchanged in one commit.
- DE25 revision: `MegaCD_DE25.qsf`, Quartus Prime Pro 26.3.
- With `MISTER_DE25` off, the core's text is upstream's, token for token (`tb/de25/megacd_de10_same.sh`).

## Fit: size and risk

| | Core | Shell | Total | Chip | Use |
|---|---|---|---|---|---|
| ALMs | 21K to 28K | 12.9K to 13.2K | **34K to 41K** | 46,800 | 73 to 88 % |
| M20K | about 237 | 61 | **about 298** | 358 | 83 % |
| DSP | up to 22 | 37 | **up to 59** | 188 | 31 % |
| IOPLL | 3 (cascade, NTSC) | 3 | **6** | 11 | |

This is an **estimate, not a Quartus result**. Where it comes from:

- Shell: total minus `emu` in the fit reports of the SNES and NES ports, which build the same shell
  options (NES also has `MISTER_LW_EVT`, about 150 ALMs).
- Core: the elaborated `de25_top` mapped by yosys to 6-input LUTs, two smaller LUTs to an ALM. That rule gives one
  fx68k 1,866 ALMs, and the Minimig port's fit has 1,864. It gives too much for `video_mixer` (1,169 against 866 to
  1,114), `video_freak` and `hps_io`. So the upper end is its own sum and the lower end takes a quarter off.
- The two cheat engines (`CODES`) are counted at the 1.1K ALMs each has in the SNES fit; yosys doubles that.
- No DE10 fit report or published size of this core was found to compare with.
- The largest parts: `gen` about half of the core, `MCD` about a third.

For comparison, the SNES port fitted at 45,646 ALMs and 290 M20K, and met timing. The size should fit; it is the
first number to read in the first build.

Fit levers, all off for the first fit. None removes a console feature:

1. `MISTER_DISABLE_ADAPTIVE`, then `_DOWNSCALE` and `_VGA_SCALER`: scaler options of the shell.
2. `CONF_STR_BRAM`: the OSD's text in block RAM. It costs a block and saves ALMs.

If the core still does not fit with these, that is a blocker to report. No chip, mode or RAM of the console may go.

## Clocks

| Clock | Region | DE10 (MHz) | DE25 (MHz) | Error |
|---|---|---|---|---|
| `clk_ram`, `CLK_VIDEO` | NTSC | 107.386350 | 107.386364 | +0.13 ppm |
| `clk_sys` | NTSC | 53.693175 | 53.693182 | +0.13 ppm |
| `clk_ram`, `CLK_VIDEO` | PAL | 106.406848 | 106.406856 | +0.075 ppm |
| `clk_sys` | PAL | 53.203424 | 53.203428 | +0.075 ppm |
| SDRAM clock | both | `clk_ram` inverted, 4656 / 4699 ps | `clk_ram` at 5300 ps | see "SDRAM" |

- The DE10 retunes one fractional PLL. The IOPLLs here divide by whole numbers, so each region has its own fixed PLL.
  NTSC comes from `de25_pll_vid` (`de25/vid_mhz`; M 189, N 4, C 22/44 is a solution, the IP picks its own).
  PAL comes from a cascade, `de25_pll_up` into `de25_pll_core` (`de25/core_up`: M 35, C 169, then M 298,
  C 29/58). One PLL alone would reach PAL only within 32 ppm.
- All of them run from BF23. No core clock uses V16, the input that the shell trims for HDMI.
- `clk_ram` is exactly twice `clk_sys` in both regions, from one VCO, as on the DE10.
- `de25/rtl/pll.sv` puts three selectors (`de25/ip_core/mm_clkmux.ip`) behind the PLLs, on one select. The region can
  change in the middle of a download (Region = Auto reads the header), so the switch is made safe in this order: the
  SDRAM controller finishes its slot and parks, the select moves, the new clocks are seen running, requests go on.
  Requests that wait are kept. The clocks pause for about 33 ns in simulation and the SDRAM is not initialised again.
  The console itself is reset by upstream's `region_set`, as on the DE10.
- `locked` rises once and stays high: a region switch is not an unlock.
- The selectors have no clock enable. That is the only form that has fitted so far (the Minimig port).
- The rates that follow PAL inside the core (CDDA and PCM references) are untouched.

## SDRAM

`de25/rtl/sdram_a5.sv` replaces `rtl/sdram.sv` in the DE25 build: the same ports, priorities, address map and busy
timing.

| Item | DE10 text on this chip | DE25 form | Needed |
|---|---|---|---|
| CAS latency | 2 at 9.3 ns, outside the rating | 3 | CL2 needs 10 ns, CL3 6 ns |
| tRCD | 2 clocks, 18.6 ns | 2 clocks | 18 ns |
| Refresh to the next command | 7 clocks, 65 ns | 9 clocks, 83 ns | 80 ns |
| Start | precharge, mode | 305 us wait, precharge, 8 refreshes, mode | 200 us, 2 refreshes |

- **No wait states are added.** ACTIVE leaves in the clock that takes the request, one clock before the DE10's. That
  pays for the extra clock of CL3, so the word arrives in the same clock.
- Refresh waits for a gap, so the longer refresh does not hold up the CPUs. Measured in simulation, mean `clk_sys`
  per access under full load, NTSC: port 0 4.1725 (DE10 text 4.1898), port 1 4.3005 (4.3112). The longest is 8 on
  both ports (DE10 text 10 and 11). One refresh per 5.8 us at the least; the chip needs one per 7.8 us.
- **Clock phase: 5300 ps for both regions, not yet swept.** It is a starting value from the other ports and this
  controller's bench, which passes from 4400 to 7000 ps. The board has the last word. In the Minimig port's timing
  report the NTSC clock reached the pin 0.5 to 0.9 ns later than the PAL one, so sweep each region alone.
- **PRECHARGE is a command of its own**, five clocks after ACTIVE: tRAS 46.6 ns (42 needed), tRP 18.6 ns (18),
  write recovery 27.9 ns (15), NTSC figures; PAL's are longer. The DE10 text uses auto-precharge two clocks after
  ACTIVE and relies on the chip holding it back until tRAS. The access times are the same with either. The bench's
  chip model gives no such hold for this controller, and checks tRAS and write recovery at the command.
- **One-clock path to the pins.** To win the clock back, the request, its priority and the address go from `clk_sys`
  registers to the SDRAM pad registers in one `clk_ram` period. See "Risks".

## Block RAM

`rtl/bram.vhd` uses `altsyncram`, so `de25/rtl/mcd_ram_a5.vhd` and `.sv` give its entities as inferred M20K. A port
that writes reads its own new data, as on the DE10. A read that meets the other port's write in one clock returns the
old word; on the DE10 that case is undefined.

| RAM | M20K, from its shape |
|---|---|
| Word RAM, 2 x 64K x 16 | 128 |
| PCM RAM, 64K x 8 | 32 |
| VRAM, 4 x 16K x 8 | 32 |
| CDC RAM | 8 |
| Z80 RAM; internal backup RAM | 4 + 4 |
| CDDA FIFO; the two 68000s' microcode | 3 + 6 |
| VDP line buffers, save buffer, scan doubler, gamma | about 20 |
| **Core** | **about 237** |

PRG-RAM, the cartridge, the Genesis work RAM and the cartridge backup RAM are in SDRAM, as on the DE10. The core never
uses the DDR (`use_sdr` is constant 1), so `ddram.sv` and `cache_2way.sv` are not built and the port is tied off.
The slower DDR of this board therefore does not matter here.

## CD words

Main sends every CD sector, subcode block and CDDA sector as a small download. On the DE10 a word takes about 20
`clk_sys`. The OCRAM ring can play one every 5, but the core holds its write strobe for 8, so strobes would merge and
words would be lost (the bench shows it: no word of a sector arrives). Under the macro `ioctl_wait` paces them:
8 cycles high as on the DE10, then at least 4 low. A sector takes 306 us; at 1x the drive needs one per 13.3 ms.

## T80

VHDL has no `ifdef`, so `de25/rtl/T80.vhd` and `T80pa.vhd` are copies with two edits: `entity work.` in the
instances, and equal widths in one `xor` (line 613). `tb/de25/megacd_t80.sh` proves that nothing else differs.

## Source changes under MISTER_DE25

- 138 names are declared before their first use. Quartus Pro makes an undriven one-bit net of them otherwise.
- Signals that a process drives are variables, not nets. Initial values sit at module scope.
- `cdd_cnt` in `MegaCD.sv` is upstream's block counter with a name of its own.
- The serial controller (SNAC) option is hidden, because this board has no user port. `SER_OPT` is 0 whatever a saved
  configuration says, and the pads' swap reads only its own option, so a file from a DE10 cannot swap them.
- `fourway.v` leaves the input `DIR` of its four pads open. It is tied to 0, which is how Quartus reads it.

What the board lacks, for every core: analog video, S/PDIF, the user port, a second SDRAM. This core uses none of
them for a console feature except the user port.

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW` | the board and its link; every DE25 core has them |
| `MISTER_LW_PAD` | five pads and the light gun's stick, with less delay |
| `MISTER_DE25_VIDEO` | scaler, HDMI, audio |
| `MISTER_DE25_SI5332` | the HDMI pixel clock's trim (V16 only) |
| `MISTER_OCRAM`, `_OSD`, `_FIO` | OSD rows; BIOS, cartridge and CD data |
| `MISTER_OCRAM_FIO_GAP=5` | the least gap at which a registered `ioctl_wait` is seen in time |
| `MISTER_DE25_UP` | the PAL cascade |

Not set: `MISTER_LW_EVT`, `MISTER_LW_OSD`, `MISTER_OCRAM_EVT` (no host uses them here), the sector and mount slots
(only the backup RAM uses a block device, at most 520 KB; the serial link carries it, as in the SNES port),
`MISTER_DE25_DDRAM2` (no DDR user), `MISTER_FB`. No active DE10 `.qsf` sets a macro for this core.

## Constraints

`MegaCD.sdc` and `rtl/FX68K/fx68k.sdc` are carried over in `MegaCD_DE25.sdc` (`de25/sdc_disposition`), with two
differences, both on the strict side. It creates no clock. The two regions' clocks are logically exclusive. A pattern
that matches nothing gives a critical warning.

- **The scaler's input is not relaxed.** Upstream gives every path from `clk_ram` into `ascal` four periods. That also
  covers paths that work in one clock: the pixel enable, `i_push`, `i_wr` and the block RAM they write. A slow one of
  those would fail on the board without a word in the report. Here they are timed at one period of 9.3 ns. The Minimig
  port's fit meets setup there at 8.73 ns without the exception (worst slack of the whole clock 1.36 ns). If a path in
  the scaler does miss, relax only registers that both change and load on `i_pce`, by name.
- **Hq2x** keeps upstream's four periods, except from its two enables (`ce_x4i`, `ce_x4o`) and its `wr*` registers,
  which last one clock.

## Checks

| Check | Result |
|---|---|
| `de25/tools/port-check.py --pre MegaCD_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | PASS; listed: no baseline fetched, no fit report yet |
| `tb/de25/static.sh` | PASS, 10,712 checks |
| `tb/de25/megacd_de10_same.sh` | PASSED, 53 checks, no exception |
| `tb/de25/megacd_elab.sh` (GHDL and Verilator, whole `de25_top`) | PASS with GHDL 7.0.0-dev (GHDL 5 does not do, the script says so); unconnected pins and lost bits are accepted by name in `megacd_elab.allow`; fx68k's struct members, jt12's unused ADPCM flags and one filter's style are let through by name |
| `tb/de25/megacd_sdram.sh 12000` (strict chip model, both controllers side by side) | PASS, 8 arms, 13 planted faults caught |
| `tb/de25/megacd_clksw.sh` (region switch under traffic, with the generated selector RTL too) | PASS, 5 arms, 5 faults caught |
| `tb/de25/megacd_ram.sh` (against Intel's `altera_mf.v`, 13 shapes) | PASS, 541,177 reads, 6 faults caught |
| `tb/de25/megacd_cdw.sh` (CD words into CDC, CDDA and subcode) | PASS, 4 arms, 2 controls fail as they must |
| `tb/de25/megacd_t80.sh` | PASS |
| `de25/ip/make-ip.sh` with a recording stand-in for `ip-deploy` | the intended M, N, C and phases |
| Quartus: synthesis, fit, timing | Not run |
| A whole-console simulation (BIOS boot) | Not run |
| A board | Not run |

## Risks

1. **Size.** See "Fit". The ALM figure is an estimate.
2. **PLL sites and selectors.** Two core PLLs, the cascade's upstream and three selectors at these sites have never
   been fitted together. Fit a skeleton of only the clocks first; it is quick and decides this.
3. **Hold between `clk_ram` and `clk_sys`.** They go through separate selectors. The Minimig port measured about 1 ns
   of skew there, and a hold slack of 0.000 ns at the fast corner. Read both regions in the first timing report.
4. **SDRAM phase.** Not swept (above).
5. **Request to SDRAM pins in one clock** (`gen.sv` and `MegaCD.sv` decode, port select, address mux, `SDRAM_A`,
   `SDRAM_BA`): one `clk_ram` period less the selectors' skew, about six LUT levels before the mux by a yosys mapping.
   In the NES port the like path was too slow and had to be registered. Read it first in the first timing report, both
   regions. If it fails, decode port 1's selects one `clk_sys` earlier or duplicate the select registers near the
   pads. A clock more in the controller is not a way out: it costs the console a whole `clk_sys`.
6. **Half-cycle paths** in the VDP (`obj_ci`), `gen.sv` and jt12: 9.3 ns, both regions.
7. **fx68k microcode.** Two `.mem` files. Check in the first RAM report that they are not zero.

## Framework requests

- None that blocks this core.
- C7 (`arcade_video`, `video_cleaner`), C13 and C14 (DDR), C15 (LBA moves under a request), C20 (clocks from a core's
  SDC), C21 (`sd_card`) and C22 (tape input) do not touch it: none of these is used, and `sd_lba` moves only after
  the acknowledge has fallen.
- C1 to C3, C6, C17 to C19 (what the build script reports) touch every core's first build, this one's too.
- C8 to C11 (low lag and picture settings) and C23 (LEDs) are the shell's and touch this core as every other.
- Wish: a shared two-region clock block (two PLLs, selectors, parked switch). This is its second copy.

## Upstream bugs found

None was reported anywhere. Only those marked are changed, and only in the DE25 build.

- `rtl/sdram.sv`: the refresh slot is 65 ns, which is too short for this board's chip (80 ns), and there is no refresh
  before the mode set. Changed.
- `rtl/GEN/T80/T80.vhd:613`: an `xor` with operands of unequal width. Changed in the copy, same result.
- `rtl/GEN/gen.sv` (`ZCLKCNT`) and `rtl/GEN/gen_io.sv` (`jdo[5:3]`): blocking and non-blocking writes to one variable
  in one block. All are non-blocking in the DE25 build; nothing reads either one later in its block.
- `rtl/GEN/fourway.v`: input `DIR` of the four pads is not connected, so it reads 0 whatever the console sets. Tied to
  0 in the DE25 build, same result.
- `MegaCD.sdc`: the four-period exceptions into `ascal` and Hq2x also cover paths that work in one clock ("Constraints").
- `rtl/hps_ext.v`: after command 0x35 `cd_out[48]` toggles every clock while the link is idle. Harmless, not changed.
- `rtl/MCD/MCD.qip`: `CDC.vhd` is listed twice, and `ASIC_PKG.vhd` after `ASIC.vhd`, which uses it. The DE25 list has
  its own order.

## Board test plan

Nothing of this has been done. Do each step in both regions where a game exists for it.

1. SDRAM phase sweep per region; take the middle of the window. Then an hour of any game as a soak.
2. BIOS: US, EU and JP boot to the CD player screen. Load a BIOS of the other region from the OSD, ten times.
3. Region = Auto with a cartridge and a CD of the other region: the switch happens during the download.
4. CD data: Sonic CD (US, EU, JP), Final Fight CD, Snatcher. Long loads without a retry.
5. CDDA: Sonic CD, Lords of Thunder. No clicks, right pitch, loops; then the CD player with an audio disc.
6. Sub CPU, PCM and the graphics chip: Silpheed, Batman Returns (driving), Soulstar.
7. Full-motion video, the hardest on the CD path: Night Trap, Sewer Shark, Road Avenger.
8. Subcode: a CD+G disc in the BIOS player.
9. Saves: internal backup RAM (Shining Force CD) and the RAM cartridge; power off, on, load again. Pier Solar with
   its `cart.rom` for the EEPROM.
10. Input: 6-button pads, multitap, mouse, light gun (Lethal Enforcers).
11. Compare with a DE10-Nano: the 240p Test Suite, the mcd-verificator, and a timed intro of Sonic CD.
12. Upstream's known issues (Microcosm, Ultraverse Prime, Supreme Warrior) should be the same, not better or worse.

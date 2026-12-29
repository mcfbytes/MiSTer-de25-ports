# Super Game Boy on the DE25-Nano: port notes

**Status, 2026-12-29: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano (starts, sound, controls).** Size: 33,101 / 46,800 ( 71 % ) ALMs, 294 / 358 ( 82 % )
M20K blocks. The framework is Template_MiSTer 424dffe.
Everything below was written before the first build. Where it says "not built", "not run on a board" or "152b982", it describes that time.

Before the first build, 2026-12-24: Status: ported, **not built, not run on a board**. No Quartus run of any kind has been made on this branch. The checks at the end
are simulations, elaborations and static checks. Base: upstream's 128954b (release 20260802), DE10 revision `SGB` (`SGB.qsf`).
The framework is the Template's `de25-framework` branch at 152b982, in one commit of its own, unchanged.

The DE10-Nano text is upstream's: every change to a core file is under `` `ifdef MISTER_DE25 `` or in a file only the DE25 build
lists (`tb/de25/sgb_de10_same.sh`). `sys/` is the framework's copy and is newer than the core's of 2026-08-02, so this branch's
DE10 build also gets three later upstream changes: 3ea1134 (S-Video/CVBS: no NTSC 7.5 IRE luma scaling), afd7808 (analog audio pins from
registers, the I/O board's mode bit read twice) and 5dda373 (sine values registered). The message of the import commit (240fd95) says
"older" for these files; that is wrong.

Marks: SIM (simulated here), COMPUTED (arithmetic), EST (estimate), READ (read in the source), OPEN (nobody has shown it).

## Decisions in short

1. A new SDRAM controller. The DE10's gives the chip one clock (11.6 ns) between ACTIVE and READ; this board's part wants 18 ns.
2. Two fixed PLLs, PAL and NTSC, with a glitch-free selector per clock, in place of one PLL retuned at run time.
3. The Game Boy's RAMs on gated clocks became RAMs on `clk_sys` that behave as the gated ones do at every edge the core uses.
4. Savestates and MSU-1 data stay in the HPS DDR, everything else is where the DE10 has it. No fabric LPDDR4.
5. Nothing of the console, the mappers or the menu is dropped, except SNAC (SNES pads and the Game Boy link cable): the board has no
   user port. The "Serial" menu line is hidden and its status bits are ignored. Analog video does not exist on this board either.

## Clocks

| Clock | Use | NTSC wanted | made | ppm | PAL wanted | made | ppm |
|---|---|---|---|---|---|---|---|
| `clk_mem` | SDRAM controller, `DDRAM_CLK` | 85.909080 | 85.909091 | +0.13 | 85.125480 | 85.125485 | +0.05 |
| `clk_sys` | the whole console | 21.477270 | 21.477273 | +0.13 | 21.281370 | 21.281371 | +0.05 |
| `CLK_VIDEO` | video output, `clk_mem` / 2 | 42.954540 | 42.954545 | +0.13 | 42.562740 | 42.562742 | +0.05 |
| `clk_ph` | `SDRAM_CLK` | `clk_mem` inverted | 6747 ps (209 deg) | | same | 6836 ps (209.5 deg) | |

MHz, COMPUTED. The 4:2:1 ratios are exact. The Game Boy's three speeds, the RTC's 32,768 Hz and the MSU sample rate are made from
`clk_sys` with the DE10's own constants, so they carry the same error and nothing more.

- **NTSC:** `de25_pll_vid` (`de25/vid_mhz`), one PLL on the board's fixed 50 MHz. **PAL:** the cascade `pll_up` -> `de25_pll_core`
  (`de25/core_up`): one PLL alone comes no closer than -75.6 ppm. No core clock takes the trimmable V16 input.
- **Three outputs per PLL, not four.** `CLK_VIDEO` is a register on `clk_mem` that follows `clk_sys` edge by edge. A fourth output
  and a fourth selector for each region have never been fitted on this chip.
- **A region switch in play** ("Video Region" in the menu) stops `clk_sys`, waits at least 1.3 us and until the DDR port owes
  nothing, stops the memory clocks, changes both and starts them again, `clk_mem` first. At most 13.5 us (SIM), far inside the SDRAM's
  retention. `locked` stays high, so the chip is not initialised again and the core is not reset. The DE10's PLL retune does not reset
  it either; there the clocks move while they run.
- If the DDR port never goes idle the switch gives up after 1.3 ms, runs on, and tries again.
- `sgb_clksel` is this core's own selector: the vendor's has one select line and cannot park its output.
- PLLs: 6 of 11 (`pll_pix`, `pll_ddr`, `pll_audio`, `pll_up`, `pll_core`, `pll_vid`). Each site was used in a fitted project before;
  this set of six together was not (OPEN).
- `SGB_DE25.sdc` makes the two families exclusive, creates `CLK_VIDEO`'s clock for each, and gives the SDRAM controller's paths their
  real lengths (next section).
- The shell makes its clock groups before `clk_vid_pal` and `clk_vid_ntsc` exist (framework item C20), so `SGB_DE25.sdc` cuts these two from
  the shell's clocks itself. They stay timed against their own `clk_mem` and `clk_sys`. `de25_lw.sdc` groups the core's other clocks. The
  file was read by a mock of the SDC commands only; the first fit's clock-transfer report must confirm it. It does no harm once C20 is in.

## SDRAM

One chip, two readers: the SGB BIOS (bank 0, up to 512 KB, read by the SNES side) and the cartridge (bank 2, up to 8 MB, read by the
Game Boy side). Downloads write through the BIOS port. `de25/rtl/sdram_a5.sv`, in `clk_mem` edges after the `clk_sys` edge M0:

| Edge | DE10 | DE25 |
|---|---|---|
| M1 | request and address taken | - |
| M2 | ACTIVE | request and address taken (2 clocks after they moved) |
| M3 | READ (11.6 ns after ACTIVE) | decision |
| data at the core | after M7, any edge | M13 (first access), M5 (same word again); changes at M1-type edges only |

| Rule | Part wants | Made at 85.9 MHz |
|---|---|---|
| tRCD | 18 ns | 2 clocks, 23.3 ns |
| tRC, tRAS + tRP one bank | 60 ns | 7 clocks, 81.5 ns |
| tRFC | 80 ns | 7 clocks, 81.5 ns |
| tRRD | 12 ns | 3 clocks, 34.9 ns; 7 after a write |
| tRAS | 42 ns | **not met by the commands:** auto-precharge is asked for with READ or WRITE, 23.3 ns after ACTIVE (below) |
| CL2 | 10 ns clock | 11.6 ns |
| Refresh | 7.8 us average | longest gap 7.6 us (SIM), downloads and reset included |
| Start | 200 us, PRECHARGE, 8 REFRESH, LOAD MODE | the same, from `locked` |

**Is the data in time?** The BIOS byte is latched 6 or 8 `clk_sys` after its first strobe, the cartridge byte 4 (fastest Game Boy
clock) or 5 after its own. An access that must wait behind the other reader's is on time because two banks need only 3 clocks between
ACTIVEs, and because the cartridge goes first when both ask at once: it has less time. SIM: 0 wrong bytes for SNES cycles of 6, 8 and mixed,
Game Boy clocks of 4, 5, 7, 9 and the SGB2 pattern, both regions, and `SDRAM_CLK` at 180, 209 and 225 degrees. The plain fix (the DE10
controller with a second tRCD clock) is late in a quarter to a third of the contended reads at the fastest speed.

**Auto-precharge before tRAS.** Every access relies on the part holding its precharge back until tRAS has passed (lockout). The data
sheet does not settle it. The evidence is the SNES port: the same spacing, and it ran clean on the board. The bench counts these
accesses and assumes the lockout.

The mode register, the address mapping and the byte lanes are the DE10's. The command pins power up at 0, which reads as a LOAD MODE
at the first clock edge, 200 us before the real start sequence. The DE10's registers power up the same way.

The capture phase is a model's answer. **The first board build needs a phase sweep, one per region.**

## Block RAM

`de25/rtl/sgb_ram_a5.vhd` has the DE10 entities (`spram`, `dpram`, `dpram_dif`, `dpram_difclk`, `mlab`), `sgb_ram_a5.sv` the inferred
memories behind them. The forms are the SNES port's, plus two new ones.

| Memory | Size | M20K (EST) | Form |
|---|---|---|---|
| SNES work RAM | 128K x 8 | 64 | dual port, one clock |
| SNES video RAM, 2 | 32K x 8 | 32 | dual port |
| SNES sound RAM | 64K x 8 / 32K x 16 | 32 | two byte lanes |
| Cartridge RAM, 2 | 64K x 8 | 64 | dual port; a save reads the old byte while the game writes, as on the DE10 |
| Game Boy video, work, high RAM | 8K, 8K, 128 x 8 | 9 | `sgb_a5_gate` (new) |
| Game Boy OAM, 2 | 128 x 8 | 2 | dual port, old data |
| SGB boot ROM | 256 x 8 / 128 x 16 | 1-2 | `sgb_a5_boot` (new): `.mif` contents, still writable by a download |
| ICD2 tile buffer | 2K x 8 / 1K x 16 | 2 | two byte lanes, old data |
| Savestate program | 4K x 8 | 2 | `.mif` |
| PPU, DSP, MSU FIFO, video mixer | small | 26 | SNES's |

**The gated clocks.** The DE10 clocks the CPU side of three Game Boy RAMs with `clk_sys & ce`, and their other side with `clk_sys`.
Agilex 5 has no RAM with two writing ports on two clocks. The new form reads on every `clk_sys`, writes only at `ce`, and shows a written
byte at once. SIM (`tb/de25/sgb_gb.sh`): a whole Game Boy with true gated RAMs beside the DE25's, 12 frames at each of three speeds with
video, sound, OAM DMA and interrupts: no output differs on any `clk_sys`, and no byte differs at any `ce`. Between two `ce` the bytes do differ, and
nothing takes them there. One assumption stays (OPEN): that Quartus 17's "gated clock conversion" left those RAM clocks gated. The
bench's `enable_only` arm is the other reading, and it breaks the picture; a Quartus 17 map report would settle it.

## Lanes

| Function | Lane |
|---|---|
| BIOS, cartridge, boot ROM, cheats, MSU audio downloads | OCRAM link frames, gap 6: the core has no `ioctl_wait`, and a write behind a refresh ends 4 `clk_sys` after its strobe |
| OSD | OCRAM |
| Pads 1-5 | LW window |
| Battery save and RTC, mouse, status, clock, gamma, MSU control | serial link, as on the DE10 |
| Savestates | HPS DDR, `0x3F80_0000`, where the host reads them |
| MSU-1 data | HPS DDR at the address the host sends |

- `sd_lba` and the direction hold from request to acknowledge (READ), as framework item C15 asks. Saves could move to an OCRAM mount slot later; the
  lines are in the qsf, commented out.

## DDR

The HPS DDR's reads take 2.4 to 2.7 times the DE10's, and the scaler is served first: waits of 3.4 us and once 28.5 us were measured on
this port, on the scaler's side. The core's own longest wait is not measured. Who can wait:

| Client | Waits? |
|---|---|
| Savestate, Game Boy half, both ways | yes, for each word |
| Savestate load, SNES half | only for the first word; then a DMA takes 8 bytes every 3 us |
| Savestate save, SNES half | no; the handler writes 8 bytes every 3 us or slower |
| MSU-1 data | for a seek; then a DMA as above |

`rtl/ddram.sv` reads one word ahead, and it drops a save's word if the port is busy, or still reading MSU data, for more than 46 ns: the
write strobe `ddr_we` lasts one `clk_sys` and is looked at only when the port is free. Either fault puts wrong bytes in memory without
an error. `de25/rtl/ddram_a5.sv` takes its place:

- Each read stream has 32 words of read-ahead, refilled in bursts of 8, so at least 24 words (71 us) are in hand when a refill starts. A savestate load
  answers its first request when 24 words are there; an MSU seek answers at its first word. A repeated or other address reads the DDR again.
- A write is taken at the first edge after its request, into a queue of 16 (about 48 us of a save). A read waits for the queue to empty.
- SIM (`tb/de25/sgb_ddram.sh`): three rounds of save, load and MSU data with every 40th access at 28.5 us and at 60 us: 0 wrong bytes. The DE10's
  text passes with short waits only; at 28.5 us it gets 1,614 bytes of 12,288 wrong in the saves alone.
- Where the MSU data jumps over the framebuffer (`0x2200_0000`) a new stream starts, with one plain read's wait, as on the DE10.

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO` | the board, its link, picture and sound |
| `MISTER_LW_PAD` | pads without the serial link's delay |
| `MISTER_DE25_SI5332` | trims V16 for the HDMI pixel clock only |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=6` | OSD rows and downloads |
| `MISTER_DE25_UP` | the PAL cascade |

Not set: `MISTER_SMALL_VBUF` (the one macro `SGB.qsf` sets; only the DE10's `sys_top.v` reads it), `MISTER_DE25_DDRAM2` (nothing needs it), `MISTER_LW_EVT` (no host serves it), `MISTER_LW_OSD`, the save slots, `MISTER_DUAL_SDRAM`.
`SGB.qsf`'s one SDC file is ported (`de25/sdc_disposition`). Its 23 ns limits are not carried: they were loose for paths of one clock.

## What Quartus Prime Pro would have refused

- `SGB.sv` used 126 nets before declaring them, and 18 other files 91 more. The declarations are moved up under the macro.
- Nets assigned in `always` blocks: `SGB.sv`, `cheatcodes.sv`, `megaswizzle.sv`, `savestates_gb.sv`, `MSU.sv`. Initial values inside `always` blocks.
- `CPU.vhd` (a `case` without `others`) and `gbc_snd.vhd` (`'high` of an integer) have DE25 copies that differ in that one line each.
- The mappers' internal tri-state buses with pull-ups (`tri0`, `tri1`) stay as they are: the NES port was built with the same style. The Game Boy
  port made them OR and AND; its change (`rtl/mappers/mapper_bus.vh` there) fits here too if the synthesis report shows a problem.
- The extra sprites' bus had no pulls, so the NES port says nothing about it. It is an OR under the macro, the Game Boy port's text (`tb/de25/sgb_spr.sh`).
- `gb_savestates.vhd`, `gb_statemanager.vhd` and `GB/savestate_ui.sv` are not listed: nothing uses them.

## Size

No fit report of this core exists for either board, so this is EST, from the SNES port's fit (45,646 ALMs, 290 M20K, 49 DSP).

| | Estimate | Chip | |
|---|---|---|---|
| ALMs | 33,000 to 35,500 | 46,800 | shell 12,900, SNES 8,900, shared 4,700, and 6,500 to 9,000 for the Game Boy side, which is a guess |
| M20K | about 296 | 358 | 235 in the core, 61 in the shell |
| DSP | about 45 | 188 | |
| IOPLL | 6 | 11 | |

The DDR port's queues add about 14 MLABs and some logic, 300 to 400 ALMs (EST), inside the range above.

## Checks

All need only the free tools (Icarus, Verilator, slang, GHDL) and take `DE25_TB_OUT` for their output.

| Check | Result |
|---|---|
| `de25/tools/port-check.py --pre SGB_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict` | PASS; 30 notes, all in the framework's files or for after the fit |
| `tb/de25/static.sh` | PASS |
| `tb/de25/sgb_de10_same.sh` | passed: with the macro off, the core's text is upstream's |
| `tb/de25/sgb_elab.sh` (`de25_top` with this core's macros, the VHDL as GHDL netlists) | slang and Verilator: 0 errors. slang without its relaxed declaration order finds errors of that kind only in `sys/` and in files equal to the SNES port's, which Quartus Pro has built |
| `tb/de25/sgb_sdram.sh` (controller, strict chip model, beside the DE10 text) | passed; 0 wrong bytes, 0 chip rules broken; 10 planted faults caught |
| `tb/de25/sgb_clksw.sh` (region switch, 4 PLL phases, 12 switches each) | passed; 5 planted faults caught |
| `tb/de25/sgb_ram.sh` (RAM forms, every shape, boot ROM download) | passed; 4 planted faults caught |
| `tb/de25/sgb_gb.sh` (Game Boy with gated RAMs beside the DE25's) | passed; 2 planted faults caught |
| `tb/de25/sgb_ddram.sh` (savestates and MSU-1 data on a DDR port with long waits) | passed; 0 wrong bytes, the DE10's text fails; 4 planted faults caught |
| `tb/de25/sgb_spr.sh` (extra sprites' bus beside the DE10 text) | passed; 2 planted faults caught |
| `tb/de25/sgb_emu.sh` (all of `SGB.sv`: downloads, both CPUs, DMA, HDMA, three speeds, a PAL switch in play) | passed; about 17,000 BIOS and 12,000 cartridge bytes a run, none wrong; 2 planted faults caught |
| Quartus synthesis, fit, timing | **not run** |
| Board | **not run** |
| A real BIOS or game, a savestate of the running core, battery saves and cheats in simulation | **not run** |

## Risks

1. **The clock tree was never fitted**: three selectors per region, their skew, and `CLK_VIDEO` as a register's output. Timing between `clk_sys`,
   `clk_mem` and `CLK_VIDEO` depends on it. A small Quartus probe of `de25/rtl/pll.sv` would tell early.
2. The SDRAM controller is new. Its phase on the real part is unknown. `clk_mem` and `SDRAM_CLK` also pass a selector each, and nothing bounds the
   difference of the two paths, so the phase at the pin can move between fits and between regions: a sweep holds for its own build only.
   After each fit, write both insertion delays, for both regions, beside the sweep's result. More than 300 ps between fits: fix the
   selectors' places or bound the skew. The nominal window is wide (about 4.1 to 10.3 ns), so this is about repeatability.
3. The cartridge's return path (SDRAM, mapper, cheats, T80) has three `clk_mem`, 34.9 ns. It may be the slowest path of the fit.
4. The Game Boy half of the size estimate.
5. The gated-clock assumption in "Block RAM".
6. The address the host sends for MSU-1 data (below).
7. Auto-precharge before tRAS relies on the part's lockout ("SDRAM").
8. `ddram_a5.sv` is new and has run in simulation only.

## Framework requests

- C20: group clocks that a core's SDC creates (`clk_vid_pal`, `clk_vid_ntsc`). Not a blocker here: `SGB_DE25.sdc` does it for these two.
- A clock selector whose output can be parked, for cores with a region switch, in place of this core's `sgb_clksel`.
- `tb/de25`'s PLL stand-ins with a guard interval and any number of outputs.
- For the host program: another base for MSU-1 data. The DE10's (`0x2060_0000`) lies in Linux's framebuffer on this board; the
  SNES port has the same open item.
- C7, C21 and C22 do not touch this core.

## Upstream bugs

For upstream, not sent.

1. **OAM DMA from cartridge ROM copies one byte 160 times.** The Game Boy holds the read strobe for the whole DMA and steps the
   address, but `rtl/sdram.sv` starts a read only when the strobe rises. SIM of the controller: 1,266 of 1,280 bytes wrong. Games that
   copy from RAM, nearly all, are not affected. The DE25 controller takes a new address under a held strobe as a request, so it is fixed here.
2. `rtl/sdram.sv` leaves one clock (11.6 ns) for tRCD. The DE10's SDRAM modules accept it, outside their data sheet.
3. No refresh during a download, so a long cartridge load leaves the BIOS unrefreshed.
4. `last_a[1]` survives a new cartridge load: the first read of the new game can return the old word at the same address.
5. A savestate can lose or mix data without an error when the DDR is slow: `savestates.sv` holds `ddr_we` for one `clk_sys`, so `ddram.sv` takes the
   request as a read if it was busy then, and a load reads only one word ahead. SIM; the SNES core has the same handler and `ddram.sv` text.
6. `CPU.vhd` has a `case` without `others`, and `gbc_snd.vhd` uses `'high` on an integer signal, which is not VHDL.

## Board test plan

0. Before the board: in the timing report, no clock transfer between `CLK_VIDEO` and a shell clock is timed, and the insertion delays of `clk_mem` and
   `SDRAM_CLK` are written down for both regions.
1. Phase sweep of `SDRAM_CLK`: 180, 195, 209 and 225 degrees, for NTSC and PAL, with a BIOS and a large cartridge running.
2. Boot the SGB and SGB2 BIOS, no cartridge, then with one. Borders and palettes: Donkey Kong '94, Pokemon Yellow. SNES code from the cartridge: Space Invaders.
3. "SGB Speed" at SGB1, SGB2 and SNES, 10 minutes each, music on.
4. "Video Region" to PAL and back in play, 20 times: the game goes on, the picture returns, no crash.
5. A battery save and reload, then an MBC3 clock game (Pokemon Gold) across a power cycle.
6. Savestates: save, load, load after another game, 20 times at 1080p output. Save, load and save again in one still scene: the two state files must
   agree in work, video and sound RAM.
7. A game that copies OAM from ROM, and one 8 MB cartridge followed by a BIOS reset.
8. An MSU-1 title with music and data. Cheats. Mouse. Two to four pads (multitap).
9. One hour of play for temperature, with the menu opened now and then.

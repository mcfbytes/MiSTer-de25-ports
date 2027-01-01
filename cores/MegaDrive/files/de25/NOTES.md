# Mega Drive on the DE25-Nano: port notes

First Quartus build (2026-12-25, text of 78a6c63): 37,119 ALMs (79 %), 263 M20K, 57 DSP. Timing met: worst setup
+0.197 ns on `hdmi_tx_clk`, worst hold 0.000 ns. Core clocks: +1.158 ns or better on the NTSC PLL, +1.215 ns or better on the PAL PLL.

The framework is now Template_MiSTer `de25-framework-next` 206dc07 plus the `OSD_STATUS` commit. The text below was written
before that import and this build: its sizes are estimates, and what it says 152b982 lacks or gets wrong is from before the import.

Status: ported, checked in simulation and by elaboration. **Built with Quartus. Run on a board as `de25-megadrive-20261226`: starts, with sound and controls.** Every fit,
timing and size figure below is an estimate.

- Upstream: MiSTer-devel/MegaDrive_MiSTer `c6efd16`. Framework: Template_MiSTer `de25-framework-ddr` 152b982, copied
  unchanged in one commit.
- Build files: `MegaDrive_DE25.qsf`, `MegaDrive_DE25.sdc`, `de25/files_de25.qip`, `de25/core_up`, `de25/vid_mhz`,
  `de25/ip_core/md_clkmux.ip`.
- DE10 revision: `MegaDrive.qsf` (`de25/de10_revision`). Its three macros are set here too, and its one constraint file is
  carried over (`MegaDrive.sdc` as `MegaDrive_DE25.sdc`).
- Every change to a core file is under `MISTER_DE25`. `tb/de25/md_de10_same.sh` shows that the DE10 text is upstream's.

## What is different on this board

| Part | DE10-Nano | DE25-Nano |
|---|---|---|
| Clocks | one PLL, retuned for PAL | two fixed PLLs and three selectors (`de25/rtl/pll.sv`) |
| `CLK_VIDEO` | a third PLL output | the same net as `clk_sys` |
| SDRAM | `rtl/sdram.sv`, CAS latency 2 | `de25/rtl/sdram_a5.sv`, CAS latency 3, same data clock |
| RAMs | `rtl/bram.vhd`, `rtl/SVP/mlab.vhd` | `de25/rtl/md_ram_a5.sv`, `md_ram_a5.vhd` |
| SNAC | on the user port | not offered: this board has no user port. The OSD line is hidden |

The `UART31250,MIDI` menu entry is gone too. The core drives nothing on those lines, and the board has none.

Nothing else is left out. Mappers, EEPROMs, the SVP, the SMS mode with its FM chip, MD+, light guns, the multitaps,
cheats, the filters and the borders are all in. Light guns use the pads and the picture only, so they do not need the
user port.

## Macros

| Macro | Why |
|---|---|
| `MISTER_LW`, `MISTER_LW_PAD` | the HPS link; pads by the fast path |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the shell's HDMI path, and the trimmed input clock for the HDMI pixel clock only |
| `MISTER_DE25_UP` | the shell's `pll_up`, which feeds the PAL PLL from the fixed 50 MHz |
| `MISTER_OCRAM`, `_OSD`, `_FIO` | OSD and downloads through on-chip RAM |
| `MISTER_OCRAM_FIO_GAP=6` | 4 passes too (`tb/de25/md_fio.sh`). 6 costs nothing, because the SDRAM write is the slower part |
| `M68K_CHEAT`, `Z80_CHEAT`, `EXT_CLOCKS` | the DE10 project sets them; `md_board` loses ports without them |

Saves stay on the HPS link, as in the NES and SNES ports. `VRAM_128K` stays off, as on the DE10.

## Clocks

| Clock | Use | NTSC | Error to the DE10 | PAL | Error to the DE10 |
|---|---|---|---|---|---|
| `clk_53m` | `clk_sys`, `CLK_VIDEO` | 53.693182 MHz | +0.13 ppm | 53.203416 MHz | -0.15 ppm |
| `clk_107m` | the machine, the SDRAM controller | 107.386364 MHz | +0.13 ppm | 106.406832 MHz | -0.15 ppm |
| `clk_ph` | the SDRAM chip | 107.386364 MHz, 6200 ps | | 106.406832 MHz, 6200 ps | |

- NTSC is `de25_pll_vid` from `de25/vid_mhz`. PAL is `de25_pll_core` from `de25/core_up`. Both start from the fixed 50 MHz
  oscillator. No core clock depends on the input that is trimmed for HDMI.
- The selectors have no clock enable. In the Minimig port every form with an enable failed to find a place on this chip.
- The PLL places are the Minimig port's for a build without the fabric memory. `pll_audio` has to stay at `IOPLL_X63_Y0_N0`:
  its reference starts at the release here, and the PLLs at the other kind of place do not lock on such a reference.
- `clk_sys` rises with `clk_107m` in both families. At a switch the old `clk_sys` may give one more edge than the old
  `clk_107m`. Nothing is moving then.

### Region switch

The DE10 rewrites its PLL while the machine runs. Here `de25/rtl/pll.sv` changes the selectors, which is glitch-free but stops
the clocks for a few cycles. The controller and the machine are brought to rest first:

1. `hold` goes up. `MegaDrive.sv` treats it as "Pause When OSD is Open": the Z80 gives up its bus, then the 68000.
2. `md_hold.sv` reports `stopped` after 1023 clocks without a cartridge cycle.
3. `quiesce` goes up. The SDRAM controller closes its banks and takes no request (`parked`).
4. The selectors change. The controller makes up 8 refreshes and serves what waited (the SVP, a download).
5. `hold` falls.

The switch itself takes about 17 us in the bench. Before it, the machine has to give up its bus, and a running DMA is
finished first: 0.2 ms on average and 0.7 ms at most with the DMA-heavy program of `md_machine.sh`. The machine is not
reset and the sound is not muted. The PAL input of the machine changes at once, as on the DE10. A machine that never stops (reset held by the user) is switched
after 84 ms all the same. While the machine is in reset, the reset does not end inside a switch.

## SDRAM

The board's chip needs 10 ns per clock at CAS latency 2, so 107 MHz needs CAS latency 3. The DE10's controller spends one
clock between taking a request and ACTIVE. This one gives ACTIVE on the clock it takes the request, and that pays for the
longer latency. Clocks after the request is taken:

| Clock | 0 | 2 | 5 | 6 | 7 |
|---|---|---|---|---|---|
| | ACTIVE | READ or WRITE | PRECHARGE | data and ack | next request |

- With the SVP idle, data and ack come on the DE10's clock whenever no refresh is in the way (all but 7 to 13 of 8,000 accesses in the bench).
- With the SVP fetching, the two controllers' slots drift apart. In one run of `md_sdram.sh`, 4,860 of 8,000 cartridge accesses came on the
  same clock, 1,457 later (by up to 7 clocks) and 1,683 earlier (by up to 8). The latest is still 15 clocks against 20. So Virtua Racing is not
  clock for clock the same as on the DE10, whose own answers move with the SVP's traffic too. Step 4 of the test plan looks at this.
- A refresh takes 9 clocks here and 7 on the DE10, because this chip needs 80 ns. It is made right after a cartridge access
  when 640 clocks have passed, and is forced at 812. A waiting cartridge access goes before a forced refresh. So a cartridge access
  is acknowledged at most 15 clocks after its request. With the SVP running, the DE10's own worst is 20.
- 16 clocks is the latest ack at which the VDP's DMA was shown to do exactly the same as with no delay
  (`tb/de25/md_machine.sh`). The 68000 and the Z80 allow more.
- The SVP's program fetches must not be slower than on the DE10, since the SVP waits for each one. `md_sdram.sh` runs the
  same fetch loop on both controllers and fails if this one makes fewer fetches. In its four runs it made 0.01 to 0.06 % more.
- The power-up sequence is the chip's: 200 us, PRECHARGE ALL, 8 refreshes, MODE REGISTER. The DE10's makes no refresh.
- The chip clock is 6200 ps (240 degrees) behind the controller's. The bench passes at these phases (steps of 500 ps, the same for
  NTSC and PAL). The first row is what the Minimig port's fit reported for these pins; 6.2 ns is its middle.

  | Command after clock, clock out plus data in | Phases that pass |
  |---|---|
  | 0 and 2.4 ns | 4.5 to 8.0 ns |
  | 0 and 3.0 ns | 4.0 to 8.0 ns |
  | 1.2 and 4.0 ns | 3.0 to 8.5 ns |
  | 2.3 and 6.5 ns | 4.0 to 6.5 ns |

  180 degrees is at the early edge. The Mega CD and 32X ports start at 5300 ps. **The phase has to be checked on a board, for NTSC and for PAL.**
- The pad registers have no clock enable. In the Minimig port one with an enable could not be placed in the I/O cell.

The core uses one of the two chips, as on the DE10 with a 64 MB module or less. `DDRAM2` is not used.

## RAMs

| RAM | Shape | Form | M20K |
|---|---|---|---|
| VRAM | 8 of 256 x 256, 32 byte enables | `altera_syncram`, one port | 56-64 |
| 68000 RAM | 32K x 16 | two byte lanes, two ports | 32 |
| Cartridge RAM, EEPROM, SVP DRAM | 128K x 8 and 64K x 16 | two byte lanes, two ports | 64 |
| SMS boot ROM | 16K x 8 | `$readmemh` of `de25/rtl/mboot.hex` | 8 |
| Z80 RAM | 8K x 8 | two ports | 4 |
| 68000 microcode | 64 and 256 x 272 | upstream's, `M20K` | 14 |
| TMSS ROM, SVP program RAM, MD+ FIFO | 1K x 16, 1K x 16, 256 x 32 | | 3 |
| SVP pointer RAMs | 2 of 256 x 16 | MLAB, read without a clock | 0 |

- The DE10's RAMs show a port its own new data in the clock of a write. An M20K does not, so the forms add it in logic.
- The VRAM is the exception: 2048 bits of bypass would cost about 1,000 ALMs. `vram.v` forwards the one byte that was written.
  The row copy to the serial port never follows a write directly (`md_machine.sh` counts it).
- The SMS boot ROM is not loaded with `ram_init_file`: an array that nothing drives may bring Warning 16788, which stops `build.sh`, and it is not shown that
  Pro loads the file then. `mboot.hex` holds the bytes of `rtl/mboot.mif`; `md_ram.sh` compares all 16,384.
  After the first synthesis, look for this ROM and its init file in the RAM summary.
- `tb/de25/md_ram.sh` compares each form with the DE10's behaviour, also with the M20K's own answer taken as undefined.

## Changes for Quartus Prime Pro

- Names used before their declaration: declarations moved up by `de25/tools/fwdref_fix.py`.
- Initial values inside `always` blocks: moved out. Quartus Prime Pro would load them on every clock.
- Nets driven from `always` blocks: made variables.
- `ym_lib.v`: two shift cells of length 1 selected bits `[-1:0]`. The same bits are written without the select.
- `pad_io`, `md_board`: inputs that upstream leaves open are tied to 0.
- VM2413: `controller.vhd`, `envelopegenerator.vhd`, `voicememory.vhd`, `voicerom.vhd` are copies in `de25/rtl/vm2413`. They add `when others`
  and take the array range from the type's name. VHDL has no `ifdef`, so upstream's files are not touched.

## Size

| | ALMs | M20K | DSP | PLLs |
|---|---|---|---|---|
| Chip | 46,800 | 358 | 188 | 11 |
| This port, planning figure | 40,000-43,000 (85-92 %) | 250-270 | about 50 | 6 |

No fit report of the DE10 build was found. The ALM figure has two sources, and neither is a fit of this design:

- Another public port of this core to the same board (NTSC only, its own shell) was reported by its author with 39,629 ALMs, 252 M20K
  and 50 DSP.
- yosys maps the core (`emu`, memories and multipliers left out) to 43,348 LUTs of up to 6 inputs and 26,470 registers: the machine
  18,732 LUTs, the cartridge with the SVP and the FM chip 9,270. At 1.5 to 2 LUTs an ALM that is 22,000-29,000 ALMs. The shell takes 11,700-13,200 in the
  fitted ports. Together 34,000-42,000.

The block RAM count was also made from the table above: 181-189 for the core, the rest for the video scaler, the line buffers and the shell.

If it does not fit or misses timing: put `CONF_STR` in block RAM, then drop the adaptive scaler
(`MISTER_DISABLE_ADAPTIVE`). Both are shell options. No part of the core may go.

## Checks

| Check | What it shows |
|---|---|
| `de25/tools/port-check.py --pre MegaDrive_DE25`, `de25/tools/lint-a5.sh --strict`, `tb/de25/static.sh` | the framework's own checks |
| `tb/de25/md_de10_same.sh` | the DE10 text is upstream's |
| `tb/de25/md_elab.sh` | the whole design elaborates from `de25_top` with this project's macros and file lists; no undriven net and no second driver in the core |
| `tb/de25/md_sdram.sh` | the SDRAM controller against a strict chip model, in lockstep with upstream's |
| `tb/de25/md_clksw.sh` | the region switch under traffic |
| `tb/de25/md_machine.sh` | the real machine: RAM forms, late data, the hold |
| `tb/de25/md_ram.sh`, `tb/de25/md_fio.sh` | the RAM forms; downloads at the player's pace |

The benches need `verilator`, `iverilog`, `ghdl` and `yosys` with its slang plugin. Each also plants faults and fails if one is not
caught, except `md_machine.sh`, which has a control with data at 24 clocks instead.
In a copy without upstream's history, set `MD_BASE=HEAD` for `md_sdram.sh` and `md_machine.sh`: `rtl/sdram.sv` is unchanged, and `md_de10_same.sh`
proves the rest of the DE10 text.

Results on the present files, 2026-12-24:

| Check | Result |
|---|---|
| `port-check.py --pre MegaDrive_DE25` | passed, 0 findings. The new version of the tool, from the framework's branch with the fixes, passes too: the three DE10 macros are set |
| `lint-a5.sh --strict --allow-missing` | **1 error, the framework's `sys/video_cleaner.sv`** (request 1). With the corrected framework files in a scratch copy: PASS |
| `static.sh` | PASS, 12,632 checks, after `de25/tools/fetch-baseline.sh`; 10,712 without the baseline (it is not in git) |
| `md_de10_same.sh` | PASSED, 54 checks, no exception |
| `fwdref_scan.py` over the core's 47 Verilog files | no late declaration |
| `md_elab.sh` (GHDL, Verilator, yosys, whole `de25_top`) | PASS; 2 planted faults seen |
| `md_sdram.sh` | PASSED, 8 runs, 16 planted faults caught |
| `md_sdram.sh sweep` | see "SDRAM" |
| `md_clksw.sh` | PASSED, 4 runs, 7 planted faults caught |
| `md_machine.sh` | PASSED: the same writes at the same clocks as the DE10 text with data at 9, at 18 and in between; a control at 24 differs; 150 holds lose nothing |
| `md_ram.sh` | PASSED, 8 planted faults caught |
| `md_fio.sh` | PASSED, 8 runs, 1 planted fault caught |
| `make-ip.sh` with a stand-in for `ip-deploy` | the counters of `de25/core_up`, the frequencies and phases of `de25/vid_mhz` |
| Quartus: synthesis, fit, timing | not run |
| SMS mode, the SVP or a game in a simulation of the whole core | not run |
| A board | not run |

## Risks

1. **Timing at 107 MHz.** ACTIVE's address goes through the three-way request mux in one clock. No clock can be added
   there: the SVP would slow down. The DE10 build was tight too.
2. **Size.** 85-92 % of the ALMs is an estimate. Above about 45,000 the fit may fail.
3. **SDRAM phase.** 6200 ps comes from another core's pin delays and a chip model. NTSC and PAL need their own check.
4. **Clock placement.** Three selectors were placed in the Minimig port, with the fabric memory and so with other places for two
   PLLs. This mix of places has not been fitted.
5. **Hold between `clk_sys` and `clk_107m`.** They pass through separate selectors. The Minimig port's fit met hold there with 0.000 ns
   to spare. Read both regions in the first timing report.
6. **Region switch.** The selector was simulated as a model of Intel's generated one, not as the generated RTL.
7. **MD+ sound** reads the HPS memory, which is slower on this board. The FIFO holds 2.9 ms at its refill mark, so this should not be heard.

## Framework requests

1. **Needs framework fix C7 before the build:** `sys/video_cleaner.sv`. As it is at 152b982, Quartus Prime Pro would load
   the counters of `s_fix` on every clock, and the sync polarity would never be found. The core uses the shared file and has no
   copy of its own. Until the framework is updated `lint-a5.sh --strict` stops on it, and so does the build.
2. A shared block for "two fixed PLLs, three selectors, hold and switch". Minimig, this core and its relatives each have their own.
3. `fwdref_fix.py` and `fwdref_scan.py` are not in the framework. The copies here also keep CRLF line ends.

What else is being fixed there, and what it means here:

| Fix | This core |
|---|---|
| Build script and `port-check` (timing verdict, constraints, DE10 macros) | wanted before the first build. `de25/de10_revision` is there for the new `port-check` |
| C13, `ddr_ll` BUSY | does not matter: one reader of single words on the normal port |
| C15, the block number must hold from request to ack | it holds: `sd_lba` moves only after the ack falls |
| C20, clock groups last | does not matter: the core's constraints create no clock |
| C22, ADC | does not matter: the core has no tape or audio input |

## Upstream bugs

Nothing was reported upstream. These are for a later decision.

1. `rtl/mdp_audio.sv`: `DDRAM_RD` is up for one clock after `DDRAM_BUSY` was seen low. If BUSY rises in that clock, the read is lost
   and the state machine waits for data for ever: MD+ music stops until the next track. Found by reading, not
   reproduced. Fixed here under the macro: the request stays up until it is taken.
2. `rtl/sdram.sv`: the start-up sequence makes no AUTO REFRESH. SDRAM data sheets ask for at least two before the mode register is set.
3. `rtl/sdram.sv`: with no traffic the refresh interval is 850 clocks, 7.92 us. 8,192 rows in 64 ms need 7.81 us.
4. `rtl/multitap_sms.sv`, `video_cond.sv` and others use names before they are declared. Quartus 17 accepts it.

## Board test plan

First boot, NTSC, with no ROM: the picture is up, the OSD opens, F1, F2 and F3 change the region.

| Step | Program | What to look for |
|---|---|---|
| 1 | Sonic the Hedgehog (JP or US) | boots, scrolls, no wrong tiles for 15 minutes |
| 2 | the same, Region in the OSD to EU and back while it plays, 50 times (F1 to F3 reset the game, as on the DE10) | the speed and pitch change, the game goes on, no garbage |
| 3 | SDRAM phase sweep, NTSC and PAL | the middle of the good window; put it in `de25/vid_mhz` and `de25/core_up` |
| 4 | Virtua Racing (US and EU) | the SVP: no broken polygons through a full race; compare the demo's length with a DE10 |
| 5 | Sonic 3 (save RAM), NBA Jam and Micro Machines 2 (EEPROM) | save, power off, load |
| 6 | Pier Solar, Super Street Fighter II, Ultimate Mortal Kombat 3 | mappers above 4 MB; Pier Solar's save |
| 7 | Overdrive 2, Titan's Overdrive, the 240p test suite | exact timing of the VDP and DMA |
| 8 | Sonic 2, two players | interlace on HDMI and with the scandoubler |
| 9 | a Master System game with FM sound; an SMS game with a save | SMS mode, VM2413 |
| 10 | Lethal Enforcers (Justifier), Body Count (Menacer), with mouse and with stick | light guns |
| 11 | a 4-player game with Team Player, one with 4-way, a J-Cart game | multitaps |
| 12 | an MD+ game | CD sound for a whole track, then track change, pause and fade |
| 13 | cheats on an MD and an SMS game; TMSS on | cheats, `boot.rom` |
| 14 | Pause When OSD is Open during a DMA-heavy scene | stops and goes on |

Compare 1, 4 and 7 side by side with a DE10-Nano.

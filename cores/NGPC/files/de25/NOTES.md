# Neo Geo Pocket (Color) on the DE25-Nano: port notes

**Status, 2026-12-29: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano (starts, sound, controls).** Size: 39,548 / 46,800 ( 85 % ) ALMs, 251 / 358 ( 70 % )
M20K blocks. The framework is Template_MiSTer 424dffe.
Everything below was written before the first build. Where it says "not built", "not run on a board" or "152b982", it describes that time.

Before the first build, 2026-12-24: Status: ported, elaborated and simulated in parts; **not built, not run on a board**. No Quartus run has been made on this branch. The
elaboration and the benches under "Checks" have run and pass; nothing has run the console as a whole. "Owed before the first build"
lists what that leaves open. The framework is the Template's `de25-framework` branch at 152b982, in one commit of its own. The base is
upstream's 238299f.

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file only the DE25
build lists. The framework import also moves `sys/` from the Template's b4726d2 to its current base; the core had no edit there.

Marks: COMPUTED, EST (estimate), BOARD (measured on a board by another port).

## Clocks

| Output | Use | Wanted | Made | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: the console, `CLK_VIDEO`, `DDRAM_CLK` | 49.152 MHz | 49.152 MHz | 0 ppm |
| `outclk_1` | `clk_ram`: SDRAM controller | 98.304 MHz | 98.304 MHz | 0 ppm |
| `outclk_2` | `SDRAM_CLK` | `clk_ram` inverted at the pin | 98.304 MHz at 5086 ps (180 degrees) | 0 ppm |

- `de25/core_up`: `pll_up` makes 50 x 64 / 125 = 25.6 MHz (VCO 3200), the core's PLL x 96 = 2457.6 MHz, divided by 50, 25 and 25.
- **Why a cascade.** One PLL on 50 MHz comes no closer than 49.147727 MHz, -86.9 ppm, or 7.5 s a day on the console's clock. That is
  the fallback (one PLL, `de25/core_mhz`). If ipgen refuses `pll_up`'s VCO at the 3200 MHz limit: M 256, N 5, C 100 is also exact.
- Both references are the board's fixed 50 MHz clock at BF23. No core clock takes the trimmable V16 input.
- Every console clock (6.144 MHz, 3.072 MHz, 32.768 kHz, the CPU's gears) is an enable of `clk_sys`, so there is nothing to retune.
- `clk_sys` and `clk_ram` are crossed with no synchroniser on the response side (`rtl/Mem/cart_sdram.sv`). They come from one VCO and
  must stay related in the SDC.
- `pll_locked` passes two flops on `clk_sys` before `hard_reset` and `base_reset`.
- PLLs: 5 of 11. `pll_audio` N0, `pll_up` N84 and the core's N91 in bank 2A are the layout MemTest was fitted with, `pll_pix` its own
  HVIO site, `pll_ddr` NES's site away from the SDRAM pads. This exact set of five has not been fitted together.

## Macros

| Macro | Why |
|---|---|
| `SYNTHESIS`, `TV80_REFRESH`, `NGPC_DOT_BURST`, `NGPC_BURST_START=60` | `files.qip` sets them for the DE10; the last two choose the released scan-out timing |
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link, picture and sound, and the V16 trim for the HDMI clock only |
| `MISTER_LW_PAD` | pads |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=5` | OSD image and downloads; the gap is explained under "Host links" |
| `MISTER_DE25_UP` | the cascade |

Not set: `MISTER_DE25_DDRAM2` and `ddr_ll` (no DDR read while a game runs), the sector and mount slots (saves start on the serial
link), `MISTER_LW_EVT` (no host serves it, 125 to 183 ALMs) and `MISTER_OCRAM_EVT`, `MISTER_DUAL_SDRAM`.

The DE10 revision is `NGPC` (`NGPC.qsf`). It sets no macro and lists no SDC of its own: its four active macros and two SDC files come from
`files.qip`. All four macros are carried; `de25/sdc_disposition` has the SDC files.

## Memory plan

### SDRAM: the cartridge (4 MB)

98.304 MHz, CL2, burst 1, 16-bit words, auto precharge on every access. Clocks counted by hand from the command registers; the
chip figures are those the other ports recorded for the IS42VM16320G, the slowest of them where they differ.

| Rule | Asks | DE10 text gives | Here |
|---|---|---|---|
| tRCD | 18 ns | 3 clocks, 30.5 | READ 4 clocks, 40.7; WRITE 3, 30.5 |
| tRAS before a READ's own precharge | 42 (48) | 4 clocks, **40.7** | 5 clocks, 50.9 |
| tRAS before a WRITE's own precharge | 42 (48) | 5 clocks, 50.9 | the same |
| tRC | 60 (66) | 8 after a WRITE, 9 after a READ: 81.4, 91.6 | 8 and 10: 81.4, 101.7 |
| tWR + tRP | 33 | WRITE to ACTIVE 5 clocks, 50.9 | the same |
| tRFC at start-up | 80 | 7 clocks, **71.2** | 8 clocks, 81.4 |
| tRFC in play | 80 | 8 clocks, 81.4 | 9 clocks, 91.6 |
| tMRD | 2 clocks | 2 | the same |
| Refresh | 7.8 us | a debt counter, 7.8 us | the same |

What differs under `MISTER_DE25` (`rtl/Mem/sdram.sv`):

1. **`SDRAM_CLK`** is the PLL's third output through `de25_sdram_clk`, in place of `altddio_out`.
2. **Read capture.** `altddio_in` took the word on the falling clock edge at 3.5 clocks after READ. Here the register in the I/O cell
   takes it at 3 clocks and a second register follows, so the state machine finds the word at the same edge 5 as on the DE10.
3. **tRFC 80 ns**, one parameter.
4. **A READ waits for the fourth clock after ACTIVE** (tRAS). It costs 10 ns.
5. **DQ data and enable registers load on every clock**, from the state, with the values the DE10 text gives them. A clock enable on
   the data register stopped Minimig's fit in periphery placement.
6. **No asynchronous reset on the controller.** Upstream asks for one because of a Cyclone V packing rule. No controller fitted on
   this board has one on its pin registers, so `reset` is registered and used synchronously. CKE is low at power-up, so the chip
   ignores the command pins until then.

**Phase.** 5086 ps (180 degrees), not measured with this controller. PSX samples at the same 3 clocks, at 101.6 MHz, CL2 and 180
degrees, and is clean on the board (BOARD). COMPUTED: with tAC 8 ns and tOH 2.5 ns the register at 3 clocks takes the right word if
the way out and back is between 2.6 and 7.3 ns. NES also samples at 3 clocks, at 5820 ps of 11.64 ns. A sweep of 4000 to 7000 ps is owed.

**Simulated** (`tb/de25/ngpc_sdram.sh`): in 60,000 accesses with a way out and back of 3, 5 and 7 ns the chip model reports no broken rule,
every word is right, the longest refresh gap is 7.9 us, and a CPU read is answered 8 to 12 `clk_sys` after the request.

**The CPU does not see the two extra clocks.** At top gear the CPU takes a cartridge byte 32 `clk_sys` after it starts the cycle, and
the byte is there after 16. A refresh and another port's access just ahead can take about 10 more, so EST 6 `clk_sys` remain. The
answer is looked at only on the CPU's enable. The erase fill is paced by its own counter (75 `clk_sys` a word), and a flash program
takes a real part 10 to 20 us, against about 1 `clk_sys` more here.

### DDR

| Region | Use | When |
|---|---|---|
| 0x3000_0000, 4 MB | unchanged copy of the cartridge | written by the load, read to compare and restore saves |
| 0x3040_0000 | staging for saves and states | save and restore |
| 0x3200_0000, 4 x 8 MB | savestates, shared with Main | save and restore, console paused |

No read happens while a game runs, so this board's slower DDR reads only lengthen saves and state loads. `rtl/Mem/ddram.v` looked at
read data only while BUSY was low; here it takes the word whenever it comes.

### Block RAM (`de25/rtl/ngpc_ram_a5.sv`)

`rtl/Mem/cache_ram.v` and `cache_ram_be.sv` instantiate `altsyncram`, which has no Agilex 5 model. The new file has the two modules
the core uses, with the same names and ports, as inferred M20K; `cache_ram` (one port) has no instance and is left out. A
byte-enabled true dual-port RAM in one array is not inferred (Info 276007), so `cache_ram_dp_be` is one 8-bit RAM a byte lane.

| RAM | Shape | M20K (EST) |
|---|---|---|
| Two BIOS images | 2 x 32K x 16 | 64 |
| Picture banks | 2 x 24K x 24 | 72 |
| Work RAM, sound RAM | 4K, 2K, 2K x 16, lanes | 8 |
| Character, scroll, sprite, palette RAM | 4K, 2 x 1K, 128, 2 x 256 x 16, lanes | 14 |
| Line, dot and sector buffers | 512, 512, 256 x 16, lanes | 6 |
| CRC table and two directories | 256 x 32, 2 x 128 x 48, lanes | 16 |
| Cheat tables | 4 x 64 x 43 | 12 |
| **Core** | | **192** |

About 13 of these are the price of lanes on instances whose byte enables are constant (dot and sector buffers, CRC table,
directories); a simple dual-port form for those is a lever, not needed at 71 %.

Read during write: a port reads its own new data, as upstream's `NEW_DATA_NO_NBE_READ`. What one port reads of a word the other
writes in that clock is unspecified on both boards; upstream's palette copier avoids it by design.

### Power-up values

`NGPC.qsf` sets `ALLOW_POWER_UP_DONT_CARE ON`; that is not carried. The registers of `ngpc_crt_framebuffer.sv:465`,
`ngp_host_clock.sv:170`, `ngp_setup_seed.sv:220`, `ngp_bios_anim_patch.sv:139`, `ngp_cheat_loader.sv:43` and
`ngp_cheat_engine.sv:281` have only their `initial` block. After the first synthesis none of them may be in `<rev>.powerup.txt`. If one
is, reset it from `hard_reset` under the macro (for the picture never from the console's reset, which must not stop it). Look first
for those that start at a value other than 0 and have no reset:

| Module | Registers | If lost |
|---|---|---|
| `ngpc_crt_framebuffer` | `video_reset_hold_q`, `build_bank_q`, `vga_hbl_q`, `vga_vbl_q` | a wrong first picture |
| `ngp_host_clock` | `day`, `month` (01), `weekday` (6), `flags` (0x40, 0) | month 0, day 0 for the BIOS until Main sends the time |
| `ngp_setup_seed` | `rtc_shadow_q` (2000-01-01, Saturday) | the same, in the setup record |

`cart_sdram.sv`, `savestates.sv`, `sdram.sv` (`reset_q`) and `de25/rtl/pll.sv` (`por`) also declare non-zero values. The first three load
theirs again from reset or before use; `por` is the framework's form.

## Timing (SDC)

`NGPC_DE25.sdc` has `NGPC.sdc`'s path families, 2 clocks of setup and 1 of hold, on Quartus Prime Pro's names. They stay valid: the
CPU's enable is still at most one `clk_sys` in 16. A pattern that matches nothing gives a critical warning. `rtl/mem/sdram.sdc` is
dropped: it models the `altddio` cells and a Cyclone V PLL pin. The longest path to watch is upstream's own: refresh debt, port
choice, `SDRAM_A`, one `clk_ram`.

## Host links

| Link | Lane |
|---|---|
| Cartridge, BIOS (`boot0.rom`, `boot1.rom`), cheats | OCRAM ring 1. `ioctl_wait` rises 1 `clk_sys` after the strobe; `GAP` 5 allows 2 |
| Save file (512-byte sectors, one at a time) | the serial link at first; a full 4 MB save may want the sector slot |
| Savestates | DDR, `SS32000000:800000` |
| Pads / OSD image | `MISTER_LW_PAD` / `MISTER_OCRAM_OSD` |
| Keyboard, clock, menu, messages | the serial link |
| **Link cable** | **none, see below** |

### Link cable

Upstream has two routes: the HPS UART at 19200 baud, and the console's own signals on the user port. The DE25 shell has neither a UART
to Main nor a user port. This is missing transport, not fit. The core is given "no cable", exactly the state upstream makes when no
host is selected: RXD 1, CTS 1, not present. It is not left to the shell's idle pins, because `UART_CTS` idles at 0, which this core
reads as a peer that is ready. The menu has no "Serial Route" and `CONF_STR` no `UART19200`. No status bit moved; bit 24 is unused.

### Outputs the board has not got

Analog video, S/PDIF and ALSA are missing on this board: picture and sound go to HDMI only. Upstream builds a 262-line raster at
15.707 kHz for CRTs. The core still makes it, and the scaler takes it, but it cannot be shown on an analog screen.

All other console features and menu options are kept: both consoles, saves, savestates, cheats, LCD response, palettes, clock, BIOS.

## Size (EST)

No fit report of the DE10 build is in the repository. From the size of the release image against other cores' the DE10 build is about
33,000 ALMs, about 10,000 of them framework.

| | Core | Shell and framework (NES's image, which has `MISTER_LW_EVT`) | Total | Of the device |
|---|---|---|---|---|
| ALMs | 23,000 | 13,150 | **36,000** (31,000 to 41,000) | 77 % of 46,800 |
| M20K | 192 | 61 | **253** | 71 % of 358 |
| DSP | 0 (the CPU's multiplier is iterative) | the framework's | | of 188 |

The ALM figure is weak; the first synthesis replaces it. The qsf lists two levers, in order, that touch only the scaler and unused
serial tiers. No feature of the core is a lever.

## Checks

| Check | Result |
|---|---|
| Framework files against 152b982, every file | the same |
| `python3 -I de25/tools/port-check.py --pre NGPC_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | PASS (30 listed, all in `sys/`, or for a missing baseline and fit report) |
| `tb/de25/static.sh` | PASS, 10712 checks |
| `sh tb/de25/ngpc_top.sh`: `de25_top` with the core's macros and file list | PASS: verilator, slang and yosys's driver check find no undriven, implicit, twice driven or truncated net, no latch and no loop in the core's files; 8 planted faults are seen. `video_freak` is a black box to yosys |
| `sh tb/de25/ngpc_de10_same.sh`: the DE10 text through iverilog's preprocessor | PASSED, 36 checks, 0 failures |
| `sh tb/de25/ngpc_sdram.sh`: the SDRAM path on a strict chip model beside the DE10 text | PASS, 3 delays of 20,000 accesses; 9 planted faults seen, at a run length the design passes |
| `sh tb/de25/ngpc_ram.sh`: the RAM forms beside upstream's simulation text | PASS, 12 shapes, 2 planted faults seen |
| `sh tb/de25/ngpc_ram.sh 50000 <altera_mf.v>`: also beside upstream's `altsyncram`, on Intel's simulation model | PASS, 12 shapes of 50,000 clocks, 2 planted faults seen. A lane that a write masks is not compared: undefined there |
| `sh tb/de25/ngpc_ddr.sh`: `ddram.v`'s two channels on a port with random latency and BUSY | PASS, 3 runs of 20,000 accesses a channel; the DE10 text stops for ever on this port, as it must |
| `sh tb/de25/ngpc_load.sh`: a download at the build's `GAP`, player to SDRAM and DDR | PASS, 3 runs (one with a DDR port busy 127 clocks of 128), 2 planted faults seen |
| Shapes in `tb/de25/ngpc_ram.sh` against the core's instances | 12 shapes, every instance has one |

The benches need Icarus 12, `ngpc_top.sh` needs GHDL, Verilator and yosys with slang. The framework's `tb/offstate.sh` is a check of the
Template's repository: here it finds nothing wrong in `sys/`, then stops at `files.qip` and `Template.qsf`, which a core has not got.

In the lint of `sys/` itself slang names uses before a declaration (`hps_io.sv`, `video_mixer.sv`, `gamma_corr.sv`, `scandoubler.v`,
`hq2x.sv`); they are the framework's text, the same in every core. `ext_bus` in `NGPC.sv` has two drivers on different bits only.

## Owed before the first build

1. `de25/tools/fetch-baseline.sh`, then `de25/tools/lint-a5.sh --strict` without `--allow-missing`.
2. A bench of the save states and the save file over the DDR and sector paths. None is written; that text is upstream's but for `ddram.v`, which has its own.

Then, from the first synthesis and timing reports:

- **The SDRAM pins have their I/O-cell registers**, before anything else about the SDRAM is judged. In the fit report every one of the 16
  `SDRAM_DQ` rows shows an input, an output and an output-enable register, and every address, bank and command pin an output register. The
  pins have no timing constraint, and this port changed the reset and the DQ registers that decide it. If `dq_out_q` or `dq_oe_q` is not
  packed, give both `ALLOW_SYNCH_CTRL_USAGE OFF` in `NGPC_DE25.qsf`: the framework's line matches `*|SDRAM_*` only.
- `P_DOT_BURST` is 1 on `k2ge_scanout:u_scanout`.
- No Warning 16788 on `clk_sys`, `base_reset`, `cart_dl_raw`, `shadow_ddr_ready`, `store_busy_w`, `z80_int_taken`, `iss_rd`, `iss_wr`,
  `cnt_align`, `ld3`, `w0_wren`. An undriven `shadow_ddr_ready` would mean that no cartridge ever finishes loading.
- `<rev>.powerup.txt`, as above; 192 M20K or near it for the core, and no RAM built as registers.
- Each collection in `NGPC_DE25.sdc` holds what its name says, `*|u_seq|st...` above all, and no critical warning from that file.

## Risks

1. The five PLLs have not been fitted together, and `pll_up`'s VCO is at its limit.
2. The SDRAM phase is taken from other ports; at 98.3 MHz CL2 the clock period is 1.7 % above the chip's 10 ns.
3. The size estimate is weak. At the top of its range (41,000 ALMs) the fit is tight.
4. `clk_ram`'s longest path ends at the pins, and the pin registers now have their reset in the data path.
5. Saves of a whole 4 MB game over the serial link may be slow.

## Framework requests

- **A UART lane** between Main and the core's `UART_*` ports: two byte streams with RTS and CTS, 19200 baud. The link cable needs it.
- Say in `docs/DE25.md` that `UART_CTS` idles at 0, the active level for a core that uses the raw line.

### Known framework faults (audit of 2026-12-24) and this core

| Fault | Here |
|---|---|
| C15, a sector request must hold still | met: `ngp_cart_overlay_sector_bridge.sv` holds `lba_q` from request to ack, the block count is a constant 0. No sector slot is built yet |
| C2, C5: SDC messages and unpacked SDRAM registers do not stop a build | read both by hand in the first build's reports (above) |
| C4: `port-check` does not read the DE10 qsf | done by hand, see "Macros" |
| C8: `vsync_adjust=2` can tear while it pulls in | touches test 7 of the board plan; judge it after the fix |
| C23: the LEDs are inverted | the USER LED follows the console's own LED, so it shows the opposite until the fix |
| C24: `UART_CTS` idles as asserted | the core does not use the shell's pin, see "Link cable" |
| C7, C14 (`arcade_video`, `screen_rotate`, `video_cleaner`), C12 (sector tier), C13 (`ddr_ll`), C20 (clocks made by the core's SDC), C21 (`sd_card`), C22 (ADC) | not used by this core |

## Upstream bugs found (nobody was contacted)

- `files.qip` names `rtl/mem/`; the directory is `rtl/Mem/`. A build on a case-sensitive disk does not find the files.
- `sdram.sv`: 71.2 ns between the start-up refreshes and 40.7 ns from ACTIVE to a READ's precharge. Fine for the 63 ns module it names
  as far as tRFC goes; the second is short of 42 ns there too.
- `ddram.v` drops read data that comes while BUSY is high.
- `ngp_cart_rom.sv`: `cart_ready` rises while the last 0xFF word of the tail is still on its way (10 to 15 `clk_sys` in the bench), against
  its own comment. Harmless: the console is still in its start-up then. Left as it is on both boards.
- README: a doubled full stop.

## Board test plan

First a memory tester around this controller, phase 4000 to 7000 ps, before the core is loaded. Then:

1. Each BIOS alone, no cartridge: setup screen, start-up animation on and off, both languages.
2. A colour game, a mono game and a 4 MB two-chip game, in System NGPC, Auto and NGP.
3. A game that writes its flash: save, power off, load again; Autosave and Save Backup.
4. Delta Warp (its save-chip exception) and Biomotor Unitron's attract sequence (open-bus value).
5. Four savestate slots, across a reload, and with "Savestate to SD" off.
6. Cheats switched in play. The console's clock against real time for an hour.
7. LCD Response Raw and Panel, the scale modes, stereo mix, `vsync_adjust=2` (59.95 Hz).
8. A game's link mode with no cable: it must say so and not wait for ever.

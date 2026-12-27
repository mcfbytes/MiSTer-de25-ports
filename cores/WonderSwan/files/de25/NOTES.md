# WonderSwan on the DE25-Nano

Status: **ported, elaborated and simulated; built (4ed63a6: 25,082 ALMs, setup slack +0.019 ns), starts on a board.** See "Checks that were run" and "Owed before the first build".
Figures say where they come from: *traced* (followed by hand in the source), *model* (a small Python model of one state machine; the simulation agrees), *estimate*.

Upstream base: `c964245`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged in one commit. The revision is `WonderSwan_DE25`.

**Lost on this board:** the link cable. Its two routes are the HPS UART and the user port; the framework ties both off. Analog video is absent too. Everything else is kept.

## The DE10 text

**The core.** Three upstream source files changed: `WonderSwan.sv`, `rtl/sdram.sv`, `rtl/savestate_ui.sv`. With `MISTER_DE25` undefined they read as upstream's, token for token, under every set of
their macros, with one accepted difference: the port list of `emu` is `sys/emu_ports.vh` in both builds. The framework's `sys_top.v` connects five `LFB_*` ports that upstream's list does not have,
and `HPS_BUS` is 46 bits now, not 49, so the DE10 project could not elaborate with the old list. `tb/de25/ws_same.py` checks all this without a simulator, the ports of `emu`, `hps_io`, `video_mixer` and `video_freak` too.
No VHDL file of the core changed; `rtl/dpram.vhd` is replaced in the DE25 file list by `de25/rtl/ws_ram_a5.vhd`.

**`sys/` is not upstream's any more, for the DE10 either.** It is the Template's at `dddef12`, newer than the one upstream has. With no macro defined these files differ, and the DE10-Nano build gets the changes:

| File | What the DE10-Nano gets |
|---|---|
| `yc_out.sv` | a rewritten Y/C pipeline and sine table |
| `audio_out.sv` (was `.v`), `sys_top.v`, `sys_analog.tcl` | a volume boost setting; the analog audio and S/PDIF pins from registers in the I/O cell |
| `ascal.vhd` | wider output counters; the scaler's state is reset at each VSync |
| `mcp23009.sv` | the I/O board's mode switch is read twice before it counts |
| `arcade_video.v`, `hps_io.sv` | the rotation's frame buffers (not used here); newer `hps_io` text |

So **no DE10-Nano build of this branch is known to work**: it needs a Quartus 17 build and a short check of HDMI, analog audio and Y/C ("Owed" below).

## Clocks

| Clock | Use | DE10-Nano | Here | Error |
|---|---|---|---|---|
| `clk_sys` | console, video, `hps_io`, DDR | 36.864 MHz | 36.864 | 0.000 ppm |
| `clk_ram` | SDRAM controller, save buffer; 3 x `clk_sys`, edges aligned | 110.592 MHz | 110.592 | 0.000 ppm |
| `clk_sdram` | the `SDRAM_CLK` pin only | `clk_ram` inverted | `clk_ram` + 4521 ps (180 degrees) | 0.000 ppm |

- `de25/core_up`: `pll_up` on BF23 (50 MHz x 54 / 125 = 21.6 MHz), then the core IOPLL (x 128: 2764.8 MHz, / 75, / 25, / 25). The trimmable V16 input feeds the HDMI pixel clock only.
- **Fallback with one PLL:** `de25/core_mhz` with `36.862745 110.588235 110.588235@4521ps`, -34.04 ppm, and without `MISTER_DE25_UP`. That is 3 seconds a day on the cartridge clock. The exact rate was preferred.
- Requests, data and saves cross between `clk_sys` and `clk_ram` with **no synchroniser**, on both boards. The two must stay on one PLL and must never be cut apart in an SDC.
- `locked` now goes through two flops on `clk_ram` before it releases the SDRAM controller.
- Sites, as fitted by other cores: core `IOPLL_X63_Y0_N91`, `pll_up` `X63_Y0_N84`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`.
- `CLK_VIDEO` is `clk_sys`. Frame rates are unchanged: 59.39 Hz, 59.98 with "Video Timing for YC", 75.40 with the 75 Hz option.

## Memory plan

| Data | Where | User |
|---|---|---|
| Cartridge ROM to 16 MB, cartridge RAM | the SDRAM on the board: two IS42VM16320G, of which only chip 0 is used. No add-on module; its phase windows are not this part's | download (ch1), saves (ch2), console (ch3) |
| Savestates and rewind | HPS DDR, through `rtl/ddram.sv`; the console is stopped while they move | not time-critical |
| Internal RAM, boot ROMs, EEPROM, frame buffers | block RAM | |

LPDDR4 bank B (`MISTER_DE25_DDRAM2`) is not used.

## SDRAM

T = 9.042 ns, CAS latency 3, single words. **The console never looks at `ready`:** it takes the word a fixed time after the request, so a slower schedule would be a wrong byte, not a slow one.

Upstream's schedule breaks the chip's data sheet at this clock. The new one keeps every rule and still delivers before the clock edge the console samples on, which is the same edge as on the DE10-Nano.

| Rule (IS42VM16320G-6) | Limit | Upstream | Here (model) |
|---|---|---|---|
| ACTIVE to READ or WRITE | 18 ns | 18.08: 0.08 to spare | 3 T = 27.1 |
| WRITE to its precharge | 15 ns | auto precharge; with tRP 27.1 of 33 | 2 T = 18.1 |
| precharge to ACTIVE or REFRESH | 18 ns | see above | 3 T = 27.1 |
| ACTIVE to precharge | 42 ns | | 5 T = 45.2 |
| ACTIVE to ACTIVE | 60 ns | 45.2 after a write | 9 T = 81.4 |
| REFRESH to ACTIVE or REFRESH | 80 ns | 63.3; 72.3 at start-up | 9 T = 81.4 |
| time between refreshes | 7.81 us average | | 4.61 us at most in play, 7.6 with downloads and saves |

**Order of commands**, in `clk_ram` clocks from the `clk_sys` edge that raises the request: ACTIVE 2, READ or WRITE 5, PRECHARGE 7, next command from 10, word in `ch3_dout` after 10.
A refresh takes chip 0 at 2 and chip 1 at 3, and the next command goes from 11. The precharge is explicit (A10 = 0 on READ and WRITE) because the chip's auto precharge starts too early after a write.
A precharge 2 clocks after READ is safe with CAS latency 3 and single words.

| Consumer (traced) | Samples at clock | Word there after | To spare |
|---|---|---|---|
| CPU, normal speed | 18 | 10 | 8 |
| CPU, fast forward (`swanTop.vhd`, `cpu.vhd` REQ, WAIT, REC) | 12 | 10 | 2 (upstream 3) |
| Savestate, reading cartridge RAM | 12 | 10 | 2 |
| DMA | 18 or later | 10 | 8 |

- **Can a request come while the controller is busy?** The next one is 9 clocks or more after the last. Every request waits for `ce` except two writes, `OP_MOVMEM` and the string store in `cpu.vhd`; they wait
  for an idle bus and nothing follows them at once. Savestate writes are exactly 9 apart, which is exactly what fits.
- **Refresh against access.** A refresh pulse comes one `clk_sys` after `ce_4x`, together with a request or not at all; a request wins. During savestates `SSMEM_busy` keeps accesses away from the pulses.
- **The controller's own refresh** (`cycles_per_refresh`) is meant for downloads and pauses. Upstream has 500 clocks. Here it is 830 (7.5 us): the only way past 500 while the console runs is a refresh pulse lost to an
  access just as the console pauses, and 830 covers the longest such gap, about 800. So this refresh cannot delay a word.
- **Start-up**: 202 us without a command, then for each chip in turn PRECHARGE ALL, 3 clocks, eight REFRESH 10 clocks apart, 10 clocks, the mode register with BA = 0. Upstream waits 100 us and refreshes twice.
  It ends 204 us after `locked`; a request made before that waits in `chN_rq`.
- **Data pins**: the output word and its enable are registers of their own; the DE10's `inout reg` with Z in it does not exist in this family.

**Capture phase.** Start: 4521 ps, upstream's 180 degrees. It must be swept on a board: 2250, 3000, 3750, 4521, 5250, 6000, 6750 ps. Then put the middle of the window into `de25/core_up`.

## Block RAM

Agilex 5 has no true dual port RAM on two clocks. Two RAMs had them; both ports now run on `clk_ram`, of which every `clk_sys` edge is one.

| RAM | Was | Why the change is not seen (traced) |
|---|---|---|
| EEPROM, 1K x 16 (`eeprom.vhd`) | port A `clk_sys`, port B `clk_ram` | a write is repeated three times with the same address and data; a read samples an address that has been still since the command was decoded |
| Save sector, 256 x 16 (`WonderSwan.sv`) | port A `clk_ram`, port B `clk_sys` | the same for the host's write; the two sides never write in the same phase of a transfer |

What a port reads while the other writes the same word is undefined in both forms. The other four `dpram` instances have one clock. The frame buffers, boot ROMs and register files are inferred from the unchanged source.

## Other edits in `WonderSwan.sv`

- 39 nets were used before their declaration, 16 of them buses. Quartus Prime Pro makes such a name an undriven 1-bit net with only a warning. They are declared at the top.
- `px_addr` was a `wire` assigned in an always block: an error in Pro. `VGA_F1` was assigned twice. Registers with an initial value inside an always block moved out of it (`savestate_ui.sv` too).
- `CONF_STR` field 1 carries `SYS_LW_CAPS` and the savestate region; the UART part is gone.
- Hidden because they can do nothing here: "Serial Port", "Serial Route", "CRT H-Sync Adjust", "CRT V-Sync Adjust". Their status bits do nothing either, as a settings file from a DE10-Nano may have them set:
  `link_cable` is held at 0, and the console's serial registers behave as they do on the DE10-Nano with the option off; `HShift` and `VShift` take only the part "Video Timing for YC" needs.
  Without that, a V-Sync Adjust of -7 to -1 would leave vertical games with no vertical blanking (last section). "Video Timing for YC" stays: it also gives HDMI 59.98 Hz.

## Links and macros

The reason for each macro is beside it in `WonderSwan_DE25.qsf`.

| Data | Path |
|---|---|
| Cartridges, boot ROMs | `MISTER_OCRAM_FIO`, `GAP` 5. `ioctl_wait` rises within one `clk_sys` of `ioctl_wr` and covers a refresh |
| Pads | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Status, saves, clock, keyboard | the serial link |

Not set: `MISTER_LW_EVT` (the host does not serve it), `MISTER_FB`, `MISTER_DUAL_SDRAM`. Fit levers, commented out in the qsf: `MISTER_DISABLE_SPI_PAD`, `MISTER_DISABLE_SPI_OSD`, `MISTER_DISABLE_ADAPTIVE`.

`WonderSwan_DE25.sdc` checks that the three clocks exist and makes `locked` into its synchroniser a false path. Upstream's SDC has no constraint of its own (`de25/sdc_disposition`).
If `clk_sys` to `clk_ram` fails at 9.04 ns, look at the paths one by one. Only `ch3_dout` to `clk_sys` may take a multicycle of 2: it changes at clock 10 and is read at 12 or later.

## Size, estimated

No fit report of the DE10-Nano build was found. This comes from the size of its compressed bitstream beside other cores', and is weak.

| | Estimate | Of |
|---|---|---|
| ALMs | 30,000 to 40,000 | 46,800: 64 to 85 % |
| M20K | about 205 | 358: 57 % |
| DSP | a handful | 188 |

The largest blocks are the CPU and `sprites.vhd`.

## Framework audit of 2026-12-24

Written for 152b982 and still useful for reading the first build; `dddef12`, which this port has since 2026-12-25, brings the central fixes (`docs/DE25.md`).

These faults of the framework at `152b982` are being fixed centrally. By reading, for this core:

| Fault | Here |
|---|---|
| C5: nothing checks that the SDRAM pins got their registers in the I/O cell | **touches it.** The phase sweep depends on them. In the first fit report every `SDRAM_DQ` pin must show input, output and enable registers, every address and command pin an output register |
| C6: a PLL rate that cannot be made is replaced without an error | **check** in the `ipgen` output that `de25/core_up` gives exactly 21.6, 36.864 and 110.592 MHz |
| C8: `vsync_adjust=2` tears until it is in phase | touches it, as every core |
| C9: 1080p cannot follow a core above 60.000 Hz | **the 75.40 Hz option**: no low-lag 1080p; use a mode with a lower pixel clock. 59.39 and 59.98 Hz are below the limit |
| C1 to C4, C17, C18: the build's own checks | read the timing report by hand on the first build. C4: the DE10 revision is `WonderSwan`; it sets no macro, and its one SDC is in `de25/sdc_disposition` |
| C15: LBA and direction must hold from request to ack | **held**: `WonderSwan.sv` changes `sd_lba` and `bk_loading` only after `sd_ack` has fallen, or when no transfer runs |
| C23: the LEDs are inverted | cosmetic |
| C24: `UART_CTS` and `UART_DSR` read as asserted | no effect: neither is read, and `link_cable` is 0 |
| C7, C14, C21, C22 | not used: `arcade_video`, `screen_rotate`, `video_cleaner`, `sd_card`, tape input. Rotation is the core's own, in block RAM |
| C12, C30 | the sector slots are not built: saves go over the serial link |
| C13, C25 | `ddr_ll` is not built. `rtl/ddram.sv` does take data only while BUSY is low, so it must not get `MISTER_DE25_DDRAM_LL` before C13 is fixed; its reads are single words |
| C20 | the core's SDC creates no clock |

## Risks

1. The SDRAM schedule is simulated against a model of the chip, not measured. The refresh has no clock to spare, savestate writes none, fast-forward reads two.
2. The SDRAM phase. Only a board can settle it.
3. The fit. The ALM estimate is weak.
4. Quartus Prime Pro reading something its own way without an error. `ws_top.sh` finds no undriven, implicit or multiply driven net outside `ws_top.allow`;
   in the first synthesis report look again: only the framework's two entries in `de25/tools/fwdref16788.allow` are expected.
   `cart_addr`, `cart_rd`, `cart_wr`, `ff_on`, `savestate_load` and `SaveStateBus_*` have no driver upstream and no reader either.
5. `rtl/export.vhd` uses `STD.textio` outside `translate_off`, and its entity is called `export`. Both should pass; if not, keep only its package.
6. The DE10-Nano build of this branch has not been made since `sys/` changed.

## Owed before the first build

- The framework's own benches on this tree (`tb/de25/all.sh`): not run here; its files are the Template's, unchanged.
- The DE10-Nano: `quartus_sh --flow compile WonderSwan` with Quartus 17.0.2, then on a board HDMI, analog audio, S/PDIF and Y/C.

Then a build with `de25/tools/build.sh`, and `port-check.py --post`. `ipgen` has not seen `de25/core_up` yet; its counters were checked against the framework's limits only.

## Checks that were run

On 2026-12-24, on the present files. Each script says in its head what it needs; run them again after every edit.

| Check | Result |
|---|---|
| `python3 -I tb/de25/ws_same.py` | passed, 487 checks: the DE10 text, the ports between `sys/` and the core in both builds (three planted port faults were caught), names used before their declaration (none), the file list, the `dpram` instances |
| `sh tb/de25/ws_vhdl.sh` | passed: GHDL analyses and elaborates the VHDL list, no latch |
| `sh tb/de25/ws_top.sh` | passed: `de25_top` with this core and its macros in Verilator, slang and yosys (the VHDL's netlist too); every finding is named with its reason in `ws_top.allow`, none is left over; 4 of 4 planted faults caught |
| `sh tb/de25/ws_sdram.sh` | passed: 37,673 reads on the console's edge, none wrong or late, no data-sheet rule broken, longest refresh gap 7.59 us; 8 of 8 planted faults trip their own counter |
| `sh tb/de25/ws_ram.sh` | passed: 106,924 reads of each RAM equal to the two-clock form; the planted fault is caught |
| `sh tb/de25/ws_core.sh 100 20` | passed, 50 minutes: two consoles in step for 31 to 33 million `clk_sys` in each of four runs (upstream's three programs, and one with 32 KB of cartridge RAM), 2.2 to 3.0 million reads each, 0.85 to 1.03 million of them in fast forward, no clock that differs; normal speed, fast forward, turbo, pauses, a savestate made and loaded. A word one clock past the deadline is caught |
| `sh tb/offstate.sh` | **stops, and cannot pass in a core's tree**: it wants the Template's `files.qip`, `Template.qsf` and `Template.sv`. Its checks of `sys/` came first and named no other file |
| `de25/tools/port-check.py --pre WonderSwan_DE25` | passed, 0 findings; also with the newer script that wants `de25/de10_revision` |
| `de25/tools/lint-a5.sh --strict --allow-missing` | passed, 30 listed, all in the framework |
| `tb/de25/static.sh` | passed, 12632 checks |
| framework files against `152b982`, before the import of `dddef12` | the same, but for the three a port replaces: `de25/files_de25.qip`, `de25/rtl/pll.sv`, `de25/sdc_disposition` |

On framework `dddef12` (2026-12-25) `ws_top.sh`, `ws_sdram.sh`, `ws_ram.sh` and the static checks passed again. `ws_core.sh` is from the day before: it reads no file of `sys/`, and the core's files are the same.

`ws_core.sh` uses upstream's programs in `testroms/` and a boot stub of 38 bytes, no boot ROM. It does not cover a colour game, a game's own writes to its RAM, or the EEPROM (`ws_ram.sh` has its RAM): those are in the board test plan.
The checks found no fault in the core's text; every correction was to the scripts.

## Board test plan

1. The SDRAM phase, first: sweep as above with a RAM tester at 110.592 MHz, then set the middle of the window.
2. Both boot ROMs, then each alone. A black screen with both means Main is older than v0.7.8.
3. Upstream's `timingtest`, `windowtest` and `spritepriority` against a DE10-Nano: the figures on the screen must be equal.
4. A mono game, a colour game, a 16 MB image, a `.pc2` title.
5. **Fast forward for ten minutes in a game that reads much ROM**: the tightest deadline. Pause and leave the pause many times while it runs.
6. Saves: each SRAM size, each EEPROM size, a cartridge with a clock; power off and on.
7. Savestates and rewind with a 512 KB SRAM game; a savestate file made on a DE10-Nano.
8. CPU turbo; 60 and 75 Hz; "Video Timing for YC"; buffer video and both flicker blends; rotation.
9. The OSD: the serial and CRT options are absent, and a settings file from a DE10-Nano with "Serial Port" on and "CRT V-Sync Adjust" at -1 changes nothing, in a vertical game too.
10. The DE10-Nano build of this branch: HDMI, analog audio, S/PDIF, Y/C, one game.

## Framework requests

- A UART from emu to the HPS. It would bring back the "Internal" route of the link cable, which is how two consoles on two boards play together.
- The benches' `de25_pll_core` stub has one output and no `permit_cal`. A core with an SDRAM on the cascade needs its own (`tb/de25/ws_stubs.sv`).

## Upstream's, for the record

Not reported anywhere. All but the last are handled under `MISTER_DE25`.

- `rtl/sdram.sv` breaks four times of the data sheet at 110.592 MHz (table above): write recovery with precharge, ACTIVE to ACTIVE after a write, the refresh time, and the refresh spacing at start-up. No symptom is known.
- Its own refresh at 500 clocks can meet an access just after a pause in fast forward, and the word would then be late. Rare.
- "CRT V-Sync Adjust" at -7 to -1 with a vertical picture: `y >= 25+224 + $signed(VShift)` is an unsigned compare, so the blanking would start at line 258 to 264, and `y` ends at 257. There is no vertical blanking then.
- `VGA_F1` is assigned twice.
- The two clock variables in `WonderSwan.sdc` name each other's clock. Nothing uses them.

# AtariST on the DE25-Nano

Status: **ported, elaborated and simulated; built (1722f02: 23,238 ALMs, setup slack +0.019 ns), starts on a board**: see "Checks that were run".
Figures say where they come from: *traced* (followed by hand in the source), *computed*, *estimate*.

Upstream base: `9c66425`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged in one commit. The revision is `AtariST_DE25`; the DE10-Nano's is `AtariST`.

**MIDI and RS-232** go to Linux as `/dev/ttyS1` through the framework's serial lane (`MISTER_DE25_UART`, docs/DE25-UART.md), switched on 2026-12-25, not tried on a board. It needs the kernel's part, which is not merged.
**Inert on this board:** MT32-pi (there is no user port; the module stays) and analog video. Everything else is kept.

## The DE10 text

With `MISTER_DE25` undefined every file of the core reads as upstream's, token for token, under every set of its macros. `tb/de25/atarist_same.py` checks it without a simulator.
Files replaced in the DE25 list only: `rtl/pll` by `de25/rtl/pll.sv`, `rtl/mfp/usart_top.vhd` by `de25/rtl/usart_top_a5.vhd`.

**`sys/` is not upstream's any more, for the DE10 either.** It is the Template's at `dddef12`. With no macro defined these files differ, and the DE10-Nano build gets the changes:

| File | What the DE10-Nano gets |
|---|---|
| `yc_out.sv` | a rewritten Y/C pipeline |
| `sys_top.v`, `sys_analog.tcl` | newer top level; audio pins from registers in the I/O cell |
| `ascal.vhd` | wider output counters; the scaler's state is reset at each VSync |
| `mcp23009.sv` | the I/O board's mode switch is read twice before it counts |
| `arcade_video.v`, `hps_io.sv`, `emu_ports.vh` | rotation buffers (not used here); newer `hps_io`; five `LFB_*` inputs |
| `sys.qip` | 22 more source entries (the LW and OCRAM bridges) and `lw_bridge.sdc`. No module of theirs is used without the macros, and the SDC file then finds no register |

So **no DE10-Nano build of this branch is known to work**: it needs a Quartus 17 build and a short check of HDMI, analog audio and Y/C.

## Clocks

| Clock | Use | DE10-Nano | Here | Error |
|---|---|---|---|---|
| `clk_96` | SDRAM controller, `CLK_VIDEO`, Viking's pixels | 96.254922 MHz | 96.2549105 | -0.12 ppm |
| `clk_32` | everything else; `clk_96` / 3, edges aligned | 32.084967 MHz | 32.0849702 | +0.10 ppm |
| `clk_sdram` | the `SDRAM_CLK` pin only | `clk_96` inverted | `clk_96` + 5195 ps (180 degrees) | |
| `clk_2` | keyboard controller; `clk_32` / 16 | 2.005310 MHz | two enables of `clk_32` | +0.10 ppm |

- `de25/core_up`: `pll_up` on BF23 (50 MHz x 298 / 5 / 79 = 37.7215 MHz), then the core's IOPLL (x 74 = 2791.4 MHz, / 29, / 87, / 29). The trimmable V16 input feeds the HDMI pixel clock only.
- **Fallback with one PLL:** `de25/core_mhz` with `96.250000 32.083333 96.250000@5195ps`, -51 ppm, and without `MISTER_DE25_UP`.
- 50, 60 and 71 Hz are counters in the chipset. Upstream has the PAL rate only, no PLL is reconfigured, and no second one is needed.
- `locked` and `RESET` go through two flops on `clk_32` before they become `init`, which drives asynchronous resets in the chipset.
- Sites, those of Gameboy and WonderSwan (no fit of that layout is recorded): core `IOPLL_X63_Y0_N91`, `pll_up` `X63_Y0_N84`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`.

## Memory plan

| Data | Where |
|---|---|
| ST RAM to 14 MB, TOS, cartridge, Viking's screen | the SDRAM on the board, chip 0, 16 MB. No add-on module |
| Floppy flux and tracks, sector buffer, keyboard ROM, fx68k microcode, line buffers | block RAM |
| HPS DDR, LPDDR4 bank B | not used |

## SDRAM

T = 10.389 ns, CAS latency 2, bursts of 4, single writes, a frame of 12 clocks (124.7 ns) locked to `mhz8_en1`. A frame without a request is a refresh.

| Rule (IS42VM16320G-6) | Limit | Upstream | Here |
|---|---|---|---|
| Clock period at CL2 | 10 ns | 10.39 | same |
| ACTIVE to READ or WRITE | 18 ns | 2 T = 20.8 | READ 2 T, WRITE 3 T |
| ACTIVE to precharge, single write (tWR included) | 42 ns | 2 T + 2 T = 41.56, **0.44 short** | 3 T + 2 T = 51.9 |
| WRITE to the next ACTIVE | 30 ns | 10 T | 9 T = 93.5 |
| ACTIVE to ACTIVE; REFRESH to anything | 60; 80 ns | 12 T = 124.7 | same |
| Start-up | 200 us, 8 refreshes | about 4 us, **no refresh** | 223 us, 8 refreshes, then LOAD MODE with BA = 0 |

- The command register powers up as NOP. At 0 the chip's first clock would be a LOAD MODE before the wait.
- **Read timing is not changed.** Edges of `clk_96` after `mhz8_en1` rises (traced): request sampled at 4, READ out at 6, input register at 9, first word in `dout` or `rom_dout` at 10, `dout64` complete at 13.
- **WRITE goes out one clock later**, from `we` and `ds` captured where upstream samples them (`t == 2`). Reading them live at `t == 3` would be wrong: edge 6 is also a `clk_32` edge, and the strobes can change on it.
- **A ROM slot never writes.** Upstream takes `we` for ROM slots as well, and `sdram_we` is forced high in a CPU slot during a download.
- `ready` rises when the start-up is done. It holds the core's reset and is part of `ioctl_wait`.
- Data pins: an output register loaded on every clock and an enable of its own, in place of `inout reg` with Z in it.
- **Refresh with the turbo bus** (Mega STE cache, or "STEroids") is upstream's schedule: all four slots can be taken while the CPU hits RAM and the display is active, and refresh then
  comes from the borders. **Counted** (`st_sys.sh`) with every border open and a CPU that only reads RAM: 502 in the poorest millisecond, 128 are needed; the poorest 8 lines had 266.

**Capture phase.** Start: 5195 ps. Computed window with an assumed 5 ns round trip: 2.9 to 7.8 ns. Sweep it on a board: 2500, 3250, 4000, 4600, 5195, 5800, 6500, 7250, 8000 ps, then put the middle into `de25/core_up`.

## Downloads

The core has one word of buffer and writes one word every 16 `clk_32`. Upstream has no `ioctl_wait`: two words in one window cancel each other. The mailbox delivers a word every 4 to 7 clocks. So here:

- `ioctl_wait = dio_pend | ~sdram_ready`. *Traced*: it rises one `clk_32` after `ioctl_wr`; `GAP` 5 allows two.
- It falls when the word's write starts. The SDRAM samples request, address and data one `clk_96` after that and `we` three after it; the next `ioctl_wr` can change the word no earlier than six after it.
- `dio_download` is held until the last word is written and eight `clk_32` more. Upstream drops it one clock after `ioctl_download`, and the last word could be lost. The start address has its own edge detector.
- `dio_pend` clears only while the clock generator runs, that is with `init` low. A button or menu reset does not stop it.

## Keyboard controller

Upstream clocks it with `clk_2`, its inverse, and two gated clocks made from that. Here all of it is on `clk_32` with two enables, `en_r` and `en_f`, eight `clk_32` apart, where `clk_2` rose and fell. *Traced*:

| Registers | Upstream's edge | Here |
|---|---|---|
| `ikbd.sv`, `ps2.sv`, ROM, RAM, ports, serial, timer, `ikbd_reset` | `clk_2` rises | `en_r` |
| the core's `CE` | falling edge of the inverse, so `clk_2` rises | `en_r` |
| `SEQ` opcode and microcode, `EXEC` source register, `MCROM` | `CLKp` = inverse & `CE` | `en_f & CE` |
| `SEQ` phase, `EXEC` main block | `CLKn` = inverse & `~CE` | `en_f & ~CE` |
| the timer's `oci` | `clk_2` falls | `en_f` |

Every register keeps its edge, so the program's timing is the same. The asynchronous resets are kept. Paths are timed at one `clk_32` (31 ns); if one fails, a multicycle of 8 inside `*|emu|ikbd|*` is correct.

## Floppy

- `fdc1772_dpram` has a 16-bit and an 8-bit port that both write. Here it is two byte-wide halves on `a5_tdp` (`de25/rtl/fdc1772_dpram_a5.sv`). Each port still reads the byte it writes.
  What a port reads while the other writes the same word is undefined in both forms; Main and the controller do not use the buffer at the same time.
- **A sector's LBA and drive are held from the request** (audit C15), for both halves of a 1024-byte sector as well (the ST has none). Upstream computes the LBA from the live track, side and drive, which the program may change before Main reads it.
- **One request at a time.** The two drives share one LBA and one block count. Upstream starts a sector request while an MFMT or SCP track of the other drive is still loading, and Main then gets the
  loader's LBA: a write would go to the wrong place in the image. Here the sector request waits for the loader (`sd_pend`), a loader waits for the other one, and `scp_track` holds `busy` over its whole
  sequence. *Traced*: the only pair that can wait for each other is the SCP probe and the MFMT loader, and the probe waits for the MFMT loader, which has started and waits for nobody.
  An alone sector request is raised one `clk_32` later than upstream's.
- Sector images can be read and written. MFMT and SCP images are read-only in the core, and Main must serve them.

## Other edits

- About 290 names were used before their declaration, many of them buses. Quartus Prime Pro makes such a name an undriven net with only a warning. `tb/de25/fwdref_scan.py` finds none now, but for two false hits listed in `atarist_same.py`.
- The reset counter had an initial value inside an `always` block. Pro applies it on every clock, and the reset would never end.
- The blitter's clock bundle was a type at file scope, used in another file. It is in a package now (`de25/rtl/blt_pkg.sv`).
- The blitter's `next` bus state (`bltBusCtrl` in `stBlitter.sv`) had no value for the unused codes of a 32-bit enum: a latch of 32 bits. It has a `default` now; the other codes are never reached.
- `blitter_fc0..2` were driven twice; `fdc1772.sv` had an `always` with no event; `Irc` in `fx68k.sv` was a `reg` driven by a port; `line_buf` had one entry too many; the USART's instances lacked `entity`.

## Constraints

| Upstream | Here |
|---|---|
| `fx68k.sdc`: four pairs, two clocks | the same, for the instance `fx68k` |
| `AtariST.sdc`: `clk_96` to `clk_32`, two clocks, everywhere | only from `dout` and `rom_dout`, where the frame proves it (written at edge 10, read at 12) |
| `AtariST.sdc`: `clk_32` to `clk_96`, two clocks, everywhere | **not copied** |
| `AtariST.sdc`: `clk_32` to `clk_2` | no such clock |

**Why not copied:** `sdram_req`, `bus_cycle` and `data_wr` change at edge 3 and the controller samples them at edge 4. They have one `clk_96`, 10.39 ns, and upstream's two hide a real failure.
The longest form is the turbo bus: on one `clk_32` edge `time4`, `ramcyc`, `bus_cycle` and `MHZ8` all change, and the path runs through the `ADDR` multiplexer, the `ram1`/`ram2` decode,
the RAS latch (`MHZ8` opens it on that same edge), RAS, `ram_req & ram_en` and the `sdram_address` multiplexer into `sd_cmd` and `sd_addr`, which sit in the I/O cells.
After the first fit report the worst paths into `*|emu|sdram|sd_cmd*`, `sd_addr*`, `sd_ba*` and `addr_latch*` first.

**If it fails, do not relax it. Neither way out is a simple retiming, and neither is designed yet:**

1. Decode the next slot from what the registers are about to become: the D inputs of `time3`/`time4`, `ramcyc`, `bus_cycle` and `MHZ8` select address, RAM and RAS, and the result is registered
   on the edge where they change today. This redesigns the RAS and address decode in `gstmcu.v`. The CPU's, video, sound and DMA addresses must be shown not to change on that edge, or need their next value too.
2. Start the frame one `clk_96` later, with `we` and `ds` still captured where they are now. The request then has two clocks. `dout` has one to its readers in place of two, and `dout64` is complete at edge 14, not 13:
   every reader of both must be traced, and the `dout` and `rom_dout` exceptions in the SDC must go.
Paths of half a clock (15.6 ns) stay timed: `register.v`, `shifter_video.v`, `CEGen.vhd`.
If a pattern in `AtariST_DE25.sdc` names nothing, the build gives a critical warning.

## Links and macros

The reason for each macro is beside it in `AtariST_DE25.qsf`. `AtariST.qsf` has no active macro and no SDC of its own; its two SDC files come from the `.qip` files.

| Data | Path |
|---|---|
| TOS, cartridge, memory clear, custom address | `MISTER_OCRAM_FIO`, `GAP` 5 |
| Pads | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Floppy images, ACSI, keyboard, mouse, status | the serial link |
| MIDI, RS-232 | nothing yet |

Not set: `MISTER_LW_EVT` (no host uses it), `MISTER_LW_KBM`, `MISTER_OCRAM_UIO`, sector and mount slots, `MISTER_DE25_DDRAM2`. `MISTER_OCRAM_UIO` would speed up ACSI with no way to stop it: see the risks.

## Size, estimated

No fit report of the DE10-Nano build was found.

| | Core | Shell | Total | Of |
|---|---|---|---|---|
| ALMs | 12,000 to 16,000 | 12,000 to 13,200 | 24,000 to 30,000 | 46,800: 51 to 64 % |
| M20K | 155 to 165 (128 are the SCP flux buffer) | 46 to 73 | 200 to 240 | 358: 56 to 67 % |
| DSP | a few | 31 to 37 | about 40 | 188 |

## Framework audit of 2026-12-24

| Fault | Here |
|---|---|
| C2 | a constraint that names nothing: the core's SDC reports it itself |
| C4 | the DE10 revision and its SDC files are named above and in `de25/sdc_disposition` |
| C6 | **check** in the `ipgen` output that `de25/core_up` gives the rates above |
| C15 | the sector path did not hold its LBA; it does now. The loaders always did |
| C16 | the shell's size is counted as measured |
| C24 | CTS reaches input 2 of the MFP; a program that uses RS-232 handshake sees its idle level |
| C33 | the PLL sites come from the ports, not from `docs/DE25_PLL.md` step 7 |
| C7, C14, C21, C22 | not used: `arcade_video`, `screen_rotate`, `video_cleaner`, `sd_card`, tape input |
| C12, C13, C20 | not used: no sector slot, no DDR, no clock made by the core's SDC |

## Risks

1. **The one-clock path from `clk_32` to `clk_96`** (request, address select, write strobes), hardest at 16 MHz with the turbo bus. If it fails, the way out is a redesign ("Constraints").
2. The SDRAM phase. Only a board can settle it.
3. **ACSI has no flow control.** Main sends up to 64 KB into a FIFO of 16 words and trusts the link to be slower than the ST's DMA (about 0.5 us a word). On this board a link word is estimated at 2 to 3 us, so it is safe but slow.
4. The keyboard's new clocking, the floppy's request order and the download pass in simulation ("Checks that were run"), with our own programs and a stand-in for Main; no Atari software has run.
5. Asynchronous clears that come from logic (`gstmcu.v`, `mcucontrol.v`, `stBlitter.sv`, `xsint`): a glitch clears a register. The DE10 has the same text; this chip's logic is faster. Watch recovery and removal.
6. Refresh with the turbo bus and overscan: four times what is needed in simulation (above); a program with another access pattern was not tried.
7. Main must have its Atari ST menu, ACSI service and, for MFMT, STX and SCP, those formats in its DE25 build. Not checked.
8. The elaboration was Verilator's, slang's and yosys's, with stand-ins for the PLLs and the HPS. Quartus Prime Pro has not read the text.

## Before a build

After every edit of the core, in this order. Tools on PATH; one at a time on a shared machine.

```
python3 -I tb/de25/atarist_same.py         # the DE10 text, names, connections. Seconds
sh   tb/de25/st_top.sh F                   # GHDL, Verilator, yosys with slang: de25_top with this core's macros, 9 planted faults. 5 minutes
bash tb/de25/st_sdram.sh                   # Icarus 12: a strict chip model, both tRAS readings, phases, 6 planted faults. 1 minute
sh   tb/de25/st_ikbd.sh rom                # Icarus 12: the keyboard against the DE10 text with Atari's ROM, 2 planted faults. 8 minutes
sh   tb/de25/st_ikbd.sh random 400 8       # the same with random programs, 3 planted faults. 6 minutes on 8 CPUs
sh   tb/de25/st_fdc.sh                     # Verilator 5: the floppy with two drives and a slow Main, 5 planted faults. 30 minutes; `st_fdc.sh 24`: 4
sh   tb/de25/st_sys.sh                     # GHDL, Verilator 5: the whole core running a 68000 program, 5 planted faults; `short`: 7 minutes
```

`tb/de25/de10_same.sh` needs the framework's history, which this repository does not have; it was not run here, and `atarist_same.py` covers the core's own files.
`tb/offstate.sh` cannot pass in a core's tree: its checks of `sys/` pass, then it asks for the Template's own `files.qip` and `Template.qsf`.

For the DE10-Nano, with Quartus 17.0.2: `quartus_sh --flow compile AtariST`, then a check on a board.

Then a build with `de25/tools/build.sh AtariST_DE25`, and `python3 -I de25/tools/port-check.py --post AtariST_DE25`. In the first reports look at: warnings 16746, 16754, 16788 and 13410, nets with two drivers,
the contents of the ROMs (`microrom.mem`, `nanorom.mem`, `ikbd.hex`), registers in the I/O cells of every SDRAM pin (also `sd_cmd`, which powers up at 7), unexpected clocks, the paths to `*|emu|sdram|*`.

## Checks that were run

| Check | Result |
|---|---|
| `tb/de25/atarist_same.py` | passed, 3427 checks: the DE10 text of 31 files under 54 macro sets, names before their declaration, double declarations, named connections, the file list. Planted port and text faults were caught |
| `de25/tools/port-check.py --pre AtariST_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | passed, 30 listed, all in the framework or for want of a baseline and a fit |
| `tb/de25/static.sh` | passed, 10712 checks. The `emif_hps_*` pins are not checked without the baseline |
| `st_top.sh F` | passed: 0 findings of Verilator, slang and yosys; every open pin, narrow connection and early name is allowed one by one in `st_top_check.py`; 9 of 9 planted faults named. It found the blitter's latch ("Other edits") |
| `st_sdram.sh` | passed: 60,000 random frames an arm, 23,068 reads and 11,133 ROM words right, no violation with either reading of tRAS, also at 6.5 ns; at 1.5 and 9.8 ns the model fails, as it must; 6 of 6 faults |
| `st_ikbd.sh rom`, `random 400 8` | passed: the same as the DE10 text over 2.2 million `clk_2` with the ROM, 6.6 million with random programs (all 256 opcodes); faults seen |
| `st_fdc.sh 300` | passed: 1,200 sectors with MFMT and SCP images in the other drive, none wrong. Upstream's text fails the same run (53,892 and 45,740 errors): "Upstream's, for the record" is real; 5 of 5 faults |
| `st_sys.sh` | passed: `emu` with the framework's `hps_io` and a 68000 program of our own. The two texts are the same clock by clock for ST, STE, Mega STE and "STEroids" (213 windows of 32,768 `clk_32` each) and for an STE that reads and writes the floppy (1,556 windows); at `GAP` 5 all 8,192 words arrive, also when the download ends at once; refreshes above; 5 of 5 faults. The keyboard's program was random bytes. Only the cycle's last read data are compared: before that upstream also latches the idle pins after a WRITE |
| `tb/offstate.sh` | every check of `sys/` passed |
| the framework's own benches (`tb/de25/all.sh`) | not run in this tree: they test `sys/`, which is the framework's |
| framework files against `dddef12` | the same, but for the three a port replaces: `de25/files_de25.qip`, `de25/rtl/pll.sv`, `de25/sdc_disposition` |

## Board test plan

1. The SDRAM phase, first: sweep as above with a memory tester at 96.25 MHz.
2. TOS 1.04 (192K), 1.62 and 2.06 (256K) load and start; a cartridge image; each RAM size, checked with a memory test on the ST.
3. Keyboard, mouse with wheel, joysticks in both ports, F11 for the STe ports. Typing during disk access.
4. 50 and 60 Hz colour, 71 Hz monochrome, the scandoubler, the crop and scale options.
5. Overscan and sync-scroll demos (Enchanted Land, Cuddly Demos, Overscan Demos), beside a DE10-Nano.
6. STe: blitter, hardware scroll, DMA sound at each rate. Mega STE at 16 MHz with the cache, an hour of a memory test: risks 1 and 6.
7. Viking at 1280x1024 with its driver.
8. `.st` images: read, write, format; compare the image on the PC. Two drives, copying from one to the other; then the same with an MFMT or SCP image in the other drive.
9. ACSI: copy 10 MB each way and compare, at 8 and 16 MHz: risk 3.
10. Cubase 2 and 3 with their dongles start. MIDI through the serial lane.

## Framework requests

- Done in dddef12: the serial lane to `UART_*`, 31250 baud for MIDI and 1200 to 19200 for RS-232.
- **A writable disk lane** for two slots, 1 to 32 blocks a request, with one LBA shared by the slots.
- Later, a fast lane for core-specific `EXT_BUS` data with a wait, for ACSI. The wait needs a time limit, or a stopped DMA would hang the link.
- The measured time of one word on the DE25's serial link: risk 3 depends on it.
- The benches' `de25_pll_core` stub has one output and no `permit_cal`; a core with an SDRAM on the cascade needs its own (`tb/de25/st_stubs.sv`).

## Upstream's, for the record

Not reported anywhere. The first seven are handled under `MISTER_DE25`.

- `rtl/sdram.v` starts the chip without a refresh and after 4 us, not the 1 ms its comment gives; writes are 0.44 ns short of tRAS.
- A ROM slot can turn into a write while a download forces `sdram_we`.
- Downloads have no `ioctl_wait`, and the last word can be lost.
- The sector's LBA is not held, and a sector request can meet a track loader (above).
- `scp_track` starts its probe one clock after it saw the link free.
- `AtariST.sdc` relaxes the one-clock request path to two.
- `line_buf` in `linedoubler.v` is one entry too deep.
- `gstmcu.v`: `romxb` has `irom6` twice; `irom5` looks forgotten.
- `ym2149.sv`: register 15 reads `IOA_in`.

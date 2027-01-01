# MacLC on the DE25-Nano

Status: **ported, elaborated and simulated; built (fa92ad1: 38,224 ALMs, setup slack +0.500 ns), starts on a board**: see "Checks that were run".
Figures say where they come from: *traced* (followed by hand in the source), *computed*, *estimate*.

Upstream base: `0b6db88` (release MacLC_20261115). Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged in one commit. The revision is `MacLC_DE25`; the DE10-Nano's is `MacLC`.

**Waiting for others**, with the core's side complete and connected:

- **The kernel's part of the serial port** (PPP, console, MIDI). The core's side is on: `MISTER_DE25_UART`, the framework's serial lane to `/dev/ttyS1` (docs/DE25-UART.md), switched on 2026-12-25, not tried on a board.
- **The Ethernet card.** Main has no mapping for the card's 1 MB window at `0x1FF00000`, and upstream warns that a card switched on under a Main without the service hangs the boot. Seam: `MACLC_DE25_ENET` gives the card its switch and its menu lines. Without it `ena_osd` is 0.
- **A disk lane.** All seven block slots work, on the serial link.

**Not on this board:** MT32-pi, because there is no user port. `sys/mt32pi.sv` is not built, its outputs read as with no Pi attached, and its menu page is gone. A setting saved on a DE10-Nano has no effect. Analog video is absent too. Everything else is kept.

## The DE10 text

With `MISTER_DE25` undefined every file of the core reads as upstream's, token for token, under the sets of its macros. `tb/de25/maclc_same.py` checks it without a simulator.
It also checks the DE25 text: 12 files differ from upstream only by where a name is declared, and the statements the other 15 change are counted in `tb/de25/maclc_edits.py`. `-v` prints each one.
Replaced in the DE25 list only: `rtl/pll` by `de25/rtl/pll.sv`; `rtl/pll_video.v` and `sys/pll_cfg` by `de25/rtl/pll_video.sv`. Left out: `rtl/dbg_probes.sv` and `rtl/egret_behavioral.sv`, which the DE10 build does not use either.

**`sys/` is not upstream's any more, for the DE10 either.** It is the Template's at `dddef12`. With no macro defined these files differ, and the DE10-Nano build gets the changes:

| File | What the DE10-Nano gets |
|---|---|
| `yc_out.sv` | a rewritten Y/C pipeline |
| `sys_top.v`, `sys_analog.tcl` | newer top level; audio pins from registers in the I/O cell |
| `ascal.vhd` | wider output counters; the scaler's state is reset at each VSync |
| `mcp23009.sv` | the I/O board's mode switch is read twice before it counts |
| `arcade_video.v`, `hps_io.sv`, `emu_ports.vh` | rotation buffers (not used here); newer `hps_io`; five `LFB_*` inputs |
| `sys.qip` | 22 more source entries (the LW and OCRAM bridges) and `lw_bridge.sdc`. No module of theirs is used without the macros |

So **no DE10-Nano build of this branch is known to work**: it needs a Quartus 17 build and a short check of HDMI, analog audio and Y/C.
`sys/emu_ports.vh` is stored with LF line ends, by this repository's `.gitattributes`; the Template's has CRLF. The text is the same.

## Clocks

| Clock | Use | DE10-Nano | Here | Error |
|---|---|---|---|---|
| `clk_mem` | SDRAM controller | 65 MHz | 65 | 0 |
| `clk_sys` | the Mac; `clk_mem` / 2, edges aligned | 32.5 MHz | 32.5 | 0 |
| `clk_sdram` | the `SDRAM_CLK` pin only | `clk_mem` inverted | `clk_mem` + 11500 ps | |
| `clk_vid`, 640x480 | scan-out, `CLK_VIDEO` | 25.175 MHz | 25.175439 | +17.4 ppm |
| `clk_vid`, 512x384 | the same | 15.664444 MHz | 15.664557 | +7.2 ppm |

- `de25/core_mhz` is one IOPLL on `CLK_50M`: x 52 = 2600 MHz, / 40, / 80, / 40. `de25/vid_mhz` is x 287 / 5 / 114, `de25/vid_alt_mhz` x 99 / 2 / 158. No core clock comes from the trimmable V16 input.
- **Pixel clock.** Upstream retunes one PLL when the monitor setting changes. Here both rates run all the time and `de25_clkmux` selects, as in the PSX core. The third rate upstream has a counter value for (58.7 MHz, Portrait) cannot be selected in either build: the monitor is 2 or 6.
- Upstream's quiet window is kept: the picture is off for about 84 ms from the change. The selector moves 5 us after it goes off, so no frame has two rates. The setting changes only while the Mac is in reset.
- Sites, those of the PSX core but for `pll_audio` (its reference, `CLK_50M`, starts at the release, and an HVIO PLL does not lock on that): `pll_core` `IOPLL_X63_Y0_N91`, `pll_vid` `X106_Y2_N346`, `pll_vid_alt` `X121_Y31_N846`, `pll_pix` `X106_Y53_N346`, `pll_ddr` `X1_Y3_N346`, `pll_audio` `X63_Y0_N0`.

## Memory plan

| Data | Where |
|---|---|
| 2 or 10 MB of RAM, ROM, floppy image, VRAM's CPU side | the SDRAM on the board, one chip. No add-on module |
| Video RAM (384 KB), SCSI and CD buffers, palettes, fetch cache, Egret | block RAM |
| HPS DDR | the Ethernet card's mailbox, 1 MB at `0x1FF00000`. The card is hidden from the Mac for now, but the module still writes one zero word there (`0x1FF20008`) after a reset, as upstream does with the card off: **the window must stay reserved** |
| LPDDR4 bank B | not used |

## SDRAM

T = 15.385 ns, CAS latency 2, single words, 8 clocks an access. E0 is the clock edge that sends ACTIVE.

| Rule (IS42VM16320G-6) | Limit | Here |
|---|---|---|
| Clock period at CL2 | 10 ns | 15.4 |
| ACTIVE to READ or WRITE | 18 ns | 2 T = 30.8 |
| ACTIVE to precharge | 42 ns | 3 T = 46.2 |
| ACTIVE to ACTIVE | 60 ns | 8 T = 123 |
| REFRESH to anything | 80 ns | 6 T = 92.3 |
| Refresh period | 7.8 us | at 4.6 us when idle, forced at 7.4 us; a floppy guard can add to it |
| Start-up | 200 us, 8 refreshes | 221 us, 8 refreshes, LOAD MODE with BA = 0. Upstream: about 118 us, BA as the last access left it |

- **The re-start.** Upstream runs the start-up again on a menu reset. LOAD MODE then went out with the last access's bank, and bank 2 is this chip's extended mode register. BA is 0 now.
- **It waits for the access in progress.** `reset` is loaded only with `seq_busy` and `ref_busy` low, and nothing starts meanwhile. Upstream cuts an access off: a row stays open for the whole start-up, and a write that was already acknowledged can be lost.
- **Read capture.** Upstream takes the pins on the falling edge E5.5. By the data sheet the word has ended there at this clock. Here a rising edge takes them at E5 and the next register follows at E6; `cpu_dout` and `eth_dout` load at E7 as before.
- **The floppy word** is in `dout` from E6, half a clock before upstream's; `floppy.v` takes it at E7. The load condition is used directly, not through upstream's `flp_cap`, which would make it one clock late.
- **The floppy address.** Upstream feeds it to the controller unregistered from `memoryAddr`, whose multiplexer also carries the CPU's whole address translation. That leg is never used in a floppy window, but it would be timed in one `clk_mem`. Here `addrController_top` has an output with the floppy's address only, `flpAddr`: the same value whenever `flp_win` is high.
- Data pins: an output register loaded on every clock and an enable of its own, in place of `inout reg` with Z in it. The command register powers up as NOP.
- No `ready` output is needed. *Traced*: CPU, download, floppy loader and Ethernet hold their requests until an acknowledge that cannot come during the start-up.

**Capture phase.** Start: 11500 ps. Computed window with an assumed 5 ns round trip: 7.9 to 14.4 ns. Half a period (7692 ps) is outside it. Sweep on a board: 7700, 8500, 9500, 10500, 11500, 12500, 13500, 14300 ps, then put the middle into `de25/core_mhz`.

## Downloads

The ROM is the only download (menu entry `F0`, `boot0.rom`). *Traced*, in `clk_sys` clocks: `ioctl_wait` is up two clocks after the lane's strobe, and `GAP` 5 allows that. After the SDRAM's acknowledge the next word cannot come before the last one's request has dropped.
Floppy images are block devices in this core: they are read into SDRAM over their slot.

## Egret

The Egret is a 68HC05 running its own firmware. Upstream reads its ROM and RAM in the same clock, which costs logic or MLABs. Its CPU moves on one `clk_sys` in eight, and address and `datain` matter only then (`m68hc05_core.sv`, `always_ff`, `cen`).
So here both are M20Ks with a registered read, ready seven clocks early. RAM has one write port, fed by the boot copy or the CPU in upstream's order; a byte written on the clock of the read is taken from the write.
`pram` stays in MLABs, because its two readers take the byte in the same clock. **Open: whether its `$readmemh` contents survive in an MLAB.** The first synthesis report tells. If not, the Mac starts with an empty PRAM until one is loaded.

## Other edits

- 331 names in 22 files were used before their declaration, about half of them buses. Quartus Prime Pro makes such a name an undriven one-bit net with only a warning. They are declared after the module header; `tb/de25/fwdref_scan.py` finds none now, but for two false hits listed in `maclc_edits.py`.
- `cd_audio.sv`'s `bin2bcd` is right here and wrong upstream: **CD times and track numbers from 10 up read correctly on this board and not on the DE10-Nano** ("Upstream's, for the record").
- `scc.v`: two registers were cleared by `reset` and `reset_a` (`reset_b`), two asynchronous controls; `reset` is a term of the other, so one is left. `swim.v`: `dataOutLo` got both kinds of assignment in one block; one now.
- `ncr5380` and `dataController_top` used a body parameter in their port lists; it is in the header. `io_lba` was an `output reg` driven by instances. Two multiplexers were `always` with no event; they are `always_comb`.
- `disk_act`'s counter had an initial value inside an `always` block, which Pro applies on every clock.
- `scsi_dpram` is the framework's `a5_tdp` with the prefetch controller unchanged. M10K is M20K at the other seven sites. `rxuart.v` and `txuart.v` restore `default_nettype`.

## Constraints

| Upstream (`MacLC.sdc`, named in `MacLC.qsf`, not in `files.qip`) | Here (`MacLC_DE25.sdc`) |
|---|---|
| two clocks inside the TG68K kernel, by entity name | the same, by instance: `*|emu|tg68k|tg68k|*` |
| two clocks into `periph_din_reg` | the same |
| the pixel clock asynchronous to all others | core clocks against both pixel clocks; the two pixel clocks exclusive |
| false paths to the `*_meta` registers | the same, and two more first flops: `sdram|init_s[0]` and `pix_alt_s1` |
| generated SDRAM clock and I/O delays | dropped: written on Cyclone V pins, and the clock is a PLL output now |
| false paths to `tbyp_meta`, `tsel_meta` | left out: their inputs are tied to 0, so the registers are constants |

`clk_sys` to `clk_mem` stays at one `clk_mem`, as upstream insists. If a pattern names nothing, for a clock group, a multicycle or a false path, the build gives a critical warning.
**Read those warnings first.** Upstream had fits that met timing and still damaged data; a kernel exception that matches nothing would make timing fail instead.

## Links and macros

The reason for each macro is beside it in `MacLC_DE25.qsf`. `MacLC.qsf` has one active macro, `USE_ASC_AUDIO`: without it the sound chip is a stub.

| Data | Path |
|---|---|
| ROM | `MISTER_OCRAM_FIO`, `GAP` 5 |
| OSD | `MISTER_OCRAM_OSD` |
| SCSI disks, CD, PRAM image, Toolbox, floppy, keyboard, mouse, status | the serial link |
| Serial port | the framework's serial lane |
| Ethernet | nothing yet |

Not set: `MISTER_LW_EVT` (no host uses it), `MISTER_LW_KBM`, `MISTER_LW_PAD` (no joysticks), sector and mount slots (they only read, with one block size), `MISTER_DE25_DDRAM2`.

## Size, estimated

DE10-Nano: 503 to 513 of 553 M10K, and 29,563 of 41,910 ALMs, from upstream's documents. **The ALM figure is a fit of 2026-08-15, three months before the release ported here.** Added after it: the demand-start SDRAM service and the fetch cache (August), the SONIC front end and DMA engine of the Ethernet card (August; only 441 ALMs are counted for them) and floppy writing and formatting (September). No later fit is on record, so the upper end of 86 % may be too low.

| | Core | Shell | Total | Of |
|---|---|---|---|---|
| ALMs | 21,800 to 26,800 | 12,900 to 13,200 | 35,000 to 40,000 | 46,800: 75 to 86 % |
| M20K | 235 to 250 (192 are video RAM) | 46 to 57 | 285 to 305 | 358: 80 to 85 % |
| DSP | a few | 31 to 37 | about 45 | 188 |

If logic is short: the twelve 256 x 8 planes in `cd_audio.sv` from MLAB to M20K, then the levers in `MacLC_DE25.qsf`. No feature is dropped.

## Framework audit of 2026-12-24

| Fault | Here |
|---|---|
| C2 | the core's SDC reports a pattern that names nothing |
| C4 | Done with the framework at dddef12: `port-check.py` reads `MacLC.qsf` (`de25/de10_revision`), and `MacLC.sdc` has its line in `de25/sdc_disposition` |
| C6 | **check** in the `ipgen` output that the three PLLs have the rates above |
| C15 | *read*: every slot holds LBA, direction and count from request to acknowledge |
| C16 | the shell's size is counted as measured |
| C24 | `UART_DSR` goes to `UART_DTR` only |
| C33 | the PLL sites come from the PSX core, not from `docs/DE25_PLL.md` step 7 |
| C7, C13, C14, C20, C21, C22 | not used |

## Risks

1. **Fits that meet timing and still damage data.** Upstream had several. Check every exception in the timing report and test more than one seed.
2. The SDRAM phase and window at 65 MHz. Only a board can settle them.
3. **Disk speed.** *Computed*, not measured: 512 bytes take about 0.7 ms on the serial link here against 0.15 ms on the DE10-Nano. A CD audio frame takes 3.3 ms of every 13.3 ms, so CD audio with a busy disk may stutter.
4. Size: the estimate starts from an old fit ("Size, estimated") and may be low. Near the top of the range timing gets harder.
5. `pram` contents in an MLAB ("Egret").
6. Main must be recent: upstream asks for 2026-10-10 or later for CUE and CHD images, Toolbox and the changer. The DE25 build of Main was not checked.
7. The simulations do not run the whole Mac: `mlc_emu.sh` has no Mac ROM and no Egret program, so its CPU stays in reset. CPU, SDRAM, fetch cache and Egret are tested one by one.

## Checks

The tools must be on PATH (GHDL, Verilator 5, yosys with slang, Icarus 12). `F` adds the planted faults; each counts only if the good file passed first and the message is the one it must cause.

```
python3 -I tb/de25/maclc_same.py           # the DE10 text, the moved declarations; after every edit
sh   tb/de25/mlc_top.sh F                  # de25_top with this core, its macros and its VHDL; 2 to 10 minutes on 8 CPUs
sh   tb/de25/mlc_moves.sh ; sh tb/de25/mlc_moves.sh F
bash tb/de25/mlc_sdram.sh                  # strict chip model, all four users, 40 re-starts
sh   tb/de25/mlc_emu.sh F                  # emu with real clocks: the ROM download, the change of monitor
sh   tb/de25/mlc_egret.sh                  # needs Apple's Egret ROM from this repository: keep it on your own machine
sh   tb/de25/mlc_bcd.sh
bash tb/de25/mlc_upstream.sh               # upstream's benches on both texts; tb_ism_sony takes 20 minutes
```

`tb_dl_cpu_seam` is upstream's test of the CPU against the download port, written after a floppy mount crashed the Mac. Its header names `TB_REAL_SDRAM` for the real controller, but the file does not have it, so `tb/de25/mlc_dl_ram.sv` puts `rtl/sdram.v` behind the bench's memory ports.
Upstream's benches that `mlc_upstream.sh` leaves out:

| Bench | Why |
|---|---|
| `tb_ism_copytest`, `_crctest`, `_gaptest`, `_race`, `_sweep` | need `floppy_all.hex`, a disk image that is not in the repository |
| `tb_ism_read`, `tb_ism_reinit`, `tb_sense` | need `track0.hex`, the same |
| `tb_mul_modes` | compares two versions of the TG68K kernel; this port does not change the kernel's files |

**Not run:** `tb/offstate.sh`, `tb/de25/de10_same.sh` and `tb/de25/all.sh`. They test the framework, whose files are those of `dddef12` here; the first two want the Template's own files or history.

**Owed.** For the DE10-Nano, with Quartus 17.0.2: `quartus_sh --flow compile MacLC`, then a check on a board.
For the DE25-Nano: `de25/tools/fetch-baseline.sh`, a build with `de25/tools/build.sh MacLC_DE25`, and `python3 -I de25/tools/port-check.py --post MacLC_DE25`. In the first reports look at: the worst paths into `sdram|sd_addr`, `sd_ba` and `col_q` (none may start in `tg68k`), warnings 16746, 16754, 16788 and 13410,
the contents of the ROMs (`egret_rom.hex`, `egret.pram`, the key table in `ps2_kbd.sv`), RAMs that became registers, and registers in the I/O cells of every SDRAM pin.

## Checks that were run

On 2026-12-24 and 25.

| Check | Result |
|---|---|
| `maclc_same.py` | passed, 7584 checks: the DE10 text of 27 files under 360 macro sets, moved declarations, names before their declaration, double declarations, named connections, the file list |
| `mlc_top.sh F` | PASS: `de25_top` with the project's macros and the VHDL; every undriven, implicit, doubly driven or truncated net, open pin, latch and loop of the core is absent or allowed by file and name with a reason; 11 of 11 planted faults named. PASS also with both seam macros |
| `mlc_moves.sh`, `F` | PASS: the 21 modules whose text the macro changes, all but `sdram`, `egret_wrapper` and the RAM forms, are proven equal to upstream's. Three edits are made on both sides first, so they are not proven by it: `bin2bcd`, and the forms of `scc.v`'s two resets and `swim.v`'s `dataOutLo` (*read*: the same function); `flpAddr` is `memoryAddr` in every floppy window; 6 of 6 faults |
| `mlc_sdram.sh` | PASS: 115,554 accesses, 41 start-ups, 0 wrong words, 0 violations, longest refresh gap 6.2 us, 7 of 7 faults |
| `mlc_emu.sh F` | PASS: 8192 words loaded at `GAP` 5 from the PLL's lock on, all right in the chip; both monitors' rates, lines and fields, 83.9 ms of quiet around each change, no short clock; 4 of 4 faults |
| `mlc_egret.sh` | PASS: 2,000,105 enables, all outputs and the RAM as upstream's, the 68k released and the PRAM copied; 3 of 3 faults. The one-second timer is shortened on both sides, as in upstream's simulation |
| `mlc_bcd.sh` | PASS: 0 of 100 wrong here, 90 of 100 in upstream's text |
| `mlc_upstream.sh` | PASS: 11 benches print the same on both texts, `tb_ism_sony` included; `tb_icache_seam` and `tb_dl_cpu_seam` pass on the real controller, each old fault is caught |
| `de25/tools/port-check.py --pre MacLC_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict` | passed with the HPS baseline in place, 30 listed, all in the framework or for want of a fit |
| `tb/de25/static.sh` | passed, 12632 checks (10712 without the baseline) |
| framework files against `dddef12` | the same, but for `sys/emu_ports.vh`'s line ends and the three a port replaces: `de25/files_de25.qip`, `de25/rtl/pll.sv`, `de25/sdc_disposition` |

## Board test plan

1. The SDRAM phase, first: sweep as above with this controller, not with a memory tester's.
2. System 6.0.8, 7.1 and 7.5.5 start, with 2 and 10 MB. A long session in the Finder: damaged icons are how upstream saw bad fits. QuarkXPress typing, upstream's own test.
3. **"Apply and reset" twenty times, also during and after floppy use**: the SDRAM re-start.
4. Both monitors at every depth, and the change between them.
5. SCSI disks: copy 20 MB each way and compare. Toolbox folder. CD data, CD audio, then CD audio while a disk is busy: risk 3.
6. 800K and 1.44M floppies: read, and with "Floppy writes" on, write and format; compare the image on the PC.
7. PRAM: a changed setting is there after a power cycle; "Clear PRAM and reset". A start with no PRAM image: risk 5.
8. Sound, keyboard, mouse, the clock against a watch for an hour.
9. Serial once the kernel has its part; Ethernet only after its seam can be switched on.

## Framework requests

- Done in dddef12: the serial lane to `UART_*`, 57600 and 115200 baud for PPP and console, 31250 for MIDI.
- **A writable disk lane** for seven slots, both directions, 512-byte blocks and the CD's 2352-byte bursts.
- **From Main, not the framework:** a mapping for the Ethernet card's window, shared with other cores that have a network card.
- `port-check.py` should read the DE10 `.qsf` for SDC files, not only `files.qip`.
- An answer, from one build, on whether an MLAB keeps `$readmemh` contents.
- The benches' `de25_pll_core` stub has one output, and there is none for the video PLLs and the selector; this core has its own (`tb/de25/mlc_stubs.sv`).

## Upstream's, for the record

Not reported anywhere. The first four are handled under `MISTER_DE25`.

- `rtl/sdram.v` sends LOAD MODE with the bank of the last access. It matters only for chips with an extended mode register.
- A re-start of the SDRAM can cut off an access, also an acknowledged write.
- The read capture at E5.5 is past the end of the word by the data sheet; it appears to rely on the bus holding its value.
- `cd_audio.sv`'s `bin2bcd` joins 4 bits and 8 bits and returns the low 8: the tens are lost, so 90 of the numbers 0 to 99 are wrong (95 gives 05). It writes the last track, the minutes, seconds and frames of the vendor TOC answers (0xC1) and of the full TOC. *Simulated* (`mlc_bcd.sh`); corrected under `MISTER_DE25`.
- `scsi.v` adds 1 to `lba` at the end of every acknowledge, also for CD audio blocks, which `ca_grant` allows during a READ. The next data sector would be one too far. *Read*, not reproduced; the same on both boards, so left alone. Test on a DE10-Nano first.

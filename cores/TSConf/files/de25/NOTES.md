# TSConf (ZX Evolution, TS-Conf) on the DE25-Nano

Status: **ported, elaborated and simulated, built (8dcb05e: 22,105 ALMs, setup slack +0.018 ns), starts on a board**: see "Checks that were run".
Figures say where they come from: *traced* (followed by hand in the source), *calculated*, *simulated*, *board* (another core's result on this board), *estimate*.

Upstream base: `a625a30`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged in one commit. The revision is `TSConf_DE25`; the DE10-Nano's is `TSConf`.
`TSConf.qsf` sets no `VERILOG_MACRO`. `files.qip` lists one SDC, `TSConf.sdc`, ported as `TSConf_DE25.sdc`. The options in `rtl/tune.v` are the same on both boards.

No feature was removed. What works differently until the framework or the board offers it is under "Needs framework".

## The DE10 text

Every change to an upstream file is under `` `ifdef MISTER_DE25 ``. With the macro off, each file is upstream's token stream, under every combination of the macros it tests: `tb/de25/tsconf_text.py`, part A.

## Clocks

One fixed IOPLL on BF23's 50 MHz. `de25/core_mhz` gives the frequencies and the IP picks the counters; expected: x 252 / 5 = 2520 MHz VCO. All outputs are exact, 0 ppm, with any VCO that is a multiple of 168 MHz. The trimmable V16 input feeds the HDMI pixel clock only.

| Output | Use | DE10-Nano | Here |
|---|---|---|---|
| 0 | `clk_sys`: SDRAM controller, General Sound, host link, SD card | 84 MHz | 84 MHz, C 30 |
| 1 | `CLK_VIDEO` | 56 MHz | 56 MHz, C 45 |
| 2 | `fclk`: the machine | 28 MHz, `clk_sys` through a clock gate | 28 MHz, C 90 |
| 3 | `SDRAM_CLK` pin only | `clk_sys` inverted (5952 ps) | 84 MHz, asked 6878 ps late, C 30 |

**fclk.** The Cyclone V clock gate has no counterpart here, and a PLL output has the same edges. Two facts must stay true: each rising edge of `fclk` is one of `clk_sys`, and `ce_28m` reads 1 at exactly that edge. The first is the PLL's (one VCO,
phase 0; the analyser checks set-up and hold between the two). For the second, `t28` toggles on `fclk` and an edge detector on `clk_sys` finds it. Traced, E0 being an `fclk` edge and E1 to E3 the next `clk_sys` edges:
`t28` changes after E0, `ce_28m_p` is 1 after E1, `ce_28m` is 1 after E2, so E3, the next `fclk` edge, reads 1 and E1, E2 read 0. `ce_28m` now has a full 11.9 ns; the DE10 makes it on the falling edge and has half of that.
`fclk` has a 50 % duty cycle, not 1/6. Its falling edge is used in `zclock.v` and `jt12_div.v`; both results are read at the next rising edge, so nothing changes, and each half path has 17.9 ns.

Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`: the ones other cores have fitted with.

## SDRAM (`rtl/dram/sdram.v`)

One slot is 12 clocks of 11.905 ns, with two fixed windows: port 1 (CPU, video, tiles, sprites, DMA, loader) in bank 0, port 2 (General Sound) in bank 1. CAS latency 2, single accesses, auto precharge.
The data-sheet limits below are those the SNES port uses for the IS42VM16320G-6; the sheet was not read again.

| Clock in slot | State | Port 1 | Port 2 | Idle slot |
|---|---|---|---|---|
| 0 | 25 | ACTIVE | | REFRESH |
| 2 | 27 | READ or WRITE | | |
| 3 | 28 | | ACTIVE | |
| 5, 6 | 30, 31 | word taken at the pins, then in `port1_do` | READ or WRITE (6) | |
| 9, 10 | 22, 23 | | word taken, then `port2_do` and ack | |
| 11 | 24 | next request taken, with `cyc` | the same | |

| Rule | Limit, ns | Here, calculated |
|---|---|---|
| ACTIVE to READ or WRITE | 18 | 2T = 23.8 |
| ACTIVE to ACTIVE, other bank | 12 | 3T = 35.7 |
| the same bank again | 60 | 12T = 142.9 |
| WRITE to the next ACTIVE or REFRESH | 30 | 6T = 71.4 |
| REFRESH to the next command | 80 | 12T = 142.9 in play, 7T = 83.3 at start-up |
| PRECHARGE to REFRESH | 18 | 3T = 35.7 |

**What changed against upstream's text**

- *One refresh in an idle slot, not two.* Upstream sends a second one in state 31, 6T = 71.4 ns after the first and before the next command. This chip needs 80. The need is 1 slot in 54.7 (2,621 of the 143,360 in a 48.8 Hz frame).
- *Column bit A9 is 0.* Upstream drives `x` in states 27 and 31, because the DE10-Nano's 32 MB chip has 9 column bits. This one has 10. Synthesis could choose 0 in one state and 1 in the other; General Sound's ROM is written in
  state 27 and read in state 31, so General Sound would read empty memory without an error anywhere.
- *Start-up.* 200 us of NOP after the PLL locks, PRECHARGE of all banks, 8 refreshes 7T apart, mode register 0x220 with BA = 0. Upstream has no wait, closes one bank and refreshes twice. The chip keeps its state when another core is loaded,
  so a bank may well be open. `sdr_cmd` powers up as NOP.
- *`ready`.* It holds the machine in reset and `ioctl_wait` high: the arbiter drops its loader byte at the next `cyc`, started or not (`arbiter.v`, `loader_wr0`), so a byte sent before that would be lost.
- *Data pins.* `dq_o` and `dq_oe` are registers. `dq_o` loads on every clock: an enable on it cannot be routed beside `dq_oe` in the I/O cell (the Minimig port's second fit).

**Nothing moves in time.** `port1_do` loads at clock 7 after the request's edge and is read at clock 9, `fclk`'s `c2` edge. The CPU, video, tiles, sprites and DMA see upstream's timing in every speed mode.
`SDRAM_A[12:11]` also drive the two mask pins, as upstream has it. Port 2's row bits at clock 3 can only mask the pins' word after port 1's; traced.

**Clock phase, calculated.** The word is sampled 3T after READ leaves, as in the NES and SNES ports. With an access time of 8 ns, a hold of 2.5 ns and the round trip their board results give (4.8 to 5.5 ns), 4.6 to 10.3 ns should work.
Start: **6878 ps asked** (208 degrees, the NES port's clean setting). A phase moves in steps of an eighth of a VCO period, 49.6 ps at 2520 MHz, so expect about 6895 ps (139 steps); at the other possible VCOs it lies between 6820 and 6909 ps.
The sweep in simulation agrees: with 4.8 ns of round trip 5.0 to 10.5 ns pass, with 3.0 ns 6.5 to 10.5, with 7.0 ns 3.0 to 8.5. All three hold from 6.5 to 8.5 ns, so 6.9 ns is near the lower edge if the board is faster than assumed;
7.5 ns is the middle. Sweep on the board, on that grid: 4514, 5506, 6498, 6895, 7490, 8482 and 9524 ps.

**Refresh when busy.** As upstream, only idle slots refresh, but with **half of upstream's supply**: one refresh in an idle slot, not two. This port needs 1.8 % of all slots idle (neither port asking), upstream 0.9 %.
Two that keep 80 ns to each other and to the next command do not fit in one slot (14 clocks of 12). RAM-to-RAM DMA takes every free slot, up to 28 ms for one transfer, and software can chain transfers. On this board SNES data survived 1 s without refresh and was lost at 4 s (*board*).
Refreshes are not stolen from other users: that would change the machine's timing. Board test 8 counts them under load.

DDR is not used by the core. There is no `MISTER_DE25_DDRAM2`.

## Block RAM

`de25/rtl/tsconf_dpram_a5.sv` has the module name and ports of `rtl/dram/dpram.v`, because Agilex 5 refuses `altsyncram`'s two-port mode. Data arrives one clock after the address, as before.

| RAM | Form |
|---|---|
| CPU cache (2), General Sound cache (2), `video_tsline0/1`, `video_vmem`, `video_sfile`, `video_tmbuf` | A writes, B reads, **old data** when both meet, contents 0 |
| palette `video_cram` | the same, with `de25/rtl/video_cram.hex` |
| RTC memory `CMOS` | both ports read and write, `de25/rtl/CMOS.hex`; the Minimig port's text, which runs on the board |
| `trdos504T_3DXX` ROM | the framework's `a5_spram_sz` with upstream's `.mif` |

- *Why old data.* Upstream says "don't care". `gs_top.v` writes tag and data while it reads the same address. With old data the next clock is still a miss and the byte comes from the SDRAM register, which is right;
  a new tag with stale data would be a false hit. The framework's `a5_dpram` and `a5_tdp` leave this case undefined, so they are not used. `zmem.v` covers the same clock with `cpu_latch`.
- With one writer the second write port is open and nothing reads it; it is a plain input (a `tri0` there stopped yosys, and Quartus Prime Pro was never asked).
- The two writers of `CMOS` never meet: the loader writes only while the Z80 is in reset.
- The `.hex` files are upstream's `.mif` contents: `tb/de25/tsconf_hex.py` checks them. **Paths are from the project folder. See in the first synthesis report that all three contents were read.** Missing CMOS contents would show only as
  wrong colours, because the checksum logic writes a valid sum over zeros.

## FIFOs

`scfifo` becomes `snes_fifo_a5` (show-ahead, one clock), copied from the VIC20 port. ZiFi: 8192 and 256 bytes, used directly; `usedw` reads 0 when full on both. Its start values need `VERILOG_CONSTANT_LOOP_LIMIT` in the qsf.
The keyboard's FIFO has no show-ahead: a register takes the word at the read, so `fifo_q` is right one clock after `rdreq`. `keyboard.v` shows `fifo_q` as long as the byte is not acknowledged, and the RTC acknowledges many clocks later (traced),
so one clock more or less has no effect.

## Resets made synchronous

A comparator's output can glitch while its inputs change, and upstream uses two as asynchronous resets. Static timing does not see it.

- `zint.v`, `intctr`: cleared at the clock while `int_start_frm` is 1. `int_frm` gives `int_start_frm` priority over the counter's end, so `int_n` is the same in every clock. (`boost_start`, which could differ, is not built.)
- `video_ts_render.v`: `cyc`, `pix_cnt` and `tsr_rld` clear at the clock and are masked while `reset` is 1. The mask matters: `cyc[4]` feeds `dram_req` in the same clock, and without it the arbiter would grant one more sprite slot.

## Quartus Prime Pro

| What | Where | Done |
|---|---|---|
| Names used before their declaration: an undriven 1-bit net, without an error (16746, 16788) | 40 in `TSConf.sv`, `tsconf.v`, `zifi.v`, `gs.v`, `gs_top.v`, `zmem.v`, `kempston_mouse.v`, `jt12_top.v`; the structs `self` and `signals` in OPL3's `channels.sv` | declared above |
| Initial value inside an `always`: applied on every clock (16754) | `TSConf.sv` 5, `turbosound.sv` 2 | module scope |
| `inout reg` | `sdram.v` | a wire and two registers |
| Open inputs | `dma` `ide_in`, `ide_stb`; `turbosound` IOA, IOB; `T80pa`'s | 0, or the VHDL's default |
| `` `default_nettype none`` left on | `saa1099.sv`, `afifo.v` | `wire` again at the end |
| `dc_blocker` beside the framework's `DC_blocker` | `mixer.v` | renamed `tsconf_dc_blocker` |
| Properties outside `translate_off` | OPL3 `control_operators.sv` | not read |
| A `unique case` over a one-hot state with no default: a latch if a tool does not honour `unique` | OPL3 `envelope_generator.sv`, `requested_rate_p0` | a value before the case |
| Start value in the declaration of an `always_comb` output | OPL3, 6 outputs | upstream's text kept: one driver; if Quartus refuses it, it is an error and not silent: drop the start value under the macro |

`rtl/T80` is upstream's text. Seven of its wrappers, `copper.v`, `jt12.vhd` and `dpram.v` are not in `de25/files_de25.qip`: nothing uses them.

## The start without Main's pulse

Upstream holds the machine in reset until the host raises and drops `status[0]` once (`nvram_initial_load_pending`). If that never comes the screen stays black. Here the hold also ends 1.6 s after the main ROM's download (index 0).
At that moment the NVRAM loader runs once, so the machine starts with the OSD's NVRAM options, as after a pulse, and not with those of `CMOS.hex`. Traced: `nvram_hold_end` is 1 for one clock, in which `nvram_hold` still holds the reset;
from the next clock `nvram_state` holds it until both checksum bytes are written. `pending` stays set, so a later pulse loads the settings again. With the usual pulse `pending` is 0 by then and nothing changes.
Simulated (`tsconf_lock.sh nopulse`, the hold cut to 0.8 ms): the machine runs, with the same CMOS contents as after a pulse; upstream's text stays in reset; without the loader's run the contents differ.

## Links and macros

The reason for each macro that is set is beside it in `TSConf_DE25.qsf`; those left out are explained here.

| Data | Path |
|---|---|
| Pads | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Disk image, both ROMs, keyboard, mouse, clock, settings | the serial link |

- **`MISTER_OCRAM_FIO` must stay off.** The arbiter keeps one byte and writes it up to 12 clocks later, and after start-up nothing holds the host. A faster lane would lose bytes without an error. The two ROMs are 96 KB together.
- **Disk.** `sd_card` holds `sd_lba` from the request to the end of the answer since the framework's `7e0db53`, which a sector lane over OCRAM needs (C15). Why the serial link needs it too: the next section.
- **The sector slot is off** because it serves reads only, and the core's one disk (slot 0) is written.
- **The mount slots are off**: they carry writes, but they are provisional, need the sector slot beside them on another slot (the core has only one), and rely on a held `sd_lba` (above).
- **`MISTER_LW_KBM` is off** because the framework calls it provisional. Keyboard and mouse use the serial link, whose rate is ample for both and which is the DE10-Nano's path.
- **`MISTER_LW_EVT` is off**: no host uses it, and it costs about 150 ALMs. `MISTER_DE25_DDRAM2` is off: the core has no DDR user.

## The card and a slow link

On the board, build 9c50731, before the correction: the boot ROM loads Wild Commander from the image, and Wild Commander then says "INI File ERROR: Device or FAT32 NOT FOUND!"; the DE10-Nano shows its file list. `sys/sd_card.sv` has the cause, in upstream's text as well:

- For CMD18 `sd_card` reads one sector ahead. The ROM and Wild Commander read one sector with CMD18 and end it with CMD12, so each time the host still works on a sector nobody wants.
- The next command sets `sd_buf` to 0 and `sd_lba` to its own number at once. If the host is not done, the falling `sd_ack` of the old sector counts as the new command's first sector, `sd_lba` goes up by one, and the
  machine gets the sector before, or a mixture. For sector 0 the host is asked for sector 1, and there is no partition table in it.
- A write right after such a read can go to the wrong sector or carry other data (`tsconf_sd.sh`): with a build before the correction, use a copy of an image.
- Wild Commander takes a sector in 0.3 ms, so the host must be about as quick: 0.37 ms in all passes, 0.71 ms fails (simulated). A DE10-Nano's link needs 0.27 ms. This board's link is acknowledged word by word, about 2.8 us a byte (computed), 1.4 ms a sector.

Simulated with the real ROMs and image (`tsconf_wc.sh`): with 1.4 ms, and also with 0.6 ms, a sector, upstream's text and this one end in the board's message; with 0.27 ms both load the plug-ins.
The framework corrects it for this board since `7e0db53` (`docs/DE25.md`, site T): a new command waits until the old answer is over. With it both benches pass. Not yet tried on a board.

## Timing constraints

What became of each part of `TSConf.sdc`:

| Upstream | `TSConf_DE25.sdc` |
|---|---|
| `derive_pll_clocks`, `derive_clock_uncertainty` | the shell's |
| `fclk` as a generated clock | gone: it is a PLL clock |
| audio clock in a group of its own | the shell groups all core clocks against it |
| CPU, arbiter, DMA, video, ports to `sdram`: 3 | 3, **from `fclk` only**. `loader_wr0`, `loader_data0` and `loader_hiaddr` are on `clk_sys` and can change one clock before |
| General Sound's CPU to itself: 2 | 2 inside `u0` (the T80). `T80pa`'s own registers move on the clock after it (`CEN_n` is 1), so they keep 1 |
| 84 to 56 MHz: 2 | 2: only menu options, gamma settings and the scan doubler switch cross |
| `spi` to `sd_card`: 3 | none. `sd_card` looks at `sck` on every clock; a late one could be seen by one register and not by another |
| ports to `mc146818a`: 3 | none. The RTC writes on every clock while `WR` is 1; a late address could write another register |

The false path to `rst_sync`'s clear pins is upstream's. New: one to the first `locked` flop. Each line counts its registers and gives a critical warning if it finds none.
`port1_do` to `fclk` registers is timed at one clock (11.9 ns) and really has two. If it fails in the fit, `set_multicycle_path 2` from `port1_do*` to `fclk` is honest.

## Size, estimated

No DE10-Nano fit report was found. All figures are estimates.

| | Core | Shell | Total | Of |
|---|---|---|---|---|
| ALMs | 15,500 to 18,500 | 11,700 to 13,200 | 27,200 to 31,700 | 46,800: 58 to 68 % |
| M20K | about 29 | 46 | about 75 | 358: 21 % |
| DSP | 8 to 15 | 31 to 37 | 40 to 52 | 188: 21 to 28 % |

Core: two T80 2,600; two jt03 4,000; OPL3 3,000; the TS-Conf logic 4,000; SAA1099, mixer, RTC, keyboard, ZiFi, SD 2,300; video mixer 1,000. OPL3 has 12 small memories with asynchronous reads, about 2,500 bits; if they become registers, add up to 1,000 ALMs.
**A first fit below about 20,000 ALMs means something was swept away.** Look for General Sound first, then ZiFi.

## Needs framework

| Item | Core side |
|---|---|
| HPS serial lane (`MISTER_DE25_UART`; in the framework since `dddef12`, but it needs a kernel part that is not merged): ZiFi at 115200, MIDI out, tape input | complete and unchanged, with `UART115200,MIDI` in `CONF_STR`. Until then the shell holds `UART_RXD` at 1: software finds ZiFi's registers and hears no answer, as on a DE10-Nano with nothing attached. One line in the qsf switches it on |

Not on this board: a physical second SD card (`SD_MISO` is held at 1, so the machine finds none; the OSD's boot list leaves out its last entry, "SD2 Z-controller", on this board) and analog video.

Requests: a two-port RAM with contents and defined old data in `ram_a5.sv`; a `de25_pll_core` bench stand-in with four outputs; a check for names used before their declaration, structs included.

## Faults known in the framework at 152b982

Written for 152b982 and still useful for reading the first build; `dddef12`, which this port has since 2026-12-25, brings the central fixes (`docs/DE25.md`).

| Item | This core |
|---|---|
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: read the timing, SDC and IP messages by hand |
| C5: nobody checks the SDRAM pins' I/O registers | applies: see "After the first fit" |
| C8: `vsync_adjust=2` with an uncommon rate | applies: 48.8 Hz is far from 60; test it |
| C15: sector address stable from request to ack | not harmless on the serial link either: "The card and a slow link" |
| C21: `sd_card` | in `dddef12`, and C15 inside it in `7e0db53`: the port uses `sys/sd_card.sv` as it is |
| C24: UART | applies, above |
| C7, C13, C14, C20, C22: `arcade_video`, core DDR, `screen_rotate`, clocks in the core's SDC, ADC | not used |

## Upstream findings

Nobody was contacted. The first four are corrected under `MISTER_DE25`.

1. Refreshes in idle slots are 71.4 ns apart; common SDRAM asks for 60 to 80.
2. The start-up PRECHARGE has A10 = 0 and closes one bank, not all; there is no 200 us wait, and 2 refreshes.
3. `x` on column bit A9 matters on 64 MB and 128 MB modules.
4. Comparator outputs as asynchronous resets (`zint.v`, `video_ts_render.v`); the machine waits for ever without a `status[0]` pulse.
5. The PLL's `locked` is not used.
6. `sd_card` takes the end of an ended read's sector for the next command's: "The card and a slow link". On a DE10-Nano a slow card or network share can show it.
7. `TSConf.sdc` relaxes paths that have one clock: the loader registers, `sck`, the RTC and General Sound's `T80pa`.

## Risks

1. The SDRAM phase is calculated; only a board settles it. The window should be about 5 ns wide.
2. Quartus has not read this text. An unread contents file gives no error there: read the reports (below).
3. Timing: 84 MHz with one-clock paths from `clk_sys` to `fclk`, and paths upstream relaxed and this port does not.
4. Refresh under chained DMA or many sprites: the rule is upstream's, the supply is half of it (1.8 % of slots must be idle, not 0.9 %). A warm board was never measured.
5. The host must send `boot0.rom` and `boot1.rom`. Without the second there is no General Sound.

## The benches

Icarus 12 or newer, Verilator 5, GHDL and yosys with slang on PATH; the Icarus benches can use a container (`DE25_TB_IMAGE`). `DE25_TB_BASEDIR` names a directory with upstream's `TSConf.sv` and `rtl/` where there is no git history.

```
sh tb/de25/tsconf_top.sh [F]               # de25_top with this core and its macros: Verilator, slang, yosys; F: 12 planted faults
sh tb/de25/tsconf_lock.sh [F|nopulse] [MS [SEED]]   # emu whole, clock for clock against upstream's text; F: 14 planted faults
sh tb/de25/tsconf_sdram.sh [sweep]         # strict chip model, both ports, ROM upload and read back, 13 planted faults; the phase window
sh tb/de25/tsconf_sd.sh [FILE]            # sd_card under Wild Commander's commands, with a quick and a slow host
sh tb/de25/tsconf_wc.sh ROMDIR IMAGE [MS] # emu whole with your own ROMs and image, up to Wild Commander, quick and slow host compared
sh tb/de25/tsconf_units.sh                 # fclk's enable, renderer, interrupts, keyboard, FIFO, RAM; 6 planted faults
```

**`tsconf_lock.sh`** needs no ROM: programs of our own for both Z80s (`tsconf_lock.py`) use the RAM at 3.5, 7 and 14 MHz, at 7 and 14 also with the cache, all eight video modes, tiles, sprites, DMA, palette and sprite file, both YM2203s, OPL3, SAA1099, Covox,
General Sound with its RAM and mailboxes, the clock and CMOS, ZiFi in a loop, the keyboard's scan codes, the TR-DOS page and an SD card (read, written, read again by DMA). In every period of `fclk` the Z80's bus, the arbiter's port, the raw picture and the sound,
in every clock General Sound's bus, the card's pins and the host's requests, and the picture at `CE_PIXEL`, must be the same in both texts; the programs also test what they read back. Real FIFO latency, the clock gate and `altsyncram` are models there; `sys/` and the T80 are the same files on both sides.
What it cannot show: RAM contents after a collision on the DE10 (upstream says don't care; the model gives the old word), the PLL, timing, and TS-BIOS itself.

Not covered by any bench: the two RAMs of `sd_card.sv` on two different clocks (this core uses one; the framework's `shared.sh` has that bench), `CMOS` with two writers in one clock (they never meet), refresh under chained DMA.

The framework's `top.sh`, `de10_same.sh` and `tb/offstate.sh` belong to the Template's own project and history and do not apply to this tree; `tsconf_top.sh` and `tsconf_text.py` part A take their place.

## After the first fit, before any board run

1. The SDRAM pins: 16 `SDRAM_DQ` rows with input, output and output enable registers, and an output register on each driven `SDRAM_A`, `SDRAM_BA`, `SDRAM_DQMH`, `SDRAM_DQML`, `SDRAM_nRAS`, `SDRAM_nCAS`, `SDRAM_nWE`. `SDRAM_CLK`, `SDRAM_CKE` and `SDRAM_nCS` have none by design.
2. Timing met, no unconstrained clock, no critical warning from `TSConf_DE25.sdc`.
3. The core PLL: 84, 56, 28 and 84 MHz, the last at about 6895 ps (asked 6878; see "SDRAM"). Write down M, N, C and the phase that the report gives.
4. Undriven and implicit nets (accept no 16788, 16746, 16749, 16754), and the contents of `CMOS`, `video_cram` and `trdos_3dxx` as read.
5. ALMs by entity: `gs_top`, `turbosound` with two `jt03`, `opl3`, `saa1099`, `zifi`, both `T80pa`.

## Board test plan

1. SDRAM phase sweep, 4514 to 9524 ps; then the machine at the middle for an hour.
2. TS-BIOS (Right Shift + F11); the start with and without a saved configuration: the BIOS must show the OSD's NVRAM options; Apply.
3. Wild Commander from the VHD that upstream's README names; read, then write to a *copy* of the VHD; activity LED.
4. CPU at 3.5, 7 and 14 MHz, cache on and off; TR-DOS entry.
5. Sprite and tile demos from prods.tslabs.info at 48.8 and 60 Hz; look for missing tiles. Text in high resolution (the 14 MHz pixel path). `vsync_adjust` 0, 1 and 2.
6. Music for General Sound, Turbosound FM, SAA1099, OPL3 and Covox; the beeper.
7. Keyboard, mouse with wheel, both pads in each mode, the clock.
8. DMA-heavy and sprite-heavy software for some minutes on a warm board. With Signal Tap count `sdr_cmd` = 001 in `sdram.v`: at least 8,192 in 64 ms. Fewer is a finding even if the picture is right.
9. Load another core and come back, ten times (start-up with open banks).
10. When the serial lane exists: ZiFi, MIDI, tape.

## Checks that were run

2026-12-24, each to its own PASS line; on 2026-12-25 the core's own benches and the static checks again, on framework `dddef12` and its `sd_card`. No Quartus and no board.

| Check | Result |
|---|---|
| `tb/de25/tsconf_top.sh` | passed: no undriven, implicit or doubly driven net, open input, latch or loop in the core but the 89 messages that `tsconf_top.allow` names with a reason. 152 widths do not fit on lines that are upstream's own; `tsconf_decl.py` (1162 names) shows that each name keeps upstream's width, so they cut what the DE10 cuts |
| `tb/de25/tsconf_top.sh F` | passed: 12 planted faults, each found with its own message |
| `tb/de25/tsconf_lock.sh 600`, seeds 11 to 14 | passed: 2.4 s of machine time, every sum the same |
| `tb/de25/tsconf_lock.sh F 150 1` | passed: 14 planted faults seen |
| `tb/de25/tsconf_lock.sh nopulse 150 5` | passed |
| `tb/de25/tsconf_sdram.sh` | passed: 4 runs, 13 planted faults caught; `sweep` as under "SDRAM" |
| `tb/de25/tsconf_units.sh` | passed: 2 runs, 6 planted faults caught |
| `tb/de25/tsconf_sd.sh` | passed with the framework's `7e0db53`; with `dddef12`'s `sd_card` it fails at 1.25 and 2.8 us a word and passes at the DE10-Nano's 0.52 |
| `tb/de25/tsconf_wc.sh`, ROMs and image of upstream's release | passed with `7e0db53`: 3 s, 1,387 sectors, 786 commands the same with both hosts, Wild Commander's file list; fails with `dddef12`'s `sd_card` |
| `tb/de25/tsconf_text.py` | passed: A 21 files, 1091 macro sets, all upstream's text; B 54 modules; C 242 nets keep upstream's value, the port's own changes listed in the script; D jt12, jt49, opl3 in order |
| `tb/de25/tsconf_hex.py` | passed |
| `de25/tools/port-check.py --pre TSConf_DE25` | passed, 0 findings; the corrected one of the framework's tools branch too |
| `de25/tools/lint-a5.sh --strict` | passed, 29 listed, all in the framework or for want of a fit report |
| `tb/de25/static.sh` | passed: 12632 checks, with Altera's baseline in place |
| the framework's `ddr_ll T`, `f2h_ocram`, `hdmi`, `lp4b S L D G`, `manifest`, `parity`, `pclk` (six short arms), `powerup`, `same16754`, `si5332` | passed on this tree |
| the framework's `run.sh` | no result: `all.sh quick`, which runs it, was cut off after two hours |

What the first runs corrected: in the core, the latch in OPL3's envelope generator and the `tri0` ports of the RAM (both under "Quartus Prime Pro" or "Block RAM"); all else was in the scripts.

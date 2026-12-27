# BK0011M on the DE25-Nano

Status: **ported, elaborated and simulated; built (0908479: 17,420 ALMs, setup slack +0.018 ns), starts on a board.** See "Checks that were run".
Figures say where they come from: *simulated*, *traced* (followed by hand in the source), *model* (a small Python cycle model written from the source text, not a simulation of it), *estimate*.

Upstream base: `dbb4ffd`. Framework: Template_MiSTer `de25-framework` at `dddef12` (first `152b982`), each copied unchanged in one commit. The revision is `BK0011M_DE25`.
Nothing of the core is left out, and no menu option is hidden. The board has no analog video or audio output, no S/PDIF and no ALSA, and
`hdmi_audio_96k`, `dvi_mode` and `hdmi_limited` have no effect (`docs/DE25.md`).

**One thing the owner should know:** a floppy sector that arrives too late stops the virtual disk until it is there ("Floppies"). In time, nothing changes.

## The DE10 text

Ten upstream source files changed, every edit under `MISTER_DE25`: `BK0011M.sv`, `rtl/memory.sv`, `video.sv`, `disk.sv`, `keyboard.sv`, `translate.v`, `ym2149.sv`, `VM1/vm1_se.v`, `VM1/vm1_qbus_se.sv`, `fdd/fdd4.v`.
`tb/de25/bk_text.py` takes those parts out and compares the rest with `dbb4ffd` byte for byte. `README.md` has a new section.
The DE10 revision is `BK0011M` (`BK0011M.qsf`). It sets no active `VERILOG_MACRO` and has one SDC file (`BK0011M.sdc`, see "Timing").

New files for the core: `de25/rtl/pll.sv`, `bios_a5.sv`, `vm1_plm_a5.v`, `sdram_a5.sv`. The last one and its bench (`tb/de25/sdram_v21*`) are the AcornElectron port's; its default parameters are this core's.
One thing was added to the bench script: upstream's text must also fail with this core's numbers. The other cores with this script can take that over.

## Clocks

| Clock | Use | DE10-Nano | Here | Error |
|---|---|---|---|---|
| `clk_sys` | machine, `hps_io`, SDRAM controller | 96.000000 MHz | 96.000000 MHz (50 x 48 / 25) | 0 ppm |
| `CLK_VIDEO` | video, mixer | 48.000000 MHz | 48.000000 MHz (50 x 48 / 50) | 0 ppm |
| `clk_sdram` | the `SDRAM_CLK` pin only | `clk_sys` inverted (DDR output) | 96 MHz, 5208 ps late | 0 ppm |

- One fixed IOPLL on the board's 50 MHz (`de25/core_mhz`, `de25/rtl/pll.sv`), VCO 2400 MHz, no run-time change. The trimmable V16 input feeds the HDMI pixel clock only.
- Enables, as on the DE10-Nano: CPU 4 MHz (BK0011M) or 3 MHz (BK0010), turbo 8 or 6 MHz; dots 12 and 6 MHz; AY 1.714 MHz. Frame: 768 x 320 at 12 MHz, 48.83 Hz.
- `vm1_reset` runs on `CLK_50M`, which is asynchronous to `clk_sys` here. Its request and its two outputs pass two flops each: tens of nanoseconds on pulses of 5 and 70 ms.
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`: a set that other cores have fitted with.

## SDRAM (`de25/rtl/sdram_a5.sv`)

At most 1 MB: 128 KB of RAM and the extension pages. T = 10.417 ns, CAS latency 2, single words with auto precharge, always bank 0. The only users are the CPU and the file copy.
**`ready` is not connected in `memory.sv`: the CPU never waits, so late data would be wrong data.**
Limits are the ones recorded in other ports for this family of 1.8 V chips; check them against the part's sheet.

| Rule | Upstream | Here | Limit used |
|---|---|---|---|
| tCK at CAS latency 2 | 10.417 ns | the same | 10 ns |
| ACTIVE to READ or WRITE | 2 T = 20.8 ns | the same | 18 ns |
| **WRITE to REFRESH** | **2 T = 20.8 ns** | **4 T = 41.7 ns** | write recovery + tRP, 33 ns |
| **ACTIVE to REFRESH after a write** | **4 T = 41.7 ns** | **6 T = 62.5 ns** | 60 ns |
| ACTIVE to REFRESH after a read | 7 T = 72.9 ns | the same | 60 ns |
| REFRESH to ACTIVE | 8 T = 83.3 ns | the same | 80 ns |
| start-up | 126 us, 2 refreshes | 209 us, PRECHARGE ALL, 8 refreshes, mode register | 200 us, 8 refreshes |
| **forced refresh, CPU idle** | each 1,563 clocks: 8,192 rows in 133 ms | each 723 clocks: 62 ms | 64 ms |

**Is the data still in time?** The word leaves the controller on upstream's clock. Edge 0 raises the CPU's `din`:

- `cpu_ack` is loaded at edge 1 at the earliest (`BK0011M.sv:445`, `ce_bus_2`). The CPU takes it on the next `ce_p`, then `ce_n`, then ends the read on a `ce_p` (`vm1_qbus_se.sv:563-566`): two CPU clocks after edge 0.
- `cpu_din` (`BK0011M.sv:450`) holds the word from edge 8, or from edge 17 when a refresh was just ahead.

| Mode | CPU samples at edge | Spare clocks, plain | Spare, behind a refresh |
|---|---|---|---|
| BK0011M turbo, 8 MHz | 24 | 15 | 6 |
| BK0010 turbo, 6 MHz | 32 | 23 | 14 |
| BK0011M, 4 MHz | 48 | 39 | 30 |
| BK0010, 3 MHz | 64 | 55 | 46 |

Traced for the turbo mode, model for the rest and for every refresh phase. Upstream has the same figures: the two extra idle clocks after a write end long before the next strobe.

**Capture phase.** 5208 ps (180 degrees) is a **starting value, calculated from other cores' clean points at 85.9 and 101.6 MHz, not measured.** Sweep 4200 to 8000 ps on the board.
In the simulated chip it passes with all three assumed board delays, but near the edge: with the shortest delays 5208 ps is the first point that passes, with the longest 5700 ps is the last. SAM-Coupe runs at the same clock and latency: one tester serves both.

## Other memories

| Memory | Form here | M20K (estimate) |
|---|---|---|
| ROMs, 65,536 x 16, `rtl/bios.mif`, writable by `boot.rom` | `bios_a5.sv` around `a5_spram_sz` | 64 |
| Screen copy, 16,384 x 16, byte writes, 96 MHz in, 48 MHz out | inferred, `M20K, no_rw_check` | 16 |
| Floppy: track template (`rawtrk.hex`), read and write buffers | inferred, as upstream | 3 |
| Hard disk buffers and partition tables | inferred, as upstream | 2 to 6 |
| hq2x, scan doubler, gamma | the framework's | about 8 |

- Upstream's ROM reads and writes one address, "don't care" while it writes. Only a download writes, so one port is exact.
- Both initial files are named from the project folder. **If one is not found there may be no error:** read their contents in the first synthesis report.
- `wbuf` in `fdd4.v` is written inside a nested `case`. If the report shows 4,096 registers there, give the write a block of its own.
- No DDR of the core's own, no fabric LPDDR4.

## Quartus Prime Pro

`tb/de25/bk_text.py` finds these in upstream's text and none in the DE25 text. It is a text scan, not a compiler.

- **90 names are used above their declaration** (Pro makes an undriven 1-bit net of them), 44 in the top, among them `status`, `bk0010`, `bus_sync`, `cpu_din`. `vram_addr` and `vram_data` reach `memory` through `.*` only. All are declared at the top of their module.
- Seven initial values inside `always` blocks went to module scope: Pro would load them on every clock.
- Nine nets of `memory.sv` (the SMK512 and A16M page tables) are assigned in `always` blocks (Error 13386): `logic`.
- `vm1_reg_ram` and `vm1_aram` (`vm1_qbus_se.sv`) are not used, and the second assigns `q_b` in two `always_ff` blocks, which is an error. They are left out here.
- `bk0010` and `disk_rom` started at `1'bZ`: 0. The SD pins were assigned twice.
- **The CPU's microcode matrix** (`vm1_plm.v`) passes `x` bits through a function argument into a `casex`, 497 times. Whether Pro keeps them is not known, and a failure would be a dead CPU. `vm1_plm_a5.v` compares under a mask instead.
  `tb/de25/bk_plm.py` makes that file, checks that it is up to date, and compares both rules: 81,011 comparisons, 0 differences.
  `tb/de25/bk_plm.sh` compares the whole matrices with upstream's in a four-state simulator, on every term and with each of its bits turned over.
- **The contention latch** `TRPLY` (`memory.sv:617`), the heart of the BK's speed, is a register with a bypass (`:613-614`): `TRPLY = RASEL | (dio & trply_q)`.
  Simulated (`bk_machine.sh` runs both forms side by side and finds the planted fault `latch`) and traced: with `RASEL` both forms are 1; without it and without `dio` both are 0; otherwise the latch holds, and `trply_q` is its value at the last edge. `RASEL` and all of `dio` change on `clk_sys` only, and `TRPLY` is read only there.

## Floppies (`rtl/fdd/fdd4.v`)

The disk turns in real time, 64 us a word. A sector is asked for when its header has passed (word `0x1C`) and its data starts at word `0x31`: **21 words, 1.344 ms**.
The serial link needs about 0.7 ms of that for a block (calculated, never measured; about 0.15 ms on the DE10-Nano). Main has the rest to see the request and read the card.
Upstream does not look whether the block came: it reads the last sector's data and reports a good CRC. The same happens when a written sector is still waiting to be fetched.

What is different here:

- **A late read stops the disk.** At the last clock before the data field `count_clk` stands still while the block is not there (`hold`), 175 ms at most. The CPU sees one longer word: `valid` is low at that point.
  After a give-up the sector fails its CRC (`late`).
- **A write waits for the one before it.** The ROM writes the first two data words in words `0x2F` and `0x30`, so the gate above comes too late to save `wbuf`.
  A second gate stands between the data mark and the first data word (`cap_first`). It opens when the host has fetched the last block (`wr_pending`, `wr_xfer`), after 1.4 s at most: the BK cannot repeat a write, and a card can stall for a while.
- If that is not enough, the new sector is not taken (`cap_drop`): the waiting block and its number stay whole, and the new sector's CRC bit stays low. **The ROM does not report it**: it waits for the next good CRC, the next header's. Upstream overwrites the waiting block in that case.
- A sector being written does not wait for its own read, whether that is still asked for or already running.
- **The request holds** (framework item C15): block number and drive are kept in `rd_lba` and `rd_drive` until the acknowledge. `want` remembers a sector whose request cannot go out yet. `sd_rd` rises one clock later than upstream.
  `wr_lba` cannot move under a request, because no sector is taken while `wbuf` is busy.

Cases. `tb/de25/bk_fdd.sh` simulates all of them but the withdrawn `want`:

| Case | Result |
|---|---|
| block in time | `busy` is 0 at both gates: no output differs from upstream |
| block late | held until `ack` falls, which is after the last word |
| write, then read | `want` waits for `wr_pending`, `wr_go` and `ack`; the order is kept |
| writes in a row | 52 words (3.3 ms) lie between a sector's last word and the next one's first; a slower host holds the disk at the mark |
| step, head, drive, motor off before the request went out | `want` is dropped |
| the same with the request out | it is finished; the next header asks again |
| no answer | released after 175 ms (read) or 1.4 s (write), CRC bad |

**The disk ROM waits as long as it takes** (read out of `rtl/bios.mif`; octal CPU addresses):

- Reading: `161266` waits for the word of the data mark and `161620` for each data word, both without a limit. Only the search for the mark gives up, after 600 loops (`161230` to `161240`).
  So **the read gate must stay behind the data mark**.
- Writing: `163154` writes the first gap word in word `0x1C`, 10 more, 6 zeros, `A1A1` in `0x2D` and the data mark in `0x2E`. `163174` then waits for the first data word without a limit, and `163236` for the CRC.
- The A16M, SMK512 and Samara ROMs hold the same loops. **Not checked:** programs with a disk driver of their own.

`smk_ide.sv` is unchanged. The BK polls BUSY, so a slow link costs time only. Its block number moves only before a request. A reset or a new image withdraws a request, which is safe on the serial link but not on an OCRAM lane.

## Reset

`sys_ready` waits for the host to pulse `status[0]`. If it never does, the screen would stay black. Here the machine also starts 2 s after the last download.
Simulated with shorter times (`RESET=1`, below). If the pulse comes after that, the machine goes back to reset and starts again cold (`cold_req`), because `status[0]` is not a reset anywhere else in this core and the late settings and files would be missed.

## Links and macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO` | the board, its link, picture and sound |
| `MISTER_LW_PAD` | both joysticks |
| `MISTER_DE25_SI5332` | `vsync_adjust=2` |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the OSD; may go |

Disks (512-byte blocks, read and write), `boot.rom`, BIN files, keyboard, mouse and status use the serial link.

- **Not `MISTER_OCRAM_FIO`:** the core has no `ioctl_wait`. A second word that comes within about 18 clocks would overwrite the first. The files are small.
- Not `MISTER_LW_EVT`: no host serves it. Not `MISTER_LW_KBM`, `MISTER_FB`, `MISTER_DE25_DDRAM2*`, `MISTER_DE25_UP`: not needed.

**Needs framework:** nothing for the first build. For the second, a writable disk lane over OCRAM would shorten a block from about 0.7 to 0.1 ms, which matters for the floppies.

## Timing

`BK0011M_DE25.sdc` carries over the one real line of `BK0011M.sdc`, the false path from `bk0010`, and adds one to the first flop of the PLL's `locked`. It creates no clock and reports a name it does not find.
Upstream closed `clk_sys` with 0.17 ns to spare. The CPU's registers load on enables at least 6 clocks apart and have no multicycle. **Build first without one.** If paths inside `*|emu|cpu|core|*` fail, 2 clocks from and to those registers are right,
**except** the timer's CSR and limit writes and the strobes that leave the CPU. Do not extend it to `memory`, `fdc` or `ide`.

## Size, estimated

No fit report of the DE10-Nano build was found.

| | Estimate, shell included | Of |
|---|---|---|
| ALMs | 16,700 to 20,700 | 46,800: 36 to 44 % |
| M20K | 140 to 160 | 358: 39 to 45 % |
| DSP | about 40 | 188: 21 % |

**A first fit under about 15,000 ALMs means logic was swept away: look at the CPU first.**

## Risks

1. Quartus reading something its own way without an error. Accept no 16788, 16746 or 16749 in a core file.
2. Floppies: the link's 0.7 ms is calculated. The disk ROMs wait without a limit; a program with its own disk driver may not.
3. `clk_sys` at 96 MHz, see "Timing".
4. The SDRAM phase at 96 MHz, CAS latency 2, with 4 % to spare on tCK.
5. The host: that it pulses `status[0]` for `BK0011M` was read in its source, not seen on a board.

## Faults known in the framework at 152b982 (the import of dddef12 fixes most of them)

From the audit of 2026-12-24. Nothing is patched here.

| Item | This core |
|---|---|
| C1 to C3, C17 to C19: the build script's exit code | apply to every core: read the reports |
| C4: macros and SDC of the DE10 project | checked: no macro, one SDC, ported |
| C5: nobody checks the SDRAM pins' I/O registers | applies: a step of its own after the first fit |
| C6: a PLL frequency that cannot be made | all three are exact |
| C15: block number and direction must hold | met in `fdd4.v`; `smk_ide.sv` as above |
| C8: `vsync_adjust=2` tears until the phase is reached, or for good | **applies**, with `MISTER_DE25_SI5332`: about 10 s at 48.83 Hz to pull in one frame at 2,000 ppm |
| C10: a refused video mode still changes the picture's timing | applies: the screen may go dark |
| C11: HDR, brightness, contrast, saturation, game mode and VIC have no effect | applies |
| C31: a pixel clock retry that succeeds is reported as a timeout | applies, rare: the HDMI chip is then not set up again |
| C26: the host cannot stop the OCRAM master while `clk_sys` stands still | applies through `MISTER_OCRAM`; `clk_sys` never stops by design, only without PLL lock |
| C27: the mailbox stops if `pll_ddr` loses lock | applies through `MISTER_OCRAM`: the OSD |
| C16: the shell's size | counted with 11,700 to 13,200 ALMs |
| C23: the LEDs are inverted | applies, harmless |
| C7, C13, C14, C20, C21, C22, C24 | not used |
| C9 | does not apply: only cores above 60.000 Hz |
| C12, C29, C30 | do not apply: no sector or mount slot on the OCRAM or register link |
| C25, C28, C32 | do not apply: no `_DDRAM_LL`, no fabric LPDDR4, no core framebuffer |
| C33 | errors in the documents, about the second PLL, `DDRAM2` and `DDRAM_CLK`: none is used |

## How to run the checks

Icarus 12, Verilator 5, GHDL and yosys with slang on PATH; the Icarus benches can use a container instead (`DE25_TB_IMAGE`).

```
sh tb/de25/bk_lint.sh            # elaborates de25_top with this core and its macros; what it allows in a core file is named there with a reason
sh tb/de25/sdram_v21.sh bk       # strict chip model with this core's numbers, 13 planted faults; upstream's text must fail
sh tb/de25/sdram_v21.sh sweep bk # the simulated phase window
sh tb/de25/bk_fdd.sh             # the cases of "Floppies", 7 planted faults
sh tb/de25/bk_plm.sh             # the CPU's microcode matrices, 3 planted faults
SEEDS="11 12 13" JOBS=8 sh tb/de25/bk_machine.sh 12000000   # the whole machine in both texts, on random programs of our own
sh tb/de25/bk_machine.sh         # the same from rtl/bios.mif
RESET=1 sh tb/de25/bk_machine.sh # the start: sys_ready, the 2 s limit, cold and warm
FAULT=plm SEEDS="1 2 3" sh tb/de25/bk_machine.sh 4000000    # also latch and word; with RESET=1 nocold, always and never: each must end in FAILED
```

`DE25_TB_BASEDIR` names a directory with upstream's text where there is no git history.
Verilator loses `x` bits that pass a function's argument, so `bk_machine.sh` gives its upstream side the matrix with `==?` and the same literals; `bk_plm.sh` proves that form too.
`bk_machine.sh` compares the CPU's bus, the picture and the sound at every clock. It mounts no disk: the floppies are `bk_fdd.sh`'s, and `smk_ide.sv` is upstream's text.
Then a build with `de25/tools/build.sh`, and `port-check.py --post`.

## After the first fit, before any board run

1. The list of 16788 empty for the core; `powerup.txt`; the contents of `bios.mif` and `rawtrk.hex`; `wbuf` in memory.
2. All 16 `SDRAM_DQ` rows must show an input, an output and an output enable register, and the other SDRAM pins an output register. `SDRAM_A[12:11]` also drive the two mask pins, so the fitter has to duplicate them.
3. Timing met in the report itself, no critical warning from `BK0011M_DE25.sdc`.
4. The core PLL: 96, 48 and 96 MHz, 5208 ps.

## Checks that were run

2026-12-25, after the import of dddef12: the text checks, port-check, lint-a5 and static.sh (17918 checks) pass. Run again and passed: `bk_lint.sh`, `sdram_v21.sh bk`, `bk_fdd.sh`, `bk_plm.sh`, `bk_machine.sh` with seeds 11 to 13 (33 runs), with the real BIOS and with `RESET=1`. The rest below is from 2026-12-24.

| Check | Result |
|---|---|
| `tb/de25/bk_text.py` | passed: 10 changed sources, each `dbb4ffd`'s without the macro; no finding in the DE25 text. The control finds 90 early names, 7 initial values, 9 nets assigned in a block in upstream's text |
| `tb/de25/bk_lint.sh` | passed: `de25_top` elaborates; no undriven, implicit, doubly driven, late or cut net of the core without a named reason, no latch, no loop; 4 planted faults seen |
| `tb/de25/sdram_v21.sh bk` | passed: 28,922 accesses with each of two board delays, longest refresh gap 7.6 us; 13 planted faults caught; upstream's text fails at 16 and at 96 MHz |
| `tb/de25/sdram_v21.sh sweep bk` | phases that pass: 5208 to 9000 ps (shortest delays), 3600 to 8000 (middle), 2000 to 5700 (longest) |
| `tb/de25/bk_fdd.sh` | passed: 1,620,305 clocks equal to upstream's while every block is in time, all eight cases; 7 planted faults caught |
| `tb/de25/bk_plm.py`, `bk_plm.sh` | passed: 497 terms, 81,011 comparisons; both matrices equal to upstream's on 5,920 inputs in a four-state simulator, 3 planted faults caught |
| `tb/de25/bk_machine.sh`, own programs | passed: 11 settings (both models, both speeds, five disk controllers) by 12 programs, 132 runs of 12 million clocks (125 ms); bus, picture and sound equal on every clock |
| the same with `rtl/bios.mif` | passed: 6 settings of 5 million clocks |
| the same with `FAULT=plm`, `latch`, `word` | each found (2, 3 and 9 of 9 runs differ) |
| the same with `RESET=1` | passed: 13 checks; the faults `nocold`, `always` and `never` found |
| `de25/tools/port-check.py --pre BK0011M_DE25` | passed, 0 findings; also with the version of `de25-fix-tools` |
| `de25/tools/lint-a5.sh --strict` with the baseline | passed, 29 listed, all in the framework or for want of a fit |
| `tb/de25/static.sh` with the baseline | passed, 12632 checks |
| the framework's `hdmi.sh`, `pclk.sh`, `si5332.sh`, `f2h_ocram.sh`, `parity.sh`, `powerup.sh`, `manifest.sh` | passed on this tree |
| the framework's `run.sh` and `all.sh` | **no result**: stopped after 45 and 90 minutes without a verdict; the files in `sys/` are the framework's own |
| `de25/tools/pll-search.py 96 48 96@5208ps` | M 48, N 1, C 25, 50 and 25, 0 ppm |
| framework files against `152b982` | the same |

Not simulated: a hard disk or a floppy together with the CPU, the BIN loader and `boot.rom` (their text is upstream's but for moved declarations), and the reset's two flops with a truly asynchronous clock.

## Board test plan

1. Time one 512-byte block over the serial link. Several cores need that figure.
2. The SDRAM phase with a tester, then the middle of the window into `de25/core_mhz`.
3. Both models from power-on, at all four CPU speeds. A black screen: look at `sys_ready` and at the ROM contents.
4. BASIC left idle for ten minutes, then a program listed: the refresh fix.
5. `100000G` (debugger) and, with no disk controller, `160000G` (the diagnostics in ROM).
6. The ANDOS and CSIDOS images of `extra/`: boot, copy a file and compare it (many sectors in a row), format a disk, seek right after a mount. Use copies of the images.
7. SMK512 and Samara hard disks, read and write; `boot0.vhd` at the start.
8. A BIN file in BK0010 mode. A game that splits the palette, for the contention. AY and Covox music, joystick, mouse.
9. hq2x at 720p and 1080p; `vsync_adjust=2` (some displays refuse 48.8 Hz, as with the DE10-Nano). Tearing for the first ten seconds or longer is the framework's C8, not the core's.

## Framework requests

- The benches' `de25_pll_core` stub with as many outputs as `de25/core_mhz` has entries.
- `port-check.py` or `lint-a5.sh`: names used before their declaration, initial values inside `always` blocks and nets assigned in one. `tb/de25/bk_text.py` can serve as the text.
- One shared script for the elaboration of `de25_top` with a core and for the comparison with upstream's text. `bk_lint.sh` can serve.
- The writable disk lane, see "Links and macros".

## Upstream's, for the record

Not reported anywhere. All but the last are handled under `MISTER_DE25`.

- `sdram.sv`: WRITE to REFRESH after 2 clocks; a forced refresh only after 1,560 clocks; 126 us and 2 refreshes at the start.
- `fdd4.v`: a block that is late, or a read dropped behind a pending write, gives the last sector's data with a good CRC. A sector written while the last one still waits overwrites its first words. `sd_lba` follows the head while a request is up.
- `BK0011M.sv`: the SD pins assigned twice, initial values of `1'bZ`.
- `ym2149.sv:116` uses `IOA_in` for port B. Harmless here: nothing reads it.

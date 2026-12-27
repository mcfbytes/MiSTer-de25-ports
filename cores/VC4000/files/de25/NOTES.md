<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# VC4000 on the DE25-Nano: porting notes

**Status, 2026-12-24: ported, elaborated and simulated; built (69ad5ef: 14,429 ALMs, setup slack +0.228 ns), starts on a board.** "Checks run" lists what passed, "Owed" what is left. Marks: READ (from the source), COMPUTED (arithmetic),
INFERRED (reasoned, not shown), ESTIMATE, MEMORY (recalled, not checked).

The base is upstream `main` at 2d12fc0. The framework is Template_MiSTer de25-framework dddef12 (first 152b982), copied unchanged.

## What changed

| Where | What |
|---|---|
| `VC4000_DE25.qpf/.qsf`, `de25/files_de25.qip`, `de25/core_mhz`, `de25/sdc_disposition`, `de25/rtl/pll.sv` | the DE25 project |
| `de25/rtl/sgs2650_a5.vhd`, `de25/rtl/vc4000_core_a5.vhd` | copies of two VHDL files with 14 listed edits |
| `vc4000.sv` | edits under `MISTER_DE25`; the text without the macro is upstream's |
| `sys/`, `de25/`, `docs/`, `tb/` | the framework |

**`files.qip` stops `build.sh`.** Upstream lists `sys/sys.qip` there. `port-check.py --pre` cannot read the first line of that file,
and `build.sh` runs it first. The DE25 build does not use `files.qip`, so nothing in the port is wrong. `files.qip` stays
upstream's, because the DE10 text must not change. Until the framework skips `sys/sys.qip` (framework request 1), take the
line out **in the build tree only** and do not commit it:

```sh
sed -i '/sys\/sys\.qip/d' files.qip     # before de25/tools/build.sh
git checkout files.qip                  # after it
```

Two files `files.qip` names, `rtl/base/ovo.vhd` and `jtag.cdf`, are not in the repository. Nothing needs them.

**The DE10 revisions** are `vc4000` (Quartus 17.0.2) and `vc4000_Q13` (13.1). Neither has an active `VERILOG_MACRO`: in
`vc4000.qsf` all of them are commented out, and `vc4000_Q13.qsf` has none. Neither lists an SDC file of the core's own.
So there is no macro and no constraint to carry over.

**The DE10 build.** Upstream's `emu` port list (`HPS_BUS [48:0]`, no `LFB_*`) is older than the framework's
`sys/sys_top.v` (46 bits, `LFB_*` connected). So `vc4000.sv` includes `sys/emu_ports.vh` under `MISTER_DE25` only, and a
DE10 image is not expected to build from this branch: build it from upstream's tree. The alternative is the include on
both boards, which changes the DE10 text. That is the maintainer's choice; ChannelF and Arcadia have the same question.

## Clocks

| Clock | DE10 asks for | Here | Error |
|---|---|---|---|
| `clksys` = `CLK_VIDEO`, the whole core | 35.454539 MHz | 35.454545 MHz = 50 x 39 / 55 (VCO 1950) | +0.18 ppm |
| `clksys_ntsc` | 28.636359 MHz | not made: it drives nothing (vc4000.sv:287) | - |

- One IOPLL on `CLK_50M` (BF23) at `IOPLL_X63_Y0_N91`. Nothing in the core follows the trimmable V16. No retune, no
  cascade, no phase. The next counter set is 105 ppm away, so check that the ipgen log reports this one.
- The CPU ticks every 32 clocks (1.108 MHz) and the dot clock is every 8 (4.432 MHz), both counted from `clksys`.
- There is no core SDC file. No project lists `vc4000.sdc`, so the DE10 build most likely never reads it. Its two `derive_`
  commands are in `sys/sys_top.sdc` too. `sdc_disposition` must hold no line for it (`port-check.py` calls that stale).
- **Frame rate:** 227 dots by 312 lines give 62.575 Hz (COMPUTED), on the DE10 too. For 1080p with `vsync_adjust` 1 or 2
  the pixel clock would be 154.87 MHz, above `pll_pix`'s limit of 148.5 MHz, so the shell refuses it. 720p needs 77.4 MHz and
  fits. `vsync_adjust=0` is not affected. What the refusal does (READ, not run):
  - `vsync_adjust=1`: the output keeps the clock it had, near 60 Hz, with three buffers. Frames are dropped, nothing tears.
  - `vsync_adjust=2`: **expect continuous tearing.** The scaler goes to one buffer all the same (`de25_pclk.sv`: `lowlat`
    does not look at the PLL's answer), and the trim reaches about 2,000 ppm where 43,000 are missing. The DE10 follows
    the core here, so this is a loss against it until the framework is fixed (C8, C9). Use 0 or 1 at 1080p, or 720p.

## Memory

No SDRAM and no DDRAM, so no latency or phase question. The SDRAM pins are held at a NOP with the clock and CKE low.
Upstream's `'Z` would not do: the shell makes the second chip's select as `~SDRAM_nCS`.

| RAM | Shape | Form here | M20K (ESTIMATE) |
|---|---|---|---|
| cartridge and RAM | 16K x 8, CPU port and download port, one clock | the framework's `dpram` (`de25/rtl/ram_a5.*`) | 8 |
| 2636 registers and shapes (sgs2636.vhd:160) | 256 x 8, CPU read/write and video read, one clock | upstream's text, inferred | 1-2 |
| CPU return stack (sgs2650.vhd:123) | 8 x 15 | upstream's text | 0 |

- Upstream's cartridge is a shared variable written by two processes. If Quartus Prime Pro did not infer it, it would
  be 131,072 registers, which do not fit. Hence the wrapper. If the 256 x 8 one is not inferred it costs about 2,048
  registers and still works, so that file is not copied.
- **Read during write.** The wrapper returns the new byte on a port's own write; upstream's text returns the old one.
  Nobody reads that value (READ): a write happens on the clock where `ack` is 1 (vc4000_core.vhd:468). The CPU next uses
  `dr` at the next `ack`, which needs `tick_cpu` (374-375), at least 32 clocks later, and the RAM is read again on every
  clock with the address held (`ad_c<=ad_i`, sgs2650.vhd:179).
- **Both ports on one address:** the download port writes only while `ioctl_download` is 1. The CPU is then held at
  address 0 (890-899) and can write only there, and only if the byte at 0 is a write-I/O opcode (221-249). Both boards
  leave that one clock undefined. Two write ports are kept so that everything else stays as on the DE10.
- **2636 RAM:** the CPU writes on `tick` (sgs2636.vhd:531), which is up in the clock where `cyc` is 0: `tick_cpu_cpt` and
  `cyc` both start at 0, count every clock and stop together under `reset_na`. The video side uses `mdr` at the end of
  that same clock (724-829), and `mdr` was loaded one clock earlier, before the write. So no colliding read is used.

## VHDL

VHDL has no `` `ifdef ``. Where the text must differ, `files_de25.qip` lists a copy with the same entity name in place of
the original. `tb/de25/vc4000_vhdl_same.py` holds every edit, checks that the copies are upstream's text plus those
edits, and writes them again with `--write` after an upstream change.

1. **Two drivers on `vga_de` and `vga_argb`.** The 2636 drives both through its port map (vc4000_core.vhd:154-155), and
   lines 453 and 457 drive them again: `vga_de` from `vga_dei`, which nothing drives, and `vga_argb` from itself. The
   copy drops the two lines. That Quartus 17 keeps the 2636's driver is INFERRED: any other result has no picture, and
   the released images have one. Do not connect `vid_de` to `vga_dei` instead: `VGA_DE` would then change one clock
   after `ce_pixel` and the window would move by a dot.
2. **The noise generator** (`lfsr`, line 78) has no initial value, and only `reset_na` loads it. `reset_na` is low only
   while the reset and a download are both active (520). Main holds the reset at the start of a core and sends a
   `boot.rom` then, if there is one; without one it never happens. At 0 the generator stays at 0: no noise and no
   explosions. On the DE10 a register with an asynchronous preset powers up set (INFERRED). The copy starts it at its
   reset value, 1.
3. **Simulation text.** Two trace files opened outside any pragma, and trace processes behind `--pragma synthesis_off`,
   are removed. So is the CPU's reset of `r0`-`r3b` behind that pragma (sgs2650.vhd:820-828), which the DE10 does not have.
4. **The cartridge RAM** (above).

`base_pack.vhd`, `sgs2650_pack.vhd` and `sgs2636.vhd` are upstream's. If the first synthesis refuses `base_pack.vhd` (it
has `wait` statements in two procedures nothing calls), list a copy without `wure` and `wufe`.

**Read and found harmless (READ):** every `case` is complete or has `others`; `and`, `or` and `xor` have equal widths;
`to_unsigned` gets no negative value; the negative results of the subtractions in sgs2636.vhd:267-327, 376 and 719 go
through `/` and `mod`, which both tools build alike, and are masked when they matter; no `std_logic` generic; no latch and
no combinational loop seen (`ack` is a register). `sys/ascal.vhd` has the same author's constructs (`x<=y WHEN
rising_edge(clk)`, the pragma) and is in every released DE25 image.

**Power-up of seven 2636 registers** (`osize` to `sval34`, sgs2636.vhd:169-170 against 541-547): initial value 00, reset
value FF. A register that can only be cleared may power up at FF instead, on either board. It shows only until a game writes
them, and only on a start without a `boot.rom` (which loads FF). Compare `<rev>.powerup.txt` with the DE10's synthesis
report, and the picture before the first load on both boards.

## Changes in vc4000.sv under MISTER_DE25

- The framework's port list; field 1 of `CONF_STR` declares the LW window.
- `status` and `clksys` are declared above their first use. Quartus Prime Pro would otherwise give `hps_io` an undriven
  clock, with no error.
- One set of the doubled `VGA_SL`, `VGA_F1` and `VGA_SCALER` assignments, no comma after `hps_io`'s last port, a driven
  `LED_USER` (0, as undriven on the DE10), the idle SDRAM pins.

## Macros and host links

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link, the picture, `vsync_adjust=2` |
| `MISTER_LW_PAD` | both pads: 14 buttons (the keypads), the D-pad, the **right** analog stick, as upstream |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO` | the OSD and the cartridge file |

- The download gap stays 4: the core writes a byte per clock (vc4000_core.vhd:482-499) and `ioctl_wait` is 0.
- Not set: `MISTER_LW_EVT` and the sector, mount and event tiers. The core has no saves, no status write-back, no upload.
- No option is hidden in the OSD. The core uses no user port, second SDRAM, ADC or UART. Analog and direct video do not exist
  on this board.

## Size (ESTIMATE)

No fit report of this core was found. Its DE10 image (2,536,952 bytes) is as small as ChannelF's.
The shell alone is 11,700-13,200 ALMs.

| | Core | With the shell | Of |
|---|---|---|---|
| ALMs | 1,500-3,000 | 13,200-16,200 (28-35 %) | 46,800 |
| M20K | 9-10 | 55-71 (15-20 %) | 358 |
| DSP blocks | 0 | about 35 | 188 |

## Checks run

2026-12-25, after the import of dddef12: the text checks, port-check, lint-a5 and static.sh (17918 checks) pass. `vc4000_elab.sh` and `vc4000_core.sh` (three seeds, the noise, six planted faults) were run again and pass. The rest below is from 2026-12-24.

GHDL, Verilator 5 and yosys with slang; no Quartus.

| Check | Result |
|---|---|
| `sh tb/de25/vc4000_elab.sh` | PASS: `de25_top` with this core's macros and file list, 0 findings; the five planted faults are caught |
| `sh tb/de25/vc4000_core.sh` | PASS: three seeds of 2,896,707 clocks, a program that writes the 2636 while it draws, the noise from power-up, its control, six planted faults |
| `python3 -I de25/tools/port-check.py --pre VC4000_DE25` | **fails** in this tree, 1 finding: `sys/sys.qip` line 1 ("What changed"). With the framework's corrected `port-check.py` and `qfiles.py` in a scratch copy: passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | PASS |
| `tb/de25/static.sh` | PASS, 12632 checks |
| `python3 -I tb/de25/vc4000_de10_same.py` | PASS: DE10 text of `vc4000.sv`, `rtl/` and the DE10 project files |
| `python3 -I tb/de25/vc4000_vhdl_same.py` | both copies are upstream's text with the listed edits |

- **Elaboration.** `vc4000_elab_check.py` judges three readings: Verilator on `de25_top`; slang on `emu` (a net used above its
  declaration is an error); yosys on the netlist of `emu` with the VHDL in it (undriven bits, two drivers, loops). GHDL
  refuses latches and double drivers in the VHDL. Each allowance names one file and one identifier, and fails when it is
  not needed any more. The allowed ones: `hps_io` inputs upstream leaves open, `hps_io` ports wider than upstream's nets
  (`status`, `ioctl_index`, `ioctl_addr`), the 13-bit aspect ports, upstream's spare nets, the loop variable of `a5_tdp`.
- **Lockstep.** Both versions load the same programs and are compared on every clock: all outputs, the CPU's bus and each
  byte read. Seed 1 reads 8,181 of the 8,192 cartridge bytes; every seed reads back at least 128 bytes of the RAM and writes all 256 addresses of the 2636.
- **Read during write is harmless** (this was only READ before). In our version of the bench the cartridge RAM returns X
  and the 2636's RAM an inverted byte whenever one address is read and written on one clock. The outputs stay equal. One
  program writes a background byte on the dot before the video side takes it: a wrong byte may last 7 clocks there, 8 show
  (the sixth planted fault).
- The bench's upstream text has the 2636 as the one driver of `vga_de` and `vga_argb`, and `lfsr` starting at 1. That Quartus 17
  builds it so is still INFERRED.

## Owed

1. Quartus 17.0.2 `quartus_map vc4000` in a checkout of 2d12fc0: which driver `vga_de` and `vga_argb` keep, and the power-up
   level of `lfsr` and the seven 2636 registers. This settles the INFERRED statements above.
2. The framework's own `tb/de25/de10_same.sh` runs on the framework's tree, not here: it compares against a commit this
   repository does not have. `vc4000_de10_same.py` takes its place.

## The first build

`de25/tools/build.sh`, then read:
- the ipgen log: "Able to implement PLL with user settings", 35.454545 MHz;
- the synthesis messages: any multiple-driver message, Warning 16788 (`<rev>.fwdref.txt`), "uninferred RAM" for `mem`;
- the RAM summary: `icart` must be 8 M20K. No such row, or almost no core logic, means something was swept;
- the ALM total: 11,700-13,200 is the shell alone, so a total in that range means the core was swept;
- `<rev>.powerup.txt`: `lfsr` must not be in it.

## Board test plan

No image has run on a board. Compare with a DE10-Nano running the 20250907 release where one is at hand.

1. The OSD opens and its options change (proves `hps_io` has its clock). For steps 5 and 8 the core's games folder must
   hold no `boot.rom`, `boot0.rom` to `boot3.rom` or `VC4000.ROM`: a ROM sent at the start resets what they test.
2. Count `clksys` against `CLK_50M`: 35.4545 MHz.
3. A 2 KB, a 4 KB and an 8 KB cartridge, then one after another without a reload of the core.
4. The left and right picture edges against the DE10, to the dot (the double drivers).
5. A game with **noise and explosions**, straight after the core loads (the generator's start value).
6. Both keypads (1-12), Start, Select; the right stick; the D-pad, absolute and integration; both swap options; Bright.
7. Both aspect ratios; 1080p with `vsync_adjust=0`; 720p with `vsync_adjust` 1 and 2; 1080p with 1
   (refused: near 60 Hz, no tearing) and with 2 (tearing expected, see "Clocks"). Then, with `vsync_adjust=1`, switch
   from 720p to 1080p: the screen may go dark (C10).
8. The picture before the first cartridge, on both boards.
9. Expected, as on the DE10: Reset in the OSD does nothing; only loading a cartridge resets the machine.

## Risks

- The two INFERRED readings of Quartus 17 (double drivers, power-up). A wrong one costs a dot of picture position or a
  different idle picture, and item 1 of the owed list settles both.
- Quartus Prime Pro has not read these VHDL files. A refusal would be an error with a line number, not a silent fault.
- As on the DE10, nothing resets the core after its PLL locks. `pll.sv` holds the PLL in reset for its first 15 reference
  clocks only. At the top of the VCO's range `clksys` would be 58 MHz, slow for this logic.

## Known framework faults that touch this core

They are being fixed in the framework; nothing here works around them.

| Fault | Here |
|---|---|
| C8: low-lag mode starts before the loop is in phase | 720p with `vsync_adjust=2` can tear until it locks; 1080p with 2 tears for as long as it runs |
| C9: no clock above 148.5 MHz | the host has to shorten the 1080p line to 2,109 clocks or fewer (148.5 MHz / 62.575 Hz / 1125; standard 2,200) |
| C10: a refused mode still changes the timing words | a mode change to 1080p with `vsync_adjust` 1 or 2 can leave the new timing on the old clock, and a dark screen |
| C11: the HDMI chip ignores HDR and picture settings | as on every core |
| C16: the shell is larger than the documents say | counted in "Size" |

C4 (SDC files and macros of the DE10 projects) is answered under "What changed". C7, C13, C14, C15, C20, C21 and C22 do not
apply: the core has no `arcade_video`, `video_cleaner`, `screen_rotate`, `sd_card`, DDR client, sector slot, clock of its own
SDC or ADC input.

## Framework requests

1. `de25/tools/qfiles.py` cannot read the framework's own `sys/sys.qip` (line 1, `pll_q<version>.qip`), so `port-check.py`
   fails on every core whose `files.qip` lists it. It should skip `sys/sys.qip` in the DE10 list.
   Until then `build.sh` needs the step under "What changed".
2. `tb/de25/top.sh` is written for the Template. A generic "elaborate this project's `de25_top`" script would replace the
   one each port now writes.

## Upstream defects, kept as they are

They behave the same on both boards. None has been reported.

- **Reset does nothing.** `reset_na<=NOT reset OR NOT ioctl_download` (vc4000_core.vhd:520) needs both at once, and the CPU's
  reset is `ioctl_download` alone. The Arcadia core had the same line; its upstream has
  since made it `NOT reset`.
- **62.575 Hz.** The real machine is a 50 Hz one with a dot clock near 3.55 MHz (MEMORY), so picture, speed and pitch are about
  25 % high. Dividers of 10 and 40 in place of 8 and 32 would give 50.06 Hz.
- **I/O instructions.** `mio` is not decoded, so WRTC, WRTD and WRTE write the cartridge memory. After any I/O instruction the
  address and the write line stay (sgs2650.vhd:624-630), so the next opcode comes from the I/O address.
- **No write protection.** The whole 16 KB can be written, the cartridge included. A file above 8 KB overwrites its own
  start, and a smaller game leaves the end of the one before it.
- The double drivers, the noise generator's missing start value, `ntsc_pal` unused, `LED_USER` undriven, two missing files in
  `files.qip`.

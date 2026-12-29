<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# SMS on the DE25-Nano: notes for the port

**Status, 2026-12-29: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano (starts, sound, controls).** Size: 34,657 / 46,800 ( 74 % ) ALMs, 267 / 358 ( 75 % )
M20K blocks. The framework is Template_MiSTer 424dffe.
Everything below was written before the first build. Where it says "not built", "not run on a board" or "152b982", it describes that time.

Before the first build, 2026-12-24: Status: **ported and checked in simulation; never compiled with Quartus Prime Pro and never run on a board. It cannot be built
yet: it needs framework fix C7** (see "Framework fixes this core needs"). Every size
below is an estimate and every statement about the board is a plan. Upstream base: bb77fbd. Framework: Template_MiSTer
`de25-framework-ddr` 152b982, unchanged. Everything of the port sits under `` `ifdef MISTER_DE25 `` or in new files; the
DE10 text is upstream's token for token (`tb/de25/sms_de10_same.sh`).

## Clocks

The core has one clock, `clk_sys` (also `CLK_VIDEO` and `DDRAM_CLK`), and the SDRAM clock at the same rate. The DE10 retunes
its PLL when the TV system changes. No IOPLL here can be retuned for a core clock, so both rates always run and are selected.

| Clock | Wanted (upstream's PLL words) | Made | Error | From |
|---|---|---|---|---|
| PAL `clk_sys` | 53.203425 MHz | 53.203405 MHz | -0.38 ppm | `de25/core_up`: 50 x 95 / 2 / 31 = 76.612903; x 25 / 36 |
| NTSC `clk_sys` | 53.693175 MHz | 53.693182 MHz | +0.13 ppm | `de25/vid_mhz`: 50 x 189 / 4 / 44 |
| SDRAM clock, each | same rate, inverted | same rate, +14500 ps | - | second output of each PLL |

All from BF23, none from V16 (which may be trimmed). PLLs: pix, ddr, audio, up, core, vid, and the HPS memory's: 7 of 11.

**The switch** (`de25/rtl/pll.sv`, `sms_ce.sv`). Two glitch-free selectors (`de25/ip_core/sms_clkmux.ip`, no enable input: the
form with one is not known to fit twice) move `clk_sys` and the SDRAM clock. They need not move at the same instant, so the
core is paused first: `hold` stops the clock enables, the SDRAM controller reports `parked`, the select moves, both clocks
are seen running, `hold` falls. Nothing is reset, as on the DE10; the enables go on where they stopped. The pause is about
3 us and `clk_sys` never has a short pulse. `locked` does not move, so the SDRAM is not initialised again. A switch in the
middle of the SDRAM's init starts the init again: at power-up the core asks for NTSC as soon as that PLL locks.

Harmless by reading, not by test: the shell's crossings from `clk_sys` and `DDRAM_CLK` (handshakes and dual-clock FIFOs)
see their clock stop for a few microseconds.

## SDRAM (`rtl/sdram.sv`)

One access in each slot of 15 clocks (10 with turbo or System E). What changed for this board, with no added read latency:
`dout`, `rd_rdy` and `we_ack` change on the same clock as upstream's (lockstep, `tb/de25/sms_sdram.sh`).

- tRCD was already 2 clocks (37 ns). CAS latency 2 at 53 MHz. Auto precharge has at least 5 clocks before the next ACTIVE.
- Data and its enable are registers and the pads are sampled every clock, so they can sit in the I/O cells.
- Init waits 228 us, then PRECHARGE ALL, eight AUTO REFRESH, LOAD MODE. Upstream sends no refresh and does not wait. No request is
  taken before init ends; it stays pending. Upstream acknowledges a write in that time without making it.
- A waiting write leaves one slot in 16 to a refresh. Upstream refreshes only in unused slots, and a fast download uses every
  one. Reads are never delayed. Longest gap in the bench: 4.5 us (7.8 us is the average the chip needs).
- **Phase.** The word is taken 3 clocks after its command. At upstream's 180 degrees that is too late unless the pads are slow.
  Phases that read correctly in the bench, for assumed delays of the clock path and the input path, at both rates:

| Clock path, input path | Works |
|---|---|
| 2.0, 1.0 ns | 13.5 to 18 ns (end of the sweep) |
| 3.3, 1.5 ns | 12 to 17 ns |
| 4.5, 2.5 ns | 9.3 to 16 ns |

  14.5 ns is inside all three. The delays are assumptions: the phase must be swept on a board at both rates. System E has about
  one clock to spare in its memory path, so taking the word a clock later is not free.

## Other memory

| Memory | Where | M20K (estimate) |
|---|---|---|
| External SMS BIOS 256 KB | `system.vhd` | 128 |
| VRAM 2 x 32 KB | `vdp.vhd` | 32, or 64 if Quartus duplicates it |
| Save RAM 32 KB, filled with FF | `SMS.sv` | 16 |
| Work RAM 16 KB, internal BIOS 16 KB, Game Gear BIOS 16 KB | | 24 |
| MC8123 key 8 KB, FM snapshot 1 KB | | 5 |

`sms_ram_a5.sv/.vhd` hold them, with upstream's entity names. They are benched against the DE10 settings: a port reads its own new
data, VRAM's second port reads the old word. The internal BIOS loads through `ram_init_file`, a form the SNES port runs. The
framework's `ram_a5.*` has no fill value and no `sprom`, and is not listed.

DDR (`DDRAM`, HPS memory) holds savestates at 0x3E000000 (4 x 96 KB) and the rotated picture at 0x24000000 (3 x 8 MB). Neither
waits for a read in real time, so the fabric LPDDR4 is not used.

**The rotated picture needs the fast port** (`MISTER_DE25_DDRAM_LL`). `screen_rotate` makes one write for each pixel. The normal
port takes one in 72 ns, measured on a board (the DE10's: 16.5 ns), the fast one in 29 ns when the addresses are scattered, as here.

| Picture | One write every, at the peak | Average over a line (border on) | Normal port | Fast port |
|---|---|---|---|---|
| 1x | 186 ns | 249 ns (226) | whole | whole |
| 2x (CRT filters) | 93 ns | 124 ns (113) | whole | whole |
| HQ2x | 37 to 56 ns | 62 ns (56) | **pixels lost in every frame** | whole |

The 29 ns were measured with a 125 MHz client; this one runs at 53.7 MHz. The framework's latency bench gives 32 ns at 125 MHz and
37 ns, two of its clocks, at 53.7. `tb/de25/sms_rotate.sh` passes up to 45 ns a write, with the port away 2 us in every 20. It loses 12 % of
the pixels with HQ2x on the normal port.
The savestate code is the port's other user. It reads one word at a time and takes the data whatever `DDRAM_BUSY` is, so the
fault C13 of the fast port cannot touch it. C25 needs 16 reads to pass one waiting write; here that write would have to be refused for
about 6 us.

## Macros (`SMS_DE25.qsf`)

| Macro | Why |
|---|---|
| `MISTER_LW`, `_PAD` | the link; pads. `_EVT` is not set: no Main serves it, and status, info and savestate events use the serial link |
| `MISTER_DE25_VIDEO`, `_SI5332` | HDMI, audio, DDR; the output clock's trim (only the pixel clock) |
| `MISTER_DE25_UP` | the cascaded PAL clock |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=5` | the OSD and ROM downloads; `ioctl_wait` rises one clock after `ioctl_wr`, as in the NES |
| `MISTER_FB` | the DE10's own, for the rotated picture |
| `MISTER_DE25_DDRAM_LL` | the fast form of the core's DDR port, for the rotated picture with HQ2x |

Saves (one drive, 64 sectors), keyboard and mouse stay on the serial link. Power-up values are kept
(`ALLOW_POWER_UP_DONT_CARE OFF`; the DE10 project has it on).

## VHDL

There is no preprocessor for VHDL, so ten files have a copy in `de25/rtl/*_a5.vhd`. `tb/de25/sms_vhdl.py` holds the edits and fails if a
copy is anything but the original plus them; `--write` makes them again after an upstream change. Edits: `when others => null`
in case statements over `std_logic` values, case expressions as named signals, `array (type'range)`, one `and` of unequal widths,
`entity` in five instances, converted formals in one port map, a `boolean` port driven by Verilog.

`SMS.sv` uses 109 names above their declarations. `de25/rtl/sms_decl.vh` declares them first; `tb/de25/sms_decl.py` compares each with
the DE10 text.

## Not possible on this board

- **SNAC and the Gear to Gear cable:** no user port. The option is hidden and its two signals are constant 0.
- **Analog video:** no pins.

Nothing was removed to save area. `MAX_SPPL` is 63 as upstream.

## Size (estimate, no fit report exists)

| | Estimate | Chip | From |
|---|---|---|---|
| ALMs, `emu` | 24,400 to 30,300 | | below |
| ALMs, shell | 13,000 to 14,700 | | fit reports: 11,700 to 13,200 with OCRAM, less 150 for `_EVT`, plus 1,400 to 1,600 for the fast DDR port (1,393 for `ddr_ll` in the N64 port) |
| ALMs, all | **37,400 to 45,000 (80 to 96 %)** | 46,800 | the sum |
| M20K | 261 to 293 (73 to 82 %) | 358 | the table above, 46 for the shell, 2 for the rotation's queue, 8 for the fast DDR port |
| DSP | not estimated for the core | 188 | the shell alone uses 35 |
| PLLs | 7 | 11 | the list above |

`emu`: no DE10 fit report was found. The DE10 bitstream's size lies near those of two cores with known reports, which suggests 28,000
to 33,000 ALMs for the whole DE10 build. SNES's DE10 shell takes 7,300 of its 35,076, and its `emu` grew from 27,774 to 32,740
(18 %) on this board. The same two steps give the range. The bitstream size is a weak guide; the first synthesis decides.

First reserve if it does not fit: `hps_io`'s `CONF_STR_BRAM(1)`, 200 to 400 ALMs for 2 M20K, no feature lost. Then the framework's own
savings (its audit names 1,200 to 1,550). The fast DDR port is not a reserve: without it rotation with HQ2x is worse than on the DE10.

## Risks

1. **Size and timing.** Up to 96 % full by the estimate, and SNES closed at 98 % only with care. The clock enables leave on the falling edge, so their paths have half a period (9.3 ns).
2. **SDRAM phase** at both rates: see above.
3. **The switch on real silicon:** the bench uses a model of the selector IP.
4. **`MISTER_FB`** in the shell is covered by lint and not known to have shown a correct picture on this board.
5. **The fast DDR port** is in no released core. It ran on a board in a test core only, at another clock.
6. **VHDL version.** GHDL read the files as VHDL-2008, because it refuses non-static port actuals in VHDL-93. Quartus uses VHDL-93 (its
   default, read from the SNES port's synthesis report, which has the same kind of actuals). So the check is not of the language version the
   build uses. Do not select 2008: `Release`, a state in `VM2413`, is a reserved word there.
7. VRAM: Quartus may duplicate it (32 more M20K; still fits by the estimate).

## Framework fixes this core needs

Fault numbers are those of the framework's audit of 2026-12-24.

| Fault | This core |
|---|---|
| **C7** `screen_rotate` under Quartus Prime Pro | **needs framework fix C7: no build before it.** The shared `sys/arcade_video.v` is listed; at 152b982 `lint-a5.sh` refuses it, and the picture's sizes and addresses would be wrong. No private copy is kept |
| **C14** `screen_rotate` ignores `DDRAM_BUSY` | needs the fix (it comes with C7's). HQ2x also needs the fast port, set here |
| C4 the DE10 project's macros and SDC files | DE10 revision: `SMS` (`de25/de10_revision`), not `SMS_Q13`. One active macro, `MISTER_FB`, set here too. No SDC file in the qsf or in `files.qip` |
| C13, C25 the fast port's BUSY and its waiting writes | do not matter: single-word reads, see "Other memory" |
| C15 LBA and direction hold from request to ack | hold: `sd_lba` changes only when the ack has fallen, or with a new request while none is up |
| C20 clocks a core's SDC creates | none created. `SMS_DE25.sdc` groups the two PLLs' output clocks (PAL and NTSC, exclusive) and names no other clock |
| C21 `sd_card`, C22 ADC input | not used by this core |

After the framework update: run `port-check`, `lint-a5.sh --strict`, `sms_lint.sh` and `sms_rotate.sh`, all of which must pass.

## Framework requests

1. `ram_a5.vhd`: a fill value, an OLD_DATA option and an `sprom` would replace `sms_ram_a5.*`.
2. A two-input clock selector without an enable, made by `make-ip.sh`. Minimig and this core each carry their own `.ip`.

## Upstream bugs (seen here; not reported to anyone)

1. `rtl/sdram.sv` sends no AUTO REFRESH between PRECHARGE ALL and LOAD MODE and does not wait after power-up.
2. `rtl/sdram.sv` can go without refresh for a whole download when the next byte comes within 6 clocks of `ioctl_wait` falling.
3. `rtl/sdram.sv` acknowledges a write during init and does not make it.
4. `screen_rotate` (shared `sys/` file) ignores `DDRAM_BUSY` and can lose pixels.

1 to 3 are fixed here under `MISTER_DE25`. 4 is the framework's fix C14.

## GameGear2P

The two-console Game Gear build comes from the `GameGear2P` branch of the same repository (216c611), which left master long
ago. It has its own SDRAM use and needs its own study. It is not part of this port.

## Checks

All run without Quartus. `ghdl`, `verilator` and `iverilog` on PATH.

| Script | What it shows |
|---|---|
| `de25/tools/port-check.py --pre SMS_DE25` | project, clock files, sites and constraints agree |
| `de25/tools/lint-a5.sh --strict --allow-missing` | no Agilex 5 trap in the listed files (`--allow-missing`: Altera's baseline is not fetched). **Fails until C7 is merged** |
| `tb/de25/static.sh` | the shell's pins and connections |
| `tb/de25/sms_de10_same.sh` | the DE10 text is upstream's |
| `tb/de25/sms_vhdl.py`, `sms_decl.py` | the VHDL copies and the moved declarations |
| `tb/de25/sms_ghdl.sh` | the VHDL analyses and elaborates, as VHDL-2008 and not the VHDL-93 Quartus uses (risk 6) |
| `tb/de25/sms_lint.sh` | `de25_top` with this core and these macros elaborates (IP as stubs) |
| `tb/de25/sms_sdram.sh` | the SDRAM controller on a strict chip, in lockstep with upstream's; `sweep` prints the phase table |
| `tb/de25/sms_clksw.sh` | the PAL/NTSC switch under traffic |
| `tb/de25/sms_ram.sh` | the RAMs |
| `tb/de25/sms_rotate.sh [FILE]` | the shared `screen_rotate` at 1x, 2x and HQ2x with both ports' write times. Needs C7; FILE names a fixed `arcade_video.v` |

Not run: Quartus, a board, a simulation of the whole machine running a program.

## Board test plan

1. SDRAM phase sweep at NTSC and PAL, with a ROM check; set the centre of both windows in `de25/core_up` and `de25/vid_mhz`.
2. NTSC: Sonic the Hedgehog, Phantasy Star (FM, save), Alex Kidd in Miracle World. Long scrolling and music.
3. PAL set in the OSD: a PAL game (Sonic the Hedgehog 2, Micro Machines). Then change region while a game runs, twenty times, on
   the title screen and in play: no crash, no wrong tile, the right frame rate (49.7 and 59.9 Hz).
4. Mappers: Codemasters (Micro Machines), Korean (a Zemina title), 4-PAK, EEPROM (a Game Gear baseball title, save and reload).
5. The largest image: a 16 MB Master System Evolution file, checked after loading.
6. Turbo and extra sprites on; System E with encryption (Hang-On Jr., Astro Flash) for the shortest memory slots.
7. Game Gear: Sonic Triple Trouble, extended resolution, BIOS. SG-1000 and SC-3000 with the keyboard.
8. Savestates in all four slots, across a power cycle, and in a rotated game. External BIOS.
9. Rotation and flip with Scandoubler Fx at None, HQ2x and a CRT filter, with and without the border, for five minutes each: no
   missing or stale pixels. HQ2x is the case the fast DDR port is there for.
10. Light gun by mouse (Safari Hunt), paddle (Alex Kidd BMX Trial), six-button pad.

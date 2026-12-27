<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# SuperVision on the DE25-Nano

Status: **ported, built (e84bebb: 16,298 ALMs, setup slack +0.146 ns), starts on a board.** It elaborates, and its simulations pass ("Checks"). The timing tables below were first worked out
from the RTL; the benches confirm the byte's clock, the command spacing and the capture window. The chip's limits in them are not from one data sheet.

Upstream base: `1f02b7b`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged. The revision is `SuperVision_DE25`; the DE10-Nano's is
`Supervision` (`Supervision.qsf`: no active macro, no SDC of its own; `files.qip` has the one SDC, see "Files").

## What is different from the DE10-Nano

| Feature | Here |
|---|---|
| Every game, both frame rates, palettes, Flickerblend, scaling, sound | kept |
| HDMI at 1080p in step with the 60hz setting | not until the framework's fix C9 ("Framework faults that touch this core") |
| The console's link port on the user port | out: the board has no user port. `USER_IN` reads all ones, as a DE10-Nano with nothing plugged in |
| Analog video | out: the board has none |
| SDRAM refresh | guaranteed (below) |
| OSD | the same lines; none is hidden |

"Journey to the West" switches banks through the link registers inside the core (`rtl/sv_top.sv`, `magnum_addr`), not through the pins, so it is not affected.

## Files

| DE10 | DE25 | Why |
|---|---|---|
| `rtl/pll.qip` | `de25/rtl/pll.sv`, `de25/core_mhz` | `altera_pll` is a Cyclone V part |
| `rtl/bram.vhd` | `de25/rtl/sv_ram_a5.sv` on the framework's `ram_a5.sv` | `altsyncram`; the framework's `ram_a5.vhd` has `dpram` and `spram` with other ports |
| `rtl/sdram.sv` | `de25/rtl/sdram_a5.sv` | tRCD, refresh, `altddio_out`, an `inout reg`, initial values inside `always` blocks |
| `rtl/r65c02_tc/core.vhd`, `r65c02_tc.vhd` | `de25/rtl/core_a5.vhd`, `r65c02_tc_a5.vhd` | `library r65c02_tc;` names a library that does not exist. The copies drop that line and the configurations that were already switched off |
| `Supervision.sdc` | `SuperVision_DE25.sdc` | the old one has only the two derive commands |

`Supervision.sv`, `rtl/sv_top.sv`, `rtl/lcd.sv` and `rtl/audio.sv` are shared, with the changes under `MISTER_DE25`. `rtl/dma.sv` and the other five CPU files are upstream's.

**This branch does not build for the DE10-Nano.** The core's DE10 text is upstream's token for token, and that includes its own `emu` port list, which has no `LFB_*` inputs. The framework's
`sys/sys_top.v` (lines 2807 to 2811) connects them, so revision `Supervision` cannot elaborate here: build DE10 images from upstream's tree. `sv_de10_same.sh` does not show this, as it leaves `sys/` out.
**Owner's choice, for every core with its own port list:** accept this, or include `sys/emu_ports.vh` on both boards as a recorded change to the DE10 text.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | every core on this board |
| `MISTER_LW_PAD` | the pad |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the OSD over the ring |
| `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | cartridge and palette downloads |

Not set: `MISTER_LW_EVT` (no host serves it, and it costs 125 to 183 ALMs), `MISTER_OCRAM_EVT` (the core sends no status, info or upload to the host), `MISTER_LW_OSD` (the host refuses it on this board), `MISTER_OCRAM_SECTOR_SLOT` (no disks or saves), `MISTER_OCRAM_DIAG` (test cores),
`MISTER_DE25_DDRAM2` (the core uses no DDR), `MISTER_DE25_FULL_HRES`. The DE10 project sets no macro and no `VHDL_INPUT_VERSION`; none is set here.
`ALLOW_POWER_UP_DONT_CARE` stays OFF, as in the Template, though the DE10 project turns it on.

## Clocks

One fixed IOPLL from BF23's 50 MHz, at `IOPLL_X63_Y0_N91`: 50 x 64 = 3200 MHz, divided by 50, 200 and 50. Nothing in the core follows the trimmable V16 input.

| Clock | Use | Wanted | Here | ppm |
|---|---|---|---|---|
| `clk_ram` | SDRAM controller | 64 MHz | 64.000000 | 0.000 |
| `clk_sys` = `CLK_VIDEO` | everything else; the CPU runs at a quarter of it | 16 MHz | 16.000000 | 0.000 |
| `clk_ram_ph` (new) | the SDRAM pin, 11500 ps late | 64 MHz | 64.000000 | 0.000 |

"Framerate 60hz / Original" only changes counters in `rtl/lcd.sv` (60.107 or 50.813 Hz), so there is no clock to switch. `pll_ddr` is at `IOPLL_X121_Y6_N846`, NES's and SNES's site:
at the Template's site beside the SDRAM pads it moved their timing by 0.08 to 0.28 ns in the NES build.

## SDRAM

The cartridge is in SDRAM. Upstream leaves 1 clock (15.6 ns) from ACTIVE to READ; this board's 1.8 V chips want about 18 ns, and NES showed that no clock phase cures that.
Setting `RASCAS_DELAY` to 2 in upstream's text would have broken the core, as the next table shows. `sdram_a5.sv` is the Atari 7800 port's controller at 64 MHz.

**The margin.** Edges are `clk_ram` edges; edge 0 is the `clk_sys` edge that ends `sys_div` = 0, and a CPU cycle has 16.

- The address changes at edge 0 only: the CPU's `a_o` is a register, and the CPU, the block DMA and the sound DMA all step on `phi1`. `rom_read` is high from edge 0 to edge 12 (`rom_cs & ~phi1`).
- First use is **edge 8** (`phi2`): the DMA from ROM writes `DII` into the video RAM, and `open_bus` takes it.
- Second use is edge 16 (`phi1`): the CPU and the sound DMA.

| Controller | ACTIVE at | READ at | Pins read at | Byte at the core after | Spare before edge 8 |
|---|---|---|---|---|---|
| Upstream | 2 | 3 | 6 | 7 | 1 clock |
| Upstream with `RASCAS_DELAY` 2 | 2 | 4 | 7 | 8 | **none: the DMA would store the byte before** |
| `sdram_a5.sv` | 2 | 4 | 7 | 7 | 1 clock, as on the DE10 |

The clock is won back at the output: upstream passes the word through two registers, here the pins' register feeds the core directly for the one clock (`fresh`) until `last_data` has it.
A read of the same 16-bit word again sends no command, and its byte is there after edge 1.

**Command timing**, T = 15.625 ns. The limits are the slowest figures the earlier ports used for this family; check them against the sheet of IS42VM16320G.

| Rule | Upstream | Here | Limit used |
|---|---|---|---|
| tRCD | **1 T = 15.6 ns** | 2 T = 31.2 ns | 18 ns |
| ACTIVE to ACTIVE (tRC, tRRD) | 7 T = 109 ns | 109 ns | 66 ns, 15 ns |
| after a refresh (tRFC) | 109 ns | 109 ns | 80 ns |
| ACTIVE to the auto precharge (tRAS) | 2 T = 31.2 ns | 3 T = 46.9 ns | 42 to 48 ns by grade; NES and SNES run about 35 ns on the board |
| write to the next ACTIVE (tWR + tRP) | 6 T | 5 T = 78 ns | 33 ns |
| CL 2 cycle | 15.6 ns | 15.6 ns | 10 ns |
| a command to a bank with a precharge pending | cannot happen | cannot happen: accesses do not overlap | |
| start-up | 3.4 us, no refresh | 200 us, PRECHARGE ALL, 8 refreshes, mode register 0x220 to bank 0 | 200 us, 2 refreshes |
| refresh | only when a word is read twice running | one is due 7 us after the last | 7.8 us on average |

**Refresh.** Upstream has none while a program runs from work RAM without reading the cartridge, nor during a download. Here `ref_slot` (`Supervision.sv`) is `ce_pix` registered once, so it is high in
`sys_div` = 3 only. A refresh that is due starts at edge 9, when the cycle's read is over (the controller is idle from edge 8), and the controller is idle again from edge 16; the next request is seen at edge 17.
A cycle without a cartridge read, and a reset, have the same slot, because `sys_div` has no reset. When a reset cuts a cycle short, a request can meet a refresh and be lost; the CPU is held in reset then.

**Downloads.** `ioctl_wr` is high for 4 `clk_ram`. If a refresh has just started in the slot, the write is taken on the last of the four (edge 16). That is enough, and there is no clock to spare. A write is over 7 clocks after
it is taken, 14 with a refresh behind it, and the host's strobes are 20 apart.

**Capture phase.** The word is taken 3 T after the READ command leaves. With the chip's tAC 8 ns and tOH 2.5 ns, phase + round trip must lie between T - tOH = 13.1 ns and 2T - tAC = 23.2 ns.

- N64's controller takes its data after the same 3 clocks at 62.5 MHz. On the board it failed at 8000 ps and was clean at 9500, 11500, 13000 and 14500 ps, which puts the round trip at about 4 to 5.5 ns.
- Here that gives a lower edge between 7.6 and 9.1 ns. Upstream's 180 degrees (7812 ps) is at or past it.
- **Start at 11500 ps**: 2.4 to 3.9 ns above the lower limit, 6.2 ns or more below the upper one, and 4.1 ns of hold for the commands. Sweep 8500 to 13500 ps on the board.

**If the return path fails timing**, the second choice is 80 MHz (`80 16 80@8000ps`, also exact): upstream's two output registers then fit, with 2 clocks spare. Its tRAS is 37.5 ns, and `INIT_WAIT`, `REF_EVERY` and the slot must be worked out again.

## DDR

Not used. The slower HPS DDR of this board does not matter to this core.

## Block RAM

| RAM | Size | M20K, estimated |
|---|---|---|
| Work RAM (`wram`) | 8K x 8 | 4 |
| Video RAM (`vram`): port A reads and writes, port B feeds the LCD | 8K x 8 | 4 |
| Flickerblend's last frame (`vbuffer`): port A writes, port B reads | 32K x 2 | 16 |

A word that is written is undefined for one clock to the other port, and in the work RAM to its own. Nothing samples it then:

- Work and video RAM are written at edge 8 (`wren` has `phi2`). The undefined word exists from edge 8 to edge 12, and the address stays, so edge 12 reads it again. Every reader samples at edge 8 or 16.
- The LCD takes `vram_data` at edge 8, the write's own edge, so it sees the word read at edge 4.
- `vbuffer` writes address - 1 and reads address: never the same word.

Contents are zero at power-up and stay over a reset, as on the DE10.

## Host links

| Data | Path |
|---|---|
| Cartridge (up to 512 KB, about 0.16 s) and palette (16 bytes) | the OCRAM mailbox, one byte each 5 `clk_sys` |
| The pad | the LW window |
| OSD | the OCRAM mailbox |
| Options | the serial link |

`ioctl_wait` must be up within `GAP` - 3 = 2 `clk_sys` of `ioctl_wr`. `cart_busy` is up within one, or two behind a refresh. Even without the wait the controller keeps up with `GAP` = 5.
There are no saves, disks or clock.

## Timing

- `clk_ram` and `clk_sys` come from one VCO with their edges aligned. The crossings are timed at one `clk_ram` period (15.6 ns), not synchronised, as on the DE10.
- Paths to watch: the CPU's or DMA's address through the bank select, `rom_mask` and the 24-bit compare to `ram_req`; the pins' register through `DII` to the video RAM; the same through the CPU's ALU.
- The first and second must hold as they are. The CPU takes its data at edge 16, so if only paths from the controller into the CPU fail, those may have a multicycle of 2. Never relax the paths into `vram` or `open_bus`.
- The one exception set is a false path to the first flop of the synchroniser for the PLL's `locked`.

## Quartus Prime Pro

Changed under `MISTER_DE25`, each a case the tool takes silently or refuses:

| Case | Where |
|---|---|
| Used before the declaration | `clk_sys`, `status`, `scale` (`Supervision.sv`); `AB`, `DII` (`sv_top.sv`). With `AB` undriven no chip select would work |
| A net assigned in an `always` block | `red`, `green`, `blue`, `last_pixel`, `sys_dout`, `CH1_dc`, `CH2_dc` |
| SDRAM pins driven twice | `Supervision.sv` ties them to `'Z` and the controller drives them |
| An `initial` block and an `always_ff` on the same registers | seven registers in `lcd.sv`: the values are in the declarations |
| Bits with no driver | `audio_right`, `audio_left` bits 5:4, 0 as on the DE10 |
| 32-bit literals on VHDL `std_logic` ports | `rdy_i`, `so_n_i` |

Read and found clean in the CPU: every `case` has `others`, every combinational output has a default, no unequal widths in `and` or `or`, no integer that can go negative, no generics.

**Look for in the first reports**

- `<rev>.fwdref.txt`: no 16788, 16746 or 16749 in a core file.
- `<rev>.powerup.txt`: not `lcd_xsize`, `lcd_ysize` or `frame_len`. They have no reset on purpose (`lcd.sv`). If they came up as 0, "Framerate: Original" would show no new frame for minutes. Also `rom_mask`, `open_bus`, `user_palette`.
- 24 M20K for the three RAMs, and the CPU present (`cpu3|U_0|U_4`).
- Fit report, I/O registers: all 16 `SDRAM_DQ` rows with an input, an output and an output-enable register; `SDRAM_A`, `SDRAM_BA`, `SDRAM_DQML`, `SDRAM_DQMH`, `SDRAM_nRAS`, `SDRAM_nCAS`, `SDRAM_nWE` with an
  output register. The capture phase rests on them, and nothing in the framework checks it (C5).
- Timing report: no `Critical Warning` from an `.sdc` file (C2); "Illegal Clocks" and "Unconstrained Clocks" both 0.

## Size, estimated

No fit report of the DE10 build was at hand.

| | Estimate | Of |
|---|---|---|
| ALMs | 15,500 to 18,000: about 13,000 for the shell (NES's 13,150 less `MISTER_LW_EVT`), the rest the core | 46,800: 33 to 38 % |
| M20K | 75 to 90, of them 24 for the core | 358 |
| DSP | about 40, nearly all the framework's | 188 |
| IOPLL | 5 as the fitter counts, as in NES and SNES: the project's four, and one more with a 166.67 MHz reference that this project does not place | 11 |

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration with planted faults, the lockstep against the DE10 text (3 seeds and faults), the SDRAM controller on the strict chip model, the text and static checks.

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre SuperVision_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict` | passed; 30 lines listed, all in the framework or about reports that do not exist yet |
| `tb/de25/static.sh` | passed, 12632 checks (10712 before `fetch-baseline.sh`) |
| `tb/de25/sv_de10_same.sh`: with the macro off, the tokens are upstream's under every set of the other macros, and no other DE10 build file differs | passed, 22 checks |
| `tb/de25/sv_static.sh`: names used before their declaration, nets assigned in procedural blocks, `initial` beside `always_ff`, two `assign`s to one name, and the CPU copies. With the macro off it must find upstream's 22 known cases | passed |
| `tb/de25/sv_elab.sh --faults` (Verilator 5, GHDL, yosys with slang): `de25_top` with this core's macros. No error, and no undriven, implicit, multiply driven, latched, looped, cut or open net of the core without a reason in `sv_elab.allow` | passed, 50 allowed; 9 planted faults caught |
| `tb/de25/sv_lockstep.sh`: the DE10 text and the DE25 text on one random 65C02 program, clock by clock, with the real `sdram_a5.sv` and random words where the M20Ks are undefined; the CPU's two sets of files give one netlist | passed, 3 seeds of 6 million `clk_sys`, no difference in bus, picture, sound or RAM contents; 6 planted faults caught |
| `tb/de25/sv_sdram.sh` (Icarus 12): the SDRAM rules on a strict chip model; the byte there on every clock from edge 7 to edge 15; download writes on all four phases of `sys_div` with the slot running | passed: 0 bad clocks in 37457 reads, no violation, longest refresh gap 7.4 us; 8 planted faults caught |
| `tb/de25/sv_sdram.sh --table`: phase against round trip | passed: 11500 ps holds from 3 to 8 ns. At 4 ns the lowest good step is 9500 ps, at 5 ns 8500 ps; no step up to 14500 ps is too late. Upstream's 7812 ps needs 5.5 ns |

The framework's own `tb/de25/de10_same.sh` compares with a Template commit this repository does not have; `sv_de10_same.sh` takes its place.
`sv_static.sh` is a text check. It does not see widths, instance outputs that drive a net twice, or anything inside the VHDL; `sv_elab.sh` does.

What the simulations leave out: the lockstep's DE10 side has a model of `rtl/sdram.sv` as the core sees it, not its text, and starts its RAMs at zero. The host link is a
stub in both. No bench has routing delays: whether the crossings of `clk_ram` and `clk_sys` hold is for the timing report.

## Owed

No simulator check is owed. Left are the first build with its reports ("Look for in the first reports") and the board ("Board test plan").

## Risks

1. The SDRAM phase. 11500 ps is taken from N64's board results, not measured with this controller.
2. The SDRAM controller and its slot are proven against a model whose limits are this family's slowest known figures, not the sheet of the chip.
3. Quartus Prime Pro and the CPU: 6082 lines of generated VHDL on `std_logic_arith`. No finished port has used this CPU.
4. Power-up values of the three LCD registers without a reset.

## Framework faults that touch this core

Numbers are those of the framework's audit of 2026-12-24. They are fixed in the framework, not here. None stops a first build.

| Fault | Here |
|---|---|
| C9: 1080p cannot follow a core above 60.000 Hz | The default rate is 16 MHz / 4 / (254 x 262) = 60.107 Hz. At 2200 x 1125 that needs 148.76 MHz; the limit is 148.5 (`FMAX_KHZ`, `sys/de25/de25_pll_seq.sv`), so the clock is refused and a frame is dropped about every 9 s. "Original" (50.813 Hz) needs 125.76 MHz and fits |
| C8: `vsync_adjust=2` tears until its loop has pulled in | Both rates |
| C10: a refused mode still changes the picture's timing; C11: the HDMI chip ignores most picture settings | As in every core. C10 can follow from C9's refusal if the host does not plan the clock itself |
| C5: nobody checks the SDRAM pins' registers; C2: nobody reads the SDC files' warnings | Read both by hand ("Look for in the first reports"). The core's own SDC has one such warning |
| C23: the LEDs are inverted | As in every core |

Not touched: C7, C14 and C21 (modules it does not use), C12 and C15 (no sector slot), C13 (no DDR), C20 (its SDC creates no clock), C22 (no ADC input).

## Framework requests

- `ram_a5.vhd` declares `spram` and `dpram` with one set of ports; cores have their own modules of those names with others. A prefix, or a second form with `address_a`/`q_a` and one `clock`, would save each core a wrapper.
- `de10_same.sh` compares with a Template commit. A form that takes a core's base and file list would replace the copy each core makes.
- A word in `docs/DE25.md` for cores whose `emu` has its own port list: their DE10 build stops at the `LFB_*` ports once `sys/` is replaced.
- A checker for names used before their declaration that runs without a compile, as part of `lint-a5.sh`.

## Upstream's, for the record

Not reported anywhere.

- `rtl/sdram.sv`: tRCD is 1 clock under a comment that says 2; refresh is not guaranteed, and there is none at start-up. Handled here; the DE10's modules tolerate it.
- `library r65c02_tc;` in two CPU files names no library of the project.
- The SDRAM pins are tied to `'Z` and driven in `Supervision.sv`.
- `rom_mask` is the last address loaded, which is right only for sizes that are a power of two. The same on both boards.
- The block DMA does not pause while the sound DMA has the bus (`dma.sv` tests only `lcd_ce`), so one byte of a transfer would be the sound's. Whether the console does this is not known; left alone.

## Board test plan

| What | With |
|---|---|
| SDRAM phase | builds at 8500 to 13500 ps in steps of 1000; at each, load a 512 KB image and play five minutes |
| First light | any 64 KB game: title, sound, pad |
| DMA from ROM to video RAM | a scrolling title screen; shifted or repeated tiles mean a late byte |
| 512 KB and the link registers | Journey to the West, past the first level |
| Sound DMA | a game with sampled speech or drums |
| Frame rate | both settings: 60.1 and 50.8 Hz, switched while a game runs |
| HDMI rate | 1080p and 720p with `vsync_adjust` 0, 1 and 2 at both frame rates. At 1080p and 60hz a dropped frame about every 9 s is expected until C9 is fixed; tearing with 2 is C8 |
| Refresh | a game left running for an hour; a game paused for ten minutes |
| Video options | Flickerblend on and off, HQ2x, CRT 25 and 50 %, the integer scales |
| Palette | Custom Palette on, load a Game Boy palette, then off |
| Downloads | load 20 games in turn; Reset from the OSD |

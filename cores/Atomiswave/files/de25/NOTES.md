# Atomiswave on the DE25-Nano: decisions, numbers and open points

The core is decoryah's Atomiswave at 9f85fb0. The framework is Template_MiSTer 5c409db, in one commit of its own; the commit after it
puts upstream's own changes in the DE10's `sys/` files back. The framework's DE25 files are unchanged.

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 44,067 ALMs, 342 M20K blocks. Games that started and showed the right picture: Metal Slug 6. It showed its title and its demo over HDMI. Maximum Speed reached its wheel setup screen; it was not tried further. Nothing else was checked on the board.
What is said below about a board that was not used was written before that. "Checks" has what else was run and what was not.

## Decisions

- **Based on upstream's HDMI build** (`AW_HDMI_ONLY`, `AW_NO_SHADOWMASK`, no `MISTER_DEBUG_NOHDMI`): the game always gives 480p, the scaler
  makes the picture. The board has no analogue output and the framework has no direct video.
- **What the DV1 build has and this one has not:** direct video (DV1), the analogue output, 480i and 240p at 15 kHz, 480p at 31 kHz for VGA,
  the "Scan rate" choice with its flicker filter, "HDMI deinterlace". Upstream's HDMI build leaves the same out. The gun, trackball and touch
  panel code is in both and is here.
- **The DE10 text does not change.** Core files get their DE25 text under `` `ifdef MISTER_DE25``; all else is in `de25/`, `tb/de25/` and the
  `Atomiswave_DE25` project. `tb/de25/aw_de10_same.sh` compares what the DE10 build sees with 9f85fb0 under every macro set. The DE10 build
  does get this framework's `sys/` files; no Quartus 17 build was made with them, and one is due before a DE10 release from this branch.
- **Upstream's MRAs must work unchanged.** The core is published alone; people use the author's HDMI zip. So `AtomiswaveHDMI` stays the name in
  `CONF_STR`, the released file is `AtomiswaveHDMI_<date>`, and the ROM indexes (1, 2, 4), the `address=` values, the header, DIP and status bits, the
  setname and the NVRAM's layout are the DE10's. Nothing found so far needs a change to an MRA. Checked against the 34 files in `mra/_DV1`; the HDMI
  zip's own files were not at hand (upstream's packer changes their `rbf` line alone).
- **All four CPU clocks are offered**, with upstream's warning in the menu. 73.6 MHz is the default, and the only one the fit is made for and signed off at,
  as upstream does. `de25/tools_aw/cpu_slack.tcl` reports the other three.
- **`ALLOW_POWER_UP_DONT_CARE` is not carried over**: a few registers start at a value other than 0.
- **No OCRAM mailbox** (`MISTER_OCRAM*`), about 1,100 ALMs: the core loads its ROM into DDR and has no `sd_*` slot.

## Known difference: 1 to 3 % slower than the DE10 in the heaviest scenes

A read from the DE25's memory takes about 19 clocks of 81 MHz where the DE10's takes about 14. In simulation the picture needs 1 to 3 % more clocks in
the heaviest scenes. This is accepted for a first version and to be improved later. It is a matter of speed alone: wrong timing or a missing function
is not covered by it.

## Clocks

| clock | upstream | here | error |
|---|---|---|---|
| machine, video, SDRAM controller | 81 MHz | 81.000000 | 0 ppm |
| SDRAM chip | 81 MHz, inverted | 81 MHz, 8000 ps late | 0 ppm |
| SH-4 | 810/11, 810/9, 810/8, 810/7 MHz | 73.636364, 90, 101.25, 115.714286 | 0 ppm |

Two integer PLLs, both on the board's 50 MHz; no core clock is on the video clock that the framework trims. The CPU's PLL sits at an IO96B site,
where `CLK_50M` can feed it. `rtl/cpu_clk.sv` keeps its sequencer; its gate is the framework's `de25_clkgate`. The two domains meet only
in `cpu_bridge.sv`'s FIFOs and are asynchronous, as upstream.

The SDRAM clock's 8000 ps is computed from the chip's sheet and another port's round trip. It was not swept on a board.

## Memory

| | DE10 | here |
|---|---|---|
| ROM image, main RAM, video RAM and its copy, lists | HPS DDR3 (`DDRAM`) | the fabric's LPDDR4 (`DDRAM2`), the same addresses |
| sound RAM | SDRAM module | SDRAM module |

Main writes the image into the HPS's DDR through `address=`, as on the DE10. When the header (index 1) has come, `de25/rtl/aw_rom_copy.sv` copies words
0x0800000 to 0x3020000 of the core's window, 336 MB, to the LPDDR4, and holds the machine meanwhile. By arithmetic that is about half a second at one word a clock,
more with the memories' latency; not measured on a board. It is the real engine, not a stub. It costs 190 ALUTs, 70 registers and 2 M20K, and the
framework's DDR read port behind it about 420 ALUTs, 350 registers and 11 M20K.

## Block RAM forms

- `M10K` marks are `M20K` ones. The Agilex 5's block is 512x40, 1024x20 or 2048x10, nothing deeper.
- `vram_snap.sv`'s marks (32,768 single bits, two sets) would take 32 blocks. `aw_a5_marks.sv` keeps 16 marks a word with a read-modify-write
  and forwarding, clock for clock the same: 8 blocks. The write's own read needs a second copy, so not the 4 the study named.
- Named `altsyncram` and `altdpram` are in `aw_a5_ram.sv`. An MLAB read without a clock is a named `altdpram` with `CONSTRAINED_DONT_CARE`: only then
  is the path from a write to a read in the next clock timed.
- Memories of up to 32 words that Quartus would put into blocks are MLABs: 28 blocks fewer.
- `ent`, `ent2` (`aw2d_core.sv`): bit 56 of an entry is always 0, as a record's beats come in pairs. 60 bits take 6 blocks, 61 take 7.
- `sh4_cache.sv`: the operand cache's tag with V and U in one block with byte enables; the snoop's tag with its V in another. Under simulation the separate
  memories run beside them and any difference stops the run.
- `aw2d_fbw.sv`, `aw2d_wcomb.sv`: row addresses and block masks, once 328 registers, are MLABs.

### Quad-port

An Agilex 5 M20K has a simple quad-port mode: two reads and two writes at four addresses, on one clock. It is 2048 x 10 only; the user guide's table gives no wider shape, and a
trial fit took two blocks for 1024 x 20. So it halves the copies of a memory with several reads if a word is 10 bits or so and the depth is over 512.

| memory | before | now | form |
|---|---|---|---|
| texture tags, 1,024 x 10, eight reads | 8 | 4 | `aw_a5_1w2r`, quad-port |
| the video memory copy's marks, two sets of 2,048 x 16, two reads | 8 | 4 | `aw_a5_marks` on `aw_a5_qp`, quad-port |
| palette, 1,024 x 32, four reads | 8 | 4 | `aw_a5_tdp2r`, true dual-port (1024 x 20 a port) |

The palette can be true dual-port because it is written between pictures only: `holly_pvr.sv` copies it while nothing is drawn, and a drawing waits for the copy. A write takes both ports,
and simulation stops if one comes with a pixel inside. Each port writes half of the words, because Quartus builds a dual-port with a port that never writes as two copies.

**What the design relies on:** a read gives the word written in any earlier clock; a write changes one word; a read port holds its word while its read enable is 0; all words are 0 at the start.
**What it does not rely on:** any value read in the clock its word is written. The guide (Embedded Memory User Guide: Agilex 5, 813901, 25.1.1, sections 1.1, 2.6, 3.3.1.2, 4.1.4.3) gives "don't care" on the
same port and new data on port A, old on port B between ports. Writes go in a clock late, and a read that meets one takes the word from a register.

`aw_quad_tb.sv` and `aw_ram_tb.sv` compare with the old arrays. The simulated block is **our own reading** of the guide: a colliding read gives the old word inverted. The same benches also passed, once, with
Altera's formal-verification model of the block from the Quartus installation (not in this repository) in its place, and it showed the planted fault at port B. At port A it gives new data where the guide
says don't care, so a fault there shows only with our model. No board has run this core; other DE25 ports use the mode with late writes.

## Logic

Each change is under `MISTER_DE25` and gives the DE10's result in the DE10's clock. `tb/de25/aw_math.sh` runs both texts side by side, with planted faults.

- **FIPR and FTRV** (`sh4_fvec.sv`). The chip's multipliers cut the Booth rows below column 16 of the 48-bit product. Upstream takes the exact product P
  from a DSP block and subtracts what is lost: E, eight rows' low bits, and N, a one for each negative row. That was six 16 to 20-bit adders
  a lane. But rows 0 to 7 sum to mul x rec modulo 2^16, and a negative row is short of its one, so **E + N and P are equal modulo 2^16**. The low 16
  bits of P - E - N are 0, and only H = (E + N) >> 16 is missing. Let T be the sum of the rows' columns 12 to 15, a number of 4,096s. What T leaves out
  is between 0 and 8 x 4,095 + 0x5555 = 54,605, less than 2^16. So E + N is the one number at or above T x 4,096, and less than 2^16 beyond it, that ends in P's low 16 bits:
  H = T >> 4, plus 1 if P[15:12] is below T[3:0]. The 28-bit product is P[47:20] plus the carry of P[19:12] + 128 + 16 x (corrections) - T.
- **MAC**: MAC.L's 65-bit saturating sum and the plain 64-bit one are one adder; MAC.W's signed and unsigned products are one 17x17 multiplier.
- **EX's adders** (`int_pipe.sv`). ADD, SUB, NEG, DT and the forms with T were seven chains with a choice behind them: one now, with its operands and carry
  in chosen before it. DIV1's two are one, as T is only the low bit of the shifted value. The four magnitude compares are one subtraction with exchanged operands.
- **The sound CPU's ALU** (`aica_arm.sv`): one adder with a chosen carry in, not four.
- **The SDRAM's output word** (`aica_sdram.sv`) loads every clock, not on a write alone. The pad's cell has one enable for the data and its OE; with
  two the fitter found no legal placement (24403). Nobody drives the word out when it is not a write.

## Size

Quartus Prime Pro 26.3. The M20K column is counted from the synthesis's RAM table by shape; the ALMs are its estimate.

| step | ALMs | M20K | DSP |
|---|---|---|---|
| converted, default mode | 46,246 | 392 | 111 |
| `OPTIMIZATION_MODE "AGGRESSIVE AREA"`, `OPTIMIZATION_TECHNIQUE AREA` | 44,901 | 392 | 111 |
| shallow memories in MLABs, 60-bit entries, merged tags, the two register files above | 43,861 | 360 | 111 |
| the frame buffer writer's and the sound DSP's small memories | 43,919 | 354 | 111 |
| the arithmetic under "Logic" | 43,909 | 354 | 110 |
| the same, fitted (first fit; the PLL's lock failed timing) | 44,035 | 354 | 110 (80 after packing) |
| with the lock and `rdir_q` below, fitted | 44,133 | 354 | 110 (80 after packing) |
| **with "Quad-port" above, fitted** | **44,067** | **342** | **110 (80 after packing)** |

The estimate is a poor guide to small steps. The arithmetic took 1,124 of 69,755 ALUTs and 330 registers away, and it moved by
10 ALMs; three different netlists gave exactly 43,909. Only a fit shows such a step.
The fit before "Quad-port" places 45,870 ALMs, 1,963 of them only for lack of density, in all 4,680 LABs, the one after 45,786 in 4,672: the chip is full, and an addition of a few hundred ALMs may not fit.

Fitted ALMs by part (first fit): `emu` 32,739 (SH-4 10,176, of it FIPR/FTRV 1,004 and fast FDIV 409; Holly 12,076; AICA 4,663; arbiter 686; L2 458; copy engine 75), the shell the rest:
`ascal` 1,982, LPDDR4 1,567, DDR 1,144, the video clock and its trim 2,543.

The chip has 46,800 ALMs, 358 M20K and 188 DSP. One memory is still registers after synthesis: `ascal`'s `pal1_mem`, a framework file (asynchronous read, no palette in this core).
Three more were (`aw2d_wcomb`'s `emask`, `aw2d_fbw`'s `am`, `int_pipe`'s `rdir_q`): MLABs now, the last after the first fit.

## Timing

One fit, seed 1, worst of all operating conditions (`de25/tools_aw/cpu_slack.tcl`):

| clock | setup | hold |
|---|---|---|
| 81 MHz, machine | +3.123 ns | +0.015 ns |
| 73.6 MHz, CPU, the default | +2.464 ns | +0.034 ns |
| 90 MHz, CPU | -0.006 ns | +0.034 ns |
| 101.25 MHz, CPU | -1.241 ns | +0.034 ns |
| 115.7 MHz, CPU | -2.476 ns | +0.034 ns |

With the quad-port memories, one fit, seed 1: 81 MHz +3.060 / +0.027 ns, 73.6 MHz +1.643 / +0.028 ns.
The fit is not asked to meet the last three; the menu's warning covers them. In the first fit 90 MHz had +0.147 ns.
The first fit failed on the machine PLL's lock alone (-3.8 ns, 164 paths): raw, it went into the reset counters. It has two flip-flops now.
`build.sh` cannot show the shell's stage 1 good at 100 MHz (-0.121 ns, `ddr_guard`, a framework path): measure a board's BF23 clock before running this image on it.



## Left for the owner to decide

Not done: each loses a function or speed.

| what | saves | loses |
|---|---|---|
| the slow FDIV | about 313 ALMs (upstream's figure for the DE10; the fast one is 409 here) | 0.25 to 2.1 % CPU clocks |
| no instruction pairs | 230 to 315 ALMs (upstream's figure for the DE10) | CPU speed; not advised |
| `MISTER_DE25_SI5332` off | 1,300 to 1,650 ALMs (its parts in the fit; not built without) | the picture's low latency mode (`vsync_adjust=2`) |
| `MISTER_DISABLE_DOWNSCALE` | about 450 ALUTs (the study's figure, not built) | the scaler's downscaling |

A tight core may also drop the link's older SPI parts (`MISTER_DISABLE_SPI_*`, `docs/OCRAM_MAILBOX.md`) where a working LW or OCRAM path carries the function.
Not done: this core fits, and Main does not act on the "link part removed" flags yet, so a failed path would leave no pads or menu, and no message.

## Framework requests

- A DDR read port with a shallow queue, or one in MLABs, for a core that only copies its ROM: 11 M20K are taken by a port used for one second.
- A switch for `ascal`'s unread palette memory (`pal1_mem`), which becomes registers. Upstream's own options for `ascal` and the shadow mask are worth no more than
  2 M20K together here, measured; not needed.

## Corrections to the study before the port

- Its list of declarations used before they are made (T5) was short; `Error 17440` from `default_nettype none` files was not in it.
- The marks take 8 blocks, not 4.
- The live trim of the video clock (`Si5332`) is about 4,000 ALUTs with its sequencer, not a small part of the shell.

## Licences

The core is GPL-3.0-or-later. `rtl/sh4` comes from HS3 (BSD-2-Clause, `rtl/sh4/LICENSE.HS3`, to be shipped). `sh4_fvec.sv` follows skmp's MIT model and `aica_dsp.sv` skmp's
caique-rtl (MIT). Both files carry the notice.

## What NAOMI adds

33 shared files differ, mostly in width. By the study's count of arrays NAOMI wants 17 M20K more than this core (16 MB of video memory, a marks set twice as large). On the DE10 it is 500 to 700 ALMs larger.
It needs `naomi_cart`, `m2crypt`, `naomi_mie`, `naomi_maple`, `x76f100` and `pic_log`, and drops `aw_cart`, `holly_maple`, the guns, touch and trackball. The changes to shared files carry over.

## Checks

Run, all in simulation:

- `tb/de25/aw_de10_same.sh`: what the DE10 build sees is 9f85fb0's text.
- `tb/de25/aw_ram.sh`: each reshaped memory beside a model of the old, with planted faults.
- `tb/de25/aw_math.sh`: each reduced piece of arithmetic beside the old text, with planted faults.
- Upstream's benches on both texts, the same logs: the CPU core, divider, FPU, caches, bus, DMA, Holly, the list builder, scan-out, the sound chip, its memory and DSP, the sound SDRAM, NVRAM and cartridge.
  The FPU bench and cache bench compare FIPR and FTRV with skmp's header, which is not in the repository. A stand-in was used, and the one check that depends on it fails in both texts alike.

Not run: a board; a sweep of the SDRAM clock's phase; a game; a DE10 build in Quartus 17; `tb/de25`'s benches need Verilator 5.

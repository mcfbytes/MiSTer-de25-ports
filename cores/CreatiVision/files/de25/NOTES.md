# CreatiVision on the DE25-Nano: port notes

Status: **ported, built (d82093f: 15,641 ALMs, setup slack +0.228 ns), starts on a board.** Verilator, slang, yosys and GHDL have read the whole design, and three
benches have run, one of them on the whole console ("Checks"). The other claims come from reading the source or from arithmetic, and the estimates say so.

Upstream base: `6d1b2ff`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged.
The revision is `CreatiVision_DE25`.

## What is different from the DE10-Nano

| Feature | Here |
|---|---|
| Both machines, both regions, all cartridge sizes, sound, keyboard, joysticks, BASIC listings, HQ2x, crop, scaling | kept |
| Tape input | through the board's ADC ("Tape input"). Upstream calls it unfinished |
| Port A's bus keeper | a register in place of a combinational loop ("Port A") |
| The VDP's line counter | loaded by the clock in a reset, not asynchronously ("VHDL") |
| Analog video, user port | the board has neither. The core uses no user port, and no menu line goes |

### Tape input

Upstream's `ltc2308_tape` on the framework's `sys/ltc2308.sv`, which reads the board's TLA2518 (`docs/DE25-ADC.md`): the macro `CV_TAPE_ADC`. The signal goes to the
PIA's CA1 with the Laser's input matrix, and to bit 7 of port A in the CreatiVision's. Elaborated and linted, not tried with a tape: step 8 of the board test plan.

## Clocks

| Clock | Use | Wanted | Here | Error |
|---|---|---|---|---|
| `clk_sys` | everything: console, video, RAMs, `hps_io` | 42.954545 MHz | 42.95454545 MHz | +0.011 ppm of upstream's figure, 0 of 945/22 MHz |

- 50 MHz x 189 / 4 / 55, VCO 2362.5 MHz (`de25/tools/pll-search.py`). `de25/core_mhz` holds it. After the first `--ipgen-only`, check that
  the IP reached this value: the next set of counters is 75 ppm off.
- One PLL, on BF23's 50 MHz, at the Template's site. No cascade, no second PLL, no phase. The trimmable V16 input drives the HDMI pixel clock only.
- **PAL changes the VDP's line count, not a clock.** 342 x 262 lines give 59.923 Hz and 342 x 313 give 50.159 Hz, as on the DE10-Nano.
- The VDP runs at 1/4 (10.739 MHz), a pixel is 1/8 (5.369 MHz), and the 6502's enable comes from an accumulator, 2328 / 25000: one in 21 or 22 clocks,
  1.99996 MHz. All are integer arithmetic on `clk_sys`, so they are the same on both boards.
- SDC: `CreatiVision.sdc` only derives clocks and uncertainty; `de25/sdc_disposition` drops it. No path needs an exception so far: a clock is
  23.28 ns, and nearly every register waits for an enable that comes once in 4 to 22 clocks.
- **Reset.** `RESET` is made on the link's clock. It passes the framework's `de25_rst_sync`: on at once, off on the third edge of
  `clk_sys` after it falls. So the CPU and the VDP leave it together, and never while the PLL's clock is still stopped.

## Memories

SDRAM and DDR: **not used**, so there is no controller, no phase to sweep and no latency question. The SDRAM pins get an idle level
(clock and CKE low, commands high), because the shell inverts `SDRAM_nCS` for the second chip and `'Z` would not give it one.

| Block RAM | Shape | M20K, estimated |
|---|---|---|
| BIOS | 16K x 8 | 8 |
| Cartridge, or the Laser's extra RAM | 32K x 8 | 16 |
| Zero page RAM | 4K x 8 | 2 |
| Video RAM | 16K x 8 | 8 |

All four are `spram` on `clk_sys`, now the framework's `ram_a5.vhd` with the same generics and ports. One thing differs: what a port reads in the
clock it writes is the new data on the DE10 and open here. Nobody uses that value. `tb/de25/cv_lock.sh` puts a random byte there and no output of the
console changes. The byte may stay open for 12 more clocks unseen; at 16 the video RAM or the bus shows it. By reading:

- **Video RAM.** `vram_we_o` is on only while the VDP's slot is the CPU's and a write waits (vdp18_cpuio.vhd, `wback_ctrl`). It ends on the edge that
  ends the slot. Data is taken at the end of a slot, 16 clocks after it began, and a read and a write for the CPU never wait together:
  `sched_rdvram_s` clears the write, `wrbuf_cpu_s` the read.
- **Zero page RAM and the Laser's RAM.** While the 6502 writes, `data_bus` is `cpu_dout` (rtl/cr_top.sv, the bus). The next address has at least 20 clocks before the CPU looks.
- **BIOS and cartridge.** Written in a download, which holds the console in reset.

A cartridge byte is there 2 clocks after the CPU's address (`rom1_pre`, `rom2_pre` are registers, then the RAM), of 21.

## Host links

| Traffic | Path |
|---|---|
| BIOS, cartridge (up to 32 KB) and BASIC listings | the serial link |
| Pads | `MISTER_LW_PAD` |
| OSD rows | `MISTER_OCRAM_OSD` |
| Keyboard, status | the serial link |

**Why not `MISTER_OCRAM_FIO`.** For a listing, the core holds `ioctl_wait` about 100 ms for each character and 200 ms for a shifted one: two or four key steps of
2,155,454 clocks (rtl/keyboard.sv, `text_writer`). A listing of 4 KB takes 7 to 14 minutes. In the mailbox a waiting word has no timeout, and its frame
holds the OSD ring too (docs/OCRAM_MAILBOX.md, "The download tier as built"). On the serial link the host waits as it does on the DE10-Nano, and 32 KB need no
faster path. If the tier is wanted later, set `MISTER_OCRAM_FIO_GAP=5`: the wait rises one clock after `ioctl_wr`, and the limit is GAP - 3.

`MISTER_LW_EVT` is out because the core sends the host nothing. The DE10 project sets no macro, so there is none to carry over.

## Quartus Prime Pro

| Trap | Where | What was done |
|---|---|---|
| Used before declaration | `cart_download`, `bootrom_download`, `text_download`, `ioctl_wait`, `kb_matrix`, `pia_ca2`, `pa_out`, `en216p` in CreatiVision.sv; `ddra`, `ddrb` in pia6520.v | declared first, or the use moved down |
| Combinational loop | rtl/cr_top.sv, port A | a register |
| Nets nobody drives or reads | `clock_locked`, `video`, `audio_dout`, `phi_div`, jt89's `update` and `last_out` | left out: the build stops on any net without a driver (Warning 16788) |
| A file-scope `enum` that declares a variable | rtl/keyboard.sv | `typedef`: the names only |
| `"\%"`, an escape the language does not define | rtl/keyboard.sv | `"%"` |
| Unequal widths on VHDL ports | RAM addresses, `1` on `enable`, `cs`, `Rdy` and others | exact widths. The 6502's 24-bit `A` still meets a 16-bit net: the NES port has the same, and unsized constants on the same entity |
| A Verilog net on a VHDL `integer` | `is_pal_g`, rtl/cr_top.sv | 32 bits. **Not shown by an earlier port**, nor by ColecoVision, which sets it from VHDL. See "In the first build" |
| Outputs without a type, set in an `always_comb` | `l74ls139`, rtl/cr_top.sv | `output logic`: without it they are nets, and Verilator and slang both refuse the text |
| Two drivers | `ADC_BUS` | one: `'Z`, or the tape reader with `CV_TAPE_ADC` |

The rest of the source was read for the other known traps: no integer that can be negative meets a `NATURAL`, no `std_logic` generic is set from
Verilog, no `case` lacks a value, no `and` or `or` has unequal widths, no initial value stands in an `always` block. Of the 6502, `T65_ALU` and
`T65_Pack` are the text the NES core builds on this board. `T65` and `T65_MCode` are not: NES's have savestates and synchronous resets where these have asynchronous ones (all to
constants, which an Agilex register can do), a switch for BCD, a cycle counter that does not overflow and another KIL. This variant has not been shown on Quartus Prime Pro;
Atari7800 and Gamate have the same text of both files.

### Port A

A pin that the PIA lets go keeps its last level. Upstream says so with `pa_out` feeding itself, eight latches made of logic. Now `pa_keep` takes `pa_mask` on every
clock and holds a released pin. The result is the same on every clock: a direction bit and its data bit are written by different accesses (pia6520.v, "PORTA" and
"DDRA"), so when a pin is let go, `pa_keep` already has the level it was driven to. The exception is a reset, which clears both on one edge. There the DE10's
latch may settle either way and the register keeps the old level, until the BIOS sets the port up. `tb/de25/cv_porta.sh` compares
the two on the real PIA: no difference in 420,000 clocks with 976 released pins, and two planted faults are found.

### VHDL

VHDL has no `` `ifdef ``, so two files have copies in `de25/rtl/`, held to upstream's text by `tb/de25/cv_vhdl.py`:

- `vdp18_core_a5.vhd`: `: entity work.` at the eight instances, where upstream has `: work.`, which the language does not allow.
- `vdp18_hor_vert_a5.vhd`: upstream loads the line counter in an asynchronous reset with -40 or -65, by region. An Agilex register has only an asynchronous
  clear. The copy loads it on the clock while the reset is on. A reset lasts at least one edge, so both start to count from the same line on the same edge.
  `tb/de25/cv_vdp.sh` compares every output of the real files (resets of 1, 2 and 1000 clocks, both regions, a change of region): no difference
  in 12 million clocks, and two planted faults are found.

`rtl/sn76489/mixer/`, `rtl/bram.vhd` and `rtl/pll*` are not in the build.

## The DE10-Nano side

- **`emu`'s port list** is upstream's own (`HPS_BUS [48:0]`, no `LFB_*`). Under the macro the core includes `sys/emu_ports.vh`. Without it the text is
  upstream's, but this branch's `sys/` expects the framework's ports. **So a DE10-Nano image must be built from upstream's repository, not from this branch.** The
  other choice is the include on both boards, as newer cores have it; that is one deliberate change to the DE10 text, for the owner to decide.
- **`files.qip`** named `rtl/T65/t65.qip`, and the folder is `rtl/t65`. That works on Windows only, and `port-check.py` reads the file. One word was changed.

## Size, estimated

No fit report of the DE10 build was found.

| | Core | With the shell | Of |
|---|---|---|---|
| ALMs | 2,500-4,500, with the video mixer and HQ2x | 14,200-17,700 (30-38 %) | 46,800 |
| M20K | 34, and 5-10 in the video path | 85-105 (24-29 %) | 358 |
| DSP | 0-5 | 35-40 | 188 |
| IOPLL | 1 | 4 | 11 |

The shell alone takes 11,700 to 13,200 ALMs. A first fit with fewer than 14,000 ALMs, or without the four RAMs, the 6502 and the VDP in the hierarchy, means that something was swept away.

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration with the tape input on and with planted faults, the console in lockstep in seven settings, the VDP counter, port A, the text and static checks.

| Check | Result |
|---|---|
| `de25/tools/port-check.py --pre CreatiVision_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict` | passed with Altera's baseline in place; 29 listed notes, none in the core. Without it: `--allow-missing`, passed too |
| `tb/de25/static.sh` | passed, 12,632 checks with the baseline, 10,712 without |
| `tb/de25/cv_de10_same.py` | passed: the six Verilog files give upstream's tokens under every macro set; an unguarded edit planted in one was found |
| `tb/de25/cv_vhdl.py` | passed: both copies are upstream's text and the listed edits |
| Nets used before their declaration, by script | none in the core |
| Every output of `emu` driven, by script | yes |
| The framework's files against its commit | the same blobs and modes, all but the two the core owns (`de25/files_de25.qip`, `de25/sdc_disposition`) |
| `tb/de25/cv_elab.sh` | passed: `de25_top` elaborates with this project's macros; 8 of 8 planted faults reported |
| `tb/de25/cv_vdp.sh` | passed, 12,088,640 clocks compared; 2 of 2 planted faults found; the VDP with both copies elaborates |
| `tb/de25/cv_porta.sh` | passed, 420,000 clocks; 2 of 2 planted faults found |
| `tb/de25/cv_lock.sh` | passed: the whole console (`rtl/cr_top.sv`), DE10 text beside DE25 text, seven settings of 20 million clocks, every output equal; 3 of 3 planted faults found |
| A simulation of `emu` with the framework, of a listing being typed, Quartus, any board | **not run** |

### The scripts

- `cv_de10_same.py` evaluates the `` `ifdef `` lines itself, with `MISTER_DE25` undefined, under no macro, each macro the text tests, all of them, and all but each. It compares
  macros and `` `include `` lines as they are written. The framework's own `de10_same.sh` compares the framework's files with a commit this repository does not have.
- `cv_elab.sh` reads the macros and file lists of the project, turns the VHDL into netlists with GHDL and lets Verilator elaborate `de25_top` with `-Wall`. In the core it fails on
  an undriven or multiply driven net, a latch, a loop, an implicit net, an incomplete case, an open input, and a value or an output that is cut. In the 6502 and the VDP it judges GHDL's netlists the same
  way. It then lets slang look for nets used above their declaration and yosys for the drivers of every bit of `emu`, which Verilator does not report. Last it plants eight faults.
- `cv_lock.sh` runs three made-up 6502 programs (`cv_lock_rom.py`, no vendor code) on both texts and compares a hash of every output of the console each 4096 clocks: picture, sound, ports,
  cartridge bus. It covers both VHDL copies, the port A register, the sound chip, the RAMs, resets, NMI, both regions, the border, no cartridge and cartridges of 6, 8, 10 and 18 KB. The first clock of a reset is left out, where the line
  counters differ by design. Both sides use GHDL's netlist of `vdp18_core_a5.vhd`, since GHDL refuses upstream's `: work.`; the line counter is upstream's on the DE10 side. The
  keyboard, the BASIC writer and the video chain are not in it.
- `cv_elab.allow` holds the exceptions, one file and one name each with a reason; an unused one fails. Those in the core are the inputs of `hps_io` that a core without disks, rumble or uploads leaves open, two
  inputs nothing reads (`key_mask`, `laser`), tests of a vector for "not 0", unused high bits, and state 7 of the BASIC writer, which nothing sets. The rest is `sys/` text that every port has.
- GHDL needs `-fexplicit` for T65_MCode.vhd, which uses `numeric_std` and `std_logic_unsigned` together. NES's file has the same lines and builds on this board.
- GHDL notes that the high halves of `ABC`, `X` and `Y` in T65.vhd have no driver. The Mode 00 this core uses does not read them; upstream's text, and NES's.
- The simulations need GHDL 4 or later, Verilator 5, yosys with slang and Icarus 12 on `PATH`.

## Owed before the first build

No check. `de25/baseline` is not in the repository: `de25/tools/fetch-baseline.sh` fetches it before the build.

There is no SDRAM bench: the core has no SDRAM controller.

## In the first build

- Accept no Warning 16788, 16746 or 16749 in the core, no latch and no combinational loop.
- The four RAMs are there with their sizes, and the PLL reads 42.954545 MHz.
- `is_pal_g`: the line counter's first and last line must still depend on `status[7]` (-40 and 221, -65 and 247). On the board PAL must give 313 lines, 50.16 Hz.
- `<rev>.powerup.txt` lists nothing of the core.

## Risks

1. **A long `ioctl_wait`.** How the host behaves on this board while a listing holds the link for minutes is not known. Sign: Main stops, or the listing ends early. Try a short listing first.
2. **The VDP's VHDL style** (ascending ports to Verilog, booleans and enumerations between units) has not been shown on Quartus Prime Pro. ColecoVision has the same VDP family, so either core's first build tells for both, except for `is_pal_g`, which only this core sets from Verilog.
3. A keyboard state of 512 bits with a write by index and wide key masks may take more logic than estimated. There is plenty of room.

4. **Tape input** through the board's ADC was only elaborated ("Tape input").

## Framework requests

Nothing beyond the fixes already planned (numbers of the framework audit of 2026-12-24):

| Fix | What it means here |
|---|---|
| C22, the ADC | done in dddef12; tape input uses it |
| C8, `vsync_adjust=2` tears | PAL, 50.159 Hz, is 3,180 ppm above a 50 Hz mode and outside the trim's 2,000 ppm: it never locks. NTSC, 59.923 Hz, is 1,280 ppm below 60 Hz: inside, but slow to settle |
| C10, C11, a refused mode and the picture settings | as in every core with a picture |
| C23, the board's eight LEDs are inverted | the core drives LED_USER and LED_DISK: read them inverted until then |

C7, C14 and C21 do not apply (no `arcade_video`, `video_cleaner`, `screen_rotate` or `sd_card`), nor C9 (below 60 Hz), C12 and C15 (no sector slot), C13 (no DDR), C20 (no clock of its own) and C24 (no serial port).

## Upstream's, for the record

Nobody was contacted. The behaviour is the same here, except for the first one.

- `files.qip` names the T65 folder in the wrong case.
- **The Laser's extra RAM is never switched on.** `rtl/cr_top.sv` turns it on when `rom_size + 1` is 0, so for a size of 0xFFFF. Without a cartridge, and after Remove Cart, the size is 0. Only a 64 KB file gets there. "Extra RAM" in the menu has no effect.
  If it were on, with the Laser 2001 or "Mirrored 4k" chosen, `laser_ram_cs` would be 1 at every address and hide the BIOS: `~sys_ram_cs` is true everywhere there (cv_lock.sh, setting 7).
- **Remove Cart** clears the size, not the contents, so the CPU still reads the old cartridge at 0x8000.
- "ZeroPage RAM: 1k" is 4 KB: both arms of the address give the same 12 bits. `[9:0]` was probably meant.
- In PAL `vblank_q` is never set (`vdp18_hor_vert.vhd`), so with Border on there is no vertical blanking.
- `text_writer` starts on any download, not only on a listing. The cartridge's reset clears the wait while the writer still types, so a listing that starts within 0.2 s of a cartridge loses every character sent until the writer is idle again. A short one can be lost whole.
- A reset during a listing drops `ioctl_wait`, and part of the listing is lost.
- A line feed is typed with Shift held. `ADC_BUS` has two drivers.

## Board test plan

1. The CreatiVision BIOS: colours, sound, both joysticks, Start and Select. Red and blue must not be exchanged, nor a picture mirrored (Risks, 2).
2. Cartridges of 4, 6, 8, 10, 12, 16 and 18 KB, a small one after a large one: Crazy Chicky, Sonic Invader, Police Jump, Locomotive, Tennis and others of the 18 released. Play one for ten minutes.
3. The Laser 2001 BIOS: BASIC starts, every key types its character, both input matrices.
4. A `.bas` file of three lines, then one of 1 KB. Watch the pads and the OSD meanwhile. Then an OSD reset in the middle: the core must come back.
5. NTSC and PAL: 59.92 and 50.16 frames a second at the HDMI output; Border on and off; vertical crop at 1080p; HQ2x. `vsync_adjust=2` only after fix C8, and not PAL on an exact 50 Hz mode: tearing before that is the framework's, not this core's.
6. `boot0.rom` alone, then with `boot1.rom`: Main before v0.7.8 dropped the first when both exist.
7. Load the core and the Menu in turn 20 times: it must start every time.
8. Play a CreatiVision BASIC tape into the ADC input. Port A bit 7 must follow the tape, and with the Laser's input matrix CA1. Then a
   tape load from BASIC, beside a DE10-Nano: upstream calls loading unfinished, so the same result is the target.

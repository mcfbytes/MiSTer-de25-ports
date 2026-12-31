# Robotron on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 19,122 ALMs, 261 M20K blocks. Games that started and showed the right picture: Alien Arena (Stargate upgrade), Blaster, Bubbles, Joust, Playball (Prototype), Robotron 2084, Sinistar, Splat!, Stargate. Blaster shows a text about factory settings at first; to be looked at again. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `a83916f`, upstream's `MiSTer-devel/Arcade-Robotron_MiSTer`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `Robotron_DE25`; the DE10 project is `Arcade-Robotron.qsf`.

## Games

The MRA byte at index 1 selects the machine (`Arcade-Robotron.sv`, `williams_soc.vhd`):

| Byte | Game | Differences |
|---|---|---|
| 0 | Robotron 2084 | |
| 1 | Joust | |
| 2 | Splat! | the second blitter (SC2) |
| 3 | Bubbles | |
| 4 | Stargate | |
| 5 | Alien Arena | a Stargate upgrade |
| 6 | Sinistar | vertical (turned), analog stick, RAM at D000, speech |
| 7 | Playball (prototype) | vertical (turned), score saving |
| 8 | Blaster (conversion kit) | banked ROM, SC2, its own control inputs |
| 9 | Blaster | as 8, with the second sound board (stereo) |

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17
build and a DE10 board check.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` `clk_vid` | `CLK_VIDEO` | 48 MHz | 48 MHz | 0 ppm |
| `outclk_1` `clk_sys` | the machine, `hps_io`, downloads | 12 MHz | 12 MHz | 0 ppm |

One IOPLL on the board's 50 MHz (BF23), never the trimmable V16. The CPU board's E and Q are data, and the sound CPU has clock enables.
`not clk_sys` clocks the 6809, the ROMs and the RAM, as on the DE10. The one made clock of the DE10, `negedge NMISample2` in
`rtl/mc6809is.v`, is an enable on `clk` here ("The NMI latch"). No SDC file of the core's own.

## SDRAM

Not used, on the DE10 too. `SDRAM_CKE` is low and no command is ever given, so there is no timing to check.

## DDR

The rotated picture only (`screen_rotate`, writes; nothing reads): a 6 MHz dot, 296 a line, 42 ns a write with HQ2x.
`tb/de25/robotron_rotate.sh`: the plain port loses a quarter of the words with HQ2x, the fast one (`MISTER_DE25_DDRAM_LL`) none, up to
41 ns a write. `de25/sdc_messages.allow` accepts the two messages for the read queues that synthesis removes. No read with a deadline.

## RAMs

Agilex 5 has no RAM with two write ports on two clocks. `de25/rtl/robotron_ram_a5.vhd` replaces `rtl/dpram.vhd`:

| RAM | Form | Behaviour against the DE10 |
|---|---|---|
| ROMs (128K, 64K, 32K x 8), sound (4K x 8, two) and speech (16K x 8) ROMs, the two video PROMs, the blitter's two remap tables | `robotron_sdp_a5`: one writer, one reader | same (`tb/de25/robotron_ram.sh`) |
| CMOS RAM (1K x 8), written by the CPU board (`not clk_sys`) and by the host (`clk_sys`) | `robotron_cmos_a5`: two copies, all writes on `not clk_sys` | a host write lands at the next such edge on which the CPU board does not write: half a period (42 ns) later when it is free |

A CPU read of a CMOS cell in the very period the host writes it may differ; on the DE10 the same read races across the two ports
(`no_rw_check`). The host writes only during the ROM download (CPU in reset) and when Main sends the score file.

M20K (EST): ROMs about 120, video RAM (two of 64K x 4) 32, CMOS 2, scandoubler and HQ2x about 6: about 160 for the core.

## The NMI latch

`NMILatched` in `mc6809is.v` has an asynchronous set and a clock that is a register (`NMISample2`), and no start value. This machine ties
NMI off (`mpu_nmi` is never set), so the clock never falls and the latch keeps whatever it starts with; 0 would mean a pending NMI. The DE10
project sets `ALLOW_POWER_UP_DONT_CARE ON`, so Quartus 17 is free to hold it at 1, which is what the working DE10 core implies (**inferred,
not read from a netlist**). This board's build does not allow that freedom, so under `MISTER_DE25` the latch starts at 1.

## Copies and edits

VHDL has no `` `ifdef ``, so `tb/de25/robotron_copies.py` makes seven copies from upstream's files and checks them; do not edit them.

| Copy in `de25/rtl/` | Change |
|---|---|
| `williams_soc_a5.vhd`, `williams_cpu_a5.vhd`, `sc1_a5.vhd`, `williams_ram_a5.vhd`, `williams_rom_a5.vhd` | the RAM forms; a signal for each expression in a port map (VHDL-93 allows none); in the SOC, the CPU's port is spelled `DOut` as the Verilog module has it |
| `williams_sound_board_a5.vhd` | two expressions in port maps |
| `hc55564_a5.vhd` | a type conversion is not sliced; its value goes into a variable first |

Edited in place, under `MISTER_DE25` only: `Arcade-Robotron.sv` (the framework's port list, names declared before their first use,
`SYS_LW_CAPS`, the idle SDRAM pins, `ioctl_wait` tied to 0, which upstream leaves open) and `rtl/mc6809is.v` (the NMI latch).
`tb/de25/robotron_de10_same.sh` shows that the DE10 text outside `sys/` is upstream's.

No menu entry goes: none drives only analog video.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads with both sticks |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD; downloads |
| `MISTER_FB` | the DE10's: the rotated picture |
| `MISTER_DE25_DDRAM_LL` | the fast DDR port ("DDR") |

Not set: `MISTER_LW_EVT` (no host uses it), sector slots (no disks), `MISTER_DE25_DDRAM2`.

## ROM indices

| Index | Content | Length |
|---|---|---|
| 1 | the game's number (above) | 1 byte |
| 0 | `00000-08FFF` banked program, `09000-0BFFF` fixed program (D000-FFFF), `0C000` sound ROM, `0D000` CMOS defaults (1K), `0D400` and `0D600` the video PROMs, then `0E000` speech, `12000` blitter tables, `20000-4FFFF` Blaster's banks | `Robotron 2084.mra`: 55,296 bytes by its parts (`00000-0D7FF`). The other games' longer sets were not checked against real ROM files |
| 4 | score file (CMOS RAM), loaded and read back | 1024 bytes (`<nvram index="4" size="1024">`; Playball's `<nvram>` is empty) |
| 254 | DIP switches | up to 8 bytes |

## Size (EST)

About 5,000 to 7,000 ALMs for the core and 17,000 to 20,000 with the framework, of 46,800; about 220 M20K of 358 with the framework.
The IIR and speech filters use DSP blocks (count not estimated).

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Robotron_DE25`, `lint-a5.sh --strict`, `tb/de25/static.sh` | passed |
| `tb/de25/robotron_de10_same.sh`, `python3 -I tb/de25/robotron_copies.py` | passed |
| `tb/de25/robotron_top.sh`, and `F` | `de25_top` elaborates with the project's files and macros; no late, undriven or doubly driven net in `emu`. 4 planted faults: 3 found in the run of all four; the fourth was found when run again alone, after the VHDL helper stopped matching its own folder's name |
| `tb/de25/robotron_ram.sh` | passed; 5 planted faults found |
| `tb/de25/robotron_emu.sh` | passed for bytes 0, 2, 4, 6, 7, 9: `emu` beside upstream's through the real `hps_io`: download, score file in and out, pads, OSD pause, picture, sync, sound, the 6809's bus, the sound board's address, DDR writes. Made-up ROMs |
| `tb/de25/robotron_emu.sh faults` | 5 planted faults, each found (run in parts: 1 and 3, 4 and 5, then 2) |
| `tb/de25/robotron_rotate.sh` | passed; 3 planted faults found |
| bytes 1, 3, 5, 8 in simulation | **not run** (same hardware paths as 0, 4 and 9) |
| `de25_top` in simulation with this core | **not run**: elaborated only |
| The DE10 project with the new `sys/`: Quartus 17, a DE10 board | **not run** |
| Quartus, a board, a real game | **not run** |

In `robotron_emu.sh`, upstream's side is not quite upstream's text: its `dpram.vhd` is `tb/de25/robotron_dpram_ref.vhd` (the same two
ports), the NMI latch starts at 1, the CPU's port name is spelled alike, and `hc55564.vhd` has the same edit as the copy (GHDL refuses the
slice). Both sides give `std_match` a `std_logic_vector`, because GHDL has no synthesis for the `unsigned` form.

In `robotron_top.sh`, `yosys` reports latches for locals of `mc6809is.v`'s functions when it keeps the hierarchy (none without), and
Verilator cannot order three of its combinational blocks (`yosys check` finds no loop). Both are upstream's text.

## Risks and the first board test

1. The VHDL mixes `std_logic_arith`, `std_logic_unsigned` and `numeric_std`; Quartus Prime Pro's reading of it has not been seen.
2. Paths between `clk_sys` and `not clk_sys` are half a period (42 ns).
3. Quartus Prime Pro's report must show the ROMs and the video RAM in M20K, and no latch of its own in the CPU.
4. M20K (about 220 of 358) is the largest use.

Test: Robotron, Joust, Stargate and Splat! (blitter pictures whole, controls, sound); Sinistar (turned picture, stick, speech, "Orientation:
Horz", HQ2x); Blaster with stereo sound; a high score saved and there again after a reload; the CMOS settings screen keeps a change.
The same scenes beside a DE10-Nano.

## Upstream's own faults, kept as they are

- `ioctl_wait` has no driver (tied to 0 here).
- The NMI latch above.

## Licences

Counted by reading the files that the DE25 build lists from the core (a copy in `de25/rtl/` has its original's).

| Licence stated in the file | Files |
|---|---|
| GPL-2.0-or-later | `Arcade-Robotron.sv` |
| GPL-3.0-or-later | `rtl/nvram.v`, `rtl/pause.v`, `rtl/sc1.vhd`, `rtl/williams_cpu.vhd`, `rtl/williams_soc.vhd` |
| BSD-3-Clause | `rtl/hc55564.vhd` |
| MIT | `rtl/iir_1st_order.v` |
| "GNU public license", no version | `rtl/cpu68.vhd`, `rtl/pia6821.vhd` |
| "Educational use only", "Do not redistribute synthetized file with roms" | `rtl/williams_sound_board.vhd` |
| copyright named, no licence in the file; BSD in the author's project, see below | `rtl/mc6809is.v` (Greg Miller) |
| copyright named, **no licence stated** | `rtl/gen_ram.vhd` (Peter Wendrich); `rtl/dpram.vhd`, by the same author, is not in the DE25 build |
| **none stated** | `rtl/CEGen.vhd`, `rtl/williams_audio.vhd`, `rtl/williams_ram.vhd`, `rtl/williams_rom.vhd` |

`rtl/mc6809is.v` is Greg Miller's MC6809 (copyright 2016; https://github.com/cavnex/mc6809). The file names no licence; the author's project offers it under the standard BSD licence
(`documentation/LICENSE.md` there). The notice has to go with the source and with the binaries: `LICENSES/mc6809-BSD.txt` in [MiSTer-de25-ports](https://github.com/mcfbytes/MiSTer-de25-ports) and `NOTICE-mc6809.txt` in the release.

## Framework requests

None.

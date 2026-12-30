# Defender on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 17,421 ALMs, 109 M20K blocks. Games that started and showed the right picture: Colony 7 (Set 1), Defender (Red Label), Jin, Mayday (Set 1). Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this branch.
Every size figure is an estimate.

Base: `42bfefc`, upstream's `MiSTer-devel/Arcade-Defender_MiSTer`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `Defender_DE25`; the DE10 project is `Arcade-Defender.qsf`.

## Games

The MRA byte at index 1 selects the machine:

| Byte | Game | Differences in `Arcade-Defender.sv` |
|---|---|---|
| 0 | Defender | horizontal; "Control" menu entry (Mode 1, Mode 2, Cabinet) |
| 1 | Colony 7 | vertical (turned), "Flip Screen" menu entry |
| 2 | Mayday | horizontal; the protection reads A190/A191 |
| 3 | Jin | vertical (turned), "Flip Screen", the other vertical blank |

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17
build and a DE10 board check.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` `clk_48` | `CLK_VIDEO` | 48 MHz | 48 MHz | 0 ppm |
| `outclk_1` `clk_sys` | `hps_io`, downloads, scores | 24 MHz | 24 MHz | 0 ppm |
| `outclk_2` `clk_6` | the machine, its CPUs, pause | 6 MHz | 6 MHz | 0 ppm |

One IOPLL on the board's 50 MHz (BF23), never the trimmable V16. No made clock: `clock_6n` is `not clock_6`, the other edge of the PLL's
clock, as on the DE10. The sound CPU's 0.89 MHz is a clock enable (`CEGen`). No SDC file of the core's own.

## SDRAM

Not used, on the DE10 too. `SDRAM_CKE` is low and no command is ever given, so there is no timing to check.

## DDR

The rotated picture only (`screen_rotate`, writes; nothing reads). A 6 MHz dot, 306 a line, 83 ns a write at 2x and 42 ns with HQ2x.
`tb/de25/defender_rotate.sh`: the plain port loses a quarter of the words with HQ2x, the fast one (`MISTER_DE25_DDRAM_LL`) none, up to
41 ns a write. `de25/sdc_messages.allow` accepts the two messages for the read queues that synthesis removes (as Mad Planets).
No read with a deadline.

## RAMs

Agilex 5 has no RAM with two write ports on two clocks, and `rtl/dpram.vhd` is one. `de25/rtl/defender_ram_a5.vhd` replaces it:

| RAM | Form | Behaviour against the DE10 |
|---|---|---|
| program ROM (32K x 8), two video address PROMs (512 x 8), sound ROM (4K x 8) | `defender_sdp_a5`: one writer, one reader | same (`tb/de25/defender_ram.sh`) |
| CMOS RAM (256 x 4), written by the CPU (6 MHz) and by the host (24 MHz) | `defender_cmos_a5`: two copies, all writes on `clk_6` | a host write lands at the next `clk_6` edge on which the CPU does not write (at most two edges, 333 ns, later) |

The host writes the CMOS RAM during the ROM download (CPU in reset) and when Main sends the score file. A CPU read of a cell in the 333 ns
after the host wrote it gets the old value; on the DE10 the same read races across the two ports (`no_rw_check`). The queue holds four
writes, so no byte is lost at the download's rate. The work RAMs (`gen_ram`) and the score buffer are one-port RAMs, unchanged.

M20K (EST): ROMs 19, video RAM 24, the CMOS copies 2, scandoubler and HQ2x about 6: about 55 for the core.

## Copies and edits

VHDL has no `` `ifdef ``, so `tb/de25/defender_copies.py` makes two copies from upstream's files and checks them; do not edit them.

| Copy | Change |
|---|---|
| `de25/rtl/defender_a5.vhd` | the RAM forms; `entity work.X`; no expression in a port map (VHDL-93); `dn_din(7 downto 4)`, undriven upstream, is 0; `hcnt = -13` (composite sync, never true) is `false` |
| `de25/rtl/williams_sound_board_a5.vhd` | `entity work.CEGen`; `hold` gets a signal |

In `Arcade-Defender.sv`, under `MISTER_DE25` only: names declared before their first use (Quartus Prime Pro can cut them off their users
without an error), `SYS_LW_CAPS`, the idle SDRAM pins, `ioctl_wait` tied to 0 (no driver upstream). `tb/de25/defender_de10_same.sh`
shows that the DE10 text outside `sys/` is upstream's.

No menu entry goes: none drives only analog video.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, the pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | OSD; downloads |
| `MISTER_FB` | the DE10's: the rotated picture |
| `MISTER_DE25_DDRAM_LL` | the fast DDR port ("DDR") |

Not set: `MISTER_LW_EVT` (no host uses it), sector slots (no disks), `MISTER_DE25_DDRAM2`.

## ROM indices

| Index | Content | Length |
|---|---|---|
| 1 | the game's number (above) | 1 byte |
| 0 | `0000-6FFF` program (D000, E000, F000, then four banked 4K pages), `7000` and `7200` the two video address PROMs (512 each), `7400` CMOS defaults (256), zeros to `7FFF`, `8000-8FFF` sound ROM (2K twice) | 36,864 bytes by the RTL's map and the `.mra` files' order (not checked against real ROM files) |
| 2, 3 | empty in the `.mra` files | 0 |
| 4 | score file (CMOS RAM), loaded and read back | 256 bytes; `Defender (Red Label).mra` has `<nvram index="4" size="256">`, the other three an empty `<nvram>` |
| 254 | DIP switches | up to 8 bytes |

## Size (EST)

About 3,000 to 5,000 ALMs for the core and 15,000 to 18,000 with the framework, of 46,800; about 115 M20K of 358 with the framework.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Defender_DE25`, `lint-a5.sh --strict`, `tb/de25/static.sh` | passed |
| `tb/de25/defender_de10_same.sh`, `python3 -I tb/de25/defender_copies.py` | passed |
| `tb/de25/defender_top.sh`, and `F` | `de25_top` elaborates with the project's files and macros; no late, undriven or doubly driven net and no latch in `emu`; 4 planted faults found |
| `tb/de25/defender_ram.sh` | passed; 5 planted faults found |
| `tb/de25/defender_emu.sh` | passed for the four games: `emu` beside upstream's through the real `hps_io`: download, DIP, score file in and out, pads, OSD pause, picture, sync, sound, the 6809's bus, DDR writes. Made-up ROMs |
| `tb/de25/defender_emu.sh faults` | 5 planted faults, each found (run in two parts, 1-3 and 4-5) |
| `tb/de25/defender_rotate.sh` | passed; 3 planted faults found |
| `de25_top` in simulation with this core | **not run**: elaborated only |
| The DE10 project with the new `sys/`: Quartus 17, a DE10 board | **not run** |
| Quartus, a board, a real game | **not run** |

In `defender_emu.sh`, upstream's side is not quite upstream's text: GHDL needs `entity work.X`, its `dpram.vhd` is replaced by
`tb/de25/defender_dpram_ref.vhd` (the same two ports), and its `hcnt = hcnt_base+64-3-128` is `false`, as in the copy. GHDL crashes
on it; the constant is -13, which `std_logic_unsigned` never matches, and it drives only the composite sync that nothing reads.

## Risks and the first board test

1. `cpu68.vhd`, `defender.vhd` use `numeric_std` and `std_logic_unsigned` together; Quartus 17 picks the explicit operator, Quartus Prime Pro's
   choice has not been seen.
2. `clock_6` to `not clock_6` paths are half a period (83 ns).

Test: each of the four games: picture, sound, controls; Colony 7 and Jin also "Orientation: Horz", "Flip Screen" and HQ2x; Defender's high
score saved, the core reloaded, and there again; Mayday starts past its protection. The same scenes beside a DE10-Nano for the sound.

## Upstream's own faults, kept as they are

- `dn_din(7 downto 4)` has no driver (0 in the DE25 copy).
- `ioctl_wait` has no driver (tied to 0 here).
- `hsync2` compares `hcnt` with a negative number (csync only).

## Licences

Counted by reading the files that the DE25 build lists from the core.

| Licence stated in the file | Files |
|---|---|
| GPL-2.0-or-later | `Arcade-Defender.sv` |
| GPL-3.0-or-later | `rtl/cpu09l_128a.vhd`, `rtl/nvram.v`, `rtl/pause.v` |
| "GNU public license", no version | `rtl/cpu68.vhd`, `rtl/pia6821.vhd` |
| "Educational use only", "Do not redistribute synthetized file with roms" | `rtl/defender.vhd`, `rtl/williams_sound_board.vhd` (and so their two copies in `de25/rtl/`) |
| copyright named, **no licence stated** | `rtl/gen_ram.vhd` (Peter Wendrich); `rtl/dpram.vhd`, by the same author, is not in the DE25 build |
| **none stated** | `rtl/CEGen.vhd` |

## Framework requests

None.

# NMK16 on the DE25-Nano: port notes

**Status, 2026-12-30: the four cores are built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Games that started and showed the right picture: Acrobat Mission, Air Attack (set 1), Arcadia (NMK), Bio-ship Paladin, Black Heart, Bombjack Twin (set 1), Bubble 2000, Dolmen, Guardian Storm (horizontal, not encrypted), GunNail (28th May. 1992), Hacha Mecha Fighter (19th Sep. 1991, protected, set 1), Koutetsu Yousai Strahl (World), Mang-Chi, Many Block, Nouryoku Koujou Iinkai, Pop's Pop's, Power Instinct (USA), Puzzle World, Red Hawk (USA, Canada & South America), S.S. Mission, Saboten Bombers (set 1), Spectrum 2000 (vertical, Korea), Stagger I (Japan), Super Spacefortress Macross - Chou-Jikuu Yousai Macross, Super Spacefortress Macross II - Chou-Jikuu Yousai Macross II, Task Force Harrier, Thunder Dragon (8th Jan. 1992, unprotected), Thunder Dragon 2 (9th Nov. 1993), Tom Tom Magic, Twin Action, US AAF Mustang (25th May. 1990), Vandyke (Japan). Arcadia shows a white screen for about 1.5 seconds while it starts; that is the game's own, and MAME shows it too. Task Force Harrier and Bombjack Twin were also compared with MAME: the same pictures. The other 68 MRAs are other sets of the same games and were not run. Nothing else was checked on the board.

| Project | ALMs | M20K blocks |
|---|---|---|
| `NMK16_DE25` (Afega) | 33,610 | 279 |
| `NMK16_Gunnail_DE25` | 40,373 | 307 |
| `NMK16_Macross2_DE25` | 31,364 | 306 |
| `NMK16_Raphero_DE25` | 32,633 | 316 |

Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported; the four projects elaborate and run in simulation beside the DE10's text. Not built.** No Quartus run, no board run.

Base: `568ebe7`, upstream's `MiSTer-devel/Arcade-NMK16_MiSTer` at `568ebe7`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `NMK16_DE25`; the DE10 project is `NMK16_Afega.qsf`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.

## Projects

| DE10 project | DE25 project | `.mra` files (parents + alternatives) | Parent games |
|---|---|---|---|
| `NMK16_Afega` | `NMK16_DE25` | 6 + 21 | Bubble 2000; Guardian Storm (horizontal, not encrypted); Mang-Chi; Pop's Pop's; Spectrum 2000 (vertical, Korea); Stagger I (Japan) |
| `NMK16_Gunnail` | `NMK16_Gunnail_DE25` | 21 + 34 | Acrobat Mission; Air Attack (set 1); Bio-ship Paladin; Black Heart; Bombjack Twin (set 1); Dolmen; GunNail (28th May. 1992); Hacha Mecha Fighter (19th Sep. 1991, protected, set 1); Koutetsu Yousai Strahl (World); Many Block; Nouryoku Koujou Iinkai; Puzzle World; S.S. Mission; Saboten Bombers (set 1); Super Spacefortress Macross / Chou-Jikuu Yousai Macross; Task Force Harrier; Thunder Dragon (8th Jan. 1992, unprotected); Tom Tom Magic; Twin Action; US AAF Mustang (25th May. 1990); Vandyke (Japan) |
| `NMK16_Macross2` | `NMK16_Macross2_DE25` | 3 + 12 | Power Instinct (USA); Super Spacefortress Macross II / Chou-Jikuu Yousai Macross II; Thunder Dragon 2 (9th Nov. 1993) |
| `NMK16_Raphero` | `NMK16_Raphero_DE25` | 1 + 2 | Arcadia (NMK) |

`SdramTest` (a memory test with its own top) and `Template` (the unused scaffold, `source files.qip`) are test projects: no DE25 project.
The four DE25 projects use the same source files and differ in their `de25/files_de25*.qip`, translated from `files_nmk16_*.qip`.

## Clocks

| PLL | Output | Use | DE10 | Here | Error |
|---|---|---|---|---|---|
| `pll_core` (`de25/core_mhz`) | `outclk_0` | `clk_sys`: the machine | 40 MHz | 40 MHz | 0; the IOPLL report is owed |
| | `outclk_1` | the SDRAM controller | 96 MHz | 96 MHz | 0 |
| | `outclk_2` | the SDRAM's clock pin only, through `de25_sdram_clk` | (`altddio_out`, inverted) | 96 MHz, 7292 ps later | - |
| `pll_video96` (`de25/vid_mhz`) | `outclk_0` | `CLK_VIDEO`, `DDRAM_CLK` of Afega, Gunnail and Raphero | 96 MHz | 96 MHz | 0 |
| `pll_video112` (`de25/vid_alt_mhz`) | `outclk_0` | the same of Macross2 | 112 MHz | 112 MHz | 0 |

All come from the board's 50 MHz, never from the trimmable V16. CPUs, sound chips and pixels run on enables of `clk_sys`. The core's PLL is held in
reset for 15 clocks after configuration, and its lock goes through two flops of `clk_sys`. PLL sites, as the qsf files name them and Raphero's fit
placed them: the video PLL X106_Y2_N346, `pll_ddr` X1_Y3_N346, the core's X63_Y0_N91.

**The video PLL's reference is `PLL_REFCLK`, not `CLK_50M`.** Its site is an HVIO one, and such a PLL does not lock on a clock that starts at the
fabric's release (`docs/DE25_PLL.md` 2.2). The first build (294e04b, Raphero) had it on `CLK_50M`: no picture and no screenshot on the board, for the
retimer, sync, `CE_PIXEL` and `DDRAM_CLK` all run on this clock. Its output goes through a `de25_clkgate` that opens on `CLK_50M`'s second edge.

## SDRAM

Chip IS42VM16320G-6, 1.8 V, CL3, single words, 10.42 ns a clock. `rtl/sdram.sv` under `MISTER_DE25`.

| Limit | Chip | Here |
|---|---|---|
| tRCD | 18 ns | 2 clocks, 20.8 ns (as the DE10) |
| tRAS | 42 ns | explicit PRECHARGE 6 clocks after ACTIVE, 62.5 ns. The DE10's auto precharge after a write comes earlier than this chip allows |
| tWR | 15 ns | 4 clocks, 41.7 ns |
| tRP | 18 ns | 2 clocks, 20.8 ns |
| tRC, tRFC | 60, 80 ns | 8 clocks, 83.3 ns |
| Refresh | 7.8125 us | every 740 clocks as on the DE10 (7.71 us) and at most one access later, 7.80 us |
| Start-up | 200 us, PRECHARGE, 8 refreshes, mode | held while the PLL has no lock, then 400 us, PRECHARGE, 8 refreshes, mode |

Every access takes the DE10's number of clocks and gives its words on the DE10's clock (lockstep bench): no reader in the core waits longer.

**Phase.** 7292 ps, about T - 3 ns. Reading wants the clock pin early, holding a command wants it late. What the pads take was read from the timing
reports of eleven finished ports on this board: clock out + data in 1.6 to 4.3 ns, the command pins up to 0.9 ns behind the clock pin, an estimated
1.4 ns ahead of it at most, and the pads' release about 3 ns ahead: so the word stays driven one clock longer than its WRITE (`dq_keep`).
SIMULATED on the strict chip, `tb/de25/nmk16_sdram.sh`:

| Clock out + data in | Pins behind the clock pin | Clock pin behind the pins | Phases that pass |
|---|---|---|---|
| 0.2 ns | 0.0 ns | 0.1 ns | 8 to 9 ns |
| 1.6 ns | 0.0 ns | 0.1 ns | 6.5 to 9 ns |
| 4.3 ns | 1.1 ns | 0.1 ns | 4 to 10 ns |
| 1.6 ns | 0.0 ns | 1.4 ns | 6.5 to 8 ns |
| 4.3 ns | 0.0 ns | 1.4 ns | 4 to 8 ns |

The first row is only swept: no fit on this board was that fast. `NMK16_DE25.sdc` constrains the pins (0 to 0.5 ns of trace each way is an
estimate). Quartus has not read it: in the first build, see that the report covers `SDRAM_*`, that no critical warning names this file, and that the
data and enable registers sit in the pads. A board trial is owed. `ALLOW_SYNCH_CTRL_USAGE OFF` is set on the controller.

## DDR

| User | Direction | Deadline |
|---|---|---|
| ROM load (`rtl/ddr_rom_load.sv`) | read | none: the core is in reset while it copies, one 8-byte word ahead |
| savestates (`rtl/savestate/`), `0x3E000000` | both | none: the machine is parked; it takes longer here |
| turned picture (`screen_rotate`) | write | one dot, 125 ns (the 384-dot games) or 167 ns, always at the native 15 kHz rate; a write keeps the port 37 ns here |

Nothing reads the DDR while the game runs. `screen_rotate` takes no BUSY; the two others wait for it (`rot_we`). The loader takes the image's length
from `ioctl_addr` while `ioctl_download` is high. The framework's `hps_io` adds one to that address at the end of a download, as upstream's own does, in the
clock in which `ioctl_download` falls: the length taken is the right one, and `nmk16_emu.sh` shows it for a load of 24 KB.

## RAMs and memory files

- No RAM changes its form. `ramstyle` "M10K" is "M20K" in `crt_adjust` and `crt_vsize`. For the two memories that do, see the next section.
- `fx68k`'s `microrom.mem` and `nanorom.mem`, `6805.uc` and the tables of `jt6295` are named without a folder; each project's qip has a `SEARCH_PATH`
  for them. `rtl/tdragon2/*.hex` are named from the project's folder. **If Quartus Pro does not find one, the CPU is dead:** look for
  "can't open" in the first synthesis report.

## Other changes under `MISTER_DE25`

- Names declared before their first use: the four tops, `gunnail_core`, `tdragon2_core`, `raphero_core`, `video_macross2`, `nmk112`, `nmk004_core`,
  `nmk004_periph`, `m68705_core`, `hiscore`, and `jt6805_ctrl`, whose include assigns `halt`, `ni`, `swi` and `jsr_sel` above their declaration.
  Quartus Prime Pro would make undriven nets of them. Twelve of these were silent, because a name first met in a port connection or in an `assign`
  declares a net of its own: the tile and sprite ROM addresses in `video_macross2` and the protection ROM's words in `gunnail_core`.
- `init_old` in `rtl/sdram.sv` is gone: the start-up is held by the lock itself.
- `SYS_LW_CAPS` in `CONF_STR`. The menus are otherwise the DE10's.
- The files that the DE10 finds by `SEARCH_PATH` (jt12, jt49, jt51, jt6295, jtopl) are named in the qip files, so that the source checks read them.
- SDC: `NMK16_DE25.sdc` (all four), `NMK16_tlcs_DE25.sdc` (Gunnail: the TLCS-90s' multicycles 5 and 10, as the DE10), `NMK16_raphero_DE25.sdc` (5).
  Instance paths. **They are unverified:** an empty match raises a critical warning.
- `sys/sys_top.v`: upstream had put one register before the DE10's analog audio pins (`aud_*_q`), for its timing. The framework's file has it not;
  the DE10 build of this branch must show that those pins close without it. No sound here depends on it.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | mailbox, OSD rows, downloads |
| `MISTER_FB`, `MISTER_DE25_DDRAM_LL` | the turned picture; the lower-latency DDR port |

## ROM indices (the `.mra` files in `releases/`)

| Index | Content |
|---|---|
| 0 | the ROMs, in all 100 files at `0x30000000` in the DDR (`address=`): Main writes them there, the core copies them to the SDRAM |
| 1 | the V-PROM (raster interrupts, sprite DMA) |
| 2 | the game's number, one byte, sent first |
| 3 | hiscore configuration |
| 4 | the scores (`nvram`) |
| 5 | the cheat table |
| 254 | DIP switches |

No ROM file was opened.

## Memories that Quartus Prime Pro must recognise

The first synthesis runs of all four projects stopped growing the log after RAM inference and were ended after 75 minutes. Their logs name every
array of more than 2 Kbit but one: `sprite_plane` (`rtl/macross2/video_macross2.sv`, 1.72 Mbit, 1.84 in Gunnail), which all four contain. The list
is complete only for Raphero (87 of 87 lines); of the others 2 or 3 lines are missing at the end, `hiscore_buffer` among them. The state machine
writes the planes at four places. That these writes became 1.7 million registers is a **conclusion, not a message of the tool**: it gives none. Upstream
met the same with Quartus 17 (its comments in that file and in `tdragon2_core.sv`: "0 RAM segments, no diagnostic at all").

| Memory | Under `MISTER_DE25` | Proof |
|---|---|---|
| `sprite_plane` | one RAM process; its enable, address and word are worked out beside the state machine; same words, same clocks | `nmk16_plane.sh`, `nmk16_emu.sh`; yosys counts 1 write port, before 4 |
| main RAM, the sprite DMA's port | a copy of only the 2,048 words the DMA reads (from 4000h, strahl 7800h) in place of a second copy of all 64 KB | `nmk16_emu.sh` compares both at the end; planted fault `window` |

The copy follows writes with the running game's base: after a change between strahl and another game without a new load of the core it is right
once the game has written its table.

M20K, ESTIMATED from the arrays' sizes and the copies that the logs list, of 358 blocks (the framework's 47 to 61 from fits of other ports):

| Project | Core | Planes | Sum with the framework |
|---|---|---|---|
| Afega | 144 | 84 | 275 to 289 |
| Gunnail | 166 | 90 | 303 to 317 |
| Macross2 | 179 | 84 | 310 to 324 |
| Raphero | 183 | 84 | 314 to 328 |

Looked at and left: Gunnail's 68705 microcode is read without a clock (4096 x 39, 1,305 words not empty, 145 different), so it becomes logic, as on the
DE10; the ROM caches (16 lines) and the cheat table (98 bytes) likewise. No loop over a memory in a reset, no index over a vector wider than 512
bits in the core.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre`, `lint-a5.sh --strict --allow-missing` | passed for each project, 0 findings |
| `tb/de25/nmk16_de10_same.sh` | passed, 697 comparisons with `master` |
| `md-import.py elab`, each project alone | 0 findings in the core's files, all four |
| `tb/de25/nmk16_top.sh` for the four projects, `F` | passed for all four, 4 planted faults seen; what upstream's text may do is in `nmk16_top.allow` |
| `tb/de25/nmk16_plane.sh` | passed: outputs on every clock and all 172,032 words after each pass, four settings, a reset while it draws; 6 planted faults seen |
| `tb/de25/nmk16_t80.sh` | passed: `T80s.v`, which the DE10 build uses too, and the VHDL it was made of alike on 299,400 clocks of random pins and instructions; no cell or port reads a bit without a driver (Warnings 16788: 112 nets that nothing reads, listed in `de25/tools/fwdref16788.allow`); 5 planted faults seen |
| `tb/de25/nmk16_sdram.sh` | passed: 5,000 requests at four sets of pad delays, the DE10 text in lockstep, phase sweep, 9 planted faults seen |
| `tb/de25/nmk16_emu.sh afega` | passed: both texts alike on every `clk_sys` clock, 5 frames straight, and turned with a savestate saved and loaded; sound heard |
| `tb/de25/nmk16_emu.sh gunnail` | passed, the same two runs; no sound: its NMK004 runs NOPs here |
| `tb/de25/nmk16_emu.sh macross2` | passed, the same two runs, sound heard |
| `tb/de25/nmk16_emu.sh raphero` | passed, the same two runs; no sound: its TLCS-90 has no program here |
| `tb/de25/nmk16_emu.sh faults` | passed: DDR reads of 44 clocks change nothing; the control passes, the planted faults `oddcol`, `window`, `length`, `refclk` (the video PLL on `CLK_50M`) and `nogate` are seen (a dropped data hold is seen by `nmk16_sdram.sh` only) |
| a second model's review, Quartus, a board, a real game | **not done** |

What `nmk16_emu.sh` is: `emu` with the real `hps_io` and the OCRAM download player, a 68000 program (and a Z80 program for Afega and Macross2) made for it,
random tile, sprite and sample data, beside upstream's own files. One game number a project: Stagger I, GunNail, Thunder Dragon 2, Arcadia. In
Gunnail the NMK004 and the protection MCU run a boot ROM of NOPs, in Raphero the TLCS-90 runs random bytes. **Not covered:** the games with a Seibu
or 68705 board, bootlegs, encrypted sets, the high-score module with a table.

## Risks and the first board test

1. The SDRAM phase, never tried on a board; try 6250 and 8333 ps if a game fails.
2. Synthesis itself: whether `sprite_plane` is now RAM ("Inferred RAM node ... sprite_plane").
3. The memory files (above) and the SDCs' instance paths.
4. Then one game of each project with sound, turned and straight, a savestate saved and loaded, high scores, CRT Adjust on an analog monitor.

## Licences

Counted by searching each file named in the four `de25/files_de25*.qip`, less the framework's, for its licence words. `LICENSE` is GPL 3.

| Licence in the file | Files |
|---|---|
| GPL 3 or later | 113 (jt12, jt49, jt51, jt6295, jt680x, jtopl; `rtl/sdram.sv`, `hiscore.v`; the port's own) |
| GPL, by reference | 2 (`crt_adjust`, `crt_vsize`; their folder has a `LICENSE`) |
| none | 38: upstream's own text, `T80s.v`, and `fx68k`, whose folder has a `LICENSE` |

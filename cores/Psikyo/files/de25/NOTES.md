# Psikyo on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 31,775 ALMs, 234 M20K blocks. Games that started and showed the right picture: Battle K-Road, Gunbird (World), Samurai Aces (World), Strikers 1945 (World), Tengai (World). Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported; elaborated and simulated, the whole `emu` beside the DE10's text included. Not built.** No Quartus run, no board run.

Base: `e2f717e`, upstream's `MiSTer-devel/Arcade-Psikyo_MiSTer` at `e2f717e`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `Psikyo_DE25`; the DE10 project is `Psikyo.qsf`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.

## Projects

| DE10 project | What it is | DE25 project |
|---|---|---|
| `Psikyo` | the core. Every `.mra` in `releases/` names it: Samurai Aces / Sengoku Ace, Gunbird, Battle K-Road, Strikers 1945, Tengai / Sengoku Blade, with their clones | `Psikyo_DE25` |
| `Psikyo_stp` | the same core with `DEBUG_ISSP`, `debug_tracer` and `issp_probe`: a debugging build | none |

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: everything, `CLK_VIDEO`, `DDRAM_CLK` | 85.909091 MHz | 85.909091 MHz | 0 ppm wanted; the IOPLL report is owed |
| `outclk_1` | the SDRAM's clock pin only | the same, shifted | the same, 8600 ps late | the same |

All core clocks come from the board's 50 MHz, never from the trimmable V16. CPUs, pixel and sound run on enables of `clk_sys`. The PLL's lock goes
through two flops of `clk_sys`.

## SDRAM

Chip IS42VM16320G-6, 1.8 V, CL2, bursts of 4, 11.64 ns a clock (CL2 needs 10). `rtl/memory/sdram/sdram.sv` under `MISTER_DE25`.

| Limit | Chip | Here |
|---|---|---|
| tRCD | 18 ns | 2 clocks, 23.3 ns (as the DE10) |
| tRAS | 42 ns | writes: explicit PRECHARGE 4 clocks after ACTIVE, 46.6 ns; reads: auto precharge, later |
| tRP | 18 ns | at least 2 clocks, 23.3 ns |
| tRC, tRFC | 60, 80 ns | 10 clocks, 116 ns |
| tWR | 15 ns | 2 clocks, 23.3 ns |
| Refresh | 7.8125 us | every 655 clocks (7.6 us; the DE10 670), and at most one access later |
| Start-up | 200 us, PRECHARGE, 8 refreshes, mode | 209 us, PRECHARGE, 8 refreshes, mode |

Every access takes the DE10's number of clocks and its word reaches the ports on the DE10's clock (lockstep bench), so no reader in the core waits longer:
the pads are loaded every clock (`dq_in`), and the last word is shown from the pad register on the clock the DE10 takes it.

**Phase.** 8600 ps, about T - 3 ns; it was 5820 ps. Reading wants the clock pin early, holding a command wants it late. What the pads take was read from
the timing reports of eleven finished ports on this board: clock out + data in 1.6 to 4.3 ns, the command pins up to 0.9 ns behind the clock pin,
an estimated 1.4 ns ahead of it at most, and the pads' release about 3 ns ahead: so the word stays driven one clock longer than its WRITE (`dq_keep`).
SIMULATED on the strict chip, `tb/de25/psikyo_sdram.sh`:

| Clock out + data in | Pins behind the clock pin | Clock pin behind the pins | Phases that pass |
|---|---|---|---|
| 0.2 ns | 0.0 ns | 0.1 ns | 9 to 10.5 ns |
| 1.6 ns | 0.0 ns | 0.1 ns | 8 to 10.5 ns |
| 4.3 ns | 1.1 ns | 0.1 ns | 5 to 10.5 ns |
| 1.6 ns | 0.0 ns | 1.4 ns | 8 to 9 ns |
| 4.3 ns | 0.0 ns | 1.4 ns | 5 to 9 ns |

The first row is only swept: no fit on this board was that fast. `Psikyo_DE25.sdc` constrains the pins (0 to 0.5 ns of trace each way is an
estimate). Quartus has not read it: in the first build, see that the report covers `SDRAM_*`, that no critical warning names this file, and that the
data and enable registers sit in the pads. A board trial is owed. `ALLOW_SYNCH_CTRL_USAGE OFF` is set on the controller.

## DDR

| User | Direction | Deadline |
|---|---|---|
| fast ROM load (`rom_loader`) | read | none: the core is in reset while it copies 18.5 MB, one 8-byte word at a time; the wait for the SDRAM is the longer part |
| turned picture (`de25/rtl/psikyo_rotate_a5.sv`) | write | one dot every 34.9 ns with HQ2x |

Nothing reads the DDR while the game runs. The loader's length is fixed; it never takes `ioctl_addr`.

The DE10's rotator makes one write a dot. Here `de25/rtl/psikyo_rotate_a5.sv` puts two dots of a 64-bit word into one write. SIMULATED
(`tb/de25/psikyo_rotate.sh`), HQ2x, the DDR's contents beside the DE10 text's after each frame:

| A write takes | 37 ns (`ddr_ll`) | 72 ns (plain port) | 100 ns | 120 ns |
|---|---|---|---|---|
| this writer | alike | alike | alike | dots lost |
| the framework's form | alike | dots lost | - | - |

So the framework's form would do on the fast port, with little to spare; `MISTER_DE25_DDRAM_LL` is set as well.

## RAMs

- `rtl/memory/dpram.sv` (work RAM, palettes, tile maps, registers, sprites): four byte-wide RAMs of one write and one read port, two for each reader.
- `dpram_hs` in `rtl/hiscore.v`: a write to the word the other port reads goes round the RAM. The reader gets the new word a clock before the DE10's
  would; only the score table's download can do that, and `hiscore.v` reads the table after it. Both RAMs: `tb/de25/psikyo_ram.sh`, clock for clock.
- `ramstyle` "M10K" is "M20K" in `crt_adjust` and `crt_vsize`.

## Other changes under `MISTER_DE25`

- Names declared before their first use (`Psikyo.sv`, `psikyo_top`, `psikyo_core`, `hiscore`, `jt12_top`). Two were silent: `op_result_hd` in
  `rtl/sound/jt10/hdl/jt12_top.v` (first used in a generate block: an undriven net, and no FM sound) and `effective_pause`.
- `sdram_arbiter6`: `sum` has a value on every path (no latch).
- `de25/rtl/T80_a5.vhd`: `T80.vhd` with `x"7"` of line 685 written with nine bits (Error 13825; Arcade-Raiden's build stopped there).
- `SYS_LW_CAPS` in `CONF_STR`. The menu is otherwise the DE10's.
- `Psikyo.sdc` is ported as `Psikyo_DE25.sdc` with instance paths. **The paths are unverified:** an empty match raises a critical warning.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | mailbox, OSD rows, downloads |
| `MISTER_FB`, `MISTER_DE25_DDRAM_LL` | the turned picture; the lower-latency DDR port |

## ROMs

The five `.mra` files in `releases/` and the twelve in `_alternatives`:

| Index | Content |
|---|---|
| 1 | the board byte: `02` SH201B, `01` KA302C, `05` SH403, `0D` SH404 (47 bytes of its MCU's table follow), `1D` SH404 for Tengai |
| 0 | the ROMs, at `0x30000000` in the DDR (`address=`): Main writes them there, the core copies them |
| 254 | DIP switches |
| 3, 4 | the high-score configuration; the scores (`nvram`, 72 to 158 bytes) |

Index 0 (`psikyo_sdram_top.sv`): `0x0000000` 68EC020 program; `0x0200000` Z80 program; `0x0240000` sprites; `0x0A40000` tiles; `0x0E40000` samples;
`0x1240000` sprite table; `0x1280000` in all. No ROM file was opened.

## Size

Not estimated: no fit report of the DE10 build is in the repository.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Psikyo_DE25`, `lint-a5.sh --strict --allow-missing` | passed |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/psikyo_de10_same.sh` | passed |
| `md-import.py elab` | 0 findings |
| `tb/de25/psikyo_top.sh`, `F` | passed: `de25_top` elaborates; 5 planted faults seen |
| `tb/de25/psikyo_sdram.sh 20000` | passed: 20,000 requests at four sets of pad delays, phase sweep, 10 planted faults seen |
| `tb/de25/psikyo_ram.sh` | passed, 2 planted faults seen |
| `tb/de25/psikyo_rotate.sh` | passed: this writer at 7, 14 and 28 MHz with HQ2x, 37 and 72 ns a write; 6 planted faults seen |
| `tb/de25/psikyo_emu.sh runs` | passed: SH201B, KA302C, SH404, CRT adjust, 6 frames each, and KA302C with HQ2x, 4 frames: both texts alike in every 100,000th clock's signatures |
| `tb/de25/psikyo_emu.sh faults` | passed: the slow DDR; a wrong ROM byte and 4 planted faults seen |
| a second model's review, Quartus, a board, a real game | **not done** |

What `psikyo_emu.sh` is: `emu` with the real `hps_io` and the OCRAM download player, a 68020 and a Z80 program made for it and random tile,
sprite and sample data, beside upstream's own files. Both sides refresh the SDRAM on the DE10's place here (655 clocks, not 670): the DE10's text as it is
would meet its refreshes at other clocks. The loader copies 32 KB, not 18.5 MB. It covers the boards SH201B, KA302C and SH404; not SH403, not Tengai's.

`psikyo_top.allow` holds what upstream leaves so: `mono` in `hq2x`, and `line_base`, a function whose argument yosys takes for two drivers.

## Risks and the first board test

1. The SDRAM phase, never tried on a board; try 8.1 and 9.1 ns if a game fails.
2. The SDC's instance paths; the kernel's multicycles must take effect at 85.9 MHz.
3. Then: a whole game of each board with sound, the turned picture with HQ2x, high scores saved and read back, the CRT adjust entries.

## Upstream's own faults, kept on the DE10

- **With any Scandoubler Fx on, the core gives no vertical sync** (SIMULATED, `psikyo_emu.sh ka302c`, both texts alike). `rtl/video/crt_chain.sv` gives an
  HBlank that stays high through the vertical blanking, also with CRT adjust off, and the framework's scandoubler counts its lines from HBlank's falls.
  Also `VBlank` never rises behind `arcade_video`. Not corrected here, so that both boards stay alike; it needs one line there (`hb_in` when off).
- The SDRAM controller lets a written row close about 38 ns after ACTIVE (this chip's tRAS is 42) and sends no refresh at its start-up.

## Licences

Counted by searching each whole file named in `de25/files_de25.qip`, less the framework's, for its licence words. `LICENSE` is GPL 3.

| Licence in the file | Files |
|---|---|
| GPL | 82 |
| LGPL (TG68K) | 4 |
| BSD-style (T80) | 6 |
| none | 42: upstream's own (`rtl/cpu`, `rtl/memory`, `rtl/video`, `rtl/sound/opl4`, `rtl/psikyo_*.sv`) and `jt12_pcm.v` |


## Framework requests

None.

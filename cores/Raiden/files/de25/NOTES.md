# Raiden on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 37,300 ALMs, 258 M20K blocks. Games that started, showed the right picture and ran the demo: all six MRAs (World; World set 2, newer hardware; Japan; US; Korea; Taiwan). Sound, controls and rotation were not checked.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported; elaborated and benched, not built.** No whole-`emu` or rotation bench is written. No Quartus run, no board run.
`Raiden_DE25` is one project for one board: every `.mra` in `releases/` names it.

Base: `4e2952d`, upstream's `MiSTer-devel/Arcade-Raiden_MiSTer` at `4e2952d`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `Raiden_DE25`; the DE10 project is `Raiden.qsf`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.

## Sprites from the DDR

The sprite ROM (512 KB, `sei440`) is read from the DDR while the line is drawn (`raiden_sprite_rom_cache`, `raiden_sprite_ddr_client`).
The renderer has one line, 320 x 16 = 5,120 clocks of 80 MHz (64 us), to draw the next one. The DE10 text clears the buffer in 320 clocks and looks
at each of 512 table entries for 5, which leaves 2,240 for the sprites. This board's DDR answers a read 19 to 23 clocks later (MemTest's 4-word
reads: DE10 172 ns, `ddr_ll` 404 ns, plain port 457 ns), and the DE10 text here would finish fewer sprites a line than on the DE10.

So under `MISTER_DE25` the table is read an entry at a time (four 16-bit lanes, 64 bits) and an entry that is not drawn costs 2 clocks, not 5. The order
of the entries, the pixels and the end of the line are the DE10's. `tb/de25/raiden_sprites.sh` runs the whole path beside the DE10 text (SIMULATED):

| | DE10 text, 14 clocks a read | here, 33 clocks (`ddr_ll`) | here, 37 clocks (plain port) |
|---|---|---|---|
| Sprites a line, every tile a cache miss | 56 | 64 | 58 |

Random lists of about 3, 6 and 12 sprites a line give the same pixels, both flips. Not in the model: the scaler, the audio and the turned picture on
the same DDR, and its refresh.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`: everything, `CLK_VIDEO`, `DDRAM_CLK` | 80.000000 MHz | 80.000000 MHz | 0 ppm |
| `outclk_1` | the SDRAM's clock pin only | the same, inverted (`altddio_out`) | the same, 9.375 ns late | 0 ppm |

All core clocks come from the board's 50 MHz, never from the trimmable V16. The CPUs, pixel and sound run on enables from `clk_sys`.
The PLL's lock goes through two flops of `clk_sys`. `posedge`/`negedge` on other nets was looked for only by the elaboration checks, which found none that stops them.

## SDRAM

Chip IS42VM16320G-6, 1.8 V, CL3 at 12.5 ns a clock.

| Limit | Chip | Here under `MISTER_DE25` |
|---|---|---|
| tRCD | 18 ns | 2 clocks, 25 ns (as the DE10) |
| tRAS | 42 ns | explicit PRECHARGE 4 clocks after ACTIVE, 50 ns. The DE10's auto precharge would be 37.5 (read) and 40 ns (write) |
| tRP | 18 ns | 4 clocks to the next ACTIVE, 50 ns |
| tRC | 60 ns | 8 clocks, 100 ns |
| tWR | 15 ns | 2 clocks, 25 ns |
| tRFC | 80 ns | 8 clocks, 100 ns |
| Refresh | 7.8 us | every 501 clocks, 6.3 us, or earlier |
| Start-up | 200 us, refreshes | 480 us as the DE10; 8 refreshes added |

The read word reaches the ports on the DE10's clock: the pads are loaded every clock (`dq_in`), shown on the clock the DE10 takes `dout`,
and then held. Cycle counts are the DE10's (lockstep bench).

**Phase.** The clock pin is 9375 ps (270 degrees) behind the controller's clock; it was 10625 ps in this port's first text. Reading wants it early
(2T - phase >= tAC + clock out + data in), holding a command wants T - phase >= 1 ns plus the skew. What the pads take was read from the timing
reports of eleven finished ports on this board: clock out + data in 1.6 to 4.3 ns, the command pins up to 0.9 ns behind the clock pin, an estimated
1.4 ns ahead of it at most, and the pads' release about 3 ns ahead. So the word stays driven one clock longer than its WRITE (`dq_keep`), and the
phase is about T - 3 ns, T being 12.5 ns. SIMULATED on the strict chip, `tb/de25/raiden_sdram.sh`:

| Clock out + data in | Pins behind the clock pin | Clock pin behind the pins | Phases that pass |
|---|---|---|---|
| 0.2 ns | 0.0 ns | 0.1 ns | 10 to 11 ns |
| 1.6 ns | 0.0 ns | 0.1 ns | 9 to 11 ns |
| 4.3 ns | 1.1 ns | 0.1 ns | 6 to 12 ns |
| 1.6 ns | 0.0 ns | 1.4 ns | 9 to 10 ns |
| 4.3 ns | 0.0 ns | 1.4 ns | 6 to 10 ns |

The first row is only swept: no fit on this board was that fast. `Raiden_DE25.sdc` constrains the pins (0 to 0.5 ns of trace each way is an
estimate) with one clock more of hold for the output enable. Quartus has not read it: in the first build, see that the report covers `SDRAM_*`,
that no critical warning names this file, and that the data and enable registers sit in the pads. A board trial is owed.
`ALLOW_SYNCH_CTRL_USAGE OFF` is set on the controller (a synchronous clear on `SDRAM_A`).

## DDR

| User | Direction | Deadline |
|---|---|---|
| sprite ROM download | write | none: the loader waits for the SDRAM, which takes longer |
| sprite ROM reads | read | the line, above: it holds, SIMULATED |
| rotation (`screen_rotate`, `raiden_rotate_fifo`) | write | 1,024 entries; write rate on this board not simulated |
| savestates (`memory_stream`, `ss_ddr_gate`) | both | none: the game is paused |

`MISTER_DE25_DDRAM_LL` is set. The download's length is never taken from `ioctl_addr`.

## RAMs

- `ramstyle` "M10K" becomes "M20K" (51 lines). The shapes are unchanged.
- `jtframe_dual_ram_cen`: one `always` block under `MISTER_DE25` (its one user has one clock and never writes port 1; `tb/de25/raiden_ram.sh`).

## Other changes under `MISTER_DE25`

- Declarations moved before their first use (`Raiden.sv`, the two CPU tops, `raiden_shared_ram`, `tile_rom_arbiter`, `v30u_biu`, `v30u_eu`).
- `memory_stream`: `chunk_select` is a `reg`. `savestate`: the bits of `storage1` above `N_BITS` are driven with 0.
- `v30u_eu`: the reset arm no longer drives `rep_chained`, which nothing reads and another block drives too.
- Loop temporaries of `tile_rom_arbiter` and `sdram_bridge` have a value on every path (no latch).
- `hps_io`'s unused upload inputs are tied to 0.
- `SYS_LW_CAPS` in `CONF_STR`. The menu is otherwise the DE10's, the CRT adjust entries included (whether each changes the HDMI picture was not checked).
- `Template.sdc` is ported as `Raiden_DE25.sdc` with instance paths. **The paths are unverified:** an empty match raises a critical warning.

## The Z80

**Second fit (2026-12-30):** timing met, 37,300 ALMs, 258 M20K. The multicycle on the savestate's read-back matched nothing (its registers are inside the RAM
blocks) and is gone: the path meets timing in one clock.

**One write port for each memory (`MISTER_DE25`).** The two CPU caches' tags and the line buffers of the three tile layers and the sprites were written in two places,
once to clear and once to fill. Quartus Prime Pro made registers of them (65,640 for each cache): 184,695 LUTs for a device of 93,600, and the fitter stopped (2026-12-30).
Now the state machine names address and word, and one statement at the end writes them, on the same clock as before. Checked: old and new text in lockstep with random
ROMs, scrolls and waits, 40 million clocks, every output the same; a cache fault and four line-buffer faults were seen.

`rtl/sound/t80/T80.vhd` line 737, `ioq and x"7"`, has 9 bits against 4: Quartus Prime Pro stops there (Error 13825, the first synthesis run).
The build lists `de25/rtl/T80_a5.vhd`, upstream's file with the mask written as `"000000111"`, made and compared by `tb/de25/raiden_t80_copy.py`.
VHDL's packages give unequal lengths no value, so what Quartus 17 makes of the line is its own affair and was not read from a netlist. But `x"7"` is
0111: extended with zeros or with its top bit it is this mask, and only this mask gives the P flag a Z80 has after INI, IND, OUTI and OUTD
(`tb/de25/raiden_t80.sh`, all 131,072 pairs). GHDL refuses unequal operands too, and finds no other in the CPU's six files.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | mailbox, OSD rows, downloads |
| `MISTER_FB`, `MISTER_DE25_DDRAM_LL` | the turned picture; the lower-latency DDR port |
| `USE_FX68K_CORE`, `SYNTHESIS` | as the DE10 project |

## ROMs

`releases/Raiden (World).mra` and the five in `_alternatives`: each has index 1 (one byte, the board: 01 for World set 2) before index 0.
DIP switches are index 254. No NVRAM. Index 0, lengths from the loader's address map and the usual ROM sizes (no ROM file was opened):

| Offset | Length | Content | Goes to |
|---|---|---|---|
| 0x000000 | 0x020000 | main 1 (`1.u0253`/`2.u0252`) | SDRAM |
| 0x020000 | 0x040000 | main 2 | SDRAM |
| 0x060000 | 0x040000 | sub | SDRAM |
| 0x0A0000 | 0x010000 | Z80 (`8.u212`) | block RAM |
| 0x0B0000 | 0x010000 | text | block RAM |
| 0x0C0000 | 0x080000 | background tiles (`sei420`) | SDRAM |
| 0x140000 | 0x080000 | foreground tiles (`sei430`) | SDRAM |
| 0x1C0000 | 0x080000 | sprites (`sei440`) | DDR |
| 0x240000 | 0x010000 | OKI samples (`7.u203`) | SDRAM |

The long comment inside the `.mra` gives other offsets and doubled tile sizes; the loader's code is what is listed here.

## Size

Not estimated: no fit report of the DE10 build is in the repository.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre Raiden_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | passed |
| `tb/de25/static.sh` | passed, 17,919 checks |
| `tb/de25/raiden_de10_same.sh` | passed |
| `md-import.py elab` | 0 findings |
| `tb/de25/raiden_top.sh` | passed: `de25_top` elaborates; 8 controls seen |
| `tb/de25/raiden_sdram.sh 20000` | passed: 20,000 requests at four sets of pad delays, phase sweep, 8 planted faults seen |
| `tb/de25/raiden_sprites.sh` | passed: equal pixels, sprites a line as above, 3 planted faults seen |
| `tb/de25/raiden_t80.sh` | passed: the Z80's mask, the copy, no other unequal operands; 3 controls seen |
| `tb/de25/raiden_ram.sh` | passed, 1 planted fault seen |
| rotation write rate (`n_rotate`) | **not run** |
| whole `emu` beside its DE10 text (`n_emu`) | **not run** |
| a second model's review | **not done** |
| Quartus, a board, a real game | **not run** |

`raiden_top.sh` reads one thing differently from the build: yosys gets a stand-in for `sys/iir_filter.v`, whose real parameters it cannot take.
It allows "multiple drivers" on the arguments of the savestate interface's functions and of `crt_vsize`'s `line_base`.

## Risks and the first board test

1. The SDRAM phase, never tried on a board; try 8.75 and 10 ns if the game fails.
2. Sprites in dense scenes (above): compare a busy stage beside a DE10.
3. Timing: the SDC's instance paths; the V30 multicycles must take effect.
4. Then: a whole game with sound, both rotations, savestate save and restore, the CRT adjust entries.
- DE10: its project now builds with the framework's `sys/`. A Quartus 17 build and a DE10 board check are owed.

## Upstream's own faults, kept as they are on the DE10

`rep_chained` is driven by two blocks of `v30u_eu`. The SDRAM controller asks for auto precharge before tRAS and sends no refresh at start-up.

## Licences

Counted by searching each whole file named in `de25/files_de25.qip`, less the framework's, for its licence words. `LICENSE` is GPL 3.

| Licence in the file | Files |
|---|---|
| GPL 3 or later | 87 |
| BSD-style (T80) | 6 |
| none | 6: `rtl/Raiden/v30_new/v30_bus.sv`, `rtl/ucore/v30_core.sv`, `v30u_biu.sv`, `v30u_eu.sv`, `v30u_ss_pkg.sv`, `v30u_ucrom.sv` |

`AUTHORS.md` names the V30 as GPL-3, by Martin Donlon and Robert Peip. 

## Framework requests

None.

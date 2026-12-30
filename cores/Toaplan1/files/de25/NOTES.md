# Toaplan1 on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 33,639 ALMs, 243 M20K blocks. Games that started and showed the right picture: Demon's World - Horror Story (Set 1), Fire Shark, Hellfire (2P Set), Out Zone, Rally Bike - Dash Yarou, Truxton - Tatsujin, Vimana (World, Set 1), Zero Wing (2P Set). Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported; elaborated and benched, not built.** The source checks, the elaboration of `de25_top`, the SDRAM bench and the RAM bench pass. The
whole-`emu` bench and the rotation bench of the recipe are **not written**. No Quartus run, no board run.

Base: `9f536ce`, upstream's `MiSTer-devel/Arcade-Toaplan1_MiSTer` at `9f536ce`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `Toaplan1_DE25`; the DE10 project is `Arcade-Toaplan1.qsf`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk_0` | all core logic and the SDRAM controller (`clk_sys`); CPU, video and sound rates are enables of it | 70 MHz | 70 MHz | 0 ppm (wanted; the IOPLL report is owed) |
| `outclk_1` | `SDRAM_CLK` pin only, through `de25_sdram_clk` | 70 MHz @10715 ps | 70 MHz @11429 ps | 0 ppm |

The OPL2 also takes `CLK_AUDIO` from the framework. All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16.
The DE10 text holds no core `posedge` of a made clock: upstream already runs `clk_10M`, `clk_7M` and the others as enables.

## SDRAM

`de25/rtl/sdram_a5.vhd` is `rtl/mem/sdram.vhd` with: every pad from a register loaded on every clock; tRFC 80 ns (REFRESH 6 clocks, the DE10's 5 give
71 ns); 8 refreshes at the start (DE10: 2); a refresh interval of 7.7 us (DE10: 7.8, whose longest gap was 7.81 us on the bench); `DESELECT` as
`1111`, a NOP for the second chip; 70.0 as the default of `CLK_FREQ`, so no real number goes from Verilog to VHDL. The cycles of a read and a write are the DE10's; a request that meets a REFRESH waits one clock (14.3 ns) longer.

| Limit (IS42VM16320G-6) | ns | Clocks here | Time | Margin |
|---|---|---|---|---|
| tRCD | 18 | 2 | 28.6 | 10.6 |
| tRP (auto precharge to ACTIVE) | 18 | 2 | 28.6 | 10.6 |
| tRAS (ACTIVE to the auto precharge) | 42 | 4 | 57.1 | 15.1 |
| tRC | 60 | 6 (read), 7 (write) | 85.7 | 25.7 |
| tRFC | 80 | 6 | 85.7 | 5.7 |
| tWR | 15 | 2 | 28.6 | 13.6 |
| tCK at CL2 | 10 | 1 | 14.3 | 4.3 |
| refresh, longest gap | 7812 | | 7743 (bench) | 69 |

**Phase.** The clock pin is 11429 ps (288 degrees) behind the controller's clock; it was 12857 ps in this port's first text. Reading wants it early
(2T - phase >= tAC + clock out + data in), holding a command wants T - phase >= 1 ns plus the skew. What the pads take was read from the timing
reports of eleven finished ports on this board: clock out + data in 1.6 to 4.3 ns, the command pins up to 0.9 ns behind the clock pin, an estimated
1.4 ns ahead of it at most, and the pads' release about 3 ns ahead. So the word stays driven one clock longer than its WRITE, and the
phase is about T - 3 ns, T being 14.29 ns. SIMULATED on the strict chip, `tb/de25/toaplan1_sdram.sh`:

| Clock out + data in | Pins behind the clock pin | Clock pin behind the pins | Phases that pass |
|---|---|---|---|
| 0.2 ns | 0.0 ns | 0.0 ns | 13 ns |
| 1.6 ns | 0.0 ns | 0.0 ns | 11 to 13 ns |
| 4.3 ns | 1.1 ns | 0.0 ns | 9 to 14 ns |
| 1.6 ns | 0.0 ns | 1.4 ns | 11 ns |
| 4.3 ns | 0.0 ns | 1.4 ns | 9 to 11 ns |

The first row is only swept: no fit on this board was that fast. The model takes tAC 8 ns and tOH 1.8 ns (CL2). `Toaplan1_DE25.sdc` constrains the pins (0 to 0.5 ns of trace each way is an
estimate) with one clock more of hold for the output enable. Quartus has not read it: in the first build, see that the report covers `SDRAM_*`,
that no critical warning names this file, and that the data and enable registers sit in the pads. A board trial is owed.

## DDR

| Who | What | Deadline |
|---|---|---|
| `screen_rotate` (vertical games) | single writes through `rtl/ddram_arb.sv`, 256-entry FIFO, overflow shown on the OSD | none but the FIFO; **not simulated here** |
| `rtl/scu_ddram.sv` (Rally Bike only) | up to 34 single 8-byte reads a line, 14 in flight, one line ahead | one line: 450 pixels of 10 clocks, 64.3 us |
| save states (`rtl/t1_ss.sv`) | stream to and from the slot, core held | none |

Rally Bike, worst case (CALCULATED): the scan of the sprite list is 2048 clocks (29.3 us); 34 reads one after another at 457 ns are 15.5 us; together
44.8 us of 64.3 us, with no overlap counted. It holds while a read stays under about 1 us. `scu_ddram` counts a restarted prefetch in `err_pf`.

The ROM download goes to SDRAM and block RAM; no loader takes `ioctl_addr` at the end of a download as a length.

## RAMs

`rtl/mem/dual_port_ram.vhd` (altsyncram, two-port with an enable a port) becomes `de25/rtl/dual_port_ram_a5.vhd` and `.sv` on the framework's inferred
`a5_tdp`. Every instance has both ports on one clock. The enable gates the write and holds `q` in a register beside the RAM, because Agilex 5 infers
no true dual-port RAM with a live clock enable. A word one port reads while the other writes it is not defined on either board.
`rtl/ddram_arb.sv`'s FIFO says M20K. M20K count: not estimated.

## Other edits under `MISTER_DE25`

- Declarations moved ahead of their first use (`Arcade-Toaplan1.sv`, `rtl/mem/cache.v`, `tile_cache.v`, `rtl/savestate/savestates.sv`).
- Nets assigned in `always` blocks declared `logic` or `reg` (`rtl/chip_select.v`, the save-state files, four nets of the top).
- `default_nettype none` left out; fx68k's `Irc` is `logic` (error 13458).
- OSD: `SYS_LW_CAPS` in field 1; the two sync position entries, which move analog sync only, are gone. Their status bits are unused.
- `SDRAM_CLK` from `de25_sdram_clk`; the PLL's lock through two flops of `clk_sys`.

## Framework's `sys/`

The import took the framework's `sys/` in place of upstream's. **What upstream had changed in `sys/` was not reviewed** (recipe step 3).

## Macros

As `Toaplan1_DE25.qsf` sets them: the shell's (`MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`, the four
`MISTER_OCRAM*` with `FIO_GAP=7`: a ROM word leaves every 28 clocks, a write and a refresh take about 13), `MISTER_DE25_DDRAM_LL` for the turned
picture, and the DE10 project's `MISTER_FB` and `PAUSE_OUTPUT_DIM`. With the fast DDR port and a core that also reads DDR: the framework's note
C13 (BUSY stays high while a long read delivers) is corrected in this framework's `sys/de25/ddr_ll.sv`: BUSY only answers a command.

## ROM indices

From `releases/*.mra` (the Truxton file read in full; the others only for their indices: all use 1, 0, 3):

| Index | Contents |
|---|---|
| 1 | one byte, the board id (bit 4: no scroll debug). Sent first |
| 0 | the ROM image: program at 0x000000, tiles at 0x080000, sprites at 0x180000, sound CPU at 0x280000; Truxton ends at 0x284000 |
| 3 | high score configuration (`rtl/hiscore.sv`) |
| 4 | NVRAM, the high scores (372 bytes for Truxton) |
| 254 | DIP switches |

## Licences (read from the first 60 lines of each listed core file)

LGPL 29, BSD 7, GPL-2 4, GPL-3 3, MIT 3, no licence line 22. The repository's `LICENSE` is GPL-3. Reported, not judged.
Without a line: `rtl/chip_select.v`, `ddram_arb.sv`, `dw/demonwld_ika32010_dsp.sv`, `hd647180_bus.sv`, `hiscore.sv`, `mem/rom_controller.v`,
`modules/IKA32010/src/IKA32010.sv`, `modules/fx68k/*.sv` (3; each module folder has its `LICENSE`), `opl2_fpga_MiSTer/src/afifo.v`,
`cdc_vector_handshake_continuous.sv`, `synchronizer.sv`, `savestate/*.sv` (5), `scu.sv`, `scu_ddram.sv`, `t1_ss.sv`, `video_timing.v`.

## Checks

| Check | Result |
|---|---|
| `tb/de25/static.sh`, `toaplan1_de10_same.sh`, `port-check.py --pre`, `lint-a5.sh --strict` | pass |
| `md-import.py elab` | 0 findings |
| `tb/de25/toaplan1_top.sh` | pass; the yosys driver check treats fx68k, IKA32010, the OPL2's `control_operators` and T80pa as black boxes |
| `tb/de25/toaplan1_sdram.sh` | pass, 9 planted faults seen |
| `tb/de25/toaplan1_ram.sh` | pass (against a model of `altsyncram`, not Altera's), 2 planted faults seen |
| `n_emu.sh`, `n_rotate.sh` | **not written, not run** |
| second review by another model | not done |

## Risks and owed

- The SDRAM phase (above). A board trial is owed.
- Upstream text that only Quartus 17 has built: fx68k's struct written both ways, initial values beside `always_comb` in the OPL2, an initial block
  beside the TMS320C10's RAM, a latch in the OPL2's envelope generator. The first Quartus Prime Pro build shows whether they pass.
- The DE10 project now builds with the framework's `sys/`: a Quartus 17 build and a DE10 board check are owed.
- Board test plan: Truxton (vertical, rotation), Zero Wing, Demon's World (TMS320C10), Fire Shark (sound latch), Rally Bike (sprites from DDR),
  a save and restore, high scores, the 17.5 MHz CPU setting.

## Size (EST)

Not estimated: no DE10 fit report was read.

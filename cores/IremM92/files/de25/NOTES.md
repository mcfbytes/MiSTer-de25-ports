# IremM92 on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 39,485 ALMs, 254 M20K blocks. Games that started and showed the right picture: Blade Master (World), Gun Force II (US), Gunforce - Battle Fire Engulfed Terror Island (World), Hook (World), In The Hunt (World), Lethal Thunder (World), Major Title 2 (World, set 1), Mystic Riders (World), Ninja Baseball Bat Man (World), R-Type Leo (World), Superior Soldiers (US), Undercover Cops (World). Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, benched and elaborated. Not built: no Quartus run, no board run.**

Base: `68a4683`, upstream's `MiSTer-devel/Arcade-IremM92_MiSTer` at `68a4683`, unchanged. Framework: Template_MiSTer `5c409db`, copied unchanged in one
commit. Project: `IremM92_DE25`; the DE10 project is `Arcade-IremM92.qsf`.

**The DE10 project now builds with the framework's `sys/`**, not upstream's copy. Owed before a DE10 release from this branch: a Quartus 17 build and a DE10 board check.

## Clocks

| PLL output | Use | DE10 | Here |
|---|---|---|---|
| `outclk_0` | SDRAM controller, tile and sprite fetch | 120.000000 MHz | 120.000000 MHz |
| `outclk_1` | the core | 40.000000 MHz | 40.000000 MHz |
| `outclk_2` | the SDRAM's clock pin | (altddio_out) | 120.000000 MHz, 5208 ps later |

All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. The CPU, pixel and sound enables are
the core's own fractional enables, unchanged. The PLL's lock goes through two flops of `clk_ram` before it starts the controller.

## SDRAM

Chip IS42VM16320G-6 at 1.8 V: tRCD 18 ns, tRP 18, tRAS 42, tRC 60, tRFC 80. The controller (`rtl/sdram.sv`, under
`MISTER_DE25`) differs from the DE10 text:

- tRCD is three clocks, not two; a write waits one clock more for tRAS; tWR + tRP, tRP and tRFC have the clocks they need.
- A requested REFRESH is taken only when one is due (400 clocks), not at every request. Without this the sprite fetch was
  late (`irem_deadline.sh`: clock 31).
- DQ is a registered value and an enable that lasts one clock longer than its WRITE; the start-up sequence gives tRFC between its commands.

`tb/de25/irem_sdram.sh`, strict chip model, 6000 requests a channel at four sets of pad delays: no chip fault, no wrong word; eight planted faults
seen.

**Phase.** The clock pin is 5208 ps (225 degrees) behind the controller's clock; it was 2083 ps in this port's first text. Reading wants it early
(2T - phase >= tAC + clock out + data in), holding a command wants T - phase >= 1 ns plus the skew. What the pads take was read from the timing
reports of eleven finished ports on this board: clock out + data in 1.6 to 4.3 ns, the command pins up to 0.9 ns behind the clock pin, an estimated
1.4 ns ahead of it at most, and the pads' release about 3 ns ahead. So the word stays driven one clock longer than its WRITE (`dq_keep`), and the
phase is about T - 3 ns, T being 8.33 ns. SIMULATED on the strict chip, `tb/de25/irem_sdram.sh`:

| Clock out + data in | Pins behind the clock pin | Clock pin behind the pins | Phases that pass |
|---|---|---|---|
| 0.2 ns | 0.0 ns | 0.0 ns | 6 to 7 ns |
| 1.6 ns | 0.0 ns | 0.0 ns | 4.5 to 7 ns |
| 4.3 ns | 1.1 ns | 0.0 ns | 3 to 6.5 ns |
| 1.6 ns | 0.0 ns | 1.4 ns | 4.5 to 5.5 ns |
| 4.3 ns | 0.0 ns | 1.4 ns | 2 to 5.5 ns |

The first row is only swept: no fit on this board was that fast. At the 2083 ps no row passes. `IremM92_DE25.sdc` constrains the pins (0 to 0.5 ns of trace each way is an
estimate) with one clock more of hold for the output enable. Quartus has not read it: in the first build, see that the report covers `SDRAM_*`,
that no critical warning names this file, and that the data and enable registers sit in the pads. A board trial is owed.

### Deadlines

Every access takes about two clocks of `clk_ram` more than on the DE10, and more under load.

- **Sprites** (channel 2): asked every 36 clocks, the line buffer takes the word at clock 30. `irem_deadline.sh`, other
  channels always asking: latest 29 of 87577 fetches (DE10 26). One clock of margin, so `rtl/ga22.sv` also holds the
  line buffer's write enable until the word is there (one 40 MHz clock later, the DE10 timing otherwise). The gate is
  elaborated, **not simulated**.
- **Tiles** (channel 1): three fetches in 8 pixels, each due 144 clocks after its request; the worst ch1 latency seen in
  `irem_sdram.sh` was about 40 clocks. By reading the code and these numbers, not simulated with GA23.
- **Main CPU** (channel 3): a cache miss stops its enables and `rtl/m92.sv` (`deferred_ce`) gives them back afterwards, so
  it loses no cycles; the order against video within a few cycles can differ from the DE10.
- **GA20 samples** (channel 4): at the sample rate, far longer than any latency seen.
- With all channels asking all the time the DE25 serves 265222 other requests while the DE10 serves 356122 (74 %). The
  core asks for far less than that by the reckoning above; this is not a measurement of the core.

## DDR

- ROM download (`rtl/rom.sv`, the .mra's `address="0x30000000"`): at load time only, no deadline. Here `DDRAM_RD` is held
  until a clock with BUSY low takes it, and one is taken off the length (this `hps_io` adds one at the end of a download
  without data).
- Screen rotation (framework `screen_rotate`): writes the picture; turning only.

## RAMs

| RAM | DE10 | Here |
|---|---|---|
| `dualport_ram` (EEPROM, four line buffers) | inferred, both ports on one clock in every instance | `a5_tdp` |
| `singleport_ram`, `singleport_unreg_ram` | altsyncram | inferred M20K, same latency |
| `objram` (512 x 64, byte enables) | altsyncram | four inferred 512 x 16 lanes |

`tb/de25/irem_ram.sh` compares them with the DE10 text, or with a model of the altsyncram form. No M20K estimate.

## ROM indices (from the .mra files in `releases/`)

| Index | Content | Length |
|---|---|---|
| 0 | game ROMs with their region headers, through DDR at 0x30000000 | by game |
| 254 | DIP switches | up to 8 bytes |
| 1 | EEPROM (nvram), Major Title 2 | 8192 |
| 3 | high score configuration | by game |
| 4 | high score data (nvram), the other games | 49 to 236 |

The order in each parent .mra is index 0 first; 255 is the cheat file.

## Macros

As the import wrote them in `IremM92_DE25.qsf`; `MISTER_DE25_DDRAM_LL` because the core uses HQ2x and drives `DDRAM_RD`.

## Other changes under `MISTER_DE25`

- OSD: `SYS_LW_CAPS`; the two analog sync position entries removed, offsets held 0.
- Declarations moved above their first use; `output logic`; initial values out of `always` blocks.
- `rtl/nec_core/v33.sv`: `do_work`, `cond` and `pop_idx` are set on every pass, as the V33 behaves. The DE10 text gives
  them only an initial value; whether Quartus 17 applies `do_work = 1` once or on every pass was not checked. If once, a
  `REP` string move with CW = 0 would stop the later ones there, not here.
- `rtl/ga20.sv`: two negative filter coefficients written as literals (Quartus Prime Pro's conversion of negative reals).
- Inputs left open upstream tied to what the DE10 build gives them (GA21 `reset`, pause `r`/`g`/`b`, hiscore RAM ports);
  nets never driven tied 0; package imports added; unused VHDL V30 left out of the file list.
- `rtl/cheatengine.sv`: parameters in the header, loop variables given a value first.
- `IremM92_DE25.qsf`: `ALLOW_SYNCH_CTRL_USAGE OFF` for the SDRAM controller.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre IremM92_DE25` | pass |
| `lint-a5.sh --strict --allow-missing` | pass (31 listed: pins without a baseline) |
| `tb/de25/static.sh` | pass, 17919 checks |
| `tb/de25/iremm92_de10_same.sh` | pass, 223 checks |
| `tb/de25/irem_top.sh` (Verilator, slang, yosys on `de25_top`) | pass; with `F`, before the last edits, 4 planted faults found |
| framework files equal `5c409db` | **fail by line endings only**: this repository stores the CRLF files as LF; with CR removed all 118 files of `sys/` are equal |
| `tb/de25/irem_sdram.sh` | pass |
| `tb/de25/irem_deadline.sh` | pass |
| `tb/de25/irem_ram.sh` | pass |
| whole core beside the DE10 text, a rotation bench | **not run** |
| Quartus, a board, a real game | **not run** |

In `irem_top.sh` yosys reads the V33 and the VHDL V35 as black boxes (its slang front end fails inside the V33), so their
insides are checked by Verilator and slang only. `irem_top.allow` also passes over pins upstream leaves open, a loop index
shared by the two ports of `a5_tdp`, and one `Hq2x` net of the framework.

## Risks and the first board test

- The SDRAM phase: never tried on a board. Load a game first; if it fails, adjust `de25/core_mhz`.
- Sprites and tiles under load: watch a busy scene for broken or missing lines.
- CPU timing: the V33 runs at 40 MHz with no multicycle constraint, as upstream. See what the STA says.

## Licences

Read from the headers of the files the DE25 build lists. The repository has a `LICENSE` (GPL version 2).

| Licence named in the file | Files |
|---|---|
| GPL-2.0-or-later | 22 |
| GPL-3.0-or-later | 26 |
| copyright line, no licence | 1 (`rtl/nec_core/nec_divider.sv`) |
| none | 14 |

Files with no licence text: `rtl/jtframe_frac_cen.v`, `rtl/rom_cache.sv`, `rtl/vshrink.sv`, `rtl/irem_video.sv`,
`rtl/nec_core/{types.sv,alu.sv,bus_control_unit.sv,nec_decode.sv,v33.sv,enums.svh,opcodes.svh}`, `rtl/v35/{v35.sv,core.vhd,divider.vhd}`.

## Framework requests

None.

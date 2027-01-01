# Pokemon Mini on the DE25-Nano: port notes

First Quartus build (2026-12-24, text of 01b8843): 18,092 ALMs (39 %), 70 M20K, 41 DSP. Timing met: worst setup
+0.162 ns on `hdmi_tx_clk`, worst hold 0.000 ns. Core clocks: +4.460 ns at 40 MHz, +4.646 ns at 32 MHz.

The framework is now Template_MiSTer `de25-framework-next` 206dc07 plus the `OSD_STATUS` commit. The text below was written
before that import and this build: its sizes are estimates, and what it says 152b982 lacks or gets wrong is from before the import.

Status: ported, elaborated and simulated, **built. Run on a board as `de25-pokemonmini-20261225`: starts.** "Checks" says what ran and what is owed. The framework is the Template's
`de25-framework` branch at 152b982, in one commit of its own. The base is upstream's 4c0baf3.

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file only the DE25
build lists (`tb/de25/pm_text.py` compares the token streams). `sys/` is the framework's newer copy, not upstream's: see "The DE10
revision".

**One behaviour differs from the DE10-Nano on purpose:** the 32 kHz timers and interrupts lose nothing here ("The 32 kHz clock").

## The DE10 revision

`pokemon_mini` (`pokemon_mini.qsf`; the repository's name is not the revision's).

- **SDC:** one, `pokemon_mini.sdc`, listed in both `pokemon_mini.qsf` and `files.qip`. Dropped: `de25/sdc_disposition` says why.
- **Macros:** none. All four `VERILOG_MACRO` lines are commented out. Its SignalTap settings (`stp1.stp`) are not carried over.
- **A DE10 build from this branch is not identical to upstream's.** The framework commit brings a newer `sys/`. With every macro off, the
  tokens of `arcade_video.v`, `audio_out.sv` (upstream: `.v`), `hps_io.sv`, `mcp23009.sv`, `sys_top.v` and `yc_out.sv` differ from
  4c0baf3's, and `ascal.vhd`, `sys_analog.tcl` and `sys.qip` have unguarded changes. A DE10 release from here is also a `sys/`
  update, to be tested as one. `pm_text.py` leaves `sys/` out.

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_ram`: SDRAM controller | 40 MHz | 40 MHz | 0 ppm |
| `outclk_1` | `clk_sys`: the console, `CLK_VIDEO` | 32 MHz | 32 MHz | 0 ppm |
| `outclk_2` | `SDRAM_CLK` | `clk_ram` inverted at the pin (12.5 ns) | 40 MHz at 7 ns (100.8 degrees) | 0 ppm |
| none | 32768 Hz | `clk_rt` / 128 = 32771.5 Hz (+107.9 ppm) | an enable of `clk_sys`, 32768 Hz | 0 ppm |

- `de25/core_mhz` holds the line. 50 MHz x 64 = 3200 MHz, divided by 80, 100 and 80 (`de25/tools/pll-search.py`; the IP may choose
  other counters with the same result). Integer mode, no reconfiguration, no second mode.
- The reference is the 50 MHz board clock at BF23. No core clock takes the trimmable V16 input.
- Enables are upstream's: 4 MHz (/8), the CPU and PRC at 2 MHz (/16), the pixel at 6.4 MHz (/5), 407 x 262, 60.0184 Hz (above 60 Hz:
  see C9 in "Framework faults that touch this core").
- PLLs: 4 of 11 (`pll_ddr`, `pll_pix`, `pll_audio`, the core's), at the sites the SNES port uses.

### The 32 kHz clock

Upstream makes `clk_rt` (4.194756 MHz) with the PLL and crosses to and from `clk_sys` without synchronisers. It loses events
there (simulated, `tb/de25/pm_rt.sh`, 10 s, ideal clocks; the DE25 text beside it lost none):

- `timer.sv` samples a 238 ns pulse every 250 ns: 312,490 of 327,680 ticks arrived (4.6 % missed), so timers on that oscillator run slow;
- `timer256.sv`'s interrupts are 238 ns pulses that `irq.sv` samples every 500 ns: of 320, 80, 20 and 10 at 32, 8, 2 and 1 Hz,
  151, 37, 9 and 4 arrived;
- multi-bit counters are read across the clocks.

Which events are lost depends on the PLL's phase, so there is nothing exact to copy. Here `clk_rt` is gone. `pokemon_mini.sv`
adds 128 on each 4 MHz enable and wraps at 15625: 4 MHz x 128 / 15625 is 32768 Hz. The pulse is one `clk_sys` wide and
falls on the 4 MHz enable; a `timer256` interrupt is held until the CPU enable takes it. The three modules keep their logic.

**For the owner:** games that use the 256 Hz timer or a timer on the slow oscillator will see more interrupts than on the
DE10-Nano, as on the real machine. The same fix would serve the DE10-Nano core.

## Memory plan

- **SDRAM:** the cartridge, up to 2 MB, byte reads.
- **DDR: not used by the core.** The scaler has the port to itself; `MISTER_DE25_DDRAM2` is not set.
- **Block RAM:** the rest.

### SDRAM controller (`de25/rtl/cart_sdram.sv`, in place of `rtl/sdram.sv`)

A new file, because upstream's read request is `clk_sys` itself used as data (pokemon_mini.sv, `ch0_rd`), and its address and data
cross between the clocks in as little as 3.1 ns. Address map, byte masks, mode register (CAS latency 2, burst 1) and the rule
that a repeated read becomes a refresh are upstream's.

- **Requests** are toggles made in `clk_sys` with the address held beside them, taken by registers in `clk_ram`. Both clocks are from
  one PLL, so the crossings are timed; the closest edges are 6.25 ns apart.
- **A read** starts at each 4 MHz enable + 1. The address moves on the falling edge at the CPU's enable; the byte is registered in
  `clk_sys` 234 ns after that, and the CPU or PRC uses it at 500 ns. That is 265 ns to spare (upstream: 103 ns).
  The byte arrives earlier than on the DE10 and is used at the same clock, so nothing the CPU sees moves.
- **Spacing** at 25 ns a clock: ACTIVE to READ 1 clock (chip: 18 ns), one access in 6 clocks = 150 ns (tRC 66, tRFC 80).
- **Start-up:** `locked` through two flops, 256 us, PRECHARGE ALL, 9 AUTO REFRESH, LOAD MODE. Upstream sends no refresh there.
- **Refresh:** due 6.4 us after the last one, before any waiting write, so a download is refreshed too (upstream: none in a download).
  The longest gap in the simulation is 6.85 us; the chip asks for one in 7.8 us on average.
- **Download:** `ioctl_wait` rises in the clock of `ioctl_wr`. A byte takes 2 `clk_sys` more, 7 with a refresh in front of it.
- **Pins:** data out, its enable and data in are registers that load on every clock. The top's `'Z` on all SDRAM pins, a second driver
  of each, is left out.

**Phase.** The data pins are sampled two clocks after READ leaves; upstream samples three after. With tAC 8 ns, tOH 2.5 ns and the
board's round trip of 4 to 5.5 ns (worked back from the NES and N64 ports' board results), sampling at two clocks works for
phases of about 2 to 11 ns (simulated: "Phase window"), and the setup margin at 7 ns is 4.0 to 5.5 ns. Upstream's sample point would leave about 1 ns of
window. The chip's and the board's figures are not measured on this core. Sweep on the board: 3, 5, 7, 9, 11 ns.

Phase window, `sh tb/de25/pm_sdram.sh --table`, phases of 1, 2, 3 ns and then each 2 ns to 23 ns:

| Round trip | Phases that pass |
|---|---|
| 0 | 2 to 15 ns |
| 2 ns | 2 to 13 ns |
| 4 and 5.5 ns | 2 to 11 ns |
| 7 ns | 2 to 9 ns |
| 8.5 ns | 2 to 7 ns |

**The window holds only if the pin registers are in the I/O cells.** The SDRAM pins have no delay constraint (`FAST_*_REGISTER` in
`de25/de25_pins.tcl` only), and the fitter just warns when it cannot place one there. It has to duplicate `dq_oe` (one
register for 16 enables) and `SDRAM_A[12:11]` (also DQMH and DQML). Do "First-fit checks" before any sweep.

### Block RAM

| RAM | Shape | M20K (estimate) |
|---|---|---|
| EEPROM | 8K x 8, two read addresses, one write port in the DE25 text | 8 |
| BIOS (`verilator/data/freebios.hex`), work RAM | 4K x 8 each, `de25/rtl/pm_spram.sv` on the framework's `a5_spram_sz` | 4 |
| Frame buffers | 4 of 768 x 8 | 4 |
| LCD RAM | 1188 x 8, two read addresses | 2 |
| Video mixer | line buffers | 7 |

- `pm_spram` leaves a read in the clock of a write undefined; upstream's gives the new data. No site depends on it: the CPU's write
  strobe is one clock and the PRC holds its address 16 clocks after one; `pm_cpu.sh` gives the DE25 side wrong data there.
- The microcode (`rom/rom.mem`, 2048 x 36, and `rom/translation_rom.mem`, 768 x 11) is read without a register and becomes logic, as
  on the DE10.
- **Check in the first synthesis report** ("First-fit checks") that `rom/rom.mem`, `rom/translation_rom.mem` and `freebios.hex` were read (the paths are from
  the project directory). A missing microcode file is a dead CPU and only a warning.

## Changes for Quartus Prime Pro

- 78 names were used before their declaration. The declarations are moved up under the macro. `cart_download` and `bios_download` were
  the dangerous ones: an undriven net there means a ROM load never resets the core.
- `BUS_COMMAND_*`, `ALUOP_*` and `ALU_FLAG_*` are enums outside any module, which other files are not expected to see. They are
  `localparam`s in `de25/rtl/pm_defs.vh`, included in each module that uses them.
- `s1c88.sv`'s task names the CPU's own registers as `s1c88.A` and so on; the DE25 text has no prefix.
- The frame blend's index `fb_read_index-1` relies on wrapping a 2-bit value that an integer has widened; it is cast to 2 bits.
- `minx`'s `lcd_read_column` is driven by an instance: a plain output. Eleven unused interrupt lines and `F` are tied to 0, and
  `bus_request` and `bus_ack` in the top, which upstream never connects.
- `ALLOW_POWER_UP_DONT_CARE` is OFF (upstream: ON): the CPU's BA and HL and the `irq` registers have no reset.

## Host links

| Traffic | Carrier here |
|---|---|
| Cartridge and BIOS files (index 1 and 0) | OCRAM mailbox (`MISTER_OCRAM_FIO`) |
| OSD | OCRAM mailbox (`MISTER_OCRAM_OSD`) |
| The pad | lightweight bridge (`MISTER_LW_PAD`) |
| EEPROM saves (16 sectors), clock, rumble, status | serial link |

- `MISTER_OCRAM_FIO_GAP` is 5: the lane must see the wait within GAP - 3 = 2 clocks of `ioctl_wr`; it is there in the same clock.
- `MISTER_DE25_VIDEO` is the picture and sound; `MISTER_DE25_SI5332` lets the display clock be trimmed (it touches no core clock).
- Not set: `MISTER_LW_EVT` and `MISTER_LW_OSD` (the host does not serve them on this board), the sector and mount slots (one 8 KB save),
  `MISTER_DE25_DDRAM2` (no DDR client), `MISTER_DUAL_SDRAM` (it stops the build).
- The core has no savestates (a TODO upstream) and no infrared. Nothing is lost for want of pins except analog video.

## Timing (`PokemonMini_DE25.sdc`)

- `pokemon_mini.sdc` had no exception to port.
- False path to the first flop of the `locked` synchroniser.
- Setup 2, hold 1 from the ALU's operand registers `alu_A` and `alu_B`: the divider is behind them. They load on a CPU enable and are
  used 500 ns later: `s1c88.sv` writes them on the falling edge of an enable with `pk` = 1, `data_out` takes them only with `pk` = 0, and
  the flags only on the next `pk` = 1. The exception allows 47 ns to a rising edge and 62.5 ns to a falling one. There is
  no exception on `alu_op`, whose path to the data bus can be a real half clock.
- Many registers load on the falling edge, so paths of 15.6 ns run through the microcode logic. If they do not close, those that both
  start and end on the CPU's enable can take a multicycle; each one needs the same proof first.

## Size

No fit report of the DE10 build was found. These are estimates by shape and by comparison; they may be 30 % off.

| | Estimate | Device | |
|---|---|---|---|
| ALMs | 16,000 to 22,000 | 46,800 | 35 to 47 % |
| M20K | 70 to 75, the core's about 25 | 358 | 21 % |
| DSP | about 40 | 188 | 21 % |
| PLLs | 4 | 11 | |

A first fit far below 14,000 ALMs means a dead net, not a good result.

## Checks

| Check | Result |
|---|---|
| `python3 -I de25/tools/port-check.py --pre PokemonMini_DE25` | passed, 0 findings |
| `sh de25/tools/lint-a5.sh --strict --allow-missing` | PASS, 30 listed, none in the core |
| `sh tb/de25/static.sh` | PASS, 10712 checks |
| `python3 -I tb/de25/pm_text.py` | PASSED: 10 changed files equal to the base's with the macro off, under 26 macro sets; 671 declarations above their first use; the data files are there, the BIOS checksums good. Three planted faults were caught |
| `sh tb/de25/pm_top.sh` | PASSED: `de25_top` elaborates with the qsf's macros and files, Verilator 0 errors; `emu` in yosys: no undriven or doubly driven net of the core; 3 planted faults caught |
| `sh tb/de25/pm_sdram.sh` | PASSED: 0 errors at the four enable positions; 7 planted faults caught |
| `sh tb/de25/pm_rt.sh 10000` | PASSED: no tick, interrupt or second lost in 10 s |
| `sh tb/de25/pm_cpu.sh` | PASSED: outputs and CPU registers equal to upstream's on every clock edge, 200 ms of the free BIOS and three runs of random code (573 to 598 of the 604 opcodes in use, each); 3 planted faults caught |
| The framework's `tb/de25/de10_same.sh` | **not run**: it cannot run in this repository (below). `pm_text.py` stands in for it on the core's files only |
| `sh de25/tools/lint-a5.sh --strict` without `--allow-missing` | **not run**: needs the vendor baseline (`de25/tools/fetch-baseline.sh`) |
| Quartus synthesis, fit, timing; any board | **not run** |

What the elaboration leaves, each explained in `pm_top.sh`: `irq.sv`'s `bus_address_out` is undriven and read by nothing (upstream's);
two 2-bit values are tested for zero; the blend's division by 255 fits its 8 bits. In the framework's `sys/`: `hq2x.sv`'s input `mono` is
open and unread at this core's `HALF_DEPTH` of 0, and 49 names are used before their declaration.

The benches need iverilog 12 (`pm_sdram.sh`, or `DE25_TB_IMAGE`), Verilator 5 (`pm_rt.sh`, `pm_cpu.sh`), and GHDL, Verilator and yosys with
slang (`pm_top.sh`). They do not cover: `pokemon_mini.sv`'s own logic running (it is elaborated only, and `pm_sdram.sh` copies its strobes), the
save's sectors, the video, and a game in the SDRAM model with the CPU.

`de10_same.sh` needs the Template's commit fcdd6ff, which this repository does not have. Run here on 4c0baf3 it would fail on
the newer `sys/` ("The DE10 revision"). The Template's result holds here because `sys/` equals 152b982's.

### First-fit checks

No tool of the framework makes these yet (C3, C5). Repeat the second one for every fit whose phase result is to be trusted.

1. `rom/rom.mem`, `rom/translation_rom.mem` and `freebios.hex` were read (the synthesis report).
2. The SDRAM registers are in the I/O cells: `grep -E '^; (Name|SDRAM_)' output_files/PokemonMini_DE25.fit.rpt`. In the tables with
   the columns Input Register, Output Register and Output Enable Register, every `SDRAM_DQ` row reads yes, yes, yes, and every
   `SDRAM_A`, `SDRAM_BA`, `SDRAM_DQMH`, `SDRAM_DQML`, `SDRAM_nRAS`, `SDRAM_nCAS` and `SDRAM_nWE` row has yes under Output Register.
   `SDRAM_nCS`, `SDRAM_CKE` (constants) and `SDRAM_CLK` do not count.
3. No "constraint is not applied" line from `PokemonMini_DE25.sdc`, and no unconstrained clock, in the timing report.

## Risks

1. **`cart_sdram.sv` is new logic**, simulated against a model with assumed chip figures, never on a chip. Answer: board test 1.
2. **The SDRAM phase** is calculated and simulated, not measured. Sign: garbage or a crash after the BIOS. Answer: the sweep.
3. **Half-clock paths** through the microcode logic. Sign: setup failures into `emu|minx|cpu`. Answer: "Timing".
4. **More interrupts than on the DE10** could show a fault that the lost ones hid. Sign: a game that behaves otherwise than on the DE10.
5. **Division by zero** gives what the tool's divider gives (upstream bug 3), which may differ between the two tools.

## Framework faults that touch this core

The framework at 152b982 has known faults, numbered C1 to C33 in its audit of 2026-12-24. They are being fixed there, not here.

| | Touches this core because |
|---|---|
| C1, C2, C3, C17, C18, C19 | the build script can report success on missed timing, unapplied constraints or an old image: read the reports by hand |
| C4 | `port-check.py` does not read the DE10 `.qsf`, and `pokemon_mini.qsf` holds an SDC. Settled by hand: "The DE10 revision" |
| C5 | nothing checks the SDRAM I/O-cell registers: "First-fit checks" |
| C8 | `vsync_adjust=2` uses one frame buffer before the loop is in phase. At this rate, pulling in one frame takes 7 to 10 s (arithmetic); the picture tears until then |
| C9 | 1080p cannot follow a core above 60.000 Hz: below |
| C10, C11, C31 | a refused video mode changes the timing all the same; the HDMI chip ignores most picture settings; a retry of the pixel PLL that works is reported as a timeout |
| C16 | the shell is 11.7K to 13.2K ALMs, not 10K; the estimate in "Size" allows for it |
| C23, C26, C27 | LEDs inverted; the mailbox after `clk_sys` stops or `pll_ddr` loses lock: every core with the mailbox |

**C9 here.** 2200 x 1125 x 60.0184 Hz needs 148.545 MHz; the limit is 148.500, so the request is refused. With `vsync_adjust=1` a
frame is then dropped about every 54 s, where a DE10-Nano follows the core. A total of 2199 x 1125 (one pixel less front porch) needs
148.478 MHz and fits. With `vsync_adjust=2` the loop is 306 ppm short, inside its window of about 2000 ppm, so it may hold
the core after the refusal; that is by reading only. 720p is well under the limit.

Do not apply: C7 and C14 (the core uses `video_mixer`, not `arcade_video`, `screen_rotate` or `video_cleaner`), C12 and C15 (no
mailbox sector slot; `sd_lba` also holds from request to acknowledge), C13, C25 and C28 (no DDR client), C20 (the SDC creates no clock),
C21 (no `sd_card`), C22 (no ADC input), C24 (no UART), C29 and C30 (no mount or lightweight sector slot), C32 (no frame buffer of its own).

## Framework requests

None beyond the faults above.

## Upstream bugs found (nobody was contacted)

By reading, and 4 also by simulation. 1 to 3 are the same on both boards; 4 to 8 do not apply to the DE25 text.

1. `rtl/alu.sv`, DIV: the remainder is `A[7:0] % B[7:0]`, but the dividend is the 16-bit HL. HL = 300, A = 7 gives 2, not 6.
2. The same lines test the overflow flag before computing it, so HL is replaced when the quotient overflows.
3. Division by zero raises no exception (`not_implemented_divzero_error`).
4. The 32 kHz crossings: ticks and interrupts lost ("The 32 kHz clock").
5. `pokemon_mini.sv`: the cartridge's read request is `clk_sys` used as data.
6. `rtl/sdram.sv`: no refresh in a download and none before LOAD MODE.
7. `pokemon_mini.sv`: every SDRAM pin is also assigned `'Z`.
8. `pokemon_mini.sv`: `bus_request` and `bus_ack` are not connected, so the LEDs never show them. (Tied to 0 here, the same result.)
9. `rtl/prc.sv`: `bus_request` has no reset. `rtl/rtc.sv` counts whatever its enable bit says. Both kept.

## Board test plan

In this order; each step needs the one before it. No ROM or BIOS file is in this repository but the free BIOS upstream ships.

1. After "First-fit checks": an SDRAM tester at 40 MHz at the five phases above, hot and cold.
2. No cartridge: the free BIOS runs, picture and OSD.
   1080p with `vsync_adjust` 0, 1 and 2 for five minutes each at 2200 and, if the host allows it, 2199 pixels a line: count
   dropped frames and tears ("C9 here").
3. Pokemon Party Mini, then Pokemon Pinball Mini: picture, sound, all buttons, the shock input. An hour without a stop (refresh).
4. Pokemon Puzzle Collection, Pokemon Zany Cards, Pokemon Tetris, Pokemon Race Mini, Pichu Bros. Mini, Togepi's Great
   Adventure, Pokemon Breeder Mini: each to its first level; compare speed and sound with a DE10-Nano beside it.
5. The clock, in a game or BIOS that shows it: the host's time after a load, and 24 hours later still right within the few seconds
   that the board's crystal allows.
6. The EEPROM: save, reload the core, the save is there; a second game's save does not touch the first.
7. Rumble on a pad that has it.
8. Frame blend on and off, all palettes, the zoom modes, the scandoubler effects.
9. An original BIOS as `boot.rom`; loading a second game over a running one, ten times.
10. A 2 MB homebrew image, for the upper address lines.

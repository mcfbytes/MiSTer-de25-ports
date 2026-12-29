# Atari Lynx on the DE25-Nano

**Status, 2026-12-29: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano (starts, sound, controls).** Size: 21,858 / 46,800 ( 47 % ) ALMs, 162 / 358 ( 45 % )
M20K blocks. The framework is Template_MiSTer 424dffe.
Everything below was written before the first build. Where it says "not built", "not run on a board" or "152b982", it describes that time.

Before the first build, 2026-12-24: Status: **ported, not built, not run on a board.** Quartus has not read this revision. `de25_top` elaborates with this core's macros, and the SDRAM controller
and the RAM pass their benches ("Checks"). What is said below about the rest of the behaviour comes from reading the source; every size and time is a calculation or an estimate, and says which.

Upstream base: `fa30cfc`. Framework: Template_MiSTer at `152b982`, copied unchanged in one commit. The revision is `AtariLynx_DE25`.
The DE10 text is upstream's: `tb/de25/lynx_de10_same.sh` compares the token streams of the three Verilog files changed; no VHDL file is changed.
`sys/` is the framework's, from a newer Template than upstream's release, so a DE10 build of this branch is not upstream's bit for bit.
The DE10 revision is `AtariLynx`: its `.qsf` sets no macro and names no SDC of its own; `files.qip` has the one SDC ("Clocks").

## What is different from the DE10-Nano

| Feature | Here |
|---|---|
| Console, turbo, all fast-forward speeds, savestates, rewind, cheats, rotation, 240p, frame buffers, flicker blend, overlay | kept |
| ComLynx on the user port, and through the HPS UART (`UART62500` in `CONF_STR`) | **out: the board has no user port and the framework has no UART to the HPS.** The menu's UART entry is not offered |
| Analog video (VGA, composite, S-Video), direct video, S/PDIF, analog audio | **out: the board has no such outputs.** Picture and sound are on HDMI |
| CRT H-Sync Adjust, CRT V-Sync Adjust | not in the menu here: they move the picture on a CRT only (below) |
| Video Timing for YC | kept: it changes the raster from 445 x 270 to 452 x 265, 59.19 to 59.37 Hz, which HDMI shows too |
| Loading a cheat file while a game runs | no longer reads the SDRAM ("SDRAM") |
| Work RAM, register shadow | the same behaviour in another form ("Block RAM") |

The two CRT options change nothing after the scaler: `ascal` never reads its `i_hs` and finds the picture by the data enable. `HShift` moves only the sync pulses, always inside the
blanking. `VShift` moves the vertical blanking in 240p mode only, and `px_addr` is held at 0 during it, so the content moves along.

The shell ties `USER_IN` and `UART_RXD` to 1, so ComLynx idles high and the Lynx hears its own transmitter, as on a DE10-Nano with nothing plugged in.

## Clocks

| Output | Use | DE10-Nano | Here | Error |
|---|---|---|---|---|
| `outclk_0`, `clk_sys` | console, SDRAM controller, video, DDR port, `hps_io` | 64.000000 MHz | 64.000000 MHz | 0 ppm |
| `outclk_1`, `clk_ram` | not used on the DE10-Nano; here the SDRAM chips' clock | 64 MHz | 64.000000 MHz, 11500 ps late | 0 ppm |

- `de25/core_mhz` is `64.000000 64.000000@11500ps`: 50 MHz x 64 = 3200 MHz, divided by 50 (`de25/tools/pll-search.py`; the IP picks its own counters). The phase goes to the nearest step of the VCO.
- One fixed PLL on BF23's 50 MHz. The trimmable V16 input drives the HDMI pixel clock only.
- Everything slower is an enable: the console steps on `ce`, one clock in four, and in turbo or fast-forward on every clock. So **every path must close at 15.625 ns**; no multicycle is claimed.
- The Lynx's own refresh rate (50 to 79 Hz) and the output's (64 MHz / 9 / (445 x 270) = 59.19 Hz) are independent, as upstream has them.
- `AtariLynx.sdc` holds `derive_pll_clocks`, `derive_clock_uncertainty` and two unused variables. `AtariLynx_DE25.sdc` has one false path: the PLL's `locked` into the first of two flops.
- PLL sites are those of the NES port: `pll_ddr` away from the SDRAM pads, `pll_pix` at V16's site, `pll_audio` and the core's at `IOPLL_X63_Y0`.

## SDRAM

`rtl/sdram.sv`, 64 MHz, T = 15.625 ns, CAS latency 2, one word an access with auto precharge. Channel 1 writes the cartridge, channel 3 reads it, channel 2 is tied off.
Limits are the IS42VM16320G-6 figures the other ports use.

| Rule | Needed | Here (calculated) |
|---|---|---|
| tRCD | 18 ns | ACTIVE, WAIT, RW1: 2 T = 31.3 ns |
| CL 2 cycle | 10 ns | 15.6 ns |
| tRAS before the auto precharge | 42 ns | 3 T = 46.9 ns |
| tRC | 60 ns | 6 T = 94 ns after a write, 8 T = 125 ns after a read |
| tWR + tRP, WRITE to ACTIVE | 33 ns | 4 T = 62.5 ns |
| **tWR + tRP, WRITE to REFRESH** | 33 ns | **3 T = 46.9 ns** (upstream: 2 T = 31.3 ns, 1.7 ns short) |
| tRFC | 80 ns | chip 0: 7 T = 109 ns, chip 1: 6 T = 94 ns |
| refresh | 8192 in 64 ms | one per 500 T on average, 7.8125 us: 8192 in 64.000 ms, **no margin**, as upstream. One is put off to 1000 T at most plus an access, so a row can wait some 10 us more |
| start-up | 200 us, PRECHARGE, 2 REFRESH, mode register | 249 us (upstream: 188 us), then those for each chip, 8 T = 125 ns apart |
| a command to a bank whose precharge is pending | never | cannot happen: accesses do not overlap, and only channel 1 writes, one word at a time |

Changes, all under `MISTER_DE25`:

- `SDRAM_DQ` is a net with a data and an enable register, loaded on the clock the DE10's register is; the chips' clock is `de25_sdram_clk` on the second PLL output; `init` goes through two flops;
  `state`, `command` and `chip` are declared where Quartus Prime Pro needs them.
- A write is followed by one more clock. Only downloads write, and a download holds the console in reset (`AtariLynx.sv`, `reset`).
- **A read takes the same clocks as on the DE10-Nano**: the word is taken from the pins on the third clock after READ, and `rom_ack` follows at the same clock. The CPU waits for it (`cart_wait`), so one more clock
  here would be a change in the console's timing. Do not add one to fix the capture; move the phase.
- Channel 1 is asked for only by a cartridge download. Upstream raises it for every word of any download, and with a cheat file it then does a read, ahead of the game's own, and throws the word away.
  The file lane here delivers a word every 7 clocks at best (`lw_link_seq`: strobe, GAP = 5, next) and such a read takes 8, so the game's reads would wait for as long as the words come back to back. The DE10-Nano's slower link hides it.

**Phase.** A word leaves the chip at P + T and must still be there at the third clock: P > T - (tOH + board delay). Upstream's 180 degrees (7813 ps) would need 7.8 ns of hold and delay. The N64 port's controller
captures at the same clock with T = 16 ns and was clean on the board from 9500 to 14500 ps; its window moves by about 0.4 ns here. 11500 ps is near the middle of what is left. In `lynx_sdram.sh --table` 10500 to 15000 ps pass, the last value tried, and 10000 ps and less fail: 11500 is nearer the early edge.
The model's board delays are assumptions. **Sweep it on the board first.**

## Block RAM

`rtl/dpram.vhd` (`altsyncram`, true dual-port) is replaced by `de25/rtl/lynx_ram_a5.vhd`, the same entity, on `lynx_ram_a5.sv`. Quartus Prime Pro does not infer a true dual-port RAM with a clock enable
that is live, and the work RAM's port A has one (`ce`). So the array has none: a write is gated by the enable, the array reads on every clock, and a register holds the answer to the last enabled clock.
A free-running read would not do: the address changes right after a `ce` edge, and the console samples `q_a` at the next one.

- A port reads its own new data, as `NEW_DATA_NO_NBE_READ` does. A word that one port writes while the other reads it is don't care in both forms, and is not used: port B writes only while `ce` is low
  (a savestate being loaded) or the console is in reset (a BS93 file).
- Both RAMs start as zero, as on the DE10-Nano. That loop is 65,536 long, hence `VERILOG_CONSTANT_LOOP_LIMIT`.
- The boot ROM (`rtl/lynxboot.vhd`) and the picture buffers have one write and one read port and are unchanged. `rtl/SyncRamDual.vhd` is not in the file list; nothing uses it.

| Memory | Shape | M20K (estimate) |
|---|---|---|
| Work RAM | 64K x 8, two ports | 32 |
| Picture buffers | 3 x 16320 x 12 | 48 |
| Register shadow, boot ROM | 512 x 8 each | 2 |
| Overlay font, up to 5 copies | 1520 x 8 | 0 to 5 |

## HPS DDR

Savestates (0x3E000000, 4 x 128 KB) and rewind (0x38000000, 256 x 128 KB) only, single 8-byte beats with a full handshake. Both ranges lie in the framework's window, 0x1E000000 to 0x40000000.
The console's `ce` is held low meanwhile, so the slower reads of this board cannot change what a game computes. Loading a state should take about 5 ms against 3 (calculated).

`rtl/ddram.sv` is unchanged. It takes read data only while `DDRAM_BUSY` is low. That is safe here: `ddr_axi4` answers each client in order, so by the time a read is answered nothing of this client's is left in its
command or write FIFO, which is what raises busy (`ddr_axi4_port`, `c_waitrequest`). The PSX core uses the same handshake on this board.

`MISTER_DE25_DDRAM2` is not set: nothing needs it.

## Host links

| Data | Path |
|---|---|
| Cartridge, `boot.rom`, cheats | `MISTER_OCRAM_FIO`, `GAP=5` |
| Pad | `MISTER_LW_PAD` |
| OSD rows | `MISTER_OCRAM_OSD` |
| Status, savestate messages | the serial link. `MISTER_LW_EVT` is not set: no Main reads its flags, and it costs about 150 ALMs |
| Keyboard | the serial link |
| Savestates | DDR; Main translates the `SS3E000000:20000` address, as for NES and PSX |

GAP: `ioctl_wait` is a `clk_sys` register, up one clock after `ioctl_wr`; the lane needs it within GAP - 3 = 2. The boot ROM and BS93 writers take a word's second byte one clock after the strobe, and the SDRAM takes address and
data until its ACTIVE; `hps_io` holds both until the next strobe, seven clocks after the last at the earliest.
A cartridge word takes 14 clocks at best, because the GAP count starts again when `ioctl_wait` falls. The reason for each macro is beside it in `AtariLynx_DE25.qsf`.

## Quartus Prime Pro

- 30 names were used before their declaration in `AtariLynx.sv`, some of them buses in port connections (picture address, savestate and cheat data), which Quartus Prime Pro can make 1-bit nets without an error. All are declared first now.
- `px_addr` was a `wire` assigned in an `always` block: an error there. It is a `reg` here.
- Two initial values inside `always` blocks (`state` in `sdram.sv`, `alt` in `savestate_ui.sv`), which would be applied on every clock, are at module scope.
- `VGA_F1` was assigned twice; ten nets had no driver and no reader. They are left out here.
- VHDL: every conversion of an integer that can be negative (`gpu.vhd` 969, 1273 and 1275, `display_dma.vhd` 198 and 200) gives the same bits in both tools, because the result is no wider than the integer or goes to a ranged signal.
  No `case` over `std_logic` lacks `others`, no `and` or `or` has unequal widths, no `std_logic` generic is set from Verilog. All by reading.

**Look at these in the first synthesis report:** the RAM table (the work RAM must be 32 M20K: if it is not, stop); Warnings 16746, 16749 and 16788; the ports `pixel_out_addr` (14 bits) and `savestate_number` (2 bits, no mode written);
`overlay.vhd`'s `std_logic_vector` generics without a range; `savestate_ui`'s `INFO_TIMEOUT_BITS`, which has no default and is set by `defparam` (27).

## Size, estimated

No fit report of the DE10 build was found. The estimate is the shell of the NES image on this board plus a count of this core's registers and RAMs.

| | Estimate | Of |
|---|---|---|
| ALMs | 17,000 to 24,000 | 46,800: 36 to 51 % |
| M20K | about 150 (core 82 to 87) | 358: 42 % |
| DSP | 40 to 55 (core 10 to 20) | 188 |
| IOPLL | 4 | 11 |

The shell alone is 11,700 to 13,200 ALMs of that. Nothing was cut to fit. The likely slow paths are the register read-back into `memorymux.vhd` and the sprite engine, at 64 MHz.

## Risks

1. The SDRAM phase: 11500 ps is scaled from another core's board window.
2. The work RAM not being inferred as intended. The first synthesis report tells. The way out is one write and one read port: the two sides never use it at the same time.
3. The console itself has not been simulated: the checks elaborate it, and simulate only the SDRAM controller and the RAM.
4. Quartus Prime Pro reading something in a way the simulators do not.

## Framework requests

None is needed for this port. Two would help:

- A UART from the core to the HPS. It would bring ComLynx over the network back.
- A `dpram` with `clken_a` and `clken_b` and the generics `addr_width` and `data_width` in `ram_a5.vhd`, for the other cores by this author.

Known faults in the framework copy, to be fixed there and not here (none stops this build): `vsync_adjust=2` can tear until it is in phase (C8), the LEDs are inverted (C23),
and the build script can report success on a build that misses timing (C1), so read the timing report itself. The core does not use `arcade_video`, `screen_rotate`, `video_cleaner`,
`sd_card`, `DDRAM2_LL`, the ADC or a sector slot.

## Upstream's, for the record

Not reported anywhere. The first three matter here and are handled under `MISTER_DE25`.

- `rtl/sdram.sv`: WRITE to REFRESH is 2 clocks, 31.3 ns; tWR + tRP is 33 ns or more on common parts. Downloads only.
- `AtariLynx.sv`: `ch1_req` is raised by every download, so a cheat file causes SDRAM reads that compete with the running game.
- `AtariLynx.sv`: `px_addr` is a `wire` assigned in an `always` block, and `VGA_F1` is assigned twice.
- `rtl/header.vhd`: a BS93 file of an odd length can wrap its remaining size to 65535 at the end of the file. Harmless there.

The two-to-four-player core on upstream's `Lynx2P` branch is not part of this port. It has the same clock and SDRAM timing; decide after the first fit of this one shows what a console costs.

## Owed before the first build

| Check | Command | Needs |
|---|---|---|
| The framework's own benches on the copied files | `tb/de25/all.sh quick` | what each script names in its header |
| `lint-a5.sh --strict` without `--allow-missing` | `de25/tools/fetch-baseline.sh`, then `de25/tools/lint-a5.sh --strict` | the network |

Then `de25/tools/build.sh AtariLynx_DE25` (Quartus Prime Pro 26.3).

## Board test plan

`boot.rom` (512 bytes) is needed. Compare with a DE10-Nano where a line says so.

1. SDRAM phase, before the first core image: a tester around this controller at 9500, 10500, 11500, 12500 and 14000 ps, with reads and idle gaps mixed.
2. A 512 KB cartridge, a headerless `.lyx` and a BS93 homebrew. Reload each a few times.
3. California Games (four-channel sound), Blue Lightning (sprite scaling), Gauntlet or Klax (a turned screen, all three orientations).
4. Turbo, fast-forward at all four speeds, and its sound option.
5. Savestates in all four slots by keyboard, pad and OSD; after a core reload; with "Savestates to SDCard" on and off.
6. Rewind for a minute, then play on.
7. Cheats on and off, and a cheat file loaded while a game runs.
8. Buffered video, flicker blend with 2 and 3 frames, sync to 60 Hz, 240p, each scaler effect, the overlay.
9. An hour of one game, then a savestate made on a DE10-Nano loaded here.

## Checks

Run on 2026-12-24 from the repository root, on the committed text (GHDL 7.0-dev, Verilator, yosys 0.69 with slang, Icarus):

| Check | Result |
|---|---|
| `tb/de25/lynx_top.sh`: `de25_top` with this core's macros and file list | PASS: no error, no implicit, undriven or multiply driven net, no truncation in the core's files; 5 planted faults seen |
| `tb/de25/lynx_vhdl.sh` (run by it) | PASS: no latch, no combinational loop, no signal that nothing writes |
| `tb/de25/lynx_sdram.sh`: two strict chip models, beside the DE10 text clock by clock | PASS, 2 seeds of 40000 reads: 0 violations, 0 wrong words, the DE10's answer on every clock; 7 planted faults fail |
| `tb/de25/lynx_sdram.sh --table` | 10500 to 15000 ps pass, 7000 to 10000 ps fail |
| `tb/de25/lynx_ram.sh <altera_mf.v>`: the RAM against Intel's `altsyncram` model | PASS, 0 differences in 20000 clocks, and in 200000; 2 planted faults fail |
| `tb/de25/lynx_de10_same.sh` (Python only) | 9 checks, 0 failures; a planted one-word change in `rtl/sdram.sv` was caught |
| `python3 -B de25/tools/port-check.py --pre AtariLynx_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | PASS; the Altera baseline was not fetched, so its pin comparison is owed |
| `tb/de25/static.sh` (the framework's; needs no simulator) | 10712 checks, 0 failures; the `emif_hps_*` pins are not checked without the baseline |
| `de25/tools/pll-search.py 64 64@11500ps` | 0 ppm |
| Names used before declaration, nets assigned in `always`, undeclared names in port connections, double drivers, by a script over the text the macros select | none |
| `sh -n` on the scripts, and the text edits of `lynx_sdram.sh` tried on the real source | clean; each edit changes what it names |
| The framework's files against `152b982` | the same trees for `sys/`, `docs/` and `tb/` before this core's scripts were added; `de25/` differs in `files_de25.qip`, `sdc_disposition`, `rtl/pll.sv` and the new files |

What the first runs found was in the scripts; the core's text did not change. `lynx_sdram_tb.sv` counted the start-up wait in the refresh rate, so every short run failed, the phase table was empty and
the planted faults proved nothing. `lynx_top.sh` did not look at undriven nets or port widths. Both now show that the unfaulted text passes and that planted faults are seen.

What the tools list in the core's files and why it is harmless: vectors used as conditions (`!div`, `scale ?`); eight `hps_io` outputs taken narrower than the port, as upstream does;
shorter constants extended with zeros; `to_signed(16#8000#, 16)` in `gpu.vhd` 844 and 845, whose 16 bits are the wanted ones; initial values on declarations; `hps_io` ports left open, as upstream does.
The names that slang finds used before their declaration are all in the framework's `sys/`, listed by file and name in `lynx_top.sh`.

Not run: everything under "Owed before the first build", any Quartus compile, anything on a board.

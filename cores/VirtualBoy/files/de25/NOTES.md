# Virtual Boy on the DE25-Nano: port notes

Status: ported, elaborated and simulated; **built (eb3d35c: 32,217 ALMs, setup slack +0.141 ns), starts on a board**. "Checks" below lists what ran and what each run covers.
The framework is the Template's `de25-framework` branch at dddef12, in commits of its own. The base is upstream's d0baa2f.

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file that only the DE25
build lists (`tb/de25/vb_de10_same.sh` proves it, with no simulator).

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`, `CLK_VIDEO`, `DDRAM_CLK` | 40 MHz | 40.000000 MHz | 0 ppm |
| `outclk_1` | `clk_ram`: the SDRAM controller, edges aligned with `clk_sys` | 80 MHz | 80.000000 MHz | 0 ppm |
| `outclk_2` | `SDRAM_CLK` only | 80 MHz, inverted, rising 4.375 ns after `clk_ram` | 80.000000 MHz at 8000 ps, not inverted | 0 ppm |

- 50 MHz x 64 = 3200 MHz, divided by 80, 40 and 40 (`de25/tools/pll-search.py`). `de25/core_mhz` holds the line.
- The reference is the 50 MHz board clock at BF23. No core clock takes the trimmable V16 input.
- One set of clocks for all modes. The console's 20 MHz is a clock enable, as upstream.
- PLLs: 4 (`pll_ddr`, `pll_pix`, `pll_audio`, the core's). `pll_ddr` is at `IOPLL_X121_Y6_N846`, as in the NES and SNES ports, away from the
  SDRAM pads.
- `pll_locked` was used as it came, asynchronous, all over `clk_sys`. Here it passes two flops first.
- The picture is exactly 50 Hz (800,000 clocks), or 60.06 Hz in "Buffered 60 Hz". The console's own frame is 50.08 Hz; upstream's
  frame banks join the two. This is the same on both boards.

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link and its picture |
| `MISTER_LW_PAD` | the pad, by the lightweight bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the OSD and all file downloads, by the mailbox |
| `SYNTHESIS=1` | upstream's own (`VirtualBoy.qsf`): it takes the simulation checks out of the text |

Not set: `MISTER_LW_EVT` and `MISTER_LW_OSD` (the host serves neither for this core), the sector and mount slots (one save file, moved when
the OSD opens), `MISTER_DE25_DDRAM2` (no use of DDR here is urgent), `MISTER_DUAL_SDRAM` (it stops the build).

`MISTER_DE25_DDRAM_LL` is not set either. `rtl/Mem/ddram.v` has one read out at a time; check it again before anyone sets that macro.

## Transport

| Traffic | Carrier |
|---|---|
| ROM, palette, brightness table, TAS file, cheats | OCRAM mailbox (`MISTER_OCRAM_FIO`) |
| OSD | OCRAM mailbox |
| Pad | lightweight bridge |
| Saves, rumble, savestate keys and messages, options | serial link |
| Savestates | shared DDR, as on the DE10 |

The player sends one word, then waits for GAP clocks in a row without `ioctl_wait`. `ioctl_wr` follows its strobe by about 2 clocks and the
wait rises 1 clock after that: 3 of the 5. The cheat, palette and brightness loaders take a word in every clock; the TAS loader raises its
wait one clock after a word.

**The cartridge RAM fill and `ioctl_wait`.** Every ROM load also fills the cartridge RAM through the SDRAM port that takes the ROM words. The port is
busy for 2 clocks in 6, so it is hardly ever free for 5 clocks in a row. Upstream raises `ioctl_wait` whenever the port is busy. With that term the player
would get no word acknowledged until the fill ends: about 2.5 ms a load, or 1.26 s with "Enable Large SRAM", and the other
mailbox rings wait too. So on this board a busy port alone does not raise the wait. A word that meets it goes to the hold register, and that raises the
wait. ROM words go before fill writes. `vb_cart.sh` shows it in simulation, with a planted fault.

## Memory plan

- **SDRAM**: cartridge ROM (bank 0) and cartridge RAM (bank 1), as on the DE10.
- **DDR**: savestates, the mirror of the cartridge RAM that the save file is read from, the TAS file. No CPU or video read goes there.
  - DDR reads are slower on this board (2.4 to 2.7 times). CPU writes to the cartridge RAM wait in a queue for the mirror, and a full queue
    stops the CPU, which the console never does. The queue has 32 entries here instead of 8, so 4.8 us of back-to-back writes, not 1.2.
  - `ddram.v` looked at the answer only while the port was not busy. Here an answer is taken in any clock.
- **Block RAM**: everything else (table below).

### SDRAM

`de25/rtl/sdram_a5.sv` replaces `rtl/Mem/sdram.sv`: a new file, because nearly every line that touches a pin changes. `vb_de10_same.sh` holds the
hash of the text it was written from, so a later upstream change cannot pass unseen.

**The CPU does not wait for the SDRAM.** READY comes from a wait counter (`rtl/vue.v`); data that is late is taken as it is, with no error. So
the controller must answer in the same clocks as on the DE10 (`vb_sdram.sh` finds no difference, `vb_console.sh` no late cycle). Traced by hand, in ns from the
start of T1 of a one-wait cycle:

| ns | Event |
|---|---|
| 25 | address and cycle tag on the bus |
| 37.5 | ACTIVE |
| 62.5 | READ |
| 100 | the data pins' register samples the word |
| 112.5 | the controller's read register |
| 125 | `rom_data_o`, on `clk_sys` |
| 150 | the CPU takes it |

The console bench measures the same: in the tightest cycle the word becomes valid just before the edge that takes it, with no whole `clk_sys` clock to spare.

There is no room for one more `clk_ram` clock. If one is ever needed, feed the CPU from the controller's read register and drop the `clk_sys`
copy; do not do it before timing or the board asks for it.

| Figure | Controller | Chip (IS42VM16320G-6) |
|---|---|---|
| tRCD, tRP | 25 ns | 18 |
| ACTIVE to ACTIVE or REFRESH | 87.5 ns | 60 |
| REFRESH to the next command | 87.5 ns | 80 |
| WRITE to the next ACTIVE | 62.5 ns | 30 |
| **tRAS**: ACTIVE to the bank's own precharge | 37.5 ns (READ), 40 ns (WRITE), if the chip did not wait | **42** |
| refreshes | 3 every 16 us, also in downloads | 2 |

**tRAS is not met by the schedule itself.** Every access uses auto precharge 25 ns after ACTIVE, as on the DE10. It relies on the chip holding its
precharge back until tRAS has passed, and the data sheet does not say that it does. The evidence is the NES and SNES cores: they do the same on this
board, at 85.9 MHz, with a shorter gap. The bench's chip model assumes the same and only prints the count ("lockout assumed"), so a pass there proves
nothing about it.

What differs from the DE10's text:

1. **Start-up.** Refreshes are 87.5 ns apart, not 75, and there are eight, not two.
2. **Pins.** Their registers load in every clock and have no reset. An enable on the data output register has stopped a fit in another port.
3. **Capture.** One input register, 3 clocks after READ, used at the fourth. The DE10 samples half a clock earlier and realigns: same latency.
4. **Clock.** `de25_sdram_clk` instead of `altddio_out`. `nCS` is constant low; there is one chip.

**Phase.** 8000 ps is computed, not measured: board results of the NES, MemTest and N64 cores put the lower edge at 4.5 to 5.2 ns and the upper
above 10 ns at this clock. A phase does not carry over from another core. Sweep 6000, 7000, 8000, 9000 and 10000 ps.

### Block RAM (`de25/rtl/cache_ram_a5.sv`)

The same two modules as `rtl/Mem/cache_ram.v`, inferred. A port reads its own new data; a read of the word the other port writes in that clock is
undefined, as on the DE10. Read for this: the CPU's register file writes and reads on different clocks, and the strip buffer forwards the write
(`vip_strip.sv`, `old_w`). Not ruled out: the CPU writes a video or wave word in the very clock the display or the sound reads it. That gives a wrong value
once, on either board, though perhaps not the same one.

| Memory | Shape | M20K (EST) |
|---|---|---|
| VIP memory, both chips | 4 x 64K x 8 | 128 |
| Work RAM | 2 x 32K x 8 | 32 |
| Eye frame banks, their tail, levels | 5 x 4K x 40, 2K x 40, 1K x 24 | 46 |
| Strip buffer | 16 x 128 x 16 | 16 |
| Luma tables | 2 x 1K x 8 | 2 |
| Resampler | 3,024 x 18, 128 x 18 | 4 |
| CPU cache and registers | 128 x 64, 128 x 32, 32 x 32 | 5 |
| Line buffer, sprite table, waves, save block | | 5 |
| **Core** | | **238** |

The tables come from the `.hex` files upstream uses for simulation; a script found the luma `.hex` and `.mif` files equal, value for value. The
paths are written from the project directory: look for the files in the first synthesis report.

## Timing constraints

`VirtualBoy_DE25.sdc` has one exception, the false path to the first flop of the PLL lock synchroniser. `rtl/Mem/sdram.sdc` is dropped: it describes
Cyclone V cells and the DE10's module.

`VirtualBoy.sdc` gives two clocks to paths between CPU registers, less a list of registers that need one. Both halves go by name, and the
names differ in Quartus Prime Pro. If the second half misses, the image is wrong **while timing is reported as met**. So the first
fit has no such exception and the CPU must close at 25 ns. If it does not, this is the text to add, after comparing both collections with the
DE10's report:

```tcl
set vb_cpu  [vb_regs {*|u_cpu|*} "the CPU"]
set vb_fast [get_registers -nowarn {*|u_cpu|u_gpr|* *|u_cpu|u_int|addend_q* *|u_cpu|u_int|multiplicand3_q*
	*|u_cpu|u_bus|ready_s_q* *|u_cpu|u_bus|szrq_s_q* *|u_cpu|u_bus|hldrq_s_q* *|u_cpu|u_bus|early_*
	*|u_cpu|hold_data_q* *|u_cpu|trace_valid_o* *|u_cpu|*|u_icache_data|* *|u_cpu|*|u_icache_tag|*}]
# every pattern of vb_fast must match on its own: check each with vb_regs before this is used
set vb_ce [remove_from_collection $vb_cpu $vb_fast]
set_multicycle_path -setup 2 -from $vb_ce -to $vb_ce
set_multicycle_path -hold  1 -from $vb_ce -to $vb_ce
```

Never relax `clk_sys` to `clk_ram`: the CPU's address reaches the SDRAM pins' registers in one 12.5 ns clock, and the table above depends on it.

## Other changes to the text

- `rtl/NECv810/NECv810.sv`: eleven nets are declared before their first use. Quartus Prime Pro would make separate, undriven nets.
- `rtl/Mem/vb_cart_rom.sv`: a ROM word that meets a busy SDRAM port is held (see "Upstream bugs", 1).
- `rtl/Audio/audio_resampler.sv`: `ramstyle` M20K. `VirtualBoy.sv`: `savestate_address` is a net.

## What this board does not have

The user port, so SNAC is off and its menu line is not there. Analog video. The rest of the menu is upstream's.

"Brightness Map: HDR HLG" is in the core and in the menu, but the HDMI output has no way yet to tell the screen that the picture is HLG (framework fix
C11). A screen then shows it as SDR, with the wrong brightness, unless it is set to HLG by hand.

## Framework faults that touch this core

Found in 152b982 and being fixed in the framework, not here. The numbers are those of the framework audit.

| Fault | Effect on this core until it is fixed |
|---|---|
| C8: `vsync_adjust=2` uses one frame buffer before it is in phase | The picture can tear for many seconds after each mode change, at 50 and at 60.06 Hz. One frame of phase takes 8 to 10 s at the trim's limit, more if the rates are close |
| C9: no HDMI pixel clock above 148.5 MHz | "Buffered 60 Hz" is 60.0597 Hz. At 2200 x 1125 it needs 148.65 MHz, which is refused, so 1080p drops one frame about every 17 s. With 2196 clocks a line it would fit (148.38 MHz). 50 Hz is not affected |
| C10: a refused mode still changes the timing | With C9, a host that asks for 148.65 MHz can leave the screen dark |
| C11: the HDMI chip's settings are fixed | No HLG or HDR signal, no VRR packet. The README's advice to try VRR for the 50 Hz picture does not work here, except `vrr_mode=4`, which sends no packet |
| C5: nothing checks that the SDRAM pins got their I/O registers | Read it by hand in the fit report: input, output and enable registers on all 16 `SDRAM_DQ`, output registers on address and command. Without them the phase changes from fit to fit |
| C1, C2: a build can end well with missed timing or a constraint not applied | Read the timing report itself; late cartridge data is silent |
| C4: `port-check` reads the DE10 `.qsf` from dddef12 on | `de25/de10_revision` names it. The DE10 revision is `VirtualBoy`. Its only active macro is `SYNTHESIS=1`, set here too. It lists no SDC; the two in `files.qip` are in `de25/sdc_disposition` |
| C23: the LEDs are inverted | The user LED shows the opposite |

Read and not touched: C7, C21 and C22 (none of those modules is used), C13 and C14 (no `_LL`, no rotation), C15 (no sector slot), C20 (the core makes no clock of its own).

## Size

Estimates. No fit report of the DE10 build was at hand.

| | Estimate | Device | |
|---|---|---|---|
| ALMs | 30,000 to 38,000 (weak): core 17,000 to 24,000, the rest 13,000 to 14,000 | 46,800 | 64 to 81 % |
| M20K | 299: core 238, shell 61 | 358 | 84 % |
| DSP | under 45 | 188 | 24 % |
| PLLs | 4 | 11 | |

The rest is the shell, 12,900 to 13,200 in the SNES and NES fits with the mailbox (11,700 to 13,200 over all the finished cores), and `hps_io` with the video
mixer. The core's share is a guess from about 15,000 register bits. The DE10 build fits 41,910 ALMs with its own framework. That is a rough
sign, not a bound: this board's shell is another design, and without the two-clock exception the CPU may take more ALMs.

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration with planted faults, the whole core on the strict SDRAM chip with our own ROM, the SDRAM controller, the cartridge path, the RAM forms beside the vendor model, the text and static checks.

| Check | Result |
|---|---|
| `port-check.py --pre VirtualBoy_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | PASS, 30 listed: 28 in the shared `sys/`, none in the core, the vendor baseline not fetched, no fit report |
| `tb/de25/static.sh` | PASS, 10712 checks (without the vendor baseline) |
| `tb/de25/vb_de10_same.sh` | PASSED, 38 checks, no allowlist |
| nets used before their declaration, by the Atari 7800 port's script, all 47 files | 0 (11 before the edit) |
| `tb/de25/vb_elab.sh` | PASSED: `de25_top` with this core's macros: no undriven, implicit, doubly driven or truncated net in the core but the listed ones; the control and 5 planted faults are seen |
| `tb/de25/vb_sdram.sh` | PASSED: 6 runs of 60,000 accesses at 5 phases, 0 differences from the DE10's text, 0 chip violations; 9 planted faults are seen |
| `tb/de25/vb_cart.sh` | PASSED: 4 runs, 0 ROM words lost, 0 of 40,000 reads late in each, no refresh lost; 5 planted faults are seen |
| `tb/de25/vb_ram.sh` | PASSED: `cache_ram_a5.sv` and the DE10's `cache_ram.v` on Intel's altsyncram model, 6 shapes, 0 differences; both luma tables; 6 planted faults are seen |
| `tb/de25/vb_console.sh` | PASSED: the whole core on a program of our own, one-wait ROM, instruction cache off and on: 52,672 ROM cycles, 3,128 RAM reads and 3,128 RAM writes; upstream's check for late data stays silent; 3 planted faults are seen |
| Quartus synthesis, fit, timing; any board | Quartus and the board: see the status at the top; anything else named here: not run |

What the elaboration lets pass is in `tb/de25/vb_elab.allow`, by file and name: names `sys/hps_io.sv` uses before their declaration, `hps_io` inputs that upstream leaves
open too, and one loop variable of `necv810_fetch_stream.sv`.

The simulations say nothing about pin delays (the phase is swept against a model), about a RAM read of a word that is written in the same clock, or about the chip's tRAS hold-off.
The console bench has stand-ins for `hps_io` and the PLL, and its HPS DDR takes writes and answers
every read with zeros. So savestates, the save file and the TAS player have not been simulated here.

## Owed before the first build

`de25/tools/fetch-baseline.sh`, then `de25/tools/lint-a5.sh --strict` and `tb/de25/static.sh` again with the vendor's baseline. It needs a network.

After the first synthesis, before the fit is trusted: the RAM summary must show every memory above as M20K, the power-up report must be
empty for the core, and `VirtualBoy_DE25.sdc` must print no critical warning.

## Risks

1. **Late cartridge data** is silent. Signs: crashes in some games, more with a one-wait ROM. Answer: `vb_cart.sh`, met timing with no
   exception on `clk_ram`, the reserve above.
2. **The CPU at 25 ns.** Sign: setup failures inside `u_cpu`. Answer: the constraint above, with its checks.
3. **The SDRAM phase** is computed. Answer: the tester before the core.
4. **A two-port memory that is not inferred** becomes registers and the fit fails. M20K is at 84 %, so there is little room for a copy.
5. **The ALM estimate** is weak. Levers that lose no feature: `CONF_STR_BRAM(1)` on `hps_io` (200 to 400 ALMs, estimated, for about 2 M20K), then
   the framework's own reductions. `MISTER_DISABLE_SPI_PAD` saves about 85, but a host without the lightweight pad then has no pad. `MISTER_DISABLE_ADAPTIVE`
   is not a lever: it takes out adaptive scanline filtering, which the DE10 build has.
6. **tRAS** rests on the chip's own hold-off (see "SDRAM"). Sign: wrong words at every phase, more when hot. Answer: READ and WRITE without auto precharge
   and a PRECHARGE 50 ns after ACTIVE. That fits in the 87.5 ns between two accesses and does not move the data.

## Framework requests

None is needed to build this port. Two of its picture features wait for fixes already on the framework's list: an HLG/HDR signal and a VRR packet from the HDMI
output (C11), and 1080p at 60.06 Hz (C9). Useful to other cores: `cache_ram` and `cache_ram_dp` in the framework, since three ports now carry a copy.

## Upstream bugs found (nobody was contacted)

1. **A ROM word can be lost during a download.** `new_rom_pulse` starts filling the cartridge RAM with FF through the same SDRAM port. A word whose one-clock
   `ioctl_wr` meets a fill write is dropped: `load_accept_w` needs the port free in that clock, and `ioctl_wait` only delays the word after it. The fill
   takes about 2.5 ms, or 1.3 s with "Enable Large SRAM". The port is busy about 2 clocks in 6. The DE10 probably escapes because the host has other
   work between the start of a download and its first word (not verified). Found by reading, not seen on a board. Here the word is held, and `ioctl_wait` differs with it ("Transport").
2. `rtl/Mem/sdram.sv`: the start-up refreshes are 75 ns apart. That is right for the DE10's module (63 ns), so it is not a bug there.
3. `rtl/Mem/ddram.v`: an answer that comes while the port is busy is ignored. Harmless with one read out, as far as traced.
4. The README says about 50.1 fps; the picture is sent at exactly 50 Hz.

## Board test plan

The last release image (20260804) is older than this source, so a comparison with a DE10-Nano needs a build of d0baa2f.

1. An SDRAM tester with this controller at the five phases, hot and cold.
2. Mario's Tennis: picture, sound, every button. Then an hour of it.
3. A ROM loaded ten times in a row, then once with "Enable Large SRAM" on: it must start every time (upstream bug 1).
4. Red Alarm (CPU load). Galactic Pinball (voices). A title that sets the ROM to one wait.
5. Wario Land and Teleroboxer: save, reload the core, load. A save while the game writes its RAM.
6. Savestates: in play, after a core reload, and from the pad.
7. 50 Hz and "Buffered 60 Hz"; `vsync_adjust` 0 and 2; a screen that takes 50 Hz. Expected until the framework is fixed:
   - 50 Hz, 0: a steady picture on a 50 Hz mode; a 60 Hz mode repeats frames, as on the DE10.
   - 50 Hz, 2: tears for some seconds, then steady (C8). It must become steady.
   - 60.06 Hz at 1080p, 0: one frame dropped about every 17 s.
   - 60.06 Hz at 1080p, 2: refused with the standard line, perhaps a dark screen (C9, C10). A mode with 2196 clocks a line should lock after some seconds.
   - VRR: `vrr_mode=4` only (C11).
8. Every colour and stereo mode, side by side, crop and scale. A `.gbp` palette, a brightness table. The HLG option waits for C11; until
   then only on a screen set to HLG by hand.
9. A cheat file switched on and off in play. A TAS file to its end. Rumble.

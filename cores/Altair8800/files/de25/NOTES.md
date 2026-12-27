# Altair 8800 on the DE25-Nano: port notes

Status: **ported, simulated, built (ce22c5a: 17,953 ALMs, setup slack +0.169 ns), starts on a board.** The core elaborates and equals upstream's machine and panel in simulation
("Checks"). Every size figure is an estimate.

Base: upstream `a142e9f`. Framework: Template_MiSTer `de25-framework` at `152b982`, copied unchanged in one commit.
Project: `Altair8800_DE25`. Marks: READ (in the source), CALCULATED (arithmetic or a small script), INFERRED, EST.

**Three things must come from the framework:**

| What | Blocks | State |
|---|---|---|
| Fix C7: `sys/video_cleaner.sv` started its counters inside an `always` block, which would give a **black picture** here | the first build | in the framework since `dddef12` |
| The tools update for `sys/sys.qip` | the first build | in the framework since `dddef12` |
| The serial lane (`MISTER_DE25_UART`), "The terminal" below | a release: **without it the machine has no keyboard and no printer** | in the framework; off, because the Linux part is not merged |

Nothing of the core was dropped. One menu entry is hidden, "Serial Port", because the board has no user port.

## Framework update, 2026-12-25

`sys/`, `sys/de25/`, `de25/` and the framework's benches are now `de25-framework` at `dddef12`, in one commit; where these notes name `152b982`, they tell the history.
`hps_io` has a new input there, `save_idle` (DE25 only). It stays open: the host reads "not known" (`docs/DE25.md`, SAVE_STAT). C7 (`sys/video_cleaner.sv`) and the corrected tools are in it. The UART lane is too, but stays off (`MISTER_DE25_UART`): the kernel's part is not merged, so there is no terminal yet.
Run again on this framework, with the results the tables below give: `altair_top.sh F`, `altair_machine.sh` (six seeds, and its faults), `altair_panel.sh` (also `netlist` and `faults`), `altair_emu.sh F`, `altair_de10_same.py`, `port-check.py --pre` and `lint-a5.sh --strict --allow-missing`.

## Clocks

| Clock | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `CLK_VIDEO` = `clk_sys` | panel, picture, `hps_io` | 20 MHz, PLL | 20.000000 MHz, `outclk_0` | 0 ppm |
| `clk_50` | the machine | the 50 MHz pin, gated by the panel's OFF switch | 50.000000 MHz, `outclk_1`, with the enable `cen` | 0 ppm |
| `sio_clk` | UART | 2 MHz made by registers | `clk_50` with the enable `cen & sio_rise` | 0 ppm |

- `de25/core_mhz` is `20 50`: M 64, N 1, C 160 and 64, VCO 3200 MHz (`pll-search.py`; the IP picks its own). One IOPLL, on the board's
  50 MHz at BF23, never the trimmable V16. No reconfiguration, no cascade. The CPU runs at exactly 2 MHz (`cpu_ce2`, 25 clocks).
- **Why the machine does not run from the 50 MHz pin.** `de25_lw.sdc` puts the pin's clock and the core PLL's clocks in separate
  asynchronous groups. The switches, the LEDs and the download cross between 20 and 50 MHz without synchronisers, so nothing would check
  them. From one PLL they are timed; the closest edges are 10 ns apart (CALCULATED).
- **16.18 Hz.** The raster is 1648 x 750, standard 720p, at 20 MHz. That is what the DE10 image does since upstream's `fb1ddd7`
  (2024-09-12), when the PLL went from 74.25 to 20 MHz without a word in the commit. Kept. A switch moves only when the raster crosses it, so a
  key held for less than 62 ms can be missed, as on the DE10. `vsync_adjust=2` cannot lock at this rate: use 0.
- 74.25 MHz would need a second PLL, and the panel's chain of 61 comparisons in 13.5 ns. That is a question for upstream.

### Clock enables

Upstream stops the machine by gating its clock in logic. Here every clocked block of the machine has the upstream line with `if (cen)` behind it, as an
`ifdef` pair: 36 blocks on the line itself, two after the `else` of their asynchronous reset (`rtl/core/vm80a.v:606`,
`rtl/core/frequency_divider.v:16`), and the two RAMs on their write and read enables. A script listed every `always @(posedge` of the machine's files; none is
without the enable. `cen` is `~on_off` and the PLL's lock through two flops (`Altair8800.sv:341`). Resets stay inside the enable: a stopped clock
did not reset either.

**The divider** (`frequency_divider.v`). Upstream ORs a rising-edge half and a falling-edge half. Logic on the rising edge sees that high for 12 clocks of 25
when the rising edge came first after power-up, else for 13. The rising-edge half alone gives 12 of 25 at the same edges (CALCULATED, a model of both). The period,
so the speed, is the same in all cases. Upstream's two dividers are equal; one serves both uses.

**The UART.** Call E0 the clock edge after which `cpu_ce2` is high. Upstream's UART is clocked by it, so it samples just after E0. Here it samples at
E1, one 50 MHz clock later. That is the same, because nothing it looks at changes in between (READ, hand trace, line numbers of this branch):

| Signal | Changes at | Where |
|---|---|---|
| `wr_n`, `t1124` (CPU, phase 1) | E1, seen after it | `vm80a.v:349`, `:348` |
| `rd` = `dbin_pin` (phase 2) | E13 | `vm80a.v:345` |
| `sio_in`, address, `ioRD`, `ioWR` | E13 and E14 | phase 2 registers; `altair.sv`, "STATUS system control" |

- *Write:* `wr_n` is low from E1 to E26. The UART samples at E1 (still high) and at E26 (still low): **one** write, as upstream's samples at E0 and E25.
- *Read:* `rd` is high from E13 to E38. The UART samples it once, at E26 (upstream: E25), and gives its byte after that edge. The CPU takes the
  bus on every clock up to E38 (`vm80a.v:344`), so 12 clocks remain.
- A single step comes at any clock, so a step in the clock between E0 and E1 can reach the UART one 2 MHz tick later than upstream. The
  signals then hold until the next step. No effect.

`tb/de25/altair_machine.sh` compares the two machines clock by clock and shows no difference ("Checks").

## Memory plan

| Memory | Shape | Form here | M20K (CALCULATED) |
|---|---|---|---|
| Background picture | 640,000 x 4, `.mif` | 320,000 x 8, `de25/rtl/sram_image_a5.sv` | 157 |
| Sprites | 8192 x 6, `.mif` | same file, own shape | 4 |
| Two palettes | 16 x 12, 64 x 12, `.mif` | same file, own shape | 2 |
| Main RAM | 8K x 8 | `de25/rtl/altair_ram_a5.sv` | 4 |
| Stack RAM at FB00 | 256 x 8 | same | 1 |
| TurnMon ROM at FD00 | 256 x 8, constant | upstream's text | 1, or logic |
| **Core** | | | **169 of 358** |

- **The background.** An M20K is at most 2048 words deep, so upstream's shape needs 313 blocks and does not fit beside the shell's 61.
  `de25/tools/pack_background.py` puts two pixels in a byte and reads its result back: all 640,000 equal upstream's `graphics/background.mif`. After a change
  of the picture: `python3 -I de25/tools/pack_background.py graphics/background.mif de25/rtl/background_2px.mif`.
- **The two clocks of latency are part of the function.** The panel finds its 36 LEDs and 25 switches in the first frame, from red and green marker
  pixels, and its offsets 6 and 10 contain the delay (`front_panel.sv:283-290`, `:329`). `altsyncram` took the address at one edge and gave the word after
  the next (`outdata_reg_a = CLOCK0`). Here the RAM takes the address at the first edge and `r` its word at the second; `lo` and `oob` travel along.
- Lines 500 to 719 address past the picture, where the DE10's word is undefined. Here it is colour 15, black, which is also what the code draws there.
- **The byte RAMs** read on every clock, without an enable, and hold the byte outside the RAM. Upstream's forms, a choice between the array and its output register
  or an enable around both ports, may end up as 65,536 registers. A read of the byte being written gives the old byte in both texts.
- **Program load.** Upstream's address is 25 bits on a RAM of 13; a longer file wraps, here and (INFERRED) on the DE10. The programs in the
  repository are 4 KB at most. `ioctl_wr` lasts two or three clocks of 50 MHz, so a byte is written again in place. `ioctl_wait` is 0: the RAM takes
  every byte, and upstream's pulse stays high for ever if OFF arrives in its one clock.
- **SDRAM and DDR are not used.** The chips' pins are driven idle with `SDRAM_CKE` low. There is no SDRAM timing, phase, refresh or DDR latency question.
- If M20K ever run short: only 243 of the picture's 500 lines differ (CALCULATED), so a line table brings 157 down to about 76.

## Host links and macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW` | the board and its link; required |
| `MISTER_LW_PAD` | the core reads no pad. The tier keeps a connected pad's traffic off the link, and every released image has it |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture, sound, the scaler's DDR; the released shape |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the mailbox; the menu's rows |
| `MISTER_OCRAM_FIO`, `_GAP=5` | the program file; 5 is the NES port's value |

Not set: `MISTER_LW_EVT` (no host uses it), `MISTER_LW_KBM` (keys stay on the serial link), the sector and mount slots, `MISTER_DE25_DDRAM2`, `MISTER_FB`.
The core has no disks, saves or sound.

**From the DE10 project.** The DE10 revision is `Altair8800`. It has no active macro. Its one SDC, `Altair8800.sdc`, has only the two `derive_` lines
(`de25/sdc_disposition`). Not copied: `ALLOW_POWER_UP_DONT_CARE ON` (the core relies on power-up values), the gated-clock conversion, the SignalTap lines.

### The terminal

On the DE10 the machine talks through the HPS's serial port (`/dev/ttyS1`) or the user port. This board has no user port, and today's framework
ties the serial pins off. **Until the lane exists, BASIC, TurnMon and the echo programs run and cannot be used.** What works: `killbits`,
`StatusLights`, `zeroToSeven`, and programs entered on the switches.

- `UART_RXD`, `UART_TXD`, `mc6850` and `simpleuart` are as upstream wrote them. When the lane is in the framework, **the commented
  `MISTER_DE25_UART` line in `Altair8800_DE25.qsf` is the whole change.** Add 220 to 300 ALMs and 2 M20K (EST).
- `UART_RXD` is asynchronous to the machine and `simpleuart` has no synchroniser, on both boards. In its idle state the pin decides one register bit, `recv_state[0]`, so a late
  edge costs one 2 MHz tick at most (READ, `simpleuart.v:70-74`). Kept as upstream wrote it.
- The rates fit (CALCULATED). The core's bit is 106 clocks of 2 MHz, 18,868 baud, on both boards. The lane sends at 19,171.8. The core samples the last data bit 451 us
  after the start edge, inside that bit (417 to 469 us), and is ready again at 504 us, before the next start at 522 us.
- **Use `stty -F /dev/ttyS1 19200 -crtscts`.** The README's `crtscts` stops typing: the core holds `UART_RTS` at 1, not asserted (`Altair8800.sv`), and that
  is the host's CTS. True on the DE10 as well (READ, INFERRED).
- The core has a one-byte buffer and no flow control, and a byte written while one is being sent is lost. Type; do not paste. As on the DE10.
- `serial_port_select` is tied to 0, so a saved setting cannot route the port to pins that are not there.

## What changed in the text

`tb/de25/altair_de10_same.py` shows that every core file, with `MISTER_DE25` undefined, equals upstream's byte for byte (a newline at the end of a file aside).

| File | Change |
|---|---|
| `Altair8800.sv` | ports from `sys/emu_ports.vh`; names declared above their first use; `LED_USER` 0 (no driver upstream); SDRAM idle; the LW window in `CONF_STR`; `clk_50`, `cen`; the panel's reset registered on its clock; "Reset" and "Enable TurnMon", below |
| `front_panel.sv` | 13 nets assigned in `always` blocks are variables (Error 13386); counters declared first; the LED register, which upstream clocks with `vga_v_blank`, takes the LEDs one clock after that edge, inside the blank |
| `front_panel_mapping.sv` | `leds_status` a variable |
| `altair.sv` | the enable; `cpu_ce` below the names it reads; one divider; the unused enums' include and three nets nobody drives are out |
| `d_flip_flop.v`, `delay.v`, `ram_memory.v`, `turnmon_mem.v`, `samples_mem_bin_io.sv` | parameters declared above their first use; the RAM forms |
| `d_flip_flop.v` | `<=` in place of `=`: the hardware is the same, and a simulator cannot pass a value through several stages in one clock |
| the rest of `rtl/core` | the enable |

Swept and clean: no use before declaration, no undeclared name, no missing or unknown port in the core's own instances, no undriven net, no initial value inside an `always` block, no latch or
combinational loop seen, every `casex` with constant patterns (scripts and reading, not a tool's elaboration).

**Reset.** Upstream sends the menu's Reset to the machine through a delay line whose clock, `clk`, does not exist (`Altair8800.sv`, "RESET", since 2018). The line
stays 0, so on the DE10 the menu's Reset has never reset the CPU: it restarts the panel, all switches go back to OFF and STOP, and CPU and RAM keep
their state (READ; that Quartus 17 ties the missing clock to 0 is INFERRED). **Kept.** `reset_machine_delayed` is 0, and `pulse_gen` and that delay are out. A reset that works would also
hide the loaded program (`rom_loaded`) until it is loaded again. That is the owner's decision.

## The DE10 build of this branch

**The DE10-Nano project does not build on this branch. Build DE10-Nano images from upstream's repository.** The framework's newer `sys/sys_top.v` (`:2807-2811`) always connects five ports,
`LFB_FMT`, `LFB_BASE`, `LFB_WIDTH`, `LFB_HEIGHT` and `LFB_STRIDE`, that upstream's port list in `Altair8800.sv` does not have. A connection to a port that does not exist is an elaboration error (READ; Quartus 17 was
not run). The DE10 text of the core stays upstream's, so this is left. Using `sys/emu_ports.vh` for both boards would add the ports.

## Size (EST, no fit report of the DE10 build exists here)

| | ALMs | M20K | DSP |
|---|---|---|---|
| Framework (released images: 11,700 to 13,200) | 13,000 | 61 | 35 |
| Front panel: 61 rectangle tests, about 1,500 registers, a 157-way ROM multiplexer | 3,000 to 6,000 | 163 | 0 to 1 |
| 8080, UART, buttons, RAM | 1,200 to 2,000 | 6 | 0 |
| **Image** | **17,200 to 21,000 of 46,800 (37 to 45 %)** | **about 230 of 358 (64 %)** | **about 35 of 188** |

Read the first fit against this. Under 160 M20K for the core: a ROM is missing. Under 3,000 ALMs for the core: the panel or the CPU was swept.

## Checks

| Check | Result |
|---|---|
| `python3 -I tb/de25/altair_de10_same.py` | passed, 0 files differ |
| `tb/de25/static.sh` | passed, 10,712 checks (12,632 with the vendor baseline in place) |
| `de25/tools/lint-a5.sh --strict --allow-missing` | passed on `dddef12`, no error |
| `python3 -I de25/tools/port-check.py --pre Altair8800_DE25` | passed on `dddef12`, 0 findings |
| `de25/tools/pack_background.py` | passed, 640,000 pixels |
| `tb/de25/altair_top.sh F` | passed. `de25_top` with this core's macros in Verilator, `emu` in slang and yosys: 82 findings, each allowed by file and name with a reason in `altair_top.allow`; no undriven, implicit, doubly driven or truncated net of the core, no latch, no loop. 10 planted faults of 10 named. Also with the C7 `video_cleaner.sv` |
| `tb/de25/altair_machine.sh` | passed, 24 arms (6 seeds): this machine beside upstream's on every clock, 27 to 28 million clocks a seed, 700,000 stops of 1 to 5 clocks. Every panel switch, single step, the program file, RUN/STOP, a random program with 236 opcodes, HOLD, READY and interrupts, the serial port and TurnMon |
| `tb/de25/altair_machine.sh faults` | passed, 5 of 5 caught |
| `tb/de25/altair_machine.sh enables` | passed, all 38 enables, below |
| `tb/de25/altair_panel.sh`, `netlist`, `faults` | passed: the packed background over 2^20 addresses, the byte RAM, 70 frames of the panel pixel for pixel, 36 LEDs, 25 switches, a spring switch held and let go; 4 planted faults of 4 caught |
| `tb/de25/altair_emu.sh F` | passed: the whole `emu` from the keyboard to the LEDs and the terminal, with ON/OFF, a program file, "Enable TurnMon" and the menu's Reset; 1280 x 720 pixels a frame; 4 planted faults of 4 caught |
| Quartus, a board, the machine's own software (BASIC) in simulation | Quartus and the board: see the status at the top; anything else named here: not run |

**Programs.** The benches make their own 8080 programs (`altair_prog.py`) and replace the TurnMon ROM's bytes in a copy, so they need none of the machine's software. `REAL=1 tb/de25/altair_machine.sh`
runs the `.rom` files of `rtl/roms/games` and the real TurnMon instead: BASIC must ask `MEMORY SIZE?`. That was not run.

**The enables.** `enables` takes `if (cen)` from one register block at a time. 38 blocks: for 19 the difference shows. For 19 no arm sees it in some 690,000 stops; those blocks
are then stopped for good, which every time is seen, so the benches do read them. So one clock too many while the machine is OFF is harmless there. INFERRED why: these registers
are loaded over many clocks of one CPU phase, or while a read lasts, and are used only later. The design has the enable in all 38.

**The order of the clocked blocks.** `front_panel.sv` assigns `cnt_h`, `useSpriteColor` and the ROM addresses with `=` in one clocked block and reads them in another, so a simulator may choose the order.
`altair_panel.sh netlist` compares both panels as yosys builds them, where every register takes the value of before the edge, as in the chip. Upstream's side is edited where a simulator refuses it (`altair_upstream.py` lists the edits).

`files.qip` stays upstream's. `port-check.py` wants the DE10 revision's name in `de25/de10_revision`: one line, `Altair8800`. No `de25/macro_disposition` is needed, because the DE10 project has no active macro.

## Owed before the first build

The framework update with C7 and the tools is in (`dddef12`).

| Command | What it shows |
|---|---|
| `de25/tools/fetch-baseline.sh`, then `de25/tools/lint-a5.sh --strict` | clean after the update |
| `python3 -I de25/tools/port-check.py --pre Altair8800_DE25` | 0 findings after the update |
| `tb/de25/shared.sh V`, `E` and `F` (they come with the update) | the repaired `video_cleaner` in both sync polarities, its elaboration, and the planted faults caught |
| `REAL=1 tb/de25/altair_machine.sh` | the same machine bench with BASIC, TurnMon and the other `.rom` files; about 2 minutes |
| `tb/static.sh`, `tb/de25/de10_same.sh`, `tb/de25/top.sh` | the framework's own, best run in the Template |

There is no SDRAM controller here, so there is no SDRAM bench. After the first synthesis, read in this order:

1. `<rev>.fwdref.txt`: no 16788 line for this core;
2. the RAM summary: 157 M20K for the background with its contents present, 169 for the core, and no RAM as registers;
3. `<rev>.powerup.txt` and the clock report: two core clocks, none unconstrained;
4. the ALM count against "Size".

## Risks

1. **A 320,000-word `altera_syncram` with a `.mif`** has not been built by any port. An empty ROM compiles without an error: no panel is drawn, and no switch is found.
2. **An enable missed or wrong** in one block would show as rare faults around ON/OFF. The lockstep bench covers all 38 blocks ("Checks"); on the chip the enable is a 50 MHz path from the panel's switch.
3. **16 Hz into the scaler**: no other port feeds it so slowly. INFERRED to work, since the scaler reads whole stored frames.
4. **A module named like its own port** (`reset`, `deposit`, `examine`) is upstream's and legal; Quartus Prime Pro has not read it yet.
5. No terminal until the serial lane is finished.

## Framework requests

1. The serial lane, `MISTER_DE25_UART`. This core cannot be complete without it.
2. Fix C7 for `video_cleaner`: in the framework now.
3. The tools update, `de25-fix-tools`, which skips `sys/sys.qip` (above).
4. A `de25_pll_core` stand-in with as many outputs as `de25/core_mhz` has entries, and a shared per-core elaboration script. `altair_top.sh` makes its own.

Faults that touch every core with a picture, this one too: C8 to C11 (video timing, HDR, brightness), C23 (the LEDs are inverted), and the build tool's C1, C2, C17, C18: read the timing and critical
warnings by hand. Not touched: C3, C13, C14, C15, C20, C21, C22 (no core-made clock, no DDR client, disk, SD card or ADC use).

## Upstream bugs (nobody was contacted)

1. **Reset**, above. Kept as it is.
2. **"Enable TurnMon" does nothing** since `2f28320` (2024-12-30), which removed `wire enable_turn_mon = status[10];`. **Restored here**, in one line; with the option at its default the machine
   is the DE10's. The jump at power-up runs before the option is known (bug 1), so after switching it on: RESET twice, EXAMINE FD00, then RUN. It needs the terminal.
3. **`SIOEcho.rom` cannot echo on this core** (READ). It waits for status bit 0 to be 0, the older serial board's sense; `mc6850.v` sets the bit when a byte has arrived. It should send DEL characters until the first key and
   then wait for ever. `serialporttest.rom` and `serialporttest00.rom` have the right sense.
4. The picture clock of 20 MHz, "Clocks": probably an accident.
5. The README's `crtscts`, "The terminal".
6. **DEPOSIT NEXT does not step** (simulated, both texts). It writes the switches at the address where the machine stands and leaves the address, so it does what DEPOSIT does. `deposit_next.v` takes the read that is
   already pending for the first read of the next address. Use EXAMINE NEXT, then DEPOSIT. Kept as it is.
7. **EXAMINE and RESET feed their JMP into the instruction the CPU stopped in** (simulated, both texts). When a running program was stopped in the middle of an instruction, or when the EXAMINE before had a high address byte that is not a
   one-byte opcode (01xx, for example), the jump is taken for operands and the address is wrong. RESET twice, then EXAMINE. Kept as it is.
8. `prg_load` and `prg_sel` are leftovers without a driver; the interrupt input is never driven; `status_menumask` masks nothing; CLR, PROTECT and AUX are not implemented (README).

## Decisions for the owner

1. Release without a terminal, or wait for the serial lane.
2. The menu's Reset: as on the DE10 (now), or repaired.
3. "Enable TurnMon": restored (now), or hidden.
4. The 16 Hz picture (now), or the original 74.25 MHz.
5. DEPOSIT NEXT and EXAMINE (upstream bugs 6 and 7): as on the DE10 (now), or repaired.

## Board test plan

Beside a DE10-Nano with upstream's image where possible. `vsync_adjust=0`. The programs are in `rtl/roms/games`.

1. The picture: 36 LEDs, 25 switches, the cursor on every switch, colours. All switches start at OFF and STOP.
2. ON, load `zeroToSeven.rom`, RESET, then EXAMINE NEXT seven times: 0 to 7 on the data LEDs, the address counts.
3. Any address on the switches, EXAMINE, data on the switches, DEPOSIT, EXAMINE NEXT, DEPOSIT, EXAMINE again: the bytes are there. Use page 0 first, then FB10 (stack RAM). DEPOSIT NEXT writes and does not step, as on the DE10 ("Upstream bugs", 6 and 7).
4. `StatusLights.rom` with SINGLE STEP: the status LEDs follow the comments in `rtl/roms/source/StatusLights.asm`; at the end HLTA.
5. `killbits.rom`, RUN: the light moves; the sense switches hit it. OFF and ON while it runs, several times: it goes on where it stopped.
6. Load with the switch at OFF: nothing is loaded, as on the DE10.
7. The menu's Reset while a program runs: switches to OFF and STOP; after ON and RUN the program goes on.
8. An hour of `killbits`, and a load of another core and back.
9. With the serial lane: `stty -F /dev/ttyS1 19200 -crtscts`, `screen /dev/ttyS1 19200`. `serialporttest.rom`: typed text comes back. `basic4k32.rom` with sense switches 15 to 10 and 8 on, 9 off: `MEMORY SIZE?`, then a small
   program with FOR, PRINT and INPUT. "Enable TurnMon" on, STOP, RESET twice, EXAMINE FD00, RUN: the monitor answers.

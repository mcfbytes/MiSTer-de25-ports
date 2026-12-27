# Coleco ADAM, ColecoVision and Super Game Module on the DE25-Nano

Status: **ported, elaborated and simulated against upstream's text; built (6b039fc: 20,987 ALMs, setup slack +0.278 ns), starts on a board.** See "Checks that were run".
Figures below say where they come from: *traced* (followed by hand in the source), *model* (a small Python model of one state machine), *upstream* (upstream's own notes), *estimate*.

Upstream base: `a674b35`. Framework: Template_MiSTer `de25-framework` at `dddef12` (first `152b982`), each copied unchanged in one commit. The revision is `ColecoAdam_DE25`.

**Not there yet:** FujiNet and the ADAM printer. Both use the HPS serial port, and the framework has no lane for it ("The serial link"). Their logic is all in the source, behind one switch.
The board or the framework does not offer: analog video, direct video, S/PDIF and ALSA, and the host's `hdmi_audio_96k`, `dvi_mode` and `hdmi_limited` settings (`de25/README.md`, section 10).

## The DE10 text

Twelve upstream source files changed. The port differs from upstream in behaviour in two places only, both repairs of a hang ("Two repairs"). With `MISTER_DE25` undefined each is upstream's, byte for byte: `tb/de25/adam_same.py` shows it without a simulator. Everything else is in new files.

The DE10 revision is `ColecoAdam` (`ColecoAdam.qsf`, the only one). It sets no `VERILOG_MACRO` and lists no SDC, nor does `files.qip`, so there is nothing to carry over.

**This branch does not build for the DE10-Nano.** Upstream's `emu` has its own port list, without `LFB_*` and with a 49-bit `HPS_BUS`; the framework's `sys/sys_top.v` connects `LFB_*` by name.
Under the macro the core includes `sys/emu_ports.vh`. The way out is one deliberate change to the DE10 text (the same include on both boards), which is the owner's to decide, for every core with its own list.

## Clocks

| Clock | Use | DE10-Nano asks for | Here | Error |
|---|---|---|---|---|
| `clk_sys` | everything, by clock enables (/4, /8, /12) | 42.666 MHz | 42.666667 (50 MHz x 64 / 75) | +15.6 ppm |
| `clk_sdram` | the `SDRAM_CLK` pin only | `clk_sys` inverted in the fabric | the same, 19400 ps late | +15.6 ppm |

- One fixed IOPLL on BF23's 50 MHz. The trimmable V16 input feeds the HDMI pixel clock only. No PAL mode, no run-time change.
- 15.6 ppm is one frame in 18 minutes and inside a crystal's tolerance. The framework's cascade could give +0.010 ppm (`core_up` = `53 1 158 145 1 57`); it is not worth a second PLL.
- The UARTs' `CLK_HZ` stays 42,666,000: the same 15.6 ppm.
- The real machine runs at 42.954545 MHz / 12, so this core is 0.67 % slow on both boards. The port keeps the DE10-Nano's rate.
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`, the ones another core has fitted with.

## SDRAM

`rtl/sdram.sv`, edited in place: channel 0 is the cartridge (1 MB) and its download, channel 1 the memory expander (up to 2 MB). T = 23.44 ns, CAS latency 2, single accesses with auto precharge,
one slot of 7 clocks at a time, a one-word cache per channel. Limits are the slowest figures seen for this family of 1.8 V parts; check them against the exact part's sheet.

| Rule | Here (traced) | Limit used |
|---|---|---|
| ACTIVE to READ or WRITE | 1 T = 23.4 ns | 18 ns |
| ACTIVE to the start of a read's auto precharge | 2 T = 46.9 ns | 42 ns |
| WRITE to the next ACTIVE or REFRESH | 6 T = 141 ns | write recovery + tRP, 33 ns |
| ACTIVE to ACTIVE; REFRESH to ACTIVE | 7 T = 164 ns | 60 ns; 80 ns |
| a command to a bank whose precharge is pending | cannot happen: slots do not overlap | |
| start-up | 332 us, PRECHARGE ALL, 8 refreshes 164 ns apart, mode register 0x220, BA 0 | 200 us, 8 refreshes 80 ns apart |
| refresh | one per 333 clocks: 8192 in 63.94 ms (model) | 64 ms |

The 1-clock tRCD that fails on this board in faster controllers is legal here: 23.4 ns.
The refresh has 0.06 ms to spare, and it holds: a late one is made up (`refresh_cnt` keeps the remainder) and forced at twice the interval. Another number would move the CPU's rare wait states.

**What changed**, all under the macro: 8 start-up refreshes instead of 2, in the same start-up time; `dq_out` loads on every clock, as the pad registers need
(`wdata` is there one clock before, so the data still leaves with WRITE); `cmd` and `booting` are used below their declarations; `init` comes through two flops.
**No command moved and no clock was added.** `tb/de25/adam_sdram.sh` compares `ready` and the data with upstream's text on every clock.

**The CPU waits for the SDRAM** (`cart_wait_n`, `exp_wait_n`), so late data is never wrong data, but each wait makes the program slower. Edges from the start of T1, a T-state is 12 clocks (traced):

| Edge | What happens |
|---|---|
| 4, 5 | MREQ and RD fall; the controller sees the request |
| 12 | `last_d` holds the byte and `busy` clears. With a refresh in the way: 18 at the latest |
| 16 | the CPU samples WAIT in T2: `busy` must have cleared at edge 15 |
| 28 / 36 | data / opcode taken |

A read that misses the cached word costs no wait, 3 clocks to spare. A refresh in the way costs one T-state on 3 of 333 such data reads (model); opcode fetches have the console's own wait state and never pay.
That is the DE10-Nano's timing. One more clock in the slot would make it 5 of 333, so none may be added.

**Capture phase.** Data is taken 3 T after READ leaves, so phase + round trip must reach T - tOH. Upstream's 180 degrees (11.7 ns) should fail here. Carrying over the window another core
measured on this board, the lower edge is at 15.4 to 16.9 ns and the upper near 21.9 ns. **Start: 19400 ps** (`de25/core_mhz`); sweep 15500 to 22000 on the board.
ColecoVision has the same clock, latency and capture point: one sweep serves both.

No DDR is used.

## Download

`MISTER_OCRAM_FIO` sends a byte every `GAP` + 2 = 7 clocks. A write takes 7, or 14 behind a refresh, and the controller holds one waiting write, so a byte could be overwritten. Upstream connects no wait.
Here `ioctl_wait = ioctl_download & ~cart_ready`. Traced through `sys/lw_lane.sv` (`lw_link_seq`): with the strobe up after edge 0, `ioctl_wr` is up after 2, `cart_ready` down after 3, and the lane looks up to edge 5 at `GAP` 5.
The wait also holds the first byte until the SDRAM's start-up is over.

## Block RAM

`de25/rtl/adam_ram_a5.sv` has upstream's four modules (`rom`, `spramv`, `dpramv`, `bram`) with the same ports. Upstream's files use each array above its declaration, which Quartus Prime Pro would not build.

| RAM | Form | M20K, estimate |
|---|---|---|
| CPU RAM, 2 x 32 KB, two ports, one clock | the framework's `a5_tdp` | 32 |
| VRAM, 16 KB, one port | `a5_spram_sz`, and a copy of the byte just written, as upstream's RAM gives it | 8 |
| BIOS 8 KB, SmartWRITER 32 KB, EOS 16 KB | inferred, `$readmemh` from upstream's `rtl/*.hex` | 28 |
| 8 sector buffers, 512 bytes, two ports | `a5_tdp` | 8 |
| FujiNet packet, printer FIFO | upstream's text, inferred | 2 |

**The `.hex` paths are from the project folder: check in the first synthesis report that all three ROMs were read.** An empty one is a black screen without an error.

A byte that one port reads while the other writes it is undefined here, for that clock. Traced:

- **CPU RAM, disk and tape reads, FujiNet:** the copy into RAM waits until the Z80 has left its bus (`DISK_READ1`, and `FJ_FETCH_REQ` and `FJ_STORE_REQ` for FujiNet, in `cv_adamnet.sv`).
- **CPU RAM, disk and tape writes:** the copy out of RAM asks for the bus but does not test the acknowledge (`DISK_READ0` goes to `DISK_WRITE0`). Nearly always the sector is loaded first, which takes far longer than the Z80 needs
  to let go. If the buffer already holds the sector the copy starts at once. The Z80 is then still in the write of the DCB's command byte, or in the opcode fetch after it, so the only byte it can write is that DCB byte, not the data.
- **Keys and printer:** the software touches those buffers only before or after the DCB's status, and the DCBs are registers.
- **Sector buffers:** a load and the core's use of the buffer cannot overlap (`buf_valid` is 0 during a load). A flush and a new write can, in the one case under "Links and macros". Then the host could get an undefined byte, but only if
  `hps_io` takes it in the clock after the collision: port A reads again on every clock, and the address stands for many. The DE10-Nano sends a mix of old and new bytes in that case. Look again when a faster disk lane is used.

`eos_a[13]` has no driver upstream, so only the lower 8 KB of `eos.hex` are read, on the DE10-Nano too. It is tied to 0 here.

## Links and macros

The reason for each macro is beside it in `ColecoAdam_DE25.qsf`.

| Data | Path |
|---|---|
| Cartridges | `MISTER_OCRAM_FIO` |
| Pads, sticks, spinners | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Keyboard; 4 floppies and 4 tapes, read and write | the serial link |
| FujiNet, printer | needs `MISTER_DE25_UART` |

Not used: `MISTER_LW_EVT` (no host serves it), `MISTER_FB`, `MISTER_DE25_DDRAM2*`, `MISTER_DE25_UP`.

**Disks.** The framework's OCRAM sector slot only reads, and all eight images are written, so they stay on the serial link: about 1.4 ms a sector against 0.27 ms on the DE10-Nano (computed, not measured).
A read holds the Z80 off its bus until the sector is there (`DISK_READ0` in `cv_adamnet.sv`), so it is a longer pause and never wrong data. When the framework has a writable disk lane it needs one qsf line and no core edit.
The rule that LBA and direction hold from request to acknowledge is met: `lba_fdd` is loaded with the request and moves only in `IDLE` (`track_loader_adam.sv`).

**One upstream weakness has a wider window here.** The last sector of a write is flushed after the Z80 has its bus back, and `disk_flush` is seen only in `IDLE`. If a new write starts on that very sector before the flush has ended,
it goes into the buffer at once (`disk_sector_loaded` stays 1 during `WRITE`), its own flush waits for the next access to that drive, and a Reset in between loses it. The window is the link's time plus the host's.
Few programs can meet it. The core makes every transfer at least 1024 bytes and starts it on an even sector, so writing the same 1024-byte block twice always reloads the first half, which waits for the flush.
It takes a DCB length of an odd number of sectors (1025 to 1536 bytes, for example) and then a write that starts on its last one.
Also upstream's: a Reset before the host has taken the last flush loses that flush, whatever the length, because the DCB reports success first. Behaviour kept; test 6 below.

## The serial link

FujiNet (UART mode 8) and the printer (mode 7) talk to programs on the HPS through `UART_TXD` and `UART_RXD`. The shell ties `UART_RXD` to 1 today.

- `ColecoAdam.sv` defines `ADAM_NO_UART` when `MISTER_DE25_UART` is not set. Then `uart_mode` is 0, field 1 of `CONF_STR` has no `UART` entry, and the item "FujiNet: boot CONFIG" is absent. Nothing else changes.
- The mode is forced, not only the menu: a saved mode 8 would make each reset wait up to 20 s (`T_PATIENT` in `cv_adamnet_master.sv`) for a gateway that cannot answer.
- With the lane, uncomment `MISTER_DE25_UART=1` in the qsf. All of it comes back as upstream wrote it. The core uses two wires and no flow control, and `UART_RXD` passes two flops.
- Until then the ADAM's printer takes bytes and drops them, as on the DE10-Nano with the connection at None, and each core load waits 1.5 s before the ADAM starts, also as there.
- Not checked: that Main on this board sends modes 7 and 8, and that `mister_printerd` and FujiNet-PC are on its image.

## Quartus Prime Pro

`tb/de25/adam_scan.py` lists the classes below in the text the build reads, and finds none left. With `--base` it finds them in upstream's.

| Found in upstream's text | Where | Edit |
|---|---|---|
| 20 names used above their declaration: silent 1-bit nets without a driver | `ColecoAdam.sv` 18, `sdram.sv` 2 | declared first |
| a net assigned in a procedure (13386) | `ctrl_p6`, `disk_flushed` | `logic` |
| **an asynchronous reset that loads a signal** | `lower_mem_adam`, `upper_mem_adam` in `cv_addr_dec.sv` | below |
| the same, in form only: the signal is a constant | `cnt_vert_q` in `vdp18_hor_vert.sv` | the constant |
| two drivers | `last_35_reset_bit`; `port_a_s`, `port_b_s` in the AY chip | removed: nobody reads them |
| no driver | `VGA_DISABLE`, `eos_a[13]`, `disk_error`, `lastkey_in*`, `ext_rom_a_o` | 0 |
| tables with a value and no driver: could be tied to 0, giving a black picture or silence | two colour tables, two DAC tables | constants |
| an `initial` block beside `always_ff` on one variable, which the standard forbids | 9 blocks in `cv_adamnet`, `cv_adamnet_master`, `cv_fuji_uart`, `cv_printer_uart` | plain `always` |
| an initial value beside `always_comb` or a port | `ctrl1`, `lastkey_in_valid` | dropped |
| `'x` as a value | `mod_6_f` in `vdp18_ctrl.sv` | 0. It is met at pixel -6 only, where 0 is also the right remainder, and an even pixel's access is not used |
| a Verilog 0 for a `std_logic` generic | `FAST_IO_G` | the entity's own default, `'0'` |

**The memory map after a reset.** Upstream loads the two map registers asynchronously from `mode | game_mode_i`. No register of this chip can do that. Here the load is clocked and lasts one clock longer than the reset.
Traced: the Z80 is in reset, or in its first clocks, and reads nothing by then. The extra clock matters in one case: changing Mode after a cartridge was loaded. That reset lasts one clock, and `game_reset` falls on the edge that ends it,
so what the DE10-Nano takes depends on delays in the chip. Here the register takes the value after the edge: SmartWRITER for Computer, as the text above `game_reset` intends.

A clocked load is also a clock late when a reset *starts*. The lockstep found it: a reset inside an access to the expander sent one stray request to the SDRAM, for one clock of old strobes met the new map.
So `lower_mem` and `upper_mem` take the reset's value in its first clock without the register (`~reset_n_i & reset_q`). `exp_bank_o` still clears a clock later; no access can see it.

**Two repairs.** Both faults are upstream's, both hang until the core is loaded again, and both are repaired here under the macro. `adam_lock.sh run 1 8 raw` shows them in upstream's text.

- *A reset inside a write to the SN76489*: `ready` stays low, it is in the Z80's WAIT, and the CPU stands still. The `ready_x <= '1'` below, made for the power-up value, repairs this too.
- *A reset inside a disk or tape write* that waits for a sector's flush: `cv_adamnet` stays in `DISK_WRITE2` for a flush that the reset has dropped, and no disk or tape works again.
  Now the reset sends it to `DISK_IDLE`, and `track_loader_adam` reports a clean buffer as flushed. The wait is about five times longer on this board (the serial link), so the fault would show more often.

`ALLOW_POWER_UP_DONT_CARE` is off (the DE10 project has it on): the power-on reset in `cv_console.sv` and `eos_en` have no initial value and rely on 0.

### The sound chips

VHDL has no preprocessor, so the two chips have copies in `de25/rtl/*_a5.vhd`. `tb/de25/adam_vhdl.py` holds every edit, makes the copies (`--write`) and checks them.
Besides the table's rows: `ready_x <= '1'` in the idle state of `sn76489_audio`. It is equal in every state that can occur without a reset, but the chip has no reset and its `ready` is in the Z80's WAIT: if `ready_r` came up 0 the machine would never start.
`io_a_i` and `io_b_i` get a default, because the core leaves them open.

`files.qip` names two files that do not exist (`rtl/tv80/tv80s.v`, `tv80n.v`). None of `rtl/tv80` is in the DE25 list: the CPU is `t80sv`. `rtl/bram.vhd` is not listed either; nothing uses it.

## Size, estimated

Upstream's DE10-Nano build takes 40 % of 41,910 ALMs and 214 of 553 M10K, with 4.75 ns of slack on `clk_sys` (`HANDOFF.md`; Quartus 17.0.2). About 7,300 of those ALMs are the DE10 shell.

| | Estimate | Of |
|---|---|---|
| ALMs | 21,400 to 24,900 (core 9,700 to 11,700, shell 11,700 to 13,200) | 46,800: 46 to 53 % |
| M20K | 132 to 147 | 358: 37 to 41 % |
| DSP | 35 to 45 | 188 |

Without the serial lane the FujiNet and printer logic is swept away on purpose, up to about 1,250 ALMs. **Below about 19,000 ALMs suspect that more was swept; above 30,000 a RAM became registers.**
The serial lane will add 220 to 300 ALMs, a disk lane about 450 to 600. Timing should be easy at 23.4 ns.

## Faults known in the framework at 152b982 (the import of dddef12 fixes most of them)

From the audit of 2026-12-24. They are being fixed centrally; nothing is patched here.

| Item | This core |
|---|---|
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: read the timing, SDC and IP messages by hand (below) |
| C5: nobody checks the SDRAM pins' I/O registers | applies: a step of its own after the first fit (below) |
| C8, C10, C11, C23, C26, C27, C31: `vsync_adjust=2`, refused modes, HDMI settings, LEDs, link and PLL recovery | common to all cores |
| C4: macros and SDC of the DE10 project | checked: there are none |
| C15: LBA, count and direction must hold from request to acknowledge | met (above) |
| C20: clocks from the core's own SDC | none are created |
| C7, C13, C14, C21, C22, C24, C25: `arcade_video`, `video_cleaner`, `sd_card`, DDR, ADC, UART's idle lines | not used |

## Risks

1. The SDRAM phase. Only a board can settle it. In the simulated sweep 19400 ps passes with all three sets of board delays, 14000 to 23000 being the outer limits.
2. Quartus Prime Pro reading something its own way, without an error. In the first synthesis report look for: undriven or implicit nets (accept no 16788, 16746 or 16749), the three ROMs' contents, latches
   (`numstick.sv` is expected to give warnings about its block-local variables), and in the power-up report `ready_r`, `noise_lfsr_r` and the tone flip-flops of `sn76489_audio`, which have no reset.
3. The pixel `case` in `vdp18_ctrl.sv` compares a signed number with negative constants. If sprites are missing, look there first.
4. Verilator, slang and Yosys accept the text; Quartus Prime Pro has not read it. Simulation says nothing about pads, timing or the ROM files' paths.

## The checks, and how to run them

```
sh tb/de25/adam_lint.sh [uart]             # Verilator, slang, Yosys, GHDL: de25_top with this core; implicit, undriven, multiply driven, truncated nets, latches; 10 planted faults
sh tb/de25/adam_sdram.sh [sweep]           # Icarus: strict chip model, `ready` and data against upstream's text on every clock, downloads, 11 planted faults
sh tb/de25/adam_ram.sh                     # Verilator: the four memory modules against upstream's, the ROM images included
sh tb/de25/adam_lock.sh run SEED MCLOCKS [uart|garbage|raw]   # the whole core against upstream's on every clock, with programs of our own
sh tb/de25/adam_lock.sh faults             # 19 planted faults
sh tb/de25/adam_machine.sh [PART...]       # SDL2: upstream's simulator with the real ROMs on both texts; about 40 minutes
```

`adam_lint.sh` allows a finding by file and name, with the reason beside it. The Yosys front end stops on `t80sv_T80pa`, so there the Z80 is checked on its own.
`adam_lock.sh` compares the CPU's bus, memories, picture, sound, sector slots, printer and serial line, with random programs, disks, tapes, cartridges, input, resets and Mode changes.
It shortens the 1.5 s hold after a load and FujiNet's 20 s, and gives upstream's copy the two repairs. A run fails too when a seed does not reach every kind of access.

**Owed:** the first build with `de25/tools/build.sh`, then `port-check.py --post`. Of the framework's own benches `run.sh` did not end within 45 minutes; `lp4b`, `ddr_ll`, `pclk` and `top` were not run here (this core uses no DDR).

## After the first fit, before any board run

1. **The SDRAM pins' I/O registers**, before the phase sweep. The fitter only warns when it cannot place one, no tool reads it, and the phase would then change from build to build.
   In the fit report's pin tables all 16 `SDRAM_DQ` rows must show an input, an output and an output enable register, and every driven `SDRAM_A`, `SDRAM_BA`, `SDRAM_DQMH`, `SDRAM_DQML`,
   `SDRAM_nRAS`, `SDRAM_nCAS` and `SDRAM_nWE` an output register. `SDRAM_CLK`, `SDRAM_CKE` and `SDRAM_nCS` have none by design.
   Look at `SDRAM_nRAS`, `SDRAM_nCAS` and `SDRAM_nWE` first: their register `cmd` powers up as 1, and no port has shown yet that an I/O register here can. If they are missing, the initial value is the first suspect.
   The qsf forbids synchronous clears and sets on `cmd`, `dq_*` and `sdram_q`, whose names `de25_pins.tcl` does not cover.
   One `dq_oe` drives 16 pins, and `SDRAM_A[12:11]` also drive the two mask pins, so the fitter has to duplicate those registers. The NES port has the same form.
2. Timing met in the final `sta.rpt`, no unconstrained clock, and no critical warning from an SDC file. Do not trust the script's exit code alone.
   Look at the recovery path of `m1_wait_q` in `cv_console`: a register clears it asynchronously, on the same clock.
3. The core PLL's frequency and phase as asked for: 42.666667 MHz, 19400 ps.
4. The points under "Risks" 2 and 3; the RAM summary (no RAM in registers); under `emu` the size of the Z80, the VDP, both sound chips and `cv_adamnet`.

## Checks that were run

2026-12-25, after the import of dddef12: the text checks, port-check, lint-a5 and static.sh (17918 checks) pass. Run again and passed: `adam_lint.sh` and its `uart`, `adam_ram.sh`, `adam_sdram.sh`, `adam_machine.sh benches`, `adam_lock.sh run` with seeds 1, 2, 5 `garbage` and 8 `uart`, and its 19 planted faults. Not repeated: `adam_machine.sh`'s scenes and the other seeds, which read no file that changed. The rest below is from 2026-12-24.

All on 2026-12-24 and 25, after the last edit of the core's text.

| Check | Result |
|---|---|
| `adam_lint.sh`, `adam_lint.sh uart` | passed, 10 planted faults seen in each |
| `adam_sdram.sh` | passed: 8 runs, 11 planted faults caught |
| `adam_sdram.sh sweep` | 18000 to 23000, 17000 to 22000 and 14000 to 20000 ps for short, middle and long board delays |
| `adam_ram.sh` | passed: 100000 clocks, 0 differences. Upstream's written-byte copy is needed: without it 33224 |
| `adam_lock.sh run`, seeds 1 to 4 | passed, 0 differences in 93, 143, 96 and 155 million clocks |
| seeds 5 and 6 `garbage` | passed, 0 differences in 98 million clocks each: no byte read during a write from the other port is used |
| seeds 8, 9 and 10 `uart` | passed, 0 differences in 89, 74 and 76 million clocks. Seed 7: 0 differences in 109 million, but its program writes no tape, so the script fails it for coverage |
| `adam_lock.sh run 1 8 raw` | passed: upstream's two hangs shown, the port has neither |
| `adam_lock.sh faults` | passed: 19 of 19 seen |
| `adam_machine.sh` | passed: SmartWRITER with typing, `banktest` 2M, `uppertest` 256K, `vramtest`, FujiNet's link: pictures and bytes the same; upstream's SDRAM and printer benches pass |
| `adam_same.py`, `adam_scan.py`, `adam_vhdl.py` | passed: 12 sources, 32 files with 0 findings, 2 copies |
| `port-check.py --pre ColecoAdam_DE25` | passed, 0 findings |
| `lint-a5.sh --strict` | passed, 30 listed, all in the framework or waiting for a fit |
| `static.sh` | passed: 12632 checks, the HPS pins included |
| the framework's `f2h_ocram`, `manifest`, `powerup`, `parity`, `si5332`, `hdmi`, `same16754` | passed |
| framework files against `152b982` | the same |

`adam_machine.sh` uses upstream's simulator, which has stand-ins for the sound chips; `adam_lock.sh` has the real ones.

## Board test plan

Upstream ships a kit in `hardware_tests/` (memory test cartridges and `.mgl` files): use it as it is.

1. The SDRAM phase, first (after the I/O register check above): a RAM tester around this controller or ColecoVision's, 15500 to 22000 ps; then the middle of the window into `de25/core_mhz`.
2. `banktest` and `uppertest` at every Expansion RAM size, `vramtest`.
3. SmartWRITER from power-on; typing with shift and control; Mode between Computer and Console, also with a cartridge loaded.
4. Donkey Kong; a MegaCart of 128 KB or more; an Opcode Super Game Cartridge, saving a high score and reading it after a reset; a Super Game Module title (AY sound).
5. A floppy and a tape boot; CP/M; drives 1 and 4 of each kind.
6. A disk write read back after the image is mounted again; a Reset during a disk write, after which disks must still work; the same 1024-byte block written twice in a row; a 1536-byte write followed at once by a write that starts on its last sector. Compare whole sectors byte by byte. A tape save.
7. Both sound chips by ear: noise and all three tones. Silence points at the DAC tables or the power-up values above.
8. Keypad from the pad, the numpad and the stick overlay, both players; "Purple Tr", "Blue Tr"; all three Spinner settings.
9. Border, hq2x, scanlines, every Scale setting, `vsync_adjust=2`.
10. Ten downloads of the same image, and a second cartridge without a reset between.
11. With the serial lane: FujiNet's CONFIG from floppy 1 empty, a FujiNet disk, "FujiNet: boot CONFIG"; a page printed to PDF.

## Framework requests

- **Needs framework (feature):** the serial lane `MISTER_DE25_UART`, with Main sending modes 7 and 8. The release waits for it.
- **Needs framework (speed only):** a writable disk lane for 8 slots of one 512-byte block.
- `lint-a5.sh` could report, in a core's files, what `tb/de25/adam_scan.py` does: it passed this core with nets assigned in procedures, doubly driven variables, an asynchronous load and 20 early names present.
- The benches' `de25_pll_core` stub has one output; every core with an SDRAM needs two.
- A word in `docs/DE25.md` for cores whose `emu` has its own port list: their DE10 build stops at the `LFB_*` ports once `sys/` is replaced.

## Upstream's, for the record

Not reported anywhere. All but the first two and the last are handled under `MISTER_DE25` or in the copies.

- `files.qip` lists `rtl/tv80/tv80s.v` and `tv80n.v`, which do not exist.
- A disk flush can be lost when a write starts on the sector that is still being flushed, or by a Reset right after a write ("Links and macros").
- The download has no `ioctl_wait` and relies on a slow host.
- A reset inside a write to the SN76489, or inside a disk or tape write, hangs the machine or its disks ("Two repairs").
- `cv_addr_dec.sv` loads two registers asynchronously from signals that change with the reset.
- `last_35_reset_bit`, `port_a_s` and `port_b_s` have two drivers; `eos_a[13]`, `VGA_DISABLE`, `disk_error` and `ext_rom_a_o` none.
- The SDRAM gets 2 start-up refreshes. `SDRAM_CLK` is `~clk_sys` through the fabric, not a DDR output register.
- `numstick`'s comment and cycle counts are for 42.95 MHz; the clock is 42.666 MHz.

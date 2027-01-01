# MSX on the DE25-Nano

Status: **ported, elaborated and simulated; built. Run on a board as `de25-msx-20261225`: starts.** What ran: "Checks that were run". What is left: "Owed before the first build".
Figures say where they come from: *traced* (followed by hand in the source), *simulated*, *model* (a small Python model of the SDRAM state machine), *estimate*.

Upstream base: `0aac8a5`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged in one commit. The revision is `MSX_DE25`.
No machine, cartridge, sound chip, mapper or disk controller is left out.

**The size was the open question before the first build; the core fits and met timing.** The estimate had been 42,000 to 48,000 of 46,800 ALMs.

## The DE10 text

Every edit of an upstream file is under `MISTER_DE25`. `tb/de25/msx_same.py` takes those parts out and compares the rest with `0aac8a5` byte for byte. `Readme.cs.md` is not changed.
The DE10 project (`MSX.qsf`) sets no `VERILOG_MACRO` and has one SDC file, `MSX.sdc`.

## Clocks

| Clock | Use | DE10-Nano asks for | Here | Difference |
|---|---|---|---|---|
| `clk_sdram` | SDRAM controller, video output | 85.90908 MHz | 85.909091 (50 MHz x 189 / 5 / 22) | +0.13 ppm |
| `clk_core` | the machine | 21.47727 MHz | 21.477273 (/ 88) | +0.13 ppm |
| `SDRAM_CLK` | the chips | `clk_sdram` inverted, 5820 ps | `clk_sdram` 6747 ps late | |

- One fixed IOPLL on BF23's 50 MHz (`de25/core_mhz`, `de25/rtl/pll.sv`). No rate changes at run time. The trimmable V16 input feeds the HDMI pixel clock only.
- The counters are `pll-search.py`'s; the IP generator has the last word.
- The PLL runs through `RESET`, as in the other DE25 cores. The machine and the SDRAM controller still take their resets from `RESET` and `locked`.
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`: the SNES port's, which has the same rates.

## SDRAM (`rtl/peripheral/sdram.sv`)

T = 11.64 ns, CAS latency 2, single words with auto precharge. Four users: ch1 CPU and the RAM fill, ch2 flash writes, ch3 SRAM saves, ch4 OPL4 samples.
Clocks are counted from the `clk_core` edge C at which an access starts: request taken C+2, ACTIVE C+3, READ or WRITE C+5, data in the pins' register C+8, the R800 takes it at C+12.
**None of these moved**, so the CPU and the VDP see the DE10's timing. Simulated: with race-free clocks both texts have the data for the 3rd `clk_core` edge, no read later (`run_sdram.sh` in `msx_upstream.sh`).

| Rule | Upstream, worst | Here, worst (model) | Limit used |
|---|---|---|---|
| ACTIVE to READ or WRITE | 23.3 ns | 23.3 ns | 18 ns |
| ACTIVE to ACTIVE, same bank | 58.2 ns | 69.8 ns | 60 ns |
| REFRESH to ACTIVE, chip 0 / chip 1 | 81.5 / 69.8 ns | 93.1 / 81.5 ns | 80 ns |
| WRITE to ACTIVE | 34.9 ns | 46.6 ns | 33 ns |
| ACTIVE to the start of auto precharge (tRAS), read / write | 34.9 / 38.3 ns | the same | **42 ns: not met without the chip's help** |
| wait before the first command | 141 us | 202.6 us | 200 us |
| gap between refreshes | 7.5 us | 7.5 us | 7.8 us |

The limits are those recorded in other ports for this family of 1.8 V chips; check them against the part's sheet.

**tRAS:** every access relies on the chip holding its auto precharge back until 42 ns have passed. The SNES port found that the sheet does not say whether it does.
NES and SNES run on the board with READ 23.3 ns after ACTIVE as here; that is evidence, not proof. `msx_sdram.sh` counts these accesses, all of them, and has a run with a chip that starts its precharge without waiting: no other rule breaks there.

What changed:

- **Refresh:** one more idle state after it. A shared refresh starts at C+11 of a cycle in which no access starts, so the controller is back exactly when the next request can be acted on, at C+19: no CPU access waits. A second one would make some accesses wait a clock. Simulated: the R800's reads are late when the refresh is three clocks longer.
- **Write:** one more idle state.
- **Start-up:** 15-bit counter, 202.6 us of NOP, then for each chip PRECHARGE ALL, 8 refreshes and the mode register, 8 T apart.
- **Data pins:** a free-running input register `dq_in`, and `ch1_saved_data`, which holds the word from C+9. The output register loads on every clock; the pins are driven in the WRITE clock only.
  The path into the CPU has 3 T = 34.9 ns, where the DE10 has 4 T. If that fails in the fit, the other form is upstream's: one register with an enable at the pins.
- **RAM fill:** `sdram_ready` falls one clock after a request is taken (C+3, from the register `ch1_rq`), also while a refresh holds the request up. The fill looks at it again at C+8.
  It is not cleared from `ram_cs` directly: that would time the CPU's address decode at one T, outside the two-clock exception on `ch1_*`. Upstream's text clears it with the ACTIVE command, so a refresh that holds up one byte can let `memory_upload.sv` (`STATE_FILL_RAM`) send the next one too early, and it is lost.
  Model: upstream's timing loses a byte in 10 of 82 starting positions of the refresh counter, the longer refresh and write in 20, the fixed form in none. Only the fill reads `sdram_ready` of ch1.
  Simulated: 160,000 bytes in each phase, none lost; without that line 386 are. The counter steps by 500, a multiple of 4, so its phase against `clk_core` is set by the end of reset for the whole run: the bench runs all four.
- `state` had its initial value inside the `always` block. Quartus Prime Pro applies that on every clock and the controller would never start.

`SDRAM_CLK` starts at 6747 ps (208 degrees), measured good in the SNES port at the same rate. This controller still needs its own sweep on the board.
With tAC 8 ns, tOH 2.5 ns and command hold 1 ns, and assumed delays (clock out DC, data each way DI), the window by hand is
`9140 - DC - DI` to the smaller of `15280 - DC - DI` and `10640 + DI - DC` ps. The three delay sets of `sweep` give 6140 to 9640, 4340 to 8840 and 2140 to 8280: 6747 is inside all three, 0.6 ns from the common lower edge.
Simulated, in steps of about 1 ns: 6747 to 9500, 5000 to 8500 and 3000 to 7500 pass, the steps next to them fail.

## Other memories

| Memory | Form here | M20K (estimate) |
|---|---|---|
| Machine RAM 256 KB, two ports | `dpram` in `de25/rtl/msx_ram_a5.sv` | 128 |
| Video RAM 2 x 64 KB | `spram`, same file | 64 |
| Keyboard tables, floppy track, SRAM-save buffer, `sd_card` | `spram`, `dpram`, `sys/sd_card.sv` | 13 |
| Matsushita SRAM, RTC, LED font, VDP buffers | inferred | 6 |

- `spram`: Agilex 5 gives undefined data on the clock after a write. A copy of the written byte goes out instead, as the DE10 does.
- `kbd.mif` and `kbd_pc.mif` are named from the project folder. **If they are not found the keyboard is dead without an error**: read the RAM contents in the synthesis report.
- `wave_ram` of the SCC (`scc_wave.sv`) reads without a clock. Two LUT RAMs with a bypass replace 2048 registers for each SCC. Traced: both outputs equal the DE10 text's on every clock.
- `sd_card` is the framework's `sys/sd_card.sv`, which has a form for this device since dddef12 (C21). The private copy is gone.
- Core DDR (`ddram.sv`) is unchanged: packs, ROMs, tapes, at 0x30000000 to 0x34000FFF, inside the framework's window. Nothing waits for it with a deadline: it is read while the machine is in reset, or far ahead by the tape.

## Quartus Prime Pro

- **Each file is compiled alone.** Nine enums at file level in `rtl/package.sv` are now in `package MSX_UNIT`, and 44 files import it. The `CONF_STR` parts of `msx_config.sv` are in `MSX_CONF_STR`.
- **A name used before its declaration becomes an undriven 1-bit net.** About 120 in 18 files were moved up. `tb/de25/msx_scan.py` lists what is left: nothing. It is a text scan, not a compiler.
- `always_ff` on a variable that an `initial` block also writes is now `always` (8 files). `"M10K"` attributes are `"M20K"`.
- **A net cannot be assigned in an `always` block** (error 13386). 48 output ports had no `logic`: 44 in `tv80_mcode.sv`, one each in `tv80.sv`, `memory_upload.sv`, `latch_port.sv` and `msx2_ram.sv`. Found by slang; Verilator and Quartus 17 accept them.
- `vdp18_cpuio.sv`: a statement stood before the asynchronous reset test. It moved into the clocked branch; the variable is used only there.
- `block_device_SD`'s `blk_cnt`, `img_size` and `img_readonly`, `cpu_bus.halt` and ch1's `sdram_done` have no driver upstream. Here they are 0; nothing reads the last four.
- Verilator, slang and yosys find no other undriven, implicit or multiply driven net, latch or loop in `emu`. `tb/de25/msx_lint.allow` lists the open pins and cut constants that remain, each with its reason.

## Macros and links

Set: `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` (pads), `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`.

| Not set | Why |
|---|---|
| `MISTER_LW_EVT` | no host serves it; 125 to 183 ALMs |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | logic. They may come back if the fit leaves room |
| `MISTER_OCRAM_FIO` | every file has a load address and goes straight to DDR |
| `MISTER_FB`, `MISTER_DE25_DDRAM2*`, `MISTER_DE25_UP` | not needed |

Disks, SRAM saves, keyboard, clock and status use the serial link. Slot 0 must stay there: see "LBA" under "Upstream's".

## Seams

Off in the first build. The core's side is complete behind each; set the macro in `MSX_DE25.qsf` when the framework can serve it. Off also forces the setting, because a saved configuration can still hold it.

| Macro | Switches | While off |
|---|---|---|
| `MSX_DE25_UART` (set, with `MISTER_DE25_UART`) | `UART115200,MIDI` in `CONF_STR`: MIDI to Linux, `/dev/ttyS1` (docs/DE25-UART.md); it needs the kernel's part, which is not merged | the entry is absent; the UART code stays connected, its input idle |
| `MSX_DE25_ADC` (set) | option "Tape Input": the board's ADC (docs/DE25-ADC.md) | absent, and the tape input is the file; the ADC module stays |
| `MSX_DE25_USER_PORT` | `mt32pi` and the MIDI page | absent, and the port mode is Off. The board has no user port |

## Size, estimated

There is no fit report to start from. The estimate comes from the size of the DE10 bitstreams of this core, SNES and Minimig, and what those two grew to here. It is the weakest figure in this file.

| | Estimate, shell included | Of |
|---|---|---|
| ALMs | 42,000 to 48,000 | 46,800: 90 to 103 % |
| M20K | about 260 | 358 |
| DSP | about 47 | 188 |

If the synthesis says more than about 46,000 ALMs, stop. These cost no accuracy: `CONF_STR_BRAM(1)` on `hps_io` (200 to 400 ALMs), more tables in M20K.
Scaler options (`MISTER_DISABLE_ADAPTIVE`, `MISTER_DOWNSCALE_NN`) are the owner's decision. Fewer sound chips, mappers or disk controllers are not an option.

## Risks

1. The size, above.
2. Quartus reading something its own way without an error. Accept no undriven or implicit net (16788, 16746, 16749) without a reason. Look for inferred latches: 31 `case` blocks have no `default`.
   Check the size of every device in the report by entity: a dead one is small.
3. Interfaces are used everywhere, arrays of them too. No other port does this as much.
4. Timing: CPU address to `ch1_*` in 23.3 ns; `ch1_saved_data` to the CPU in 34.9 ns; `ch1_saved_a0`, which picks the byte, has 11.6 ns as on the DE10. It is set with the ACTIVE command, so it could have the same exception.
5. The chip's auto precharge has to wait for tRAS by itself (see "SDRAM").
6. 50 Hz machines run at 50.16 Hz. 1080p at standard totals needs 148.97 MHz, above the shell's 148.5: until the host shortens the blanking, one frame is dropped every 6 s or so.

## Owed before the first build

- `msx_boot.sh machine PACK.msx none` with a C-BIOS pack, and `msx_boot.sh ocm 1chipMSX.msx OCM-BIOS.rom`, which also runs `sys/sd_card.sv` against the core's SPI master. They need BIOS files, which do not leave the owner's PC.
  `msx_boot.sh machine` itself works: it passes with a pack of `msx_lock_pack.py`.
- `sh tb/de25/all.sh`, the framework's own benches, are the framework's to run; `sys/` is unchanged here.

Then a synthesis-only run for the ALM count, then `de25/tools/build.sh`, then `port-check.py --post`.

## After the first fit

1. All 16 `SDRAM_DQ` rows must show an input, an output and an output enable register, the driven `SDRAM_*` command and address pins an output register. The fitter only warns when it cannot place one.
2. Timing met, no critical warning from an SDC file (`MSX_DE25.sdc` reports a name it does not find).
3. Core PLL as in the table above, 6747 ps on the third output.

## Checks that were run

Verilator 5.053, yosys with slang, GHDL. Every script prints a PASSED line; planted faults are part of each.

| Check | Result |
|---|---|
| `tb/de25/msx_lint.sh --faults` | passed: `de25_top` with this core's macros, 273 files, 0 errors, 56 listed messages allowed by file and name; 7 planted faults seen |
| `tb/de25/msx_sdram.sh` | passed: two sets of board delays and a chip without tRAS lockout, four refresh phases each, about 132,000 reads and 206,000 writes a run, no late CPU read; 9 planted faults seen |
| `tb/de25/msx_sdram.sh sweep` | the window above |
| `tb/de25/msx_ram.sh` | passed: 200,000 clocks, 0 differences; both controls fail as they must |
| `tb/de25/msx_upstream.sh` | passed: 99 of upstream's benches, on both texts. In `run_sram_save_cpu.sh` upstream's text fails and this one passes: "Upstream's", IM 2 |
| `tb/de25/msx_lock.sh` | passed: turbo R, MSX2 (Z80, V9938) and MSX1 (TMS99xx, PAL) kinds, three random programs each, 1 s of MSX time a run: bus, picture, sound and memory port the same as upstream's text; planted fault seen |
| `tb/de25/msx_same.py` | passed: each changed source is `0aac8a5`'s without the macro |
| `tb/de25/msx_scan.py` | passed: 0 findings in 203 files. With `--base`, upstream's text: 121 early names, 38 undeclared, 179 from another file, 1 initial value |
| `msx_boot.sh machine` with a pack of our own | passed |
| `sd_card.sh` of the BBC Micro port, with this core's `sd_card_a5.sv` | passed: lockstep with `sys/sd_card.sv` at three clock ratios, `four` is this core's; planted fault seen |
| `de25/tools/port-check.py --pre MSX_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict` | passed, 8 listed, none in the core |
| `tb/de25/static.sh` | passed, 12632 checks, HPS pins included |

- `msx_upstream.sh`: the benches with the real `sdram.sv` get a split data bus and one process for both clocks. With upstream's two, the simulator lets the core see SDRAM data on the edge that loads it, a clock too early, and hides the IM 2 fault.
  `run_mappers_eq.sh` runs once, this board's mappers against upstream's. `run_nvram_backup.sh` is left out: its module no longer exists.
- `msx_lock.sh` makes its own machine pack: a random program with VDP commands, PSG, OPLL, OPM, SCC, mappers, floppy, R800 and Z80 switching, no BIOS. SDRAM and block RAM are models there; `msx_sdram.sh` and `msx_ram.sh` test the real ones.
  Verilator 5.053 sets `int a = ...` in a clocked block only once, so upstream's `machine_boot_tb.sv` reads a pack of one repeated byte. The scripts give it a copy with `automatic`.
- Where git lacks `0aac8a5`, give upstream's tree in `DE25_TB_BASEDIR`.

## Board test plan

1. SDRAM tester around this controller: 180, 208 and 225 degrees, then the edges.
2. C-BIOS MSX1, no commercial ROM needed. C-BIOS MSX2 and MSX2+ with a MegaROM.
   A cartridge needs the FW pack as well, a MegaROM also the mapper database: see "Cartridges".
3. Keyboard in the positional and one character layout; pads; mouse.
4. A .DSK: read, write, format. A .CAS. 1chipMSX from a VHD, with writes, on a copy of the image.
5. A turbo R machine in R800 mode. MoonSound with FM-PAC. SCC music. MegaFlashROM flashing.
6. 50 and 60 Hz machines, an interlaced screen, scandoubler, `vsync_adjust=2`.
7. Ten loads of the same pack and ROM, compared by behaviour. A pack that fills RAM with a pattern.
8. SRAM saves, if Main has them.

Main must report 128 MB (`sdram_sz` 3), or large ROMs are refused. SRAM saves need this core's support code in Main, as on the DE10.

## Cartridges: the FW pack

A machine pack and a ROM are not enough. `memory_upload.sv` takes the slot layout of every cartridge, a plain 16 KB ROM too, from the FW pack (OSD "Load FW PACK", index 2).
Without it the load stops with an error, the machine stays in reset and the picture is black, on both boards. The OSD shows the reason.

| Loaded | Antarctic Adventure, 16 KB | Gradius 2, 128 KB |
|---|---|---|
| machine pack, ROM | error 5, NOT FW CONF | error 8, No CRC32 DB |
| and the database | error 5 | not run |
| and the FW pack, no database | starts (plain ROM) | error 8 |
| and both | not run | starts, mapper from the database |

Simulated with the real files, loaded in the order of an MGL file (C-BIOS runs first, then the other files); upstream's text and this one give the same errors, and the same picture each second up to the KONAMI logo of both games.
Gradius 2 lies half in block RAM and half in SDRAM: through `sdram.sv` and the chip model every byte of the SDRAM half is right after the load.
`python3 createDev.py` in `tools/CreateMSXpack` makes `MSX/CART_FW_EN.msx` without any ROM of one's own; the database is `tools/CreateCRC/vampier.db` (index 6). Both belong in `games/MSX/`.
The packs in this tree have ID records (since 2026-11-13); a DE10-Nano control needs `MSX_20261212.rbf`. A file named `MSX_20260603.rbf` is not a release of this core, which was called MSX1 until 2026-11-18.

## Framework requests

- Done in dddef12: `sd_card` for Agilex 5 (C21), the ADC for the tape input (C22), and a lane for `UART_*`. The last two are not tried on a board.
- A writable disk lane with several blocks a request: floppies ask for a track side (up to 16 blocks) in slots 1 and 2, the VHD for one block in slot 0.
- A `dpram` and `spram` with MiSTer's `clock` and `addr_width` names and the written data on the clock after a write; `msx_ram_a5.sv` can serve as the text.
- 1080p slightly above 50 Hz (C9).
- C5 (nobody checks the SDRAM pins' registers) and C15 (LBA, count and direction must hold until the ack) also touch this core. C7, C13 and C14 do not.

## Not on this board

User port (MT32-pi, MIDI adapter), an SD card on SPI pins, analog video.

## Upstream's, for the record

Not reported anywhere. The SDRAM items, the undriven nets, IM 2 and the `vdp18_cpuio.sv` item are handled under `MISTER_DE25`.

- **`tv80a.sv`, IM 2:** the bytes of the vector table are taken at T2, where every other read is taken at T3. With the program in SDRAM, a Z80 at 10.7 MHz and the R800 in "T-states" mode then get the byte before, and jump to a wrong address.
  Both boards have it (simulated with upstream's `sdram.sv`); RAM in the first 256 KB is block RAM and is fast enough. Here the table is read at T3 (one condition; no cycle changes its length). `run_sram_save_cpu.sh` passes with it in all five modes.
- `sdram.sv`: chip 1 can get its next ACTIVE 69.8 ns after a refresh that came late, and a write that waits behind a write 58.2 ns after the last ACTIVE. The start-up wait is 141 us.
- `sdram.sv`, `memory_upload.sv`: the RAM fill can lose a byte behind a late refresh (model; above).
- LBA: `sys/sd_card.sv` holds `sd_lba` from the request to the end of the answer since the framework's `7e0db53` (C15; `docs/DE25.md`, site T). A command after CMD18 and CMD12 waits for an answer that is still under way.
  Before it, the card took that answer as the new command's first block, and the serial link does not tolerate that: it is slower than the DE10's, so the case is more common here. Nothing is held in a register of this core.
  The other slots do hold: the floppies use the registered `rq_lba`, and `nvram.sv` changes its LBA only outside a request.
- ch1's `sdram_done`, the SD slot's `blk_cnt`, `img_size` and `img_readonly`, and `cpu_bus.halt` have no driver.
- 48 output ports without `logic` are assigned in `always` blocks (above).
- `vdp18_cpuio.sv`: a statement before the asynchronous reset test.

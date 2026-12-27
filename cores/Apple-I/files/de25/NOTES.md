# Apple-I on the DE25-Nano

Status: **ported, elaborated and simulated, built (d5fc0fe: 13,660 ALMs, setup slack +0.169 ns), starts on a board.** Sizes are estimates.

Upstream base: `56159e3` (release 20251001). Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged.
The revision is `Apple-I_DE25`, in the repository root.

## Where things are

| | DE10-Nano | DE25-Nano |
|---|---|---|
| Project | `boards/MiSTer/Apple-I.qpf` | `Apple-I_DE25.qpf` in the root |
| Framework | `boards/MiSTer/sys/`, upstream's, untouched | `sys/`, `de25/`, `docs/`, `tb/` in the root |
| File list | `boards/MiSTer/files.qip` | `de25/files_de25.qip` |
| Top level | `boards/MiSTer/Apple-I.sv`, the same file, with guarded text | same |
| Core | `rtl/`, `roms/` | same |

- The framework's tools take one directory as the project and see nothing above it. The core is in `rtl/`, so the project has to be in the root.
- **`files.qip` in the root belongs to no Quartus project.** `de25/tools/port-check.py` wants the DE10 list under that name. It is `boards/MiSTer/files.qip` with
  paths from the root and without `sys/sys.qip`. When upstream changes its list, change this one and `de25/files_de25.qip` too.
- **Two traps with `` `include ``.** A file named in `Apple-I.sv` is probably looked for beside `Apple-I.sv` first. So delete a `boards/MiSTer/build_id.v` that a DE10 build left
  (it would only give the wrong date), and if upstream's `boards/MiSTer/sys` ever gets an `emu_ports.vh`, that one would be read in place of the root's.
- **What this port adds or changes inside the framework's directories**; a framework update must keep it:
  - added: `de25/NOTES.md`, `de25/core_mhz`, `de25/de10_revision`, `de25/tools/fwdref_scan.py`, `tb/de25/apple1_*`;
  - changed, as every core does: `de25/files_de25.qip`, `de25/rtl/pll.sv`, `de25/sdc_disposition`.
  - `fwdref_scan.py` is not the framework's. It is the scan for early uses; several DE25 ports carry a version of it.
- The DE10 revision is `Apple-I`. It sets no active macro and has no SDC file of its own, only the framework's `sys_top.sdc`; `sys_dual_sdram.tcl` is not sourced. Nothing to carry over.
  Its `ALLOW_POWER_UP_DONT_CARE ON` is **not** carried over: see "Quartus Prime Pro".

**The DE10 build.** With `MISTER_DE25` undefined `Apple-I.sv` and `ascii_input.v` are upstream's token for token, and every other upstream file but `Readme.md` and `.gitignore`
is unchanged, its `sys` included (`tb/de25/apple1_de10_same.sh`). So the DE10 project should build here as it does upstream (not tried).

## What changed

Only two of the core's files, all under `MISTER_DE25`.

| File | Change | Why |
|---|---|---|
| `Apple-I.sv` | port list from `sys/emu_ports.vh` | the framework's bus is wider; upstream has an older list of its own |
| | `clk_sys`, `status`, `ioctl_download`, `ps2_kbd_clk`, `ps2_kbd_data`, `locked` declared first | used before their declaration (`clk_sys` was never declared) |
| | `LED_DISK`, `AUDIO_L` are 0 | `LED` and `audiomix` have no driver upstream: the same 0 |
| | SDRAM pins at idle levels | `'Z` leaves the second chip selected with floating commands |
| | `SYS_LW_CAPS` in `CONF_STR` | the host then uses the framework's lanes |
| | the five ROM and RAM file names | "Memories" |
| | `uart_rx` 1, `vga_cls` 0 | open inputs. `vga_cls` high would clear the screen for ever |
| | reset through two flops, held until the PLL locks | `RESET` and `locked` come from other clocks, and `clock.v` and `pwr_reset.v` sample them directly |
| | the whole of `ioctl_addr` to the text buffer | "Upstream's", 1 |
| `ascii_input.v` | the text buffer read through a register, a 17-bit count | "Memories", and "Upstream's", 1 |

- No function is dropped and no OSD line is hidden. "Scanlines" does nothing on the DE10-Nano either (`VGA_SL` is 0). The core has no sound, saves, disk or joystick.
- Outputs the board lacks: analog video. The core uses no user port and no serial pins (upstream ties them off).
- The cassette line in the OSD is a comment upstream, and `TAPE_IN` and `ADC_BUS` are not read. There is no tape feature to keep, so nothing waits for the framework.

## Clock

| Clock | Use | Wanted | Reached | ppm |
|---|---|---|---|---|
| `clk25` = `clk_sys` = `CLK_VIDEO` | everything | 25.000000 MHz | 25.000000 MHz (for example M 64, N 1, C 128) | 0 |
| `clk6p25` | nothing reads it | 6.250000 MHz | not made | |

- One IOPLL, one output (`de25/core_mhz`), from BF23, which nothing trims. No switch, no reconfiguration, no cascade. The IP picks its own counters: read what it reports.
- The CPU runs on an enable every 25 clocks (`rtl/clock.v:63-68`): exactly 1.000000 MHz. No derived or gated clocks; `new_clk` in `ascii_input.v` is only sampled.
- Picture: 800 x 521 at 25 MHz, 640 x 480 shown, 31.250 kHz, **59.9808 Hz**. A 60.000 Hz mode with `vsync_adjust=2` needs a trim of -320 ppm, inside the range of 1000.
- PLL sites are NES's: `pll_ddr` at `IOPLL_X121_Y6_N846`, the core's at `IOPLL_X63_Y0_N91`.

## Memories

**SDRAM and DDR: not used.** No controller, no phase, no latency question, and no SDRAM bench is owed.

| Memory | Shape | Read | M20K |
|---|---|---|---|
| main RAM, `rtl/ram.v` | 32K x 8 | registered | 16 |
| BASIC, `rtl/rom_basic.v` | 4K x 8 | registered | 2 |
| WozMon, `rtl/rom_wozmon.v` | 256 x 8 | registered | 1 |
| screen, `rtl/vga/vram.v` | 2K x 6 | registered | 1 |
| text buffer, `rtl/ascii_input.v` | 64K x 8 | registered here, asynchronous upstream | 32 |
| font, `rtl/vga/font_rom.v` | 1K x 8, 640 used | asynchronous | 0, logic |

- The CPU's address, data and write strobe stand still for 25 clocks (`rtl/cpu/arlet_6502.v:56-75`) and every memory answers in one: 24 clocks to spare.
  What a RAM returns while the same address is written lasts one clock, so the CPU never sees it.
- `vram.v` can be written where the display reads, for one pixel. It is written as "old data"; keep it so, no `no_rw_check`.

**Contents.** Upstream's defaults are `../../../roms/...`, which leads out of the repository from the root and from `rtl/`. The top level now names `roms/...`, relative to the
project directory, and `apple1` hands the names down. Minimig loads a file the same way (`rtl/init/nvram_init.hex`). **Not shown for this core: a file that is not found gives a dead machine.** Check it
in the first synthesis report.

**The text buffer.** Upstream reads the array inside a clocked block with an asynchronous reset, at the moment it is used. Agilex 5 has no block RAM for that, and the alternative is
524,288 registers. Under the macro one block writes and reads it every clock, and the reader takes `ascii_q`. Traced:

- `ascii_q` is used only at a tick (`ascii_input.v:108-114`), once every 4000 clocks. `text_byte` changes only at a tick (`:124`) or while a file loads (`:139`), so `ascii_q` has been right for 3999 clocks.
- After a load the first tick needs `in_dl` and `ioctl_download` low (`:83`). `text_byte` has then been 0 since the first clock of the load.
- A file of one byte writes address 0 on every clock of the load while `ascii_q` reads address 0. The form gives the old data, which is the same byte: the last byte arrives many clocks before the end. With
  "don't care" it might not be, so do not add `no_rw_check` and do not use `a5_dpram_difclk`.
- Reset: upstream's reset branch blocks the write; `& ~rst` does the same.
- A clock model in Python (outside the repository) of both forms gave the same outputs on every clock in 200 runs of three files. It is not a simulation of the Verilog.

**The font** stays as upstream wrote it: a constant table should become a few hundred ALMs of logic on both boards (INFERRED). If the first report shows 8,192 registers for it, register the array read and form the pixel after it.

## Links to the host

| Data | Path |
|---|---|
| Text file | `MISTER_OCRAM_FIO`, `GAP=5` |
| OSD | `MISTER_OCRAM_OSD` |
| **Keyboard** | the serial link, through `hps_io`'s PS/2 emulation (`PS2DIV`) |
| Status, reset | the serial link |

- **The text file.** The core ignores `ioctl_wr` and writes on every clock of the load, so it depends on when the address moves. In `sys/hps_io.sv` (`fio_block`) address and data change on the same edge, and at the
  end the address steps past the file on the edge that drops `ioctl_download`. So the last address written is the file's last byte, as with upstream's older `hps_io`. Any gap serves.
- **The keyboard.** `MISTER_LW_KBM` is refused on a core with `PS2DIV` (`lw_kbm_ps2div`), so the keys stay on the serial link. `ps2_device` and the PS/2 clock are the same text as in upstream's `sys`.
  Traced: data changes when the PS/2 clock rises and the core samples it when the clock falls, 4001 clocks later; a byte has 11 falling edges, and `ps2keyboard.v` counts 11 (`:78-101`).
  **No core that has run on this board uses this path, so test it first.**
- **The serial transmitter looks unused and is not.** WozMon and BASIC wait for bit 7 of `$D012`, and that is `TxD_busy` (`rtl/uart/uart.v`, `UART_TX`). A character takes 11 bit times at 115,204 baud, 95.5 us. Without it the
  screen would run faster than on the DE10-Nano. Keep `rtl/uart` whole.

Macros, each with its reason in `Apple-I_DE25.qsf`: `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`, `MISTER_OCRAM`, `MISTER_OCRAM_OSD`,
`MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5`. Not set: `MISTER_LW_EVT` (no host reads it), the sector tiers, `MISTER_DE25_DDRAM2`.

## Quartus Prime Pro

- **Power-up values matter here.** `rxcnt` in `ps2keyboard.v` and `blink` in `vga.v` are never reset. A wrong start value of `rxcnt` garbles every key until the core is loaded again.
  The project keeps `ALLOW_POWER_UP_DONT_CARE OFF`, which starts them at 0.
- The scan for early uses lists nine names in `ALU.v` and `cpu.v`: ports declared again as `reg` or `wire`, the old Verilog style. No fault.
- A second scan found no net without a driver, and no procedural assignment to a net. No Cyclone V block is left once `rtl/pll.v` is out. No initial value sits inside an `always` block.
- The 6502's `casex` for the next state has no default, so an undefined opcode stays in `DECODE`. It is a clocked hold and the same with both tools.

## Size, estimated

No DE10 fit report is in the repository.

| | ALMs | M20K | DSP |
|---|---|---|---|
| shell and framework (from NES's fit) | 13,000 | 61 | 35 |
| the core and `hps_io` | 1,200 to 2,200 | 52 to 53 | 0 |
| **total** | **14,200 to 15,200 of 46,800: 30 to 33 %** | **about 114 of 358** | **35 of 188** |

The core's paths have 40 ns. No fit lever is needed.

## Risks

1. The ROM files are not found: a dead machine, seen at once in the report or on the screen, and quick to fix.
2. The text buffer does not become block RAM: no fit. Look for 32 M20K under `ascii`.
3. The keyboard path is new on this board.

## Framework faults that touch this core

Numbers of the framework's own review; all are being fixed there, so nothing here works around them.

| Fault | Here |
|---|---|
| C1, C2, C17, C18: `build.sh` can end well after a timing miss, a lost constraint or with an old image | read `sta.rpt` yourself |
| C6: a frequency the PLL cannot make is replaced without an error | check that the IP reports 25.000000 MHz |
| C19: a register whose initial value is lost in a core file is only listed | look for `rxcnt` and `blink` |
| C8: `vsync_adjust=2` can tear until it has locked | some seconds |
| C10, C11, C23: refused modes, the HDMI chip's picture settings, inverted LEDs | as in every core |
| C26, C27: the mailbox when `clk_sys` stops | the clock never stops by design |

Not used: `arcade_video`, `video_cleaner`, `sd_card`, sector slots, the core's DDR ports, a clock or SDC of the core's own, the ADC, the serial port.

## Framework requests

None is needed to build.

- `port-check.py`: accept a DE10 project in a subdirectory (here `boards/MiSTer/Apple-I.qsf` and its `files.qip`). The tool of dddef12 wants the project
  that `de25/de10_revision` names to be in the root, so `Apple-I_DE10.qsf`, which is no project to build, sources the real one: 0 findings. That file and the
  flat `files.qip` could go then.
- `quartus-run.sh`: mount the repository's top level, for a project in a subdirectory.
- `fwdref_scan.py` in the framework's `de25/tools`; many ports carry their own copy today.
- One elaboration script and one DE10 text check for all cores; each port writes its own today.

## Upstream's, for the record

Not reported anywhere.

1. **A text file over 8 KB overwrites its own start** (`Apple-I.sv`, `ioctl_addr[12:0]` to a buffer of 64 KB). Fixed here. The count had to grow to 17 bits as well: with 16, a file of exactly 65,536
   bytes repeats for ever. Files over 64 KB still wrap.
2. **The last byte of every file is lost** (`ascii_input.v:146-148`). `in_dl` falls on the edge that makes the last byte ready, and the CPU then polls the keyboard instead. With `E000R` and one line end the CPU gets no return,
   and the user presses Enter. The byte stays pending (`ascii_rdy`) until a reset or a read of
   `$D010`, which any key causes (`ascii_input`'s `cs` does not depend on `data_ready`). A file loaded before either starts with it (traced; `apple1_ascii.sh` states it as "pending"). **Kept as on the DE10-Nano; the owner decides.** The commented-out line above it,
   which also waits for `ascii_rdy` to clear, is the way to fix it. Until then end a file with an extra line end.
3. A character is lost if a tick falls into the 24 clocks after the CPU's first clock of a read. It needs a CPU that was busy for more than one tick (INFERRED).
4. `ps2keyboard.v:220`: the plain backslash key gives "4" (`8'h34`; backslash is `8'h5C`).
5. `ps2keyboard.v` decodes the scan code before the one that has just arrived. A character appears at the key's release or repeat. **This is not a DE25 fault.**
6. `rst` does not clear `rxcnt`: a reset in the middle of a key garbles the keyboard until the core is loaded again.

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration with planted faults, the text loader, the keyboard, the whole machine in lockstep with ROM contents of our own and with the real WozMon and BASIC, the text and static checks.

Run and passing (2026-12-24). The scripts need `verilator` 5 on `PATH`, the elaboration `ghdl` 4 and `yosys` with slang too. Run them from the root.

| Check | Result |
|---|---|
| `python3 -B -I de25/tools/port-check.py --pre Apple-I_DE25` | 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` (no baseline fetched) | pass, 30 listed, none in the core |
| `tb/de25/static.sh` | 10712 checks, 0 failures |
| `tb/de25/apple1_de10_same.sh` | 11 checks, 0 failures |
| `python3 -B -I de25/tools/fwdref_scan.py --defs Apple-I_DE25.qsf` over the core's files | the nine names under "Quartus Prime Pro" and no other |
| `tb/de25/apple1_elab.sh` | `de25_top` with this core's macros: 0 errors, no undriven, implicit or doubly driven net, latch or loop in the core; 10 of 10 planted faults named |
| `tb/de25/apple1_ascii.sh` | the text buffer: the same outputs as upstream's text on every change; files of 8,193, 65,535 and 65,536 bytes; the pending byte; both planted faults caught |
| `tb/de25/apple1_ps2.sh` | the framework's `ps2_device` into the core's keyboard: 100 characters at divider 40, 6 at the core's 4000; the planted fault caught |
| `tb/de25/apple1_system.sh own` | the whole machine with ROM contents of our own (`apple1_rom.py`): both texts alike in every clock of 3.4 million, the RAM and colour registers right; both planted faults caught |

- `apple1_elab.allow` lists what passes in the core: open inputs of `hps_io` that upstream leaves open too, three open outputs, and five outputs onto narrower nets, each with its reason.
  The other 18 entries are framework text that names a net above its declaration.
- The first run of each bench passed without a change to the core. The elaboration was made stricter: it now also judges widths and open pins, reads `emu` with slang and yosys, and plants faults.
- `roms/basic.hex` and `roms/wozmon.hex` are Apple's. Do not send them to another machine: use `own` there.

**Owed, not run:** `tb/de25/apple1_system.sh` without `own`, about a minute: the same bench with the real WozMon and BASIC. It must print `apple1_system: PASSED`. A first build need not wait for it:
the contents are upstream's bytes, and a dead machine shows at once.

The framework's `tb/de25/all.sh`, `top.sh` and `de10_same.sh` need the Template's sources or history. Run them in the Template at `dddef12`; the framework files here are the same bytes.

## First build

1. `de25/tools/fetch-baseline.sh`, then `de25/tools/build.sh --ipgen-only`: `de25_pll_core` makes 25.000000 MHz.
2. Synthesis: no "cannot open" message for a file of `roms/`; BASIC, WozMon and the screen RAM have contents; the text buffer is 32 M20K; no Warning 16788, 16746 or 16749 in a core file.
3. `rxcnt` and `blink` are not in `<rev>.powerup.txt`.
4. Fit: below about 13,500 ALMs or 50 M20K in the core, something was swept. Look for the 6502, the transmitter in `my_uart` and the text buffer.

## Board test plan

1. Picture and a blinking cursor; Reset in the OSD gives a backslash.
2. **The keyboard**: every key once, plain and shifted; hold a key; the arrow keys give nothing.
3. `FF00.FFFF` and Enter: compare with `roms/wozmon.hex`. It also shows the speed of the screen: the listing takes as long as on a DE10-Nano.
4. `E000R`, then `10 PRINT "HELLO"`, `20 GOTO 10`, `RUN`.
5. Load a hex dump as a TXT file, then one over 8 KB (the DE10-Nano fails there), then a short one again.
6. RAM Size 8K and 32K: write and read `4000`. It answers only with 32K.
7. Colours and font: write 0 to 7 to `C001` and `C002`, 0 to 3 to `C000`.
8. Reset in the OSD while typing, ten times: note whether item 6 of "Upstream's" shows.
9. `vsync_adjust` 0, 1 and 2; the host reports 59.98 Hz.

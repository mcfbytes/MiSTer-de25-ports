# TurboGrafx-16 on the DE25-Nano: port notes

First Quartus build (2026-12-24, text of 0e71a5d): 30,570 ALMs (65 %), 274 M20K, 51 DSP. Timing met: worst setup
+0.278 ns on `hdmi_tx_clk`, worst hold 0.000 ns. Core clocks: +4.683 ns at 85.9 MHz, +3.695 ns at 42.95 MHz.

The framework is now Template_MiSTer `de25-framework-next` 206dc07 plus the `OSD_STATUS` commit. The text below was written
before that import and this build: its sizes are estimates, and what it says 152b982 lacks or gets wrong is from before the import.

Status: ported, **built. Run on a board as `de25-turbografx16-20261226`: starts, with sound and controls.** The PSG's LFO is still an open question ("VHDL"). The framework
is the Template's `de25-framework` branch at 152b982, in one commit of its own. The base is upstream's 604c8c7.

The core's own DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file only
the DE25 build lists (`tb/de25/tgfx_de10_same.sh` proves it). `sys/` is not covered by that check: see the next section.

## The DE10-Nano build of this branch

- **Revision ported: `TurboGrafx16`** (`TurboGrafx16.qsf`, Quartus 17.0.2). The other project, `TurboGrafx16_Q13`, has the same sources
  and older tool settings. The qsf sets no `VERILOG_MACRO`. The core has one SDC, `TurboGrafx16.sdc`, from `files.qip`;
  what became of each line is under "Timing (SDC)".
- **`sys/` moves from the core's version to upstream Template d6324f2** with the framework commit, so a DE10 build of this
  branch is not the released core bit for bit. The DE10 differences, in 8 files:
  - `yc_out.sv`: a newer S-Video and composite encoder;
  - `ascal.vhd`: the scaler's output state is reset at each VSync, and three handshake flags at reset;
  - `sys_top.v`, `sys_analog.tcl`: the analog audio and S/PDIF pins are registered; the `LFB_*` ports are connected;
  - `hps_io.sv`: commands 0x45 (force feedback) and 0x46 (analog triggers), a count of video clocks a frame, `ioctl_rd`;
  - `arcade_video.v` (`screen_rotate`, not used by this core), `mcp23009.sv` (the mode switch is debounced), `emu_ports.vh`.
- No DE10 build of this branch has been made.

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_ram`: SDRAM controller, `CLK_VIDEO` | 85.909090 MHz | 85.909091 MHz | 0 ppm |
| `outclk_1` | `clk_sys`: the console | 42.954545 MHz | 42.954545 MHz | 0 ppm |
| `outclk_2` | `SDRAM_CLK` | `clk_ram` inverted at the pin (180 degrees) | 85.909091 MHz at 6747 ps (208.7 degrees) | 0 ppm |

- 50 MHz x 189 / 5 = 1890 MHz, divided by 22, 44 and 22 (`de25/tools/pll-search.py`; the IP may choose other counters with
  the same result). `de25/core_mhz` holds the line. Integer mode, no reconfiguration.
- The reference is the 50 MHz board clock at BF23, as in the shipped ports. No core clock takes the trimmable V16 input.
- One PLL, one set of clocks for all modes: the dot clocks (/8, /6, /4 of `clk_sys`) and the CPU's 7.16 and 1.79 MHz are
  clock enables, so a change of dot clock never touches a PLL. That is upstream's design and stays.
- PLLs: 4 of 11 (`pll_ddr`, `pll_pix`, `pll_audio`, the core's), at the sites the SNES port uses.
- The SDRAM phase is the SNES port's, measured on boards at this same frequency, not measured with this controller.

## Memory plan

- **SDRAM** (64 MB on the board, the core uses 8 MB): HuCard ROM, CD RAM, Super CD RAM, Arcade Card RAM.
- **DDR: not used by the core.** On the DE10, `ddram.sv` and its cache are the fallback for a board with no SDRAM module, and
  the README calls that less accurate. This board always has the SDRAM, so `use_sdr` is 1, `ddram.sv` and `cache_2way.sv` are not
  in the build, and the two "ROM Storage" lines are not in the menu.
- **Block RAM:** all the rest, table below.

### SDRAM controller (`rtl/sdram.v`)

A CPU access: `ce_rom` rises at clock 0 (of `clk_ram`), the request is taken at 2, ACTIVE goes out at 3, READ at 5, the data
register loads at 8, `dout` and `rd_rdy` at 9, and the CPU samples them at 10. Nothing in this was moved: the bench
compares the answers with the DE10 text's on every `clk_sys` edge.

What differs under `MISTER_DE25`:

1. **Pins.** `SDRAM_DQ` is an output and an enable register, both loaded on every clock, and a free-running input register.
   `de25_sdram_clk` replaces `altddio_out`.
2. **Initial values** (`reset`, `init_old`, in an always block upstream) are at module scope, or Quartus Prime Pro would
   reload them on every clock and the start-up sequence would never end.
3. **Start-up.** `locked` passes two flops, then 32768 clocks (381 us; the chip asks 200) go by before the first command.
   Ten AUTO REFRESHes stand between PRECHARGE and LOAD MODE; upstream sends none there.
4. **No REFRESH less than 80 ns before an ACTIVE** (tRFC). Upstream refreshes in every round of 16 clocks without a request.
   `ce_rom` comes at multiples of 12 clocks, so after a VDC stall of 36, 84, ... clocks the ACTIVE came 4 clocks (46.6 ns) after
   a REFRESH. The third round after a `ce_rom` is the only one that can do this, so it does not refresh. The gap is now 8 clocks
   (93 ns) or more. `run` closes the one other case: from the end of reset to the first `ce_rom`, no REFRESH.
5. **A REFRESH in every eighth round of a download.** File words can come fast enough on this board to fill every round, and a
   2.5 MB HuCard would then load for a quarter of a second with no refresh. It delays a file word, never the CPU.

With the CPU running, refresh is upstream's: any CPU cycle that does not use the SDRAM. A program that reads ROM on every cycle
gets none until it branches or touches something else, on both boards (29 us at most in the bench's worst loop).

### Timing (SDC)

`TurboGrafx16.sdc` gives every path from the controller to `clk_sys` two `clk_ram` periods. **That is one too many for `dout`
and `rd_rdy`**, which change one period before the CPU samples them (clocks 9 and 10 above; the bench measures 11640 ps). So
`TurboGrafx16_DE25.sdc` has no exception on any SDRAM path. If one period does not close:

- a bypass from the data register to the CPU does not help: the switch back to `dout` still launches at clock 9;
- the lever is to take the request one clock earlier (clock 1), which gives the return two periods and the request one. The
  request already has one period today. It needs the bench again.

Every READ carries auto-precharge and comes 2 clocks (23.3 ns) after ACTIVE, less than tRAS (42 ns). The chip must hold the
precharge back by itself (its tRAS lockout). Upstream and the SNES port rely on the same, and the bench assumes it: its
"0 violations" has this condition, and it prints the count (every access).

Kept: setup 3, hold 2 from the two audio filters. Dropped: the `ddram` lines and the `use_sdr` false path (a constant here).

### Block RAM (`de25/rtl/tgfx_ram_a5.sv`, `.vhd`)

`rtl/dpram.vhd`'s two entities, same generics and ports, the form chosen by shape. The framework's `ram_a5` has other port names
and no `cs`, so it does not serve this core.

| RAM | Shape | Form | M20K (EST) |
|---|---|---|---|
| VRAM of the two VDCs | 32K x 16 each | two ports, one clock | 64 |
| Work RAM, Populous RAM | 32K x 8 each | same | 32 |
| ADPCM RAM | 128K x 4, one port | packed as 64K x 8, a write put back one clock later | 32 (64 unpacked) |
| MB128 | 1M x 1 and 64K x 16 | 64K x 16, the 1-bit port reads its word and puts it back | 64 |
| Backup RAM | 2K x 8 and 1K x 16 | two byte lanes | 2 |
| Sprite tables, line buffers | 256 x 16, 512 x 9, for two VDCs | two ports | 6 |
| Colour table | 512 x 9, from a .mif | two copies, written together | 2 |
| PSG volume table, output palette | 4K x 24, 512 x 24, from .mif files | ROM | 7 |
| CD audio, SCSI, subcode FIFOs | 4K x 32, 4K x 8, 490 x 8 | `tgfx_fifo_a5` | 11 |

- A port reads its own new data, as on the DE10. When one port writes the word the other reads in the same clock, the answer is
  open on the DE10 too (`DONT_CARE`), and no site depends on it: port B of the VRAM, work and Populous RAMs only clears them in a
  cold reset, and the others were read one by one.
- MB128: after a bit is written, the 1-bit port answers two clocks late. `rtl/mb128.sv` moves on joypad clock edges, dozens of
  clocks apart, and raises the address one clock after the write; the form holds the address of its write.
- The .mif paths are written from the project directory (`rtl/HUC6280/voltab.mif`), which is how Quartus Prime Pro read them
  in the SNES port. Check them in the first synthesis report: a missing table is silence or a black picture.
- `SCSI_FIFO` was a dual-clock FIFO with the same clock on both sides. Its `rdempty` falls three clocks after a write, and
  `SCSI.vhd` ends the data phase when it sees it empty, so the delay is kept exactly (`tb/de25/tgfx_fifo.sh`).

## VHDL

VHDL has no preprocessor, so three files have a copy in `de25/rtl/`. `tgfx_de10_same.sh` allows only these differences:

- `huc6270.vhd`: the reset value of the sprite cache gives the 4-bit `PAL` the literal `"00"`; the copy has `"0000"`.
- `pce_top.vhd`, three lines: `genie_ovr`, the cheat module's output, is `std_logic` and not `boolean`. A Verilog output on a VHDL
  `boolean` port has not been seen to pass Quartus Prime Pro; the SNES port has built with `std_logic`.
- `psg.vhd`, the `CH` record: three processes drive different fields of it, some through a run-time index. Quartus 17 takes that;
  GHDL does not, and it is not proven in Pro. The copy has one record for each process (`CHA`, `CHB`, `CHC`). It is a renaming
  only, which the check undoes and compares. The benches read this file as the build does.
- `psg.vhd`, the LFO: `DATA := <5 bits> xor "1000"`. **Open question.** The copy has `"01000"`, what Quartus 17 is expected to
  build: it extended a short literal with zeros in the one case the SNES port measured (an `or`; no `xor` was measured). The next lines use bit 4 as the
  sign, so `"10000"` was probably meant. This expression has not been synthesised on Quartus 17. If the DE10 builds
  something else, the copy must follow the DE10. It is heard only in games that use the PSG's LFO. **It is still open in the
  test release `de25-turbografx16-20261226`.** To settle it: synthesise the expression in a small entity on Quartus 17.0.2, compare all 32 inputs, write the result here.
  No check here can show a difference: they all take `"01000"` as given. A first test build need not wait.

Read for the traps of the earlier ports: no integer that can be negative meets a `NATURAL` operand; no `std_logic` generic is set
from Verilog; every `case` ends in `others`.

## Host links

| Traffic | Carrier here |
|---|---|
| HuCard, SuperGrafx and CD BIOS files, cheats (index 0, 1, 255) | OCRAM mailbox, ring 1 (`MISTER_OCRAM_FIO`) |
| CD sectors, CD audio, subcode (index 2, 3, 4) | the same |
| CD commands and status (0x34, 0x35 on `EXT_BUS`), saves, mouse | serial link |
| Pads, sticks, paddle | lightweight bridge (`MISTER_LW_PAD`) |
| OSD | OCRAM mailbox (`MISTER_OCRAM_OSD`) |

- **Why the downloads go by the mailbox:** this core takes CD sectors as file downloads, not on an `sd_*` slot, so the
  framework's sector lanes do not apply; the download tier is the lane for them.
- **`MISTER_OCRAM_FIO_GAP` is 5.** The core splits each word into two bytes with no `ioctl_wait`, and needs 5 `clk_sys` a word. The
  lane strobes every GAP + 2 clocks: 7. The bench passes at 7 and at 5, and at 4 it loses bytes and fails, as it should.
- A sector is 1025 words, about 170 us on the lane, while the CPU takes about 2 ms or more to read it. If the host stops in the
  middle of a sector for longer than the bytes in the FIFO last, the core reports the sector's end early. This is true on the
  DE10 as well.
- **Order of sector and status: a rule for the host.** The sector goes by the mailbox and the status word (0x35) by the serial link, and
  nothing in the FPGA orders them. On the DE10 one link carries both. The host must see `C_IDX[1]` pass the sector's last
  frame before it sends 0x35. `SCSI.vhd` tests the status before the FIFO when it is idle, so a status that arrives before the
  sector's first byte is delivered instead of the data. One that arrives while the CPU reads the sector is harmless: it
  waits. `tgfx_core.sh` runs both. Upstream Main sends the last status at its next poll, about 13 ms after it sends the sector, so the
  lane would have to be that late to break it. The host code for this lane was not checked.

Macros not set: `MISTER_LW_EVT` and `MISTER_LW_OSD` (the host does not serve them on this board), the sector and mount slots (saves are
small), `MISTER_DE25_DDRAM2` (no DDR client), `MISTER_DUAL_SDRAM` (it stops the build).

## What this board does not have

- **SNAC.** The board has no user port. `snac` is 0 and the menu line is not there.
- Analog video. The rest of the menu is upstream's.

## Size

No fit report of the DE10 build was found, so these are estimates by shape and by comparison with the SNES port. No tool has
confirmed them.

| | Estimate | Device | |
|---|---|---|---|
| ALMs, core (a guess by comparison, 16,000 to 24,000) | 20,000 | | |
| ALMs, shell and link (fits of other cores: 11,700 to 13,200) | 13,000 | | |
| **ALMs, total** | **33,000 (28,000 to 37,000)** | 46,800 | 71 % (60 to 79 %) |
| M20K | 287: core 220, shell 60, video mixer 7 | 358 | 80 % |
| DSP | under 40 | 188 | 21 % |
| PLLs | 4 | 11 | |

The microcode tables (`HUC6280_MC.vhd`, 3 x 2048 x 42 bits) are counted as logic: their output register has an asynchronous reset.
If Quartus makes them ROM, add about 15 M20K. Run synthesis alone first, and read the ALMs of the two HUC6270s, the PSG and
`HUC6280_MC` by entity before a full fit. Levers, in order: `MISTER_DISABLE_ADAPTIVE`, then `MISTER_DISABLE_SPI_PAD`.

## Checks

| Check | Result |
|---|---|
| `port-check.py --pre TurboGrafx16_DE25` | passed, 0 findings |
| `lint-a5.sh --strict --allow-missing` | PASS, 30 listed, none in the core; also PASS without `--allow-missing`, with the vendor baseline fetched |
| `tb/de25/static.sh` | PASS, 12632 checks (with the baseline) |
| `tb/de25/tgfx_de10_same.sh` | PASSED, 22 checks, no allowlisted delta; the three VHDL copies differ only as "VHDL" says. `sys/` is not in this check |
| `tb/de25/tgfx_top.sh` | PASS: `de25_top` with the qsf's macros and file list. Verilator: 0 errors, no implicit net, no double driver. slang: no error in the core's files |
| `tb/de25/tgfx_ram.sh` | PASS, 9 shapes against Intel's model, 100000 clocks each |
| `tb/de25/tgfx_fifo.sh` | PASS, 3 FIFOs against Intel's models, 400000 clocks each, 0 mismatches |
| `tb/de25/tgfx_sdram.sh` | PASS, 2 seeds of 60000 CPU cycles: 0 violations, on the condition that the chip has the tRAS lockout (the DE10 text: 1337 and 1385 of tRFC), 0 wrong reads, answers equal to the DE10 text's on every clock; 7 planted faults all fail |
| `tb/de25/tgfx_core.sh` | PASS, the whole `emu` for 80 ms, file words 7 and 5 clocks apart: 349,000 SDRAM reads, 0 wrong, 0 violations; the program's 10 tests pass (CD RAM, VRAM under a running display, slow CPU, colours, backup RAM, ADPCM RAM, a SCSI sector); 900 CD audio samples in order. The status word sent while the CPU reads the sector: passes. Sent before the sector: test 9 fails (no data), as it should |
| Quartus synthesis, fit, timing; any board | not run |

`tgfx_ram.sh` and `tgfx_fifo.sh` need Intel's `altera_mf.v`, which is not in this repository. `lint-a5.sh` without
`--allow-missing` needs the vendor baseline (`de25/tools/fetch-baseline.sh`).
`tgfx_top.sh` and `tgfx_core.sh` need the GHDL 7 development build of OSS CAD Suite first on the PATH: GHDL 5.0.1 writes a port named `do`,
which Verilator refuses.
`tgfx_core.sh` plays the host at `hps_io`'s ports: the mailbox's own path into `hps_io` is the framework's and is not in it.

## Risks

1. **Timing of `dout` and `rd_rdy`**, one period of 11.64 ns through the CPU's data multiplexer. Sign: setup failures from
   `emu|sdram|dout`. Answer: "Timing" above.
2. **The SDRAM phase** with this controller. An SDRAM tester at 180, 208, 225 and 250 degrees should come before the first core image.
3. **`psg.vhd`'s LFO literal**, an open accuracy question ("VHDL"). It is still open in the test release.
4. **The order of sector and status** ("Host links"). Sign: CD games that hang or read bad data while loading. Answer: the host's
   wait for `C_IDX[1]`.
5. **Microcode as logic** may take more ALMs than estimated. Answer: a ROM with a registered address.
6. **A CD sector that ends early** if the host stalls while it writes one. Sign: CD games hang while loading.

## Known framework faults and this core

From the framework audit of 2026-12-24 on 152b982. They are to be fixed there; nothing was patched here.

| Item | This core |
|---|---|
| C1 to C3, C5, C17 to C19: the build's verdict, unread SDC messages, clocks without a constraint, SDRAM I/O registers, the image | apply to every core. Until they are fixed, read by hand after the first fit: the timing summary, `Critical Warning` lines from the SDC files, "Unconstrained Clocks" (must be 0), and the I/O registers of all 16 `SDRAM_DQ` pins |
| C8, C9: `vsync_adjust=2` may tear for long; 1080p cannot follow more than 60.000 Hz | both apply. The console makes 263 lines (59.83 Hz) or, when the game asks, 262 (60.05 Hz); the second is above the 1080p limit, so a frame is dropped about every 18 s until C9 is fixed |
| C10, C11: refused video modes, HDMI picture settings | apply, as to every core |
| C16: the shell is 11.7K to 13.2K ALMs | counted under "Size" |
| C4: SDC files and macros of the DE10 qsf | checked by hand, above: none missed |
| C15: LBA, count and direction must hold from request to ack | hold: `sd_lba`, `sd_rd` and `sd_wr` change only when a new transfer starts or after the ack falls. The save slot is on the serial link anyway |
| C20: clocks made by the core's SDC | none: `TurboGrafx16_DE25.sdc` creates no clock |
| C7, C12 to C14, C21, C22 | do not apply: no `arcade_video`, `screen_rotate` or `video_cleaner`, no OCRAM sector slot, no DDR client, no `sd_card`, no ADC |

## Framework requests

None needed in the FPGA. The host side of the download lane needs the order rule under "Host links". Useful to other cores by the same author: `dpram` and `dpram_difclk` forms with this port set (`clock`,
`enable_a`, `cs_a`, `mem_init_file`, `disable_value`).

## Upstream bugs found (nobody was contacted)

1. `rtl/sdram.v`: ACTIVE 46.6 ns after AUTO REFRESH after VDC stalls (tRFC is 60 to 80 ns on the usual chips). The bench counts them.
2. `TurboGrafx16.sdc`: the two-clock exception covers `dout` and `rd_rdy`, which have one clock.
3. `rtl/HUC6280/psg.vhd`, line 285: a 4-bit literal XORed with 5 bits, probably meant as `"10000"`.
4. `rtl/huc6270.vhd`, line 794: a 2-bit literal for a 4-bit field (harmless on Quartus 17).

## Board test plan

In this order; each step needs the one before it.

1. An SDRAM tester with this controller, at the four phases above, hot and cold.
2. A HuCard with simple graphics: picture, colours, sound, all buttons. Then an hour of any fast shooter (long VDC stalls: the
   refresh rule).
3. Dot clocks: a 256, a 320 or 352, and a 512 pixel game, and one that changes width between screens. Watch HDMI sync.
4. Street Fighter II' (2.5 MB, its mapper, 6 buttons); Populous (its RAM); a cheat file.
5. SuperGrafx: Ghouls 'n Ghosts or 1941 (two VDCs).
6. CD: boot to the BIOS menu, an audio CD (CD audio, track times: subcode), then Ys I & II (ADPCM, CD audio with loading), a
   Super CD game (Dracula X), an Arcade Card game (Sapphire or Fatal Fury 2). Loading must never hang.
7. Saves: backup RAM saved, core reloaded, still there; MB128 with Emerald Dragon.
8. Mouse (Lemmings), multitap with two pads, pachinko on a paddle, the XE-1AP option on an analog stick (After Burner II).
9. The LFO: a game that uses it, against a DE10-Nano recording.
10. CD loading under load: a game that streams from the disc (Sherlock Holmes) with the OSD open and a file copy running on the
    host. It must never hang (the order of sector and status).
11. `vsync_adjust=2` with a 263-line game (59.83 Hz) and a 262-line one (60.05 Hz).

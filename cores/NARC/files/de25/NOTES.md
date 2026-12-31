# NARC on the DE25-Nano: port notes

**Status, 2026-12-30: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano.** Size: 34,462 ALMs, 267 M20K blocks. Games that started and showed the right picture: NARC. Two coins, start, the briefing and the first level with the player moving and firing. Nothing else was checked on the board.
Everything below was written before that. Where it says "not built", "not run on a board" or "estimate", it describes that earlier time.

Before the first build: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run has been made on this branch. Every size figure is an estimate.
**The released `NARC.mra` does not fit this core** ("ROMs"): use `de25/NARC.mra`.

Base: `c35a91d`, upstream's `cores/narc` unchanged (`meathax/meatsauce` `00383ea`). Framework: Template_MiSTer `5c409db`, copied unchanged in one commit.
Marks: READ (in the source), CALCULATED, SIMULATED, EST, GUESS.

- `de25/tools/build.sh NARC_DE25`.
- **Two cores lie in upstream's folder.** This port is of the project `Arcade-NARC.qsf` with `rtl/`. `cores/narc/` with `modules/jtframe` is another core for the same game on Jotego's framework, not built by that project and not touched here.
- **The DE10 project does not build with the framework's `sys/` as it stands** (READ): `Arcade-NARC.sv` gives `arcade_video` the parameters `CE_LEVEL`, `HQ2X` and `LITE_RGB555`, which upstream added to its own `sys/`.
  A DE10 release from this branch needs them in the framework, then a Quartus 17 build and a board check. Upstream's `sys/pll_q17.qip` leaves out `rtl/pll.qip`, because `files.qip` lists the PLL; the framework's reads it.
- `ext_snd/jt51/` was missing upstream; it is the folder's own copy, `modules/jt51`, in a commit of its own.
- The core's own DE10 text is unchanged, token for token (`narc_de10_same.sh`).

Upstream's other changes in `sys/`: RAMs moved between block RAM, MLAB and logic, a registered end of line and picture in `ascal.vhd`, `IHRES(512)`, resets on the audio filter's counters, `i2s` data 0 in reset. All serve the fit on the DE10 (READ); none was carried over.

## Clocks

| PLL output | Use | DE10 | Here | Error |
|---|---|---|---|---|
| `outclk0_clk` | `clk_ram`: SDRAM controller; here also the frame buffer's RAM and `CLK_VIDEO` | 96.634615 MHz | 96.634615 MHz | 0 ppm |
| `outclk1_clk` | `clk_sys`: everything else | 24.158653 MHz | 24.158654 MHz | 0 ppm |
| `outclk2_clk` | the SDRAM's clock pin only | 96.634615 MHz @5174 ps | 96.634615 MHz @5174 ps | 0 ppm |

- All core clocks come from the board's 50 MHz at BF23, never from the trimmable V16. `outclk0` is four times `outclk1` with aligned edges, and both boards cross between them directly.
- `locked` goes through two flops into `clk_sys`: the core starts two of its clocks later.
- The pixel enable (2 of 3), the sound board's 8 MHz and the YM2151's enable are upstream's.
- `narc_audio_cdc` takes the sound to `CLK_AUDIO`, as on the DE10; the shell's clock groups hold the two apart (READ).

### 6809

On the DE10 the sound board's two 6809s are clocked by E and Q, two bits of a counter on `clk_sys` that stands still while a ROM word is fetched. Here they run on `clk_sys` with an enable for each falling edge.

- What Q samples (interrupts) is the DE10 text's value on every clock (SIMULATED).
- What E samples (data and reset) is the value just before the edge. On the DE10 a value that changes on that very edge can be taken old or new, by routing (READ). It matters for a YM2151 status that changes on just that clock: the 6809 then
  sees it one of its cycles (0.5 us) later. The bench gives the DE10 side the old value too.

## Picture

**Upstream's enable is a level: two of three clocks carry a pixel each.** The framework's video modules take a pixel at a rising edge of the enable and would lose every other one. Upstream changed its `sys/` and left the gamma table out for that reason.

Here `arcade_video` runs on `clk_ram`, with one enable every six clocks: exact, since the pixel is 1.5 clocks of `clk_sys`. Pixels, sync and blanking are taken from the core's outputs in their own `clk_sys` clock.

- The pixels at `VGA_*` are the same as those of upstream's text with upstream's own video modules (SIMULATED).
- The gamma table is in the path (READ, not simulated); on the DE10 its entry does nothing.
- With a scandoubler effect the line has all 512 pixels. Upstream's text gives 256 (SIMULATED): its 24 MHz are too slow for two lines of 512.

**A fault of upstream's that is put right here.** The transfer of a line from the frame buffer starts at `ce_pix && hcount == 0`. The line is 674 pixels, 337 times the enable's pattern, so every line starts in the same place of it, and that place depends on the clock
in which the reset ended. In two of three places `ce_pix` is low in the only clock that counts: no line is ever read, and the picture shows one colour (SIMULATED, all three). Under `MISTER_DE25` the start does not ask for `ce_pix`; where upstream's
text shows a picture, both are the same on every clock. A DE10 with this text should show a blank game after about two of three resets (CALCULATED, not seen on a board).

## SDRAM

The board's chip is an IS42VM16320G-6 at 1.8 V, CL2, burst 1; one clock is 10.348 ns. One transaction at a time over all four banks; a row stays open until another row of its bank or a refresh is wanted.

| Limit | Chip | Controller | Margin |
|---|---|---|---|
| tCK at CL2 | 10 ns | 10.35 | 0.35 |
| tRCD | 18 ns | 3 clocks, 31.0 | 13 |
| tRP, one bank | 18 ns | 3 clocks, 31.0 | 13 |
| tRP, precharge all to REFRESH | 18 ns | 2 clocks, 20.7 | 2.7 |
| tRAS | 42 ns | 8 clocks or more | over 40 |
| Longest time a row is open | 100 us | one refresh interval, 7.3 us | |
| tWR | 15 ns | 6 clocks or more | |
| tRFC | 80 ns | 9 clocks, 93.1 | 13 |
| Refresh | 8192 in 64 ms | every 701 clocks, 7.25 us | 7 % |
| Start-up | 100 us, 8 refreshes | 667 us, 8 refreshes | |

- Nothing had to be changed for the chip. `dq_out` is loaded on every clock, and data and enable have no clock enable (Error 14996). The project has `ALLOW_SYNCH_CTRL_USAGE OFF` on the controller.
- `COLBITS=9`, upstream's: 512 columns of a row are used, and row bit 0 is also column bit 9. The chip has 1024 columns and 8192 rows, so each row is half used and every word has its own place (SIMULATED).
- The second chip: a deselect here has all lines high, so its inverse select sees a NOP (SIMULATED).

| Words | Contents | Bank |
|---|---|---|
| `0x000000` to `0x03FFFF` | program | 0 |
| `0x400000` to `0x7FFFFF` | graphics | 1 |
| `0x800000` to `0x80FFFF` | work RAM | 2 |
| `0x810000` to `0x813FFF` | CMOS RAM | 2 |
| `0xC00000` to `0xC8FFFF` | sound ROMs, master, then slave | 3 |

### Phase

Data is taken on the second controller edge after the chip's clock edge: 15.52 ns from edge to capture, and 5.17 ns after the edge before. **180 degrees, upstream's value, is kept.**

- **Covered by measurements on one board at room temperature:** controllers at 86 to 101.6 MHz with this capture ran memory tests clean for phases that make 4.4 to 6.0 ns at this clock. By the sheet's worst case (tAC 8, tOH 1.8 ns) there
  is no safe phase: the hold side fails if the pads' round trip is under 3.4 ns, and fits of other cores show 1.6 to 4.2 ns.
- `NARC_DE25.sdc` constrains the pins with the sheet's tAC and the measured tOH of 3.8 ns. Its hold check is one clock looser than here, where the next word must not come before the capture edge.
  **A build that meets timing does not prove the phase; the first board run does.**

SIMULATED, `narc_sdram.sh`, 5174 ps:

| tOH | Clean with a round trip (clock out + data in) of |
|---|---|
| 1.8 ns (sheet) | 3.6 to 7.0 ns; not 2.8, not 8.0 |
| 3.8 ns (measured) | 1.6 to 7.0 ns; not 1.2, not 8.0 |

| Round trip, tOH 3.8 ns | Phases that are clean, whole ns |
|---|---|
| 1.6 ns | 5 to 9 |
| 3.0 ns | 4 to 9 |
| 4.2 ns | 3 to 8 |

At 1.6 ns the lower end is 4.95 ns (CALCULATED), 0.2 ns below the value taken. If a board shows wrong words, 5.5 to 6 ns in `de25/core_mhz` is the first thing to try. In the first fit report, look that `dq_in`, `dq_out`, `dq_oe`, `cmd`,
`SDRAM_A` and `SDRAM_BA` sit in the pads.

## DDR

Not used. The core ties `DDRAM_*` off; the framework's scaler has the port alone.

## RAMs

| RAM | Change under `MISTER_DE25` | Blocks (EST) |
|---|---|---|
| Frame buffer 256K x 13, 16 banks of an `altsyncram` with two full ports | `de25/rtl/a5_slot_ram.sv`, see below | **168 M20K** |
| Palette 8K x 16 (`dpram_tdp`) | one writer and two readers: a copy for each reader | 16 M20K |
| Sound: two work RAMs of 8 KB, two ROM windows of 8 KB | `ramstyle` | 16 M20K |
| Erase cache 1K x 13, sixteen words read at once | sixteen banks, read a clock ahead at the next address | 32 MLAB |
| One line, 512 x 13, sixteen words written at once | one memory of 32 x 208, the lane picked behind it | 11 MLAB |
| JT51, sound cache tags and data, queues | none | about 6 M20K, MLABs |

- **Frame buffer.** All 16 banks get one row address on each port, so it is one RAM of 16384 rows by 208 bits with 16 write enables. Agilex 5 has no true dual-port RAM that gives the old word when the other port writes, which `OLD_DATA` asks for. One simple dual-port
  RAM works in the four `clk_ram` clocks of each `clk_sys` clock: read A, read B, write A, write B; a row with a part of its lanes written is read, changed and written back. Both users see what they see on the DE10: the word one clock after the address, their own write as the new word,
  the other's of that clock as the old one. The core never writes one word from both ports (READ).
- The words are there for the last quarter of the `clk_sys` period, 10.35 ns.
- Erase cache and line: in the DE10's text each is an array with sixteen accesses at once, which here would become 20,000 registers.
- The frame buffer powers up with any contents on the DE10. Here Quartus sets it to 0.

## Other changes in the text, all under `MISTER_DE25`

- Declarations moved before their first use (`emu`, `smashtv_core`, `smashtv_vram`, `tms34010_core`, `narc_sound`). `` `default_nettype none`` left out where ports have no net type.
- **`narc_nvram_if`, the save.** Upstream asks for the first word at the read pulse that comes with the start of the upload. The CPU has not stopped yet then, and the pulse is lost: byte 0 of the file is 0 (SIMULATED). It also holds the host for one clock only, while the
  word takes several; a slow link hides that. Here the address asks for the word, and the host waits until it is there.
- `crt_adjust` is not in the list of files, see "Menu".

## ROMs

**The two released MRAs, `NARC.mra` and `Narc [15kHz CRT].mra`, name the core `Arcade-NARC` and have the layout of the other core in upstream's folder.** They cannot start this one: index 0 begins with 0x80000 bytes of FF, the program follows at 0x80000, then the sound ROMs without
gaps, then the graphics at 0x160000; index 1 holds two or three bytes of settings; the save is index 2 with 8 KB. Upstream's folder has no MRA for this project.

**`de25/NARC.mra` is written for this one**, with the chip names and checksums of the released file. `tb/de25/narc_mra.py` puts it together with made-up chips: lengths, byte order, and the place of every sound chip agree with the loader and, address by address,
with the bank decoder of the other NARC core in this folder. It started the game on a board ("On the board"). Its `rbf` is `Arcade-NARC`: give the image that name, and do not keep the released MRA beside it.

From the loader's text (READ, and SIMULATED with made-up images):

| Index | Bytes | Contents | SDRAM word |
|---|---|---|---|
| 0 | 0 to 0xF | header, "NZ" by the comment; not looked at | none |
| 0 | 0x10, length 0x80000 | program, low byte first: `u42`/`u24` interleaved, then `u41`/`u23` | 0 |
| 0 | from 0x80010, 0x3C0000 for this game | graphics, a byte for each pixel; the released MRA's `interleave output="32"` part, `u94`/`u76`/`u58`/`u40` first | `0x400000` |
| 1 | 0, length 0x90000 | the master 6809's region | `0xC00000` |
| 1 | 0x90000, length 0x90000 | the slave 6809's region | `0xC48000` |
| 3 | 0x8000 | CMOS RAM, loaded and saved | `0x810000` |

- **Index 1 must have all 0x120000 bytes, or the sound board stays in reset** (READ). Each region is a 6809's full space of banks: ROM data from 0x10000 on, the fixed window at 0x8C000 to 0x8FFFF (READ, from `rom_byte_addr`).
  Master: `u4` at 0x50000 and again at 0x60000, `u5` at 0x70000 and 0x80000; nothing below 0x50000. Slave: `u35`, `u36`, `u37`, `u38` at 0x10000, 0x30000, 0x50000, 0x70000, each again 0x10000 on (READ in both cores' decoders).
- The MRA wants `<nvram index="3" size="32768"/>`. The file's comment says index 2; the text takes 3.
- The buttons are Fire, Jump, Rocket Bomb, Crouch, Start, Coin, Advance, Hi Score Reset. The released MRA has "Service" in the fifth place.
- No DIP switches. `MISTER_OCRAM_FIO_GAP` is 7, the tested pace.
- Opening the menu after the game wrote to the CMOS RAM asks for a save; the CPU stops for it at the end of an instruction and goes on afterwards (SIMULATED).

## Menu

`` `SYS_LW_CAPS`` in the first field. Out: "CRT Adjust" and its three amounts (bits 17 to 34), which move and stretch the picture for an analog tube; the module behind them is out, too. Aspect ratio, pixel scaling, scandoubler effects, pause, service switch and reset are unchanged.

## Macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` | the board, its link, pads |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture and sound; `vsync_adjust=2` |
| `MISTER_OCRAM`, `_OSD`, `_FIO`, `_FIO_GAP=7` | the mailbox, OSD rows, downloads |

`MISTER_LW_EVT` is not set: no host uses it. The DE10's `MISTER_DOWNSCALE_NN`, `MISTER_DISABLE_ADAPTIVE`, `_YC` and `_ALSA` save area there and are not set (`de25/macro_disposition`).

## Size (EST)

| | Core | Whole image | Device |
|---|---|---|---|
| M20K | 205 to 210 | **260 to 275** | 358 |
| ALMs | not estimated | | 46,800 |

The CPU keeps its 32-bit registers, its instruction cache and its decoder in logic. If the synthesis report shows tens of thousands of registers more than the DE10's, a RAM was lost: search for 276007, 276009 and 276012.

## Checks

| Check | Result |
|---|---|
| framework files equal `5c409db` | ok |
| `port-check.py --pre` | passed, 0 findings |
| `lint-a5.sh --strict` | PASS |
| `tb/de25/static.sh` | PASS |
| `tb/de25/narc_de10_same.sh` | PASSED |
| `tb/de25/narc_top.sh`: `de25_top` in Verilator, slang and yosys, and every port for a net type (Error 17440) | PASS, 9 planted faults seen |
| `tb/de25/narc_sdram.sh`: controller beside its DE10 text on a strict chip with open rows | PASS, 12 planted faults seen |
| `tb/de25/narc_ram.sh`: frame buffer and palette against the `altsyncram`'s settings | PASS, 6 planted faults seen |
| `tb/de25/narc_emu.sh`: the real `emu` beside its DE10 text | PASS, 4 planted faults seen |
| `tb/de25/narc_mra.py`: `de25/NARC.mra` against the loader and the other core's sound decoder; it refuses the released MRA | PASS |
| Quartus, a board, the real game | **not run** |

`narc_emu.sh` loads made-up ROMs through the real `hps_io` at the build's pace, once whole and else in part, and compares each byte in the SDRAM. A TMS34010 program then uses work RAM, frame buffer, CMOS RAM, palette, blitter with all its modes, graphics window, inputs, both
interrupts, scroll, row copies through the shift register (whole groups and word by word), erase and sound commands with either strobe. The two 6809 programs use both RAMs, the hidden RAM, banked and fixed ROM, the YM2151 and its timer, both DACs, the CVSD, the talkback, and commands from one to the other.
Over six pictures the main CPU's bus, the frame buffer's port, the SDRAM handshakes, both 6809s' buses, the sound and the picture before the video modules are the same on every clock; the pixels behind the video modules are the same in every picture. The CMOS RAM is saved and compared.

What it does not show: real game code, the pads one by one, the gamma table, the DE10 side's `altsyncram` other than by its settings. On the DE10 side reset ends in the one place where its text shows a picture.

The benches need Verilator 5, GHDL, Icarus and yosys with slang on `PATH`; `narc_emu.sh` reads upstream's video modules from the branch `master`.

## Risks and the first board test

1. The MRA, `de25/NARC.mra`, gives a playable game; its sound was not heard yet. A silent game with a good picture means index 1 was short.
2. The SDRAM's phase ("Phase"). Wrong words show as a crash or as wrong pixels in the sprites. Let the attract mode run for half an hour.
3. Timing of the frame buffer's four slots at 96.6 MHz: 168 blocks spread over the device, 208 bits wide. If it fails there, a register more in the write path is possible: slot 4 has room up to the next slot 1.
4. Reset from the menu ten times: a picture after each.
5. Compare with a DE10: speed, sprites, the scrolling score table, speech and the sound of an explosion.
6. Change a setting in the operator's menu (service switch, Advance), open the menu, switch off and on: it must be kept.

## On the board

2026-12-30, one DE25-Nano, build 4659b22, `de25/NARC.mra`: the self-test shows its chips in green; two coins, start, the briefing, and the first
level with the player moving and firing (screenshots). Sound, a long run and the comparison with a DE10 are still open.

**First start:** the game restores its settings and stops at "Default adjustments restored"; no button leaves it. MAME 0.289 does the same with
an empty CMOS. Open the menu once, so that the settings are saved, and load the game again: it then goes on to the score table.

## Upstream's own faults, kept as they are

- `rom_loaded` rises after any download, the first index included.
- An index 1 that is short, or one byte odd, leaves the sound board silent without a message.
- The comment on the video path says the gamma entry does nothing; that holds for the DE10 alone.

## Licences

The author of the core is Meathax. The port is published with Meathax's permission.

Counted by reading all of the core's listed files, the wrapper of the PLL left out.

| Licence named in the file | Files |
|---|---|
| none (`Arcade-NARC.sv`, all of `rtl/` in the list) | 37 |
| none in the file, wrapper of the 6809 (`mc6809e.v`); see below | 1 |
| a copyright line only (`mc6809i.v`, Greg Miller); see below | 1 |
| GPL-3.0-or-later (JT51, Jose Tejada) | 22 |

Upstream's folder has a `LICENSE` file with the text of the GPL version 3 and no word on which files it is meant for. `rtl/video/crt_adjust.sv` names a licence file that is not there; it is not built here. That is reported, not judged.

`mc6809i.v` and `mc6809e.v` are Greg Miller's MC6809 (copyright 2016; https://github.com/cavnex/mc6809). The file names no licence; the author's project offers it under the standard BSD licence
(`documentation/LICENSE.md` there). The notice has to go with the source and with the binaries: `LICENSES/mc6809-BSD.txt` in [MiSTer-de25-ports](https://github.com/mcfbytes/MiSTer-de25-ports) and `NOTICE-mc6809.txt` in the release.

## Framework requests

- `arcade_video`, `video_mixer` and `scandoubler` with an enable that is a level (upstream's `CE_LEVEL`), and switches for HQ2x and 555 colour: the DE10 project of this core needs them.
- `sys/pll_q17.qip` with a core that lists its own PLL from `files.qip`.

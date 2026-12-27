# Macintosh Plus on the DE25-Nano

Status: **ported, elaborated and simulated; built (d578f54: 40,872 ALMs, setup slack +0.366 ns), starts on a board** ("Checks that were run"). Figures say where they come from: *traced* (followed by hand in the source), *computed*, *estimate*.

Upstream base: `abfd64a`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged in one commit. The revision is `MacPlus_DE25`.
Every model, processor, drive and option of the core is there. The modem port reaches Linux through the framework's serial lane, switched on 2026-12-25, not tried on a board. Not available on this board, for every core:
analog video, direct video, S/PDIF, ALSA and the host's `hdmi_audio_96k`, `dvi_mode` and `hdmi_limited` settings.

## The DE10 text

23 of upstream's source files changed, each only under `MISTER_DE25`. Without the macro they are upstream's byte for byte: `tb/de25/macplus_same.py`. New files: `de25/rtl/sdram_a5.sv` (in place of
`rtl/sdram.v`, same module name), `de25/rtl/flp_cellbuf.sv`, `de25/rtl/pll.sv`.

The DE10 revision is `MacPlus` (`MacPlus.qsf`). It sets no `VERILOG_MACRO` and has no SDC of its own; the only SDC is `rtl/fx68k/fx68k.sdc`, ported in `MacPlus_DE25.sdc`.
Its `ALLOW_POWER_UP_DONT_CARE ON` is not carried over.

## Clocks

| Clock | Use | DE10-Nano asks for | Here (computed) | Error |
|---|---|---|---|---|
| `clk_mem` | SDRAM controller | 62.668800 MHz | 62.668800 | 0 |
| `clk_sys` | everything else, by clock enables; `CLK_VIDEO` | 31.334400 MHz | 31.334400 | 0 |
| `clk_sdram` | the `SDRAM_CLK` pin only | `clk_mem` inverted (7,979 ps) | `clk_mem`, 11,500 ps late | 0 |

- `de25/core_up` = `306 5 125 64 1 25 50 25@11500ps`: 50 MHz x 306 / 5 = 3,060; / 125 = 24.48 MHz; x 64 = 1,566.72 MHz; / 25, / 50, / 25. One PLL from 50 MHz would be 34 ppm slow, about 3 s a day.
- The seconds, the 48 kHz sound enable, the CD's rate and the serial port's divider all count on 31,334,400 Hz; none of them changed. One rate: no PAL and no run-time change.
- No core clock comes from the trimmed input (V16). The sites are Minimig's for a build without the fabric memory: `pll_audio` at `X63_Y0_N0`, `pll_up` at `X63_Y0_N84`.
- The PLL's `locked` goes through two flops into `clk_sys`. The core's `pll_locked` also waits for the SDRAM's start-up, so the Mac stays in reset and `ioctl_wait` stays up until then.

## SDRAM

T = 15.957 ns, CAS latency 2, single words with auto precharge, one access or one refresh in each frame of 8 clocks. E0 is the `clk_sys` edge on which `clk8` rises.

| Edge | What happens |
|---|---|
| E1 | the request is taken; ACTIVE, or AUTO REFRESH if there is none |
| E3 | READ or WRITE; data, strobes and column are taken here, as upstream does |
| E6 | the pins' input registers take the word |
| E7 | `dout` (E6 upstream) |
| E8 | every consumer takes the word: all of them look only on `clk8_en_p` or `memoryLatch`, which is this `clk_sys` edge |

| Rule | Here (traced) | Limit used |
|---|---|---|
| ACTIVE to READ or WRITE | 2 T = 31.9 ns | 18 ns |
| ACTIVE to the end of an auto-precharge access | 3 T = 47.9 ns or more | 42 ns |
| ACTIVE to ACTIVE; REFRESH to anything | 8 T = 127.7 ns | 60 ns; 80 ns |
| WRITE to the next ACTIVE | 6 T = 95.7 ns | write recovery + tRP, 33 ns |
| a command to a bank whose precharge is pending | cannot happen: accesses do not overlap | |
| start-up | 228 us, PRECHARGE ALL, 8 refreshes, mode register 0x220 with BA 0, 8 T apart | 200 us, 2 refreshes |
| refresh | every frame without a request; the video slot is idle in blanking | 8,192 in 64 ms |

What changed against `rtl/sdram.v`: the start-up (below, "For upstream"), data registers that load on every clock so that they fit the I/O cells, `dout` one clock later, the clock pin.
**No command moved, and no consumer sees a word on another clock.** The word now has one `clk_mem` period, not two, to reach the consumers: look at `sdram|dout` to `clk_sys` in the timing report.

**Phase.** Upstream's 180 degrees should fail here: READ at E3 and capture at E6 is the relation of the N64 port at 62.5 MHz, which was clean on the board from 9,500 to 14,500 ps and failed at 8,000.
Start at **11,500 ps** and sweep 8,500 to 15,500 in 500 ps steps. The simulation (`mac_sdram.sh sweep`, the data sheet's slowest and shortest figures) reads right
from 10,500 to 15,500 ps, the end of the sweep, and wrong at 10,000 and below: with these figures 11,500 has only 1 ns to its early side. If a board shows errors there, try later phases first.

## The FDHD's track buffer

`rtl/se30_flp_encoder.v` keeps a cylinder as 524,288 single bits with two ports. An M20K's two-port mode is 10 bits wide at the least, so this takes 256 blocks a drive and 512 for the two; the chip has 358.
`de25/rtl/flp_cellbuf.sv` keeps the same cells as 65,536 bytes: 32 blocks a drive. **It is the one new piece of logic in this port, and a fault in it would corrupt floppies. Its two benches pass; run them again after any change.**

Facts it rests on (traced; line numbers of upstream's text):

- *The drive's read* counts only on a clock with `c16_en` high (`se30_fdhd.v` 333-344: `pos` and `cs_q` change there, and the bit is used on the next such clock). The address that matters is the one in the
  `c16_en`-low clock between, so the RAM's port A is free in every `c16_en`-high clock.
- *The drive's writes*: at most a 0 and a 1 on neighbouring clocks (305-321), then half a cell of quiet, 16 clocks in MFM. A change of side closes a recording and opens another within two clocks (291-303),
  and the new one starts with a single 1. That is at most three bytes at once.
- *The encoder's writes* come in rising order from cell 0 of a side, one a clock at most, with pauses inside a byte. Both sides begin on a byte (cell 200,000 = byte 25,000; MOOF 262,144).

How it works:

1. Port A's writes go into a queue of three bytes, each with a mask. A cell of the newest entry's byte joins it. The oldest entry is read in one `c16_en`-high clock and written back merged in the next: 4 clocks an entry.
2. Port B's writes are gathered into a byte. It goes to the RAM when a cell of another byte comes, or in the first idle clock. Nothing is read first: the unused bits of a side's last byte lie past the end of the track.
3. A read takes a bit that is still on its way (queue, gathered byte, or the byte written on this very clock) from where it waits. The original's `save_bypass` stays and covers a cell written on the clock of the saver's read.
4. A build waits in `S_SIDE` until the queue is empty: a recording's last cell can leave the drive one clock after a build has begun, and must not land in the new track. The wait is 14 clocks at most.

Known differences, all harmless (traced): the first idle clock after a build gives the decoder's port no new bit (the decoder needs two more clocks before its first read); a bit read in the clock before a write is held
two clocks longer, while nobody looks; after a seek has cut off a build, the rest of the last byte is 0, in a track that is not valid.

## Block RAM

| Memory | Form here | M20K (estimate) |
|---|---|---|
| track buffers, two drives | `flp_cellbuf`, 64K x 8 each | 64 |
| SCSI rings and HD20 buffers, `scsi_dpram` | the framework's `a5_tdp`: same clock, new data on the writing port, as in the original | 26 |
| CD audio | `"M20K, no_rw_check"` in place of `"M10K,..."`; twelve small ones stay in MLABs (about 960 ALMs; they can move to M20K if room is short) | 5 |
| PRAM, `rtl/rtc.v` | inferred with its table of defaults | 1 |
| floppy buffers, fx68k's microcode, others | inferred as before | 20 |

- **PRAM.** Upstream reads a byte's old value while writing it, which a two-port M20K does not have; here the port reads its own write. Traced: the serial side uses `ser_q` only two clocks after a read address,
  never after a write, and the image is loaded and saved in separate passes. The two ports never write at once: loads run with the Mac in reset. **The first synthesis report must show this RAM with contents**, 03 88 00 6C at 08.
- fx68k's `microrom.mem` and `nanorom.mem` are found through `SEARCH_PATH`: check there too that they are not empty.

## Quartus Prime Pro

- 242 names in 19 files were used before their declaration, which Pro turns into undriven one-bit nets without an error. They are declared first now; `tb/de25/macplus_fwdref.py` finds none.
  `tb/de25/macplus_moves.sh` proves with yosys that the 18 modules below `emu` with moved text have the same registers and logic with and without the macro.
- Three variables had an initial value inside an `always` block, which Pro applies on every clock. `old_cyc` would have hung the first ROM download, `old_download` broken the ROM's size check.
- `ncr5380` and `dataController_top` use their parameters in their port lists: they are in the module header now. `io_lba` and `Irc` were registers driven by a port. TG68K's generics are given by name.
- `cpuAddr[0]` has no driver upstream; it is 0 here. `iwm.v` gave `dataOutLo` its default with `=` and its value with `<=`: both `<=` now. Three unused outputs of `scc.v`'s receiver got declared nets.
- Allowed, with a reason each, in `tb/de25/macplus_top_check.py`: 16 connections or assignments narrower than their value, all upstream's; none loses a bit.
- `serialCTS` has no driver upstream (its assignment is inside a comment). Quartus took it as 0; here it is 0. It is not joined to `UART_CTS`: the Mac can see it.
- `floppy_ejected` and `driveRegs` are written bit by bit from several `always` blocks: legal; watch the first synthesis.

## Links

| Data | Path |
|---|---|
| ROMs, "Load ROM" | OCRAM mailbox, `MISTER_OCRAM_FIO`, `GAP` 5. `ioctl_wait` rises one clock after `ioctl_wr`; the lane allows two |
| OSD | `MISTER_OCRAM_OSD` |
| SCSI disks (slots 0, 1), floppies (2, 3), CD-ROM (4), HD20 (5), PRAM image (6), keyboard, mouse, clock, status | the serial link |
| modem port | the framework's serial lane, `/dev/ttyS1` (`MISTER_DE25_UART`, docs/DE25-UART.md; it needs the kernel's part, which is not merged). `MACPLUS_UART` puts the `UART115200` field into `CONF_STR` |

- Every disk request is one block. `sd_blk_cnt` is tied to 0.
- CD audio asks for one 2,352-byte transfer at a time, about 176 kB/s. The serial link's rate under this load has not been measured: test it with a disk busy.
- Request, address and direction hold until the acknowledge on every slot (traced). A request can be withdrawn without one, after a SCSI reset, a remount or a time-out: harmless on the serial link, to be known before a mailbox lane.
- Not set: `MISTER_LW_PAD` (no joystick), `MISTER_LW_KBM` (provisional), `MISTER_LW_EVT` (no host serves it), `MISTER_FB`, `MISTER_DE25_DDRAM2*`. The core uses no DDR.

## Framework requests

1. Done in dddef12: the UART lane for the modem port.
2. **A disk lane** that writes as well as reads, serves several slots, and carries both 512 and 2,352 bytes on one of them.
3. An option for initial contents in the framework's two-writer RAM (`a5_tdp` ignores `INIT`).

Faults known in the framework at 152b982, the first import (dddef12, the present one, has the central fixes) that touch this core: C1, C2, C3, C5, C6 (what `build.sh` does not notice: read the timing, SDC, IP and I/O register messages by hand),
C15 (kept, above), C16 (the shell's size), C24 (`UART_CTS`). C4: checked, above. C7, C13, C14, C20, C21, C22 do not: none of those modules or features is used.

## Size, estimated

No fit report of the DE10-Nano build was at hand.

| | Core | Shell and lanes | Total | Of |
|---|---|---|---|---|
| ALMs | 17,000 to 20,000 | 13,000 | 30,000 to 33,000 | 46,800: 64 to 71 % |
| M20K | 115 to 125 | 50 | 170 | 358: 47 % |
| DSP | | | under 60 | 188 |

A total far below this means logic was swept away: read the undriven nets first. If room is short, move the CD's twelve MLAB buffers to M20K.

## Risks

1. The track buffer. Two benches cover it and pass; floppy writes on a board are still the first thing to check.
2. The SDRAM phase. Only a board can settle it.
3. Timing from the CPU's address, through the decoder, to the SDRAM command register: one `clk_mem` period, as on the DE10-Nano. If it fails, place registers first; a later ACTIVE would move the capture.
4. CD-ROM needs a Main that knows this core's table of contents and audio requests, as upstream's readme says.

## Before the first build

Every check that needs no Quartus has passed. Still to do on the build machine: `de25/tools/fetch-baseline.sh`, then `lint-a5.sh --strict` and `static.sh` again (they check the HPS pins
only with it), then `de25/tools/build.sh MacPlus_DE25` and `port-check.py --post`.

To run the checks again (Icarus 12, GHDL, Verilator, yosys with slang): the commands of the table at the end. The framework's own benches (`tb/de25/all.sh`) are not in it:
`top.sh`, `de10_same.sh` and others need the Template's `emu` or its history, so `all.sh` cannot pass here. Run them in the Template at `dddef12`; the framework files here are the same bytes.
For this core `macplus_top.sh` takes the place of `top.sh`, and `macplus_same.py` that of `de10_same.sh`.

Not covered by a bench: a byte of `scsi_dpram` read by one port on the clock on which the other writes it. An M20K gives no defined word there. Traced: it happens while the Mac waits at the
sector that is arriving; the address stands still, so the next clock reads the new byte, and the Mac is let on (`rd_hps_blk`) only after the sector's acknowledge has fallen.

## After the first fit, before any board run

1. Accept no 16788, 16746 or 16749 (undriven or implicit nets), and no latch or loop, in the core.
2. RAM summary: each `flp_cellbuf` 32 M20K, the PRAM and both fx68k ROMs with contents, no RAM built from registers.
3. All 16 `SDRAM_DQ` pins with input, output and output enable registers, and an output register on every driven address, bank and command pin.
4. Both PLLs' frequencies and the 11,500 ps phase. Timing met, no critical warning from an SDC file, all four fx68k multicycles applied.

## Board test plan

1. SDRAM phase sweep with a build per phase: the Plus boots System 6 from floppy at each; keep the middle of the good range.
2. Each model with its ROM (128K, 512K, 512Ke, Plus, SE, SE FDHD); 8 and 16 MHz; 68000, 68010, 68020; 1 MB and 4 MB.
3. **SE FDHD**: 1.44 MB, 720K, 800K and MOOF images: read, then write, format, eject, remount and compare; both drives at once; copy a disk between them; seek-heavy copying of many small files.
4. SCSI: boot, large copies between both disks, compare. HD20 on a 512K. 400K and 800K floppies with "Floppy Write" on.
5. CD data, then CD audio while a SCSI disk is busy.
6. PRAM: change the settings, save the image, load the core again; the clock over an hour. Keyboard, mouse, Caps Lock lamp.
7. Compare sound pitch and level, and game speed, with a DE10-Nano: Dark Castle, Crystal Quest, Shufflepuck Cafe, Lode Runner.

## For upstream (not sent)

- `rtl/sdram.v` waits about 4 us, then sends PRECHARGE and LOAD MODE without a refresh and without setting the bank pins; the chip's sheet asks for 100 to 200 us and two refreshes. It is changed here because this board has another chip.
- `serialCTS` has no driver.
- Reading CD data while CD audio plays (read in the source, not reproduced): `scsi.v` 1292 moves `lba` on at every end of an acknowledge, the audio engine's too, while the ring's counter ignores those.
  The next data block could then come from one too far on. The same on both boards, so left alone; try it on a DE10-Nano first.

## Checks that were run

On the text of this commit, 2026-12-24.

| Check | Result |
|---|---|
| `python3 tb/de25/macplus_same.py` | passed: 23 sources without the macro are `abfd64a`'s |
| `python3 tb/de25/macplus_fwdref.py` | passed: 0 forward references in 46 files |
| `sh tb/de25/macplus_top.sh F` | passed: no undriven, implicit, doubly driven or truncated net without a reason, no loop, no latch, the VHDL included; 11 of 11 planted faults named |
| `sh tb/de25/macplus_moves.sh` and `... F` | passed: 18 modules proven equal; 5 of 5 planted faults seen |
| `bash tb/de25/mac_sdram.sh` | passed: 26,768 reads, 22,685 writes, 11,328 refreshes, no wrong word, no violation, never two drivers; 6 of 6 planted faults caught |
| `bash tb/de25/mac_sdram.sh sweep` | right from 10,500 to 15,500 ps, wrong from 6,000 to 10,000 ps |
| `bash tb/de25/mac_cellbuf.sh` | passed: 3 seeds, 0 of 884,000 and 0 of 4.4 million reads differ from upstream's buffer; 6 of 6 planted faults caught |
| `bash tb/de25/mac_fdhd.sh F` | passed: MFM, GCR and MOOF, 27.7 million clocks, no output differs; 7,680 words written back; 3 of 3 planted faults caught |
| `bash tb/de25/mac_rtc.sh` | passed: the clock and the PRAM, 2,910 reads and 2,130 writes as upstream; 4 of 4 planted faults caught |
| `de25/tools/port-check.py --pre MacPlus_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict --allow-missing` | passed, 30 listed: 28 in the framework, and the baseline and fit report that do not exist yet |
| `tb/de25/static.sh` | passed: 10712 checks (HPS pins not checked: no baseline here) |
| `de25/tools/pll-search.py --up` | the `core_up` counters, 0.000 ppm |
| framework files against `dddef12` | the same |

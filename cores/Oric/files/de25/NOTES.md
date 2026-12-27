# Oric-1, Atmos and Pravetz 8D on the DE25-Nano

Status: **ported, elaborated and simulated; built (e018713: 20,778 ALMs, setup slack +0.149 ns), starts on a board.** See "Checks that were run".
Figures below say where they come from: *traced* (followed by hand in the source), *model* (a small Python model), *computed*, *estimate*, *simulated*.
Line numbers are upstream's (`c4cf449`) unless a line says otherwise.

Upstream base: `c4cf449`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged in one commit. The revision is `Oric_DE25`.

| Feature | Here |
|---|---|
| Three machines, loadable ROM, 50 and 60 Hz, sound, keyboard, both joystick adapters, HQ2x, scanlines, scaling | kept |
| TAP files (Fast, Ultra, Off), SNA snapshots, four savestate slots | kept |
| Microdisc (4 drives) and Pravetz disks (2 drives), read and write | kept, over the serial link; slower than on the DE10-Nano ("Links") |
| Extended DSK images of 512 KB and more | **better than on the DE10-Nano**: both sides ("Large disk images") |
| Tape input from the ADC | there, through this board's own ADC ("Tape input") |
| Analog video, direct video, S/PDIF, ALSA | the board has none (`de25/README.md`, section 10). No menu line of this core belongs to them |

## The DE10 text

Every change to a source file is under `MISTER_DE25`. Without it Oric.sv and the seven files changed in `rtl/` are upstream's byte for byte:
`tb/de25/oric_same.py` shows it without a simulator. VHDL has no preprocessor, so three files have copies in `de25/rtl/*_a5.vhd`; `tb/de25/oric_vhdl.py`
holds every edit, makes the copies (`--write`) and checks them.

The DE10 revision is `Oric` (`Oric.qsf`). It sets no `VERILOG_MACRO`, no VHDL version and lists no SDC; `files.qip` lists none either. So there is nothing to carry over.
Its `sys/` was older than the framework's: this branch's DE10 build gets the newer files.

## Clocks

| Clock | Use | Wanted | Here | Error |
|---|---|---|---|---|
| `clk_sys` | the whole machine by enables, the host link, the core's DDR port | 24 MHz | 24 MHz (50 MHz x 48 / 100) | 0 |
| `CLK_VIDEO` | the video mixer; 6 MHz pixels by an enable | 48 MHz | 48 MHz (50 MHz x 48 / 50) | 0 |
| output 2 | upstream asks for 96 MHz and connects nothing | | left out | |

- One fixed IOPLL on BF23's 50 MHz. The trimmable V16 input feeds the HDMI pixel clock only. Upstream never reprograms its PLL.
- 50 and 60 Hz are the ULA's line count (312 or 260 lines and one, 64 us each: 49.92 and 59.87 Hz), written by software. The clocks do not change.
- The two clocks leave one PLL with their edges in step, so `clk_pix2` and the RGB, sync and blank nets into `CLK_VIDEO` (`Oric.sv:500-517`) are timed paths of 20.8 ns. No exception is needed.
- No clock is made in logic: `clk_2m` in the Pravetz controller and `clk_pix` are sampled as data. The core needs no SDC of its own.
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`, the set another core has fitted with.

### Resets

Upstream uses the PLL's `locked` as it comes for the asynchronous reset of the ULA (`oricatmos.vhd:504`) and in the Microdisc's (`:689`). The ULA's 24-state ring holds one
token; if its registers left the reset on two different clocks the token could be lost, and with it the CPU clock and the picture. Here `locked` and the shell's `RESET` go through
the framework's `de25_rst_sync`: on at once, off in step with `clk_sys`. `RESET` also waits for the lock, so the RAM clear always runs on the locked clock.

## Memories

**SDRAM:** not used. Its pins are driven to an idle chip, because the shell inverts `SDRAM_nCS` for the second one.

**DDR:** savestates only, at core address 0x3E00_0000, 2 MB a slot, which the host reads and writes. `rtl/snap_ss.v` moves one 64-bit word at a time and waits for each.

| | Words | With this board's slower reads |
|---|---|---|
| Save | 1 read, 10,277 writes | the CPU stands still for 3 clocks a byte, 10 ms, as on the DE10-Nano. The one read comes before that |
| Load | 10,277 reads | about 3 ms longer (computed: 285 ns more a read), before the machine's state is replaced |

`rtl/ddram.sv` takes read data only while `DDRAM_BUSY` is low. Traced in `sys/de25/ddr_axi4.sv:601`: with one single-word read out and nothing else, BUSY rises only
for a full command FIFO or a closed port, so the word is not missed. The core does not need the fabric memory (`DDRAM2`).

### Block RAM

| RAM | Form here | M20K (computed) |
|---|---|---|
| File cache, 192K x 8 | `rtl/spram.v` around the framework's `a5_spram_sz` | 96 |
| Main RAM 64K, loadable ROM 16K | the same | 32 + 8 |
| Three 16K ROMs, Microdisc ROM 8K, Pravetz bank ROM | upstream's VHDL, inferred | 24 + 4 + 1 |
| Pravetz track buffers, 2 x 8K | `de25/rtl/dpram_a5.sv` around `a5_tdp`, upstream's name and ports | 8 |
| WD1793 sector buffers, 4 x 2K | `de25/rtl/wd1793_dpram_a5.sv` around `a5_tdp` | 4 |
| WD1793 sector tables, 4 x 4096 x 54 | inferred, `ramstyle` says M20K | 48 |
| WD1793 `spt` and `tsizes`, 8 x 166 x 8 | the same | 8 |
| **Core** | | **233** |

`wd1793_dpram_a5.sv` is the shared text for the cores with that module, taken from the SVI-328's port.

**Reads in the clock of a write.** Upstream's single-port RAM then gives the old byte; here the value is undefined.

- Main RAM. A write leaves the ULA in state 17 of its 24 (`ula.vhd`, `SRAM_WE`), is registered (`Oric.sv:337`) and written at the end of state 18, so the output is undefined in state 19 only.
  The CPU's data register loads in state 20 and on reads only (`oricatmos.vhd:832`), the ULA takes data in states 2, 3 and 10.
- **While a loader or the RAM clear writes in every clock, the ULA does read on** (an Ultra load: up to 64K clocks, 2.7 ms, some 42 lines). An undefined byte could look like a mode attribute and stay.
  So `Oric.sv` gives 40 hex, a blank and never an attribute, in the clock after every write. The DE10-Nano shows the old bytes in those lines, mostly the 01 of the clear.
- File cache and loadable ROM: written by downloads and by a savestate load, read afterwards.
- `edsk`, `spt`, `tsizes`: read in every clock and written during the mount scan only, so an undefined value lasts one clock. `tsize` is used thousands of clocks after its write.
- Two-port RAMs: a port that writes reads its own byte, as upstream. The two ports of a track buffer meet only if the drive reads the track that is being loaded, as on the DE10-Nano.

**Read latency is unchanged:** address register, then the RAM, data two clocks after `ram_ad`. An output register would shift every fetch of the ULA.

## What changed in the Verilog, all under `MISTER_DE25`

| File | Edit | Why |
|---|---|---|
| `Oric.sv`, `wd1793.sv`, `psg.v`, `floppy_track.sv` | 105 names declared above their first use, and two that `wd1793.sv` declares inside a `generate` block and uses outside | Quartus Prime Pro makes an undriven net of them without an error (16788, 13406) |
| `Oric.sv` | `spram_*` are `reg`, `ram_q` and `fdd_busy` are `wire`; exact widths into the VHDL; three nets nobody drives or reads are gone | 13386, 13458, 16788 |
| `floppy_track.sv` | three initial values at module scope | inside the block they would hold on every clock: Pravetz disks would never load |
| `floppy_track.sv` | no nibble while a track loads; a load that the head has left starts again | "Pravetz disks" below |
| `wd1793.sv` | a sector command waits for the mount scan, and a reset drops it | "Mounting a disk" below |
| `Oric.sv` | the main RAM's output is masked after a write | "Block RAM" above |
| `cas_sig_gen.v` | `start` loads on the clock edge, and both outputs are masked while it is up | it was an asynchronous load, which Agilex 5 has no register for. A Python model of both forms, made in the study before this text was written, agreed in 12,000,000 clocks |
| `cassette.v` | four header bytes with non-blocking assignments | mixed with non-blocking ones on the same registers. They are used one byte later (`:112`) |
| `joystick.sv` | outputs are `reg`; line 44 is gone | the assignment at `:62` overwrites it in the same clock, so it has no effect on the DE10-Nano either |
| `psg.v` | FF for the internal `z` | `oricatmos.vhd:727` does not use the bus in that state |
| `wd1793.sv` | one write port for `spt` | upstream writes it in two places, never both in one clock; two ports could turn it into 1,300 registers a drive |
| `wd1793.sv` | large images, below | a fault of upstream's |

## The VHDL copies

| File | Edit | Why |
|---|---|---|
| `ula` | the clear of the colours at the end of a line comes from a register | below |
| `microdisc` | the floppy controller's enable counts in a 3-bit vector | below |
| `oricatmos` | `clk_in` and the PSG's `mix`, `a`, `b`, `c` in the case the Verilog has | upstream writes them in capitals. VHDL does not mind, but a strict elaborator finds no such port in `psg` |
| `microdisc`, `oricatmos` | expressions in port maps have signals; `ENTITY work.Microdisc`; the sound goes out as `std_logic_vector` | safer at the language boundary; no change in logic |
| `oricatmos`, `microdisc` | open inputs and unused register bits read 1 | **UNVERIFIED**, below |

**The ULA's clear.** INK, PAPER and STYLE are cleared asynchronously by a comparison, column >= 49 (`ula.vhd:370, 453`). When the column goes from 31 to 32 its bits go from 011111 to 100000;
if bit 5 arrives before bit 4 leaves, the comparison is true for a moment and the colours reset in the middle of a line. A model of all steps finds only 31 to 32 and 47 to 48. The copy sets a register
one step earlier, which has the same value in every clock (model) and cannot glitch.

**The floppy enable is 3 MHz.** Its counter is an integer of range 0 to 5 that nothing sets back (`microdisc.vhd:502-512`), so Quartus is expected to build 3 bits that wrap at 8: 24 MHz / 8. GHDL's synthesis of upstream's file builds just that, and the copy runs in step with it.
Upstream's comment says 4 MHz. The copy states the 8, because 4 MHz would make index pulses, seeks and bytes a third faster than on the DE10-Nano. A simulator stops at the original with a range error.

**Open inputs.** Upstream leaves PSG ports A and B as inputs (registers 14 and 15) and VIA port B bit 5 at `Z`, and bits 6 to 0 of $0314 and $0318 at `-`. What Quartus 17 makes of them is not known.
Here they read 1. That is a guess: both chips have pull-ups, and from memory, not looked up, the Oricutron emulator returns 7F in those register bits. One Quartus 17 synthesis of the DE10-Nano's core settles it ("Owed").

The ROMs are VHDL signals with an initial value and no driver. Both tools are expected to keep the contents, but **an empty ROM builds without an error**: look in the first synthesis report.
The CPU (T65) is not the exact text the NES port has built: this one has asynchronous resets, to constants only, and the snapshot port.

## Large disk images

At mount the floppy controller reads the whole extended DSK image and lists its sectors. From 512 KB on upstream addresses the block buffer with 10 bits (`wd1793.sv:106`), although every block goes
to its first 512 bytes. So it reads zeros for every odd block, and misses the tracks that start in one. On an 80-track, two-sided disk that is the whole of side 1.
With that line put right, such a disk has 2720 sectors and the table 1992 entries. This board therefore has the address the other cores with this controller use, and 4096 entries (24 M20K more).
`tb/de25/oric_edsk.py` models both texts on upstream's own images: `SEDO40u_DSK.dsk` gives 1360 + 0 sectors upstream and 1360 + 1360 here, the smaller images the same in both.
It is a commit of its own, so it can be taken out. A disk that was written on this board is a normal image for the DE10-Nano.

## Links and macros

The reason for each macro is beside it in `Oric_DE25.qsf`.

| Data | Path |
|---|---|
| Tapes, snapshots, a ROM | `MISTER_OCRAM_FIO`. A byte every 7 clocks into block RAM that takes one in every clock: no wait is needed |
| Pads | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Disks: four slots, read and write, one 512-byte block at a time | the serial link, until the framework has `MISTER_OCRAM_DISK` |
| Keyboard, menu mask, messages | the serial link |
| Savestates | DDR, by the host |

Not used: `MISTER_LW_EVT` (no host serves it), `MISTER_FB`, `MISTER_DE25_DDRAM2*`, `MISTER_DE25_UP`.

- **The end of a file.** `tape_end` and `snap_end` take the last address seen while `ioctl_download` is up (`Oric.sv:626`). `hps_io` drops that signal on the edge that adds 1, so they hold the last byte's address (traced). The mailbox feeds the same block.
- **Disk speed.** A block takes about 1.4 ms over this board's serial link against 0.27 ms on the DE10-Nano (computed for the framework, not measured). After the mount scan the Microdisc waits for the host, so it only loads slower.
- **The block address** can change while a request is up, because the side bit is the CPU's (`wd1793.sv:81`, `microdisc.vhd:492`). On the serial link the host reads the address when it answers, as on the DE10-Nano,
  so it must not be held in the core. `MISTER_OCRAM_DISK` is designed to hold it itself. The sector and mount slots do not fit: all four slots are written.

### Pravetz disks

The drive turns without waiting for the host, and `drive_ii.vhd:163` drops, without an error, what a program writes while the track buffer loads. Upstream lets the program read the buffer meanwhile. The blocks
come in order, so DOS could find the right sector header in the first of them and lose the sector it then writes. With this board's slower link that window would be five times longer.

Here the buffer gives 00, no valid nibble, until the whole track is in. The usual read loop (`LDA`, `BPL`) waits for bit 7, so no header can match before a write is safe. The disk turns on meanwhile, as on the DE10-Nano.
Upstream also finishes a load whose track the head has already left. Here the load starts again at the next block. The time until the buffer is ready, computed at 1.4 ms and 0.27 ms a block:

| After | Here | With upstream's text on this board | DE10-Nano |
|---|---|---|---|
| one step, nothing to save | 18 ms | 18 ms | 3.5 ms |
| the last step of a long seek | up to 20 ms | up to 36 ms | up to 7 ms |
| a seek from a track that was written: 13 blocks are saved first | up to 36 ms from the start of the save | up to 55 ms | up to 10.5 ms |

**Still open:** a program that writes a track without reading it first, as formatting does, loses what it writes in that time, here as on the DE10-Nano but for longer. How long DOS 8D waits after a seek is not known.
Format only a scratch copy until `MISTER_OCRAM_DISK` is in. A program that takes unchanging data for a stopped motor would wait for the motor again: slower, not wrong.

### Mounting a disk

The Microdisc's controller reads an extended image whole when it is mounted: 1.365 ms of scan (4096 enables at 3 MHz) and one transfer a block. Computed: 400 KB in 2.2 s (1.3 s on the DE10-Nano), the 737,536 bytes of Sedoric 4.0 in 4.0 s (2.4 s).
Upstream takes sector commands during the scan: the block fetched is then the scan's, or the sector is "not found", and the scan can lose sectors. Here such a command waits, busy, until the scan is over (`STATE_SEARCH`).
A reset still does not stop the scan (`wd1793.sv:425`), but it drops a waiting command. The disk LED is on during the scan.

## Tape input

The reader is `sys/ltc2308.sv`, which speaks the board's TLA2518 behind the DE10's ports (`docs/DE25-ADC.md`). Tape signal: J5 pin 2, ground pin 10, **never above 3.4 V**.
`ORIC_TAPE_ADC` in `Oric_DE25.qsf` switches it on, and `de25/files_de25.qip` lists the file. `ltc2308_tape`'s outputs pass two flops each (it runs on `CLK_50M`; upstream has none).
Without the macro the "Tape Input" line is out of the menu and the input is the file. The reader has been simulated in the framework, never tried on a board.

## Size, estimated

No fit report of the DE10-Nano build was found, so the core's share is a guess from its source. The shell's share is from other cores' fits. The high end would be about 23,000 ALMs if the
floppy controller's tables became registers.

| | Core | With the shell | Of |
|---|---|---|---|
| ALMs | 3,000 to 6,000, with the video mixer and HQ2x | 15,000 to 19,500 (32 to 42 %) | 46,800 |
| M20K | 233, and about 8 for the mixer | about 302 (84 %) | 358 |
| DSP | 0 to 2 | 35 to 45 | 188 |

**A first fit below about 14,500 ALMs means logic was probably swept away.** One far above 20,000 means that a table of the floppy controller became registers.
If block RAM ever gets tight, the file cache can hold five bytes in a 40-bit word: 77 blocks for 96.

## Faults known in the framework at 152b982

Written for 152b982 and still useful for reading the first build; `dddef12`, which this port has since 2026-12-25, brings the central fixes (`docs/DE25.md`).

From the audit of 2026-12-24. They are being fixed centrally; nothing is patched here.

| Item | This core |
|---|---|
| C22: no ADC driver | in `dddef12`: tape input is on |
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: read the timing, SDC and IP messages by hand |
| C8, C10, C11, C23, C26, C27, C31: `vsync_adjust=2` tears until it is in phase, refused modes, HDMI settings, LEDs inverted, link and PLL recovery | common to all cores |
| C4: macros and SDC of the DE10 project | checked: there are none |
| C15: a block address must hold from request to answer | the core's does not, see "Links". It matters only on an OCRAM lane that does not hold it |
| C9: above 60 Hz | not touched: 59.87 Hz at most |
| C5: SDRAM pin registers | the SDRAM is not used |
| C7, C14, C21: `arcade_video`, `screen_rotate`, `video_cleaner`, `sd_card`; C12, C13, C25, C28, C29, C30, C32; C20 | not used; the core makes no clock |
| C24: UART | upstream ties it off |

## Risks

1. Something Quartus Prime Pro reads its own way without an error. The first synthesis report must show five ROMs with contents, the 12 tables of the floppy controller as M20K, and no 16788 or 16754 in a core file.
2. The constants marked UNVERIFIED above.
3. Pravetz disks: seeks are slower than on the DE10-Nano until the disk lane is there, and formatting can lose data in a longer window ("Pravetz disks").
4. The simulations use stand-ins for the block RAM, the PLL, `hps_io` and the video chain, and a test program of our own, not the Oric's ROMs.

## Owed

Nothing before the first build (`de25/tools/build.sh`, then `port-check.py --post`). Useful, and not in the way:

- One Quartus 17 synthesis of the unchanged DE10-Nano core, no board: the width of `count` in `microdisc.vhd` (3 bits expected), and what PSG registers 14 and 15,
  VIA bit 5 and the low bits of $0314 and $0318 are tied to. Copy those constants into `tb/de25/oric_vhdl.py`.

## After the first fit

1. `Oric_DE25.fwdref.txt`: every 16788 in a core file must be judged. Only one that is harmless, with its reason, goes into `de25/tools/fwdref16788.allow`.
2. The RAM report: contents of `BASIC10`, `BASIC11A`, `PRAVETZ8D`, `PRAVETZ8D_FDC` and `ORICDOS06`; `edsk`, `spt` and `tsizes` as M20K, four of each; two track buffers.
3. The power-up report: nothing of the core. The DAC table in `psg.v` must be there.
4. The PLL: 24 and 48 MHz. Timing met, no unconstrained clock, no critical warning from an SDC file. Do not trust the script's exit code alone.

## Checks that were run

The scripts need GHDL, Verilator 5, yosys with slang, and Icarus 12 on PATH. `DE25_TB_BASEDIR` names a copy of upstream's tree where there is no git history.
The core's own benches and the static checks passed again on 2026-12-25, on framework `dddef12`; the framework's benches were not repeated.

| Check | Result |
|---|---|
| `oric_ghdl.sh`: the VHDL list, analysis and synthesis; a latch would stop it | passed, 17 files |
| `oric_top.sh`: `de25_top` with this project's macros and files, by Verilator, slang and yosys; the tape reader is in it | passed: no undriven or doubly driven net, no use before a declaration, no width cut. What is allowed is in `oric_top.allow`, by file and name |
| `oric_top.sh F` | 13 planted faults, each named |
| `oric_lock.sh`: the **whole core in lockstep with upstream's text**, below | passed: five arms of 40,000,000 clocks |
| `oric_lock.sh F` | passed: 7 planted faults, each seen |
| `oric_cas.sh`: the tape signal against upstream's | passed, 20,000,000 clocks at the real bit lengths, 2 planted faults |
| `oric_ula.sh`: the ULA's copy against upstream's, at 50 and 60 Hz | passed, 20,000,000 clocks, 2 planted faults |
| `oric_fdc.sh`: the floppy controller against upstream's | passed, 2,935,947 clocks, 3 planted faults |
| `oric_edsk.sh`: an image over 512 KB, commands and a reset in the scan | passed, 8960 bytes read, 3 planted faults |
| `oric_trk.sh`: the Pravetz track buffer | passed, 3 planted faults |
| `oric_ss.sh`: a savestate at three DDR latencies | passed, 1 planted fault |
| `oric_same.py`, `oric_vhdl.py`, `oric_edsk.py` | passed: 8 sources without the macro are `c4cf449`'s, 3 copies, 5 images |
| `port-check.py --pre Oric_DE25`; `lint-a5.sh --strict`; `static.sh` | passed: 0 findings; 30 listed, all the framework's or for want of a fit; 12632 checks, the HPS pins with them |
| The framework's benches on this tree | `f2h_ocram`, `hdmi`, `manifest`, `parity`, `powerup`, `same16754`, `si5332`, `ddr_ll T`, `lp4b S L D G` and `pclk` (without `vadj`) passed. `run.sh`: its 31 simulated arms pass; arm V, a Verilator lint, fails on PROCASSINIT, a newer warning of this Verilator, in the framework's own files |
| `tb/de25/top.sh`, `de10_same.sh`, `de10_same_faults.sh`, and so `all.sh` | **do not apply**: they build or compare the Template's own project |
| A Quartus build, a board | Quartus and the board: see the status at the top; anything else named here: not run |

**The lockstep.** `oric_lock.sh` builds `emu` twice, from upstream's files and from this port's, with GHDL's netlists of the VHDL. Both get one host, one DDR memory and a test program of our own (`oric_lock.py`).
In every clock it compares the memory bus, the picture, the sound, the disk requests and data, and the DDR port. Five arms: Atmos with Fast tape and the Microdisc, Oric-1 with tape Off and a joystick adapter, the Pravetz with its drive,
Ultra tape with autorun, and the loadable ROM. Each has a savestate, its way back, and an NMI. The block RAM's output after a write is a mode attribute, the worst value for the ULA: without the mask in `Oric.sv` the picture differs at once.

- Left out on purpose: the picture's colours and the ULA's font address from a loader's or the clear's first write to the next frame, where the DE10-Nano shows old bytes ("Block RAM"). The syncs are compared there too.
- Made equal: upstream's open inputs read 1, and its reset ends three clocks later (`de25_rst_sync`).
- Not covered: disk commands during the mount scan and the Pravetz drive while a track loads, where this board differs by design (`oric_edsk.sh`, `oric_trk.sh`), and downloads through the real mailbox.

## Board test plan

1. Each machine boots: Pravetz 8D, Atmos, Oric-1. Banner and free memory. A missing ROM is a striped screen.
2. A BASIC program with INK and PAPER attributes at the left edge: the colours must hold across column 32 on every line, for minutes, board cold and warm.
3. A HIRES game, a 60 Hz program, `ZAP`, `PING`, `EXPLODE`. Count the frame rate: 49.92 and 59.87 Hz.
4. A multi-part tape in Fast, Ultra and Off, with autoload on and off; tape sound in Off. Ultra ten times, in TEXT and in HIRES, at 50 and 60 Hz: the video mode and rate must be the DE10-Nano's after each load.
5. From `dsk/`: Space:1999, B7, 1337, Oricium, and Sedoric 4.0 (`SEDO40u_DSK.dsk`), whose side 1 the DE10-Nano cannot read: list and read files on it. A save on a copy, then a read after a power cycle.
   Mount and wait until the disk LED goes out (4 s for Sedoric 4.0), then reset. Then once more with the reset at once: it must boot too, only later.
6. A copy of `dos8d_231.dsk` on the Pravetz: boot, a catalogue, a seek across many tracks, a seek straight after a write; the times against the DE10-Nano. Then save and rewrite files at once after long seeks,
   on many tracks, mount the image again and compare every file, and the image with one written the same way on the DE10-Nano. Last, format a scratch copy.
7. Four drives at once, mounted one after the other without waiting; write protection on and off.
8. Savestates: save and restore all four slots, in HIRES and text, after a power cycle, and with a file made on a DE10-Nano. An `.sna` from an emulator.
9. A tape from an audio player with "Tape Input" at ADC; the user LED shows the signal.
10. Both joystick adapters; F10 and F11; a loadable ROM; HQ2x, scanlines, `vsync_adjust=2`; ten resets in a row, ten cold starts.

## Framework requests

- **`MISTER_OCRAM_DISK`**: all four slots, both directions, holding the block address itself. The Pravetz drive needs 13 blocks after a seek, 26 after a write: 18 to 36 ms on the serial link, 3.5 to 7 ms on the DE10-Nano's.
- `dpram` with the generics `addr_width_g` and `data_width_g`, one clock: it comes with `floppy_track.sv` in the Apple family of cores.
- The benches' `de25_pll_core` stub has one output; a shared elaboration script per core, and a shared `*_same.py`, would save each port its own.

## Upstream's, for the record

Not reported anywhere.

- `drive_ii.vhd:163`, `floppy_track.sv`: a write while a track loads is lost without an error, though its header can already be read. The header part is put right here; formatting is not.
- `wd1793.sv:425, 454, 563`: sector commands during the mount scan share its request, address and buffer. Put right here.
- `wd1793.sv:106` and `:772`: images of 512 KB and more lose the tracks that start in an odd block. Put right here.
- `ula.vhd:453`: an asynchronous clear from a comparison that can glitch. Put right here.
- `microdisc.vhd:500`: the enable is 3 MHz by an overflow; the comment says 4 MHz. Kept.
- `joystick.sv:44`: the "IJK interface is present" bit never gets out. Kept.
- `pravetz8d_fdc.vhd:129` toggles `disk_change` at each mount, but `floppy_track.sv:70` reloads `mount` on its rising edge only: every second mount keeps the old state, and a changed track could be written to the new image. Kept.
- `ltc2308_tape`'s outputs cross from `CLK_50M` to `clk_sys` without a synchroniser.
- Two names of `wd1793.sv` are used outside the `generate` blocks that declare them.
- `README.md` describes files in `docs/` that are not in the repository.

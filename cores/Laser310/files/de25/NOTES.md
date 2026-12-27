# Laser 310 (VZ200, VZ300, Laser 200 to 310) on the DE25-Nano: port notes

Status: **ported and simulated, built (3dda074: 20,718 ALMs, setup slack +0.149 ns), starts on a board.** The elaboration of `de25_top` and the
simulations under "Checks" pass, with planted faults. Sizes and timing below are estimates from before it.

Upstream base: `333acf2` (release 20261118). Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged (first `152b982`).
The revision is `Laser310_DE25`; the DE10-Nano's is `Laser310` (`Laser310.qsf`). Every `VERILOG_MACRO` line there is a comment and neither it nor
`files.qip` nor `T80.qip` names an SDC, so nothing had to be carried over. With `MISTER_DE25` off, every core file is upstream's token for token.

## What is different from the DE10-Nano

| Feature | Here |
|---|---|
| Machines, PAL and NTSC, CPU 3x, SHRG, both keyboard layouts, joysticks, .VZ, Load ROM, two writable disks, tape, overlay, sound | kept, every menu line too |
| Fast WAV tapes: at "Tape speed: 3x", and high-rate files at any speed | **needs framework: `MISTER_OCRAM_DISK`** ("Tape deadlines"). The code is complete; the serial link is probably too slow |
| Reading an address with no device | FFh, a level, in place of a floating bus ("Open bus") |
| The end of a .VZ load | the CPU waits up to one CPU clock more ("Upstream", first item) |
| Analog video | the board has none. The scandoubler effects still act on HDMI |

The core uses no ADC, serial port, user port, SDRAM or DDR.

### Tape deadlines

The player holds two blocks of 512 bytes and asks for one ahead. If a block is late the tape waits but the CPU does not, so a pulse gets longer and the load fails.
What counts is the bytes a second that are played: the file's rate, times 3 at 3x, times the pitch. The default pitch, Auto, plays a slowly recorded tape
up to 5/4 faster (`hz_hi`, rtl/vz_tape.sv); +12% is 9/8. The 100 kB/s limit for 3x (`byte_rate_ok`) looks at the recorded rate only, and a file above it plays at 1x at every setting.

| Tape | Plays at | One block lasts | Shortest, Auto at 5/4 |
|---|---|---|---|
| `.cas` | 3x | seconds | seconds |
| `.wav` 22.05 kHz, 8 bit, mono | 3x | 7.7 ms | 6.2 ms |
| 44.1 kHz, 16 bit, mono | 1x | 5.8 ms | 4.6 ms |
| 44.1 kHz, 16 bit, mono | 3x | 1.93 ms | 1.55 ms |
| the most that 3x allows, 100 kB/s | 3x | 1.71 ms | **1.37 ms** |
| 44.1 kHz, 16 bit stereo or float mono | always 1x | 2.90 ms | 2.32 ms |
| 48 kHz float stereo, 96 kHz float mono or 16 bit stereo | always 1x | 1.33 ms | 1.07 ms |
| 96 kHz float stereo | always 1x | 0.67 ms | 0.53 ms |
| the most the player takes, 192 kHz float stereo | always 1x | 0.33 ms | **0.27 ms** |

The framework's own estimate for a block on the serial link here is 1.4 ms, against 0.27 ms on the DE10-Nano, before the host's polling, its file read and its other work.
Nobody has measured it. So expect:
- `.cas` at any speed, and mono files up to 44.1 kHz and 16 bit at Normal: they should load.
- 44.1 kHz 16-bit stereo and others of 100 to 200 kB/s: 0.9 to 1.5 ms are left for the host. It may fail.
- `.wav` at 3x near the 100 kB/s limit, and at any setting the files above 300 kB/s (stereo float, 96 kHz float): they will probably fail until the disk lane is there. The Tape speed setting does not help the last group.

**When the framework has `MISTER_OCRAM_DISK`:** add its macro line to `Laser310_DE25.qsf`. Nothing in the core changes: all three slots go through
`hps_io`'s ports as they are. It serves the tape (slot 0, reads) and both disks (slots 1 and 2, reads and writes). Do not make the default slower or add a buffer in the meantime;
testers should choose Tape speed Normal and mono files up to 44.1 kHz and 16 bit. This does not hold up the first build. A release should wait for it or name it.
`MISTER_OCRAM_SECTOR_SLOT=0` fits too, since the slot never writes, but it has a known fault (C12) and gives way to the new lane.

## Clocks

| Clock | Use | Wanted | Here | Error |
|---|---|---|---|---|
| `clk_42` = `clk_sys` | the whole machine, `hps_io`, `CLK_VIDEO` | 42.954545 MHz (945/22) | 50 x 189 / 4 / 55 = 42.95454545 MHz | 0 |
| `clk_10` | one counter (`INT_CNT`, `CPU_INT`) that nothing reads | 10 MHz, 9.947 on the DE10 | not made | |

- One PLL on BF23's 50 MHz, never retuned, no phase, no cascade. The trimmable V16 input drives the HDMI pixel clock only.
  After the first `--ipgen-only` check that the IP took this value: the next set of counters is 75 ppm off, and nothing stops the build then (C6).
- PAL and NTSC are a line count in the 6847: 456 x 312 and 456 x 262 at 7.159 MHz are 50.320 and 59.923 Hz, as on the DE10-Nano.
- The CPU is at `clk_sys` / 12 = 3.5795 MHz, or / 4 at 3x. The tape's sample clock divides 42954545, so it stays right.
- PLL sites: the set the NES port was fitted with. `pll_ddr` is not at the Template's site beside the SDRAM pads.
- No SDC of the core. All of it runs on one clock now, so "Unconstrained Clocks" must read 0 after the fit.

### Three clocks that registers made are enables now

| Upstream's clock | Here | Why it is the same edge |
|---|---|---|
| `KB_CLK[3]`, keyboard matrix and PC layout | `KB_CE`, rtl/LASER310_TOP.v:267, used at :1340 and :1436 | the counter is free-running; bit 3 rises on the edge that finds 7 in the low four bits |
| `CLK_CNT[5]`, reset stretcher | `CLK_CNT==31`, rtl/reset_de.v:65 | bit 5 rises on the edge that finds 31. The 65,536 counts (97.6 ms) are the same. `RESET_N` now ends on a clock edge |
| `GCLK`, the loader's `oneclock` | `CLK==0` and not `vz_wr`, rtl/LASER310_TOP.v:644, used at rtl/vz_loader.sv:51 | `CPU_CLK` rises on the edge that finds `CLK` at 0. It is not `CPU_CEN_P`, which also waits for `vz_hold` |

- `GCLK` could also rise when `vz_wr` falls while `CPU_CLK` is high. The enable then acts one CPU clock later. It only ends the pulse on `execute_enable`,
  and the T80 path uses that pulse's rising edge alone (`DIRSet & ~dirset_old`).
- The keyboard is sampled every 16 clocks, 373 ns, as before. Two key events closer than that would lose one. The serial link is far slower; think of it before
  moving the keys to another lane.
- The video RAM's second clock was `clk_sys` through a `keep` wire. It is `clk_sys` now.

### Reset

- `RESET` is made on the link's clock. It passes the framework's `de25_rst_sync`: on at once, off in step with `clk_sys`.
- The machine's latches (rtl/LASER310_TOP.v:364) took switch settings in an asynchronous reset. Agilex 5 registers can only be cleared or set, so they load on the clock while the
  reset is on. The reset lasts 97.6 ms and ends on this clock, so the phase counter `CLK` leaves 0 on the same edge as before.
  They clear one clock later when a reset begins. A memory write in that clock is not possible: the T80's address is already 0, which is ROM.
- The 6847's line counter took a value that depends on PAL (rtl/6847/mc6847.v:303). Now it takes 1FFh. The first line end tests `>=` the total (:324) and
  sets it to 0 in both cases, and nothing that is used reads it before.

## Block RAM

SDRAM and DDR are **not used**, so there is no controller, phase, tRCD or latency question. Upstream already gives the SDRAM pins idle levels.

| RAM | Shape | Form | M20K, estimated |
|---|---|---|---|
| Sector data of both drives | 160K x 8, two ports that both write | `vz_sector_ram`: two `a5_tdp`, 128 KB and 32 KB | 64 + 16 |
| BASIC ROM | 16K x 8, contents, written by Load ROM | `a5_dpram_difclk` | 8 |
| DOS ROM, character ROM, boot ROM | 8K, 4K and 512 x 8, contents | `a5_spram_sz` | 4 + 2 + 1 |
| RAM 7800h, 8000h, C000h | 2K, 16K, 16K x 8 | `a5_spram_sz` and a register | 1 + 8 + 8 |
| Video RAM | 8K x 8, CPU and picture | two copies | 4 + 4 |
| Sector offsets, write-back block, tape buffer | 1280 x 19, 512 x 8, 1024 x 8 | inferred, as upstream's text | 2 + 1 + 1 |
| **Core** | | | **124** |

`de25/rtl/laser_ram_a5.sv` has upstream's module names and ports. `ram_a5.vhd` is not listed: it has other modules of the same names.

- **`spram`.** Upstream asks for the new byte when a port reads the word it writes. Agilex 5 has no one-port RAM that does, so a register beside the RAM gives it.
- **Video RAM.** The picture's port read the old byte when the CPU wrote the same address, and Agilex 5 has no single RAM with both answers. Two copies written together do it exactly.
  The second copy has no `no_rw_check` on purpose.
- **Sector RAM.** Upstream's text writes one array from two processes. That is the form that cost another port thousands of registers, and 1.3 million bits in registers cannot fit.
  A read of the byte that the other port writes in the same clock is undefined here, and does not matter: the SD side writes only while a mount has `ready` at 0, so the drive gives no flux;
  and a sector that the drive writes while it is copied out is marked dirty again after its last byte, so it is saved a second time, whole.
  Addresses at and above 163,840 occur only in reads with the head beyond track 39, where `rd_on` is 0.
- **Load ROM** writes the BASIC ROM with the machine in reset (`rom_download` in `Laser310.sv`).
- **Latency** is upstream's, one clock everywhere. At 3x the CPU's address changes on the edge that finds `CLK` at 0 and is used two clocks later at the earliest.
- **Contents.** Upstream's `./roms/x.mif` is relative to `rtl/`; the framework's forms look from the project's root, so the DE25 text says `rtl/roms/x.mif`.
  The four files were compared with their `.bin` and `.hex` twins: equal, no gap, no overlap. `boot_rom_6000.mif` has 115 of 512 words, so expect a warning. That ROM is never switched on.

## Host links

| Traffic | Path |
|---|---|
| Load ROM, `boot0.rom`, `.VZ` | `MISTER_OCRAM_FIO`, `GAP` 5 |
| OSD rows | `MISTER_OCRAM_OSD` |
| Pads | `MISTER_LW_PAD` |
| Tape and disk blocks, keyboard, status, messages | the serial link |

- **Downloads need no `ioctl_wait`.** The ROM and the overlay's name take a byte in one clock. The loader puts each byte in a register and writes it on the next clock (rtl/vz_loader.sv, `inbody`).
- **Block address, count and direction hold from request to answer** (C15) on all three slots. `vz_floppy.sv` loads `sd_lba` with each request (:439, :501, :524), and `lba` moves only after the
  answer has fallen. `vz_tape.sv` sets both together, and only while `fetching` is 0.
- **A lane must never repeat a strobe:** the disk parser counts them.

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, the link, the picture, the HDMI clock's trim |
| `MISTER_LW_PAD`, `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the lanes above. 5 is the gap the NES port runs with |
| not `MISTER_LW_EVT` | no host serves it |
| not `MISTER_LW_KBM` | refused with `PS2DIV`, which the core sets |
| not `MISTER_OCRAM_SECTOR_SLOT` | "Tape deadlines" |
| not `MISTER_DE25_DDRAM2` | no DDR user |

## Quartus Prime Pro

| Trap | Where | Here |
|---|---|---|
| Names used before their declaration | 18 in `Laser310.sv`, 23 in `LASER310_TOP.v` | declared first. The dangerous ones carry a value in the declaration: `scale`, `CPU_D_INPORT`, `DOS_ROM_DATA_P` |
| `.do(` as a port name, a SystemVerilog keyword | the CPU's instance | `.DO(` |
| A net assigned in an always block | `execute_enable`, `vz_loader.sv` | `output reg` |
| Two drivers | `RAM_89AB_WR`, `RAM_CDEF_WR`: the same two lines twice | once |
| `initial` and `always_ff` on one variable | `vz_tape.sv`, `vz_overlay.sv` | `always` |
| A function with static arguments, called from two processes | `sidx`, `vz_floppy.sv` | `function automatic`: yosys saw two drivers on its arguments |
| No reset and no initial value | the SD side of `vz_floppy.sv` | explicit zeros, and `ALLOW_POWER_UP_DONT_CARE` OFF, where upstream has ON |
| `altsyncram`, `altera_pll`, a RAM on two clocks | above | above |
| A bare `` `include `` name | `vz_intfont.svh` | `SEARCH_PATH rtl` |
| VHDL: `and` of 9 and 4 bits, instances without `entity`, an expression in a port map | `T80.vhd` 1 and 3, `T80pa.vhd` 1 and 1 | two copies |

**VHDL copies.** `tb/de25/t80_vhdl.py` holds the edits of `T80_a5.vhd` and `T80pa_a5.vhd`, makes them and checks them. TRS-80 has the same `T80.vhd` and can take the script and
`T80_a5.vhd` unchanged. This core's `T80pa.vhd` has one line more, a reset of `IntCycleD_n`, so its copy is its own.

### Undriven nets

Quartus 17 makes them 0 and the working machine depends on it, so here they are 0 by an `assign`.

| Net | What 0 means |
|---|---|
| `PRESS` | the old F-key functions (boot ROM, autostart ROM, old tape, Ctrl+F12) never fire. Do not connect it: that would change the machine |
| `EXTENDED` | right Alt acts as left Alt; neither is used |
| `CPU_BUSRQ` | the CPU keeps the bus. A 1 would stop it |
| `AUTOSTART_ROM_DATA`, `CASS_BUF_Q`, the UART's side of `EMU_CASS_KEY` | never selected |

Nets that nobody drives and nobody reads are not declared: the build stops on any net without a driver.

### Open bus

`CPU_DI` ended in `8'hzz` where no device answers: 6000h to 67FFh always, 4000h to 5FFFh with Disk drives Off. The BASIC ROM reads it at every boot, looking for `AA 55 E7 18` at 4000h, 6000h and 8000h.
What Quartus 17 puts there is not known; often it is another input of the multiplexer. FFh cannot match the signature, and the core already gives FFh for unmapped ports.

## Files

Not in the build, though `files.qip` lists them: `mc6847_vga.v`, `PIXEL_DISPLAY.v`, `CHAR_GEN.v`, `PIXEL_GEN.v`, `VIDEO_OUT.v`, `SVGA_*.v`, `rom_char.v`, `LaserKeyboard.sv`, `cass_ram_16k_altera*.v`, `T80s.vhd` (nothing
instantiates them); `sprom.vhd`, `sprom_wr.vhd`, `spram.vhd`, `dpram.vhd` and `rtl/pll` (replaced).

## Size, estimated

No fit report of this core was found for either board.

| | Core and video mixer | With the shell | Of |
|---|---|---|---|
| ALMs | 6,000-8,500 | 17,700-21,700 (38-46 %) | 46,800 |
| M20K | 124, and about 8 for the mixer | 175-195 (49-54 %) | 358 |
| DSP | about 5 | 40 | 188 |
| IOPLL | 1 | 4 | 11 |

The disk lane will add 450 to 600 ALMs. A first fit below 17,000 ALMs suggests that something was swept away: read the undriven nets first. Fewer than 150 M20K, or more than 45,000 registers, means the
sector RAM was not built as RAM.

## Checks

| Check, all on this branch | Result |
|---|---|
| `python3 -B tb/de25/laser_text.py` | passed. 9 changed files equal upstream's under 54 macro sets with `MISTER_DE25` off. In the DE25 text, with every `.*` written out, no name is undeclared, early, undriven, never assigned or driven twice, every port exists and every input is connected. On upstream's text it finds the 41 early names and 41 other faults |
| `python3 -I tb/de25/t80_vhdl.py` | passed, 2 copies |
| `python3 -I -B de25/tools/port-check.py --pre Laser310_DE25` | passed, 0 findings |
| `de25/tools/lint-a5.sh --strict` | passed with Altera's baseline fetched, on the tree as it is and with `vz_loader.sv`'s one-line `` `ifdef `` taken apart ("Framework"); 81 files, 30 listed notes, none in the core |
| `tb/de25/static.sh` | passed, 10,712 checks here, 12,632 with the baseline |
| The framework's files against its commit | the same blobs, all but the three the core owns (`files_de25.qip`, `rtl/pll.sv`, `sdc_disposition`) |
| `sh tb/de25/laser_top.sh F` | passed. Verilator on `de25_top`, slang and yosys on `emu` with the T80's netlist: 76 findings, all explained one by one in `laser_top.allow` (inputs of `hps_io` the core does not use, open outputs, upstream's widths). No implicit, early, undriven or doubly driven net, no latch, no loop. 9 planted faults named |
| `sh tb/de25/laser_ram.sh` | passed, 200,000 clocks against upstream's RAM models without a difference; the planted fault gives 200,724 |
| `sh tb/de25/laser_sim.sh F` | passed, 16 jobs, job by job (`JOBS`): both texts give the same picture in every frame, the same lines and CPU cycles, memory, sound and saved disk. 2 planted faults seen |
| `ROM=own sh tb/de25/laser_t80.sh F` | passed with the real T80: 60 `.VZ` starts and 7,104 loads over a running program. Without `vz_hold`, and with one of a single clock, the bench finds the lost byte |
| `PARTS=boot sh tb/de25/laser_t80.sh` | passed: the real BASIC ROM and T80 reach READY with the DOS off and on, at 1x and 3x, PAL and NTSC |
| Quartus, any board | Quartus and the board: see the status at the top; anything else named here: not run |

### What the simulations cover

From the repository's root, with GHDL, Verilator 5, Icarus 12 and yosys with slang on `PATH`.

- **`laser_sim.sh`** is upstream's harness on the DE10's text and on ours, each job with a result of its own: READY in PAL, NTSC and at 3x; the PC keyboard; 7FFFh reads back; the colour
  blocks (upstream's own picture hash); `SOUND`; a machine-code `.VZ`; the share of 6800h reads with bit 7 low, 18.1 % PAL and 12.1 % NTSC; Load ROM; one BASIC tape as `.cas` at 3x and 1x and as a
  22.05 kHz `.wav` at 3x, compared in memory; `SAVE` and `DIR` on drive 1 at 1x and on drive 2 at 3x. It takes 2 to 6 minutes a job. The harness has a `tv80` and answers a block after 0.47 ms,
  so it says nothing about "Tape deadlines".
- **`laser_t80.sh`** has the real T80 and the DE25's RAM modules. `ROM=own` puts a ROM of 43 bytes in place of BASIC. It does not cover the key latch with a key down.
- `laser_top.sh` leaves `video_freak` out of yosys' driver check (a register there is written with both kinds of assignment, which yosys refuses); Verilator and slang read it.
- `T80_a5.vhd` and `T80pa_a5.vhd` were not run beside upstream's two files: `t80_vhdl.py` proves that the copies differ by the listed edits only.

**Not run:** the jobs of upstream's `verilator/regression.sh --full` that need programs which are not in the repository (`software/` and `refs/`, both ignored by git). To run it on the text with the macro:

```
R=$PWD; cd verilator && make headless-clean HL_DIR=obj_hl && make headless HL_DIR=obj_hl \
  HL_DEFS="+define+MISTER_DE25=1 $R/de25/rtl/ram_a5.sv $R/de25/rtl/vz_sector_ram_a5.sv $R/tb/de25/laser_stubs.sv" && ./regression.sh --full
```

A missing file is a SKIP and the script still ends well, so a run counts only if its last line says `fail 0  skip 0`. Nothing here holds up the first build.

An SDRAM bench is not owed: there is no SDRAM controller.

### In the first build

- **ROM contents:** the BASIC, DOS and character ROMs must name their `.mif` in the RAM report. An empty BASIC ROM builds without an error and gives a black or constant screen.
- No Warning 16788, 16746 or 16749 from a core file, no latch, no loop, and nothing added to `de25/tools/fwdref16788.allow`.
- `floppy|mem` is 80 M20K. No RAM built from registers (276007).
- The PLL reads 42.954545 MHz, and no other clock starts inside `emu`.
- `Laser310_DE25.powerup.txt` lists nothing of the core, above all not `hz`, `name`, `s`, `dirty` or `ready`.
- Read the timing and SDC messages by hand (C1, C2). The slowest path is probably `dirty` in `vz_floppy.sv`: 1,280 registers behind one multiplexer and one OR, in 23.3 ns.

## Risks

1. A silent fault of the kinds above. If the first image is dead, suspect in this order: the BASIC ROM's contents, `status`, `ACPU_A`, `CPU_D_INPORT`.
2. `.wav` tapes at 3x, and high-rate ones at any speed, on the serial link ("Tape deadlines").
3. This T80 text has not been through Quartus Prime Pro in our ports. The family's edits are known; the two copies cover what reading found.
4. `a5_spram_sz` and `a5_dpram_difclk` with a `.mif` have not been built by a finished port.
5. At mount the player reads up to 10 s of a tape (at most 2 MB) to measure its speed. On the serial link "Tape ready" may come seconds later than on the DE10-Nano.

## Framework

**Needed:** `MISTER_OCRAM_DISK`, for the tape. Its design lists this core under "no deadline"; it has one. From `sd_rd` to the last byte of a 512-byte block, with the host's polling and file read:
**1.37 ms** at 3x, 1.07 ms for 48 kHz float stereo, 0.53 ms for 96 kHz float stereo, 0.27 ms for the fastest file the player takes. Blocks follow each other without a pause, and the core asks for one ahead.

**Requests:**
- `de25/tools/qfiles.py`, `preprocess()`: a directive in the middle of a line. `` `ifdef X text `endif `` on one line (rtl/vz_loader.sv) opens a branch that never closes, so `lint-a5.sh` reads 76 of that file's 209 lines and says nothing.
- `ram_a5.sv`: a one-port form that gives the new byte on a write, and one with one write and two reads.

**Known faults that touch this core**, to be fixed there, not here (numbers of the framework audit of 2026-12-24):

| | What to expect |
|---|---|
| C1, C2, C3, C6, C18, C19 | `build.sh` can pass a build that should fail: read the reports by hand |
| C8 | `vsync_adjust=2`: NTSC is 1,280 ppm below 60 Hz, inside the trim but slow to settle. PAL is 6,400 ppm above 50 Hz, outside it, and never locks |
| C9 | `vsync_adjust=1`: PAL at 1080p with the standard 2640 x 1125 total needs 149.45 MHz, above the 148.5 allowed, and is refused. 2620 x 1125 (148.32 MHz) or 720p50 fits |
| C10, C11 | a refused mode still changes the timing; HDR and picture settings do nothing |
| C12, C15 | only with a sector slot or disk lane; the core keeps C15's rule |
| C23 | the board's LEDs are inverted: `LED_USER` shows a `.VZ` start, `LED_DISK` a selected drive |

C7, C13, C14, C20, C21, C22 and C24 do not apply. The points are those of `152b982`; `dddef12` has the framework's fixes. `hps_io`'s input `save_idle` (new in `dddef12`) stays open: it reads 0, "not known" to the host (docs/DE25.md).

## Upstream's, for the record

Nobody was contacted.

- **A `.VZ` load can spoil the CPU's cycle.** The loader freezes the CPU and drives the memories' address while `vz_wr` is 1. `CLK` runs on, and a frozen cycle can end without a `CLK` 1 of its own. Three things can go wrong:
  - The RAM and ROM outputs show the loader's last address for one more clock. An enable in that clock (`CLK` at 0 or 6) can take that byte: by calculation about one load in fifty.
  - The key register (`LATCHED_KEY_DATA`, rtl/LASER310_TOP.v:425) is loaded only at `CLK` 1, from the loader's address if `vz_wr` is 1 then. It matters only with a key down.
  - The write strobe exists only at `CLK` 1. If the loader has the bus in that clock, the CPU's write is lost.

  A machine-code program does not notice, because it restarts at the next fetch; after a BASIC program the ROM's idle loop may derail. Fixed here with `vz_hold` (rtl/LASER310_TOP.v:622): both enables wait until a whole `CLK` 1 without `vz_wr` has passed,
  so strobe, key register and RAM outputs are the CPU's own at `CLK` 2, the earliest enable. A write may be made twice with the same byte, as upstream's can. `vz_wr` stays 1 from the first body byte to the end of the load, so this costs at most one CPU clock a load.
  Not changed: `vz_wr` also hides `IORQ`, so an IN or OUT at the disk ports that a load interrupts counts twice in `vz_floppy.sv` (:140, :141), as on the DE10-Nano.
  Found by reading, not seen.
- `files.qip` names two files that do not exist, `rtl/ps2_keyboard_glb.v` and `rtl/tv80/Text1.txt`.
- `PRESS`, `EXTENDED` and `CPU_BUSRQ` have no driver, so the F-key functions and the Ctrl+F12 reset are dead. `RESET_KEY_N` is not used either.
- `RAM_89AB_WR` and `RAM_CDEF_WR` are driven twice, `execute_enable` is a net assigned in an always block, three clocks are made by registers without constraints, and the PLL's 10 MHz serves nothing.
- `z80_regset.sv`'s list has 211 bits for a 212-bit port. The top bit, IFF2, reads 0, which is right.

**Licence, for the owner of a release:** `rtl/z80_regset.sv` allows non-commercial use only and no fee for a build. The DE10-Nano's releases contain it as well.

## Board test plan

The image goes to `_Computer/`, files to `games/Laser/`. Start with the first line; it needs no other file.

| What | With |
|---|---|
| Boot | `VIDEO TECHNOLOGY`, `READY`, with Disk drives On (`DOS BASIC V1.2`) and Off. PAL and NTSC: 50.32 and 59.92 Hz at the HDMI output |
| Load the core and the Menu in turn, 20 times | it must start every time |
| Host link | the time from request to answer of one 512-byte block on the serial link. Eight ports wait for this figure |
| Keyboard | every key in both layouts, fast typing, Shift+2 and Shift+', Ctrl+- (BREAK). `SOUND 20,3` |
| `.VZ` | a BASIC one with `RUN` (flappy bird) 50 times, since a wrong byte would show there; a machine-code one (Soundfx) |
| Load ROM | another BASIC ROM, then `boot0.rom` at the core's start |
| Disks | `DIR` and `RUN"INVADERS"` on both drives; `INIT`, `SAVE`, `ERA` and `DCOPY`; then read the image on a PC with `verilator/tools/vzdsk.py`. A write-protected image. At 3x too |
| Tapes | a `.cas` and a 44.1 kHz 16-bit `.wav`, each at 3x and at Normal, five times. `CRUN` of a machine-code tape. Polarity, pitch, rewind, Tape deck Play. Write down which fail at 3x. Then a mono one recorded slow (Auto near its +25 % limit; `sox in.wav out.wav speed 0.82` makes one), a 44.1 kHz 16-bit stereo and a 96 kHz float one |
| Two joysticks | HAMBURGER SAM or another game that reads both, and port 20h to 2Fh in BASIC |
| Picture | SHRG modes, the colour blocks, HQ2x and the CRT options, V-Integer at 1080p, the overlay and the load hint |
| Long run | a game for 30 minutes with the OSD opened now and then |

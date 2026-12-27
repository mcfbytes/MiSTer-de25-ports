# PC-8801 on the DE25-Nano: port notes

Status: ported, elaborated and its SDRAM controller and RAM forms simulated (2026-12-24, "Checks run"); **built (b9c7002: 31,873 ALMs, setup slack +0.146 ns), starts on a board**.
No simulation of the whole machine exists.
The framework is Template_MiSTer's `de25-framework` at dddef12, in one commit of its own. The base is upstream's 44d2f53 (2026-12-07).

The DE10-Nano text is upstream's: each change to a core source is under `` `ifdef MISTER_DE25 `` or in a file that only the DE25 build lists.
`tb/de25/pc88_src.py` takes the guarded text out of the changed sources and compares the rest with 44d2f53, byte for byte.

## The DE10-Nano build

The DE10 project is `PC88.qsf`, revision `PC88`. It sets no macro (`MISTER_FB`, `MISTER_FB_PALETTE`, `MISTER_DUAL_SDRAM` and `MISTER_DEBUG_NOHDMI` are
commented out). Its core SDC, `PC88.sdc`, is named in the qsf and not in `files.qip`, and has its line in `de25/sdc_disposition`: "SDC" below.

The framework commit replaces 16 files of upstream's `sys/`. With every framework macro off, what still differs from upstream was read from the diff, not built:
`ascal.vhd` (wider output counters), `arcade_video.v` (`screen_rotate`, not used here), `hps_io.sv` (ports this core does not connect), `emu_ports.vh` (a macro that
gives nothing) and `sys.qip` (the framework's files). `pc88_src.py` compares the 14 Verilog files with their conditionals resolved, derived macros too, with none of the
macros above and with each of them on: only `arcade_video.v`, `emu_ports.vh` and `hps_io.sv` differ. `sys_top.v` is upstream's in all five cases: its
`MISTER_DEBUG_NOHDMI` arm at the VGA scaler output has moved, not gone. Treat a DE10 release from this branch as a `sys` update.

## Files

`de25/files_de25.qip` is `files.qip`, flat. `pc88_src.py` checks that each of its 265 files is listed, left out by name,
in a directory left out as a whole (41 files) or not HDL (26), and that no listed file uses a module or entity that no listed file has. Left out:

- under a `generate` that is off (`USE_OPN` is 5, `sramuse` is false): `rtl/sound/OPN/*` but the rhythm ROM, `OPNAADPCM`, `FMcommon`, the sine tables, `b7lev`, `mult16`,
  `noisegen`, `susmult`, `ssmult`, `addsat`, `sramcont`, `sramram`. With them go all `lpm_mult`;
- instantiated by nothing: `T80a`, `SPI_IF`, `cpuclk`, `romcopy`, `crctest`, `dc2ry`, `IO_WR`, `IO_RW` and some jt12 and jt49 files;
- replaced: the originals of the copies below.

If Pro asks for an entity named in a `generate` that is off, put its file back in the list.

## Clocks

| Output | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_ram`: SDRAM controller, both Z80, video, `CLK_VIDEO` | 75.892857 MHz | 75.892857142857 MHz | 0 ppm |
| `outclk_1` | `clk_sys`: disks, sound, `hps_io` | 18.973214 MHz | 18.973214285714 MHz | 0 ppm |
| `outclk_2` | `SDRAM_CLK` only | 75.892857 MHz, inverted | the same at 8500 ps, not inverted | 0 ppm |

- 50 MHz x 85 / 2 = 2125 MHz, divided by 28, 112 and 28. The two clocks are 4 to 1 exactly, which the core needs. `de25/core_mhz` holds the line; if the IP
  picks another set, give it M 85, N 2 by hand. Four PLLs in all. No core clock takes the trimmable V16 input.
- `clk_emu` (60.71 MHz) is gone: it reached only `SUBunits.pclk`, which nothing reads.
- CPU at 3.947 or 7.895 MHz, dot clocks, FM, real-time clock and tape rates are enables made from these two, as upstream. So they are the DE10's.
- `locked` was used raw as an asynchronous reset. Here two flops on `clk_ram` end it (`lock_s`). An OSD reset does not reach the SDRAM controller, as upstream.

## Macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link and its picture |
| `MISTER_LW_PAD` | the pads, by the lightweight bridge |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO` | the OSD and the ROM downloads, by the mailbox |
| `MISTER_OCRAM_FIO_GAP=5` | `ioctl_wait` is `ldr_wr` (`PC8801SR.sv`), up one clock after the strobe; the limit is GAP - 3 = 2 |
| `PC88_TAPE_ADC` | the core's own seam: "Tape input" |

Not set: `MISTER_LW_EVT` (no host serves it), `MISTER_LW_KBM` (refused with `PS2DIV`), `MISTER_OCRAM_SECTOR_SLOT` (every image is written, that lane is read
only), `MISTER_FB` and `MISTER_DE25_DDRAM2` (no frame buffer, no DDR), `MISTER_DUAL_SDRAM` (it stops the build). `ALLOW_POWER_UP_DONT_CARE` is OFF (ON upstream).

## Links to the HPS

| Traffic | Carrier |
|---|---|
| BIOS and dictionary ROM | OCRAM mailbox. Each byte waits for the SDRAM |
| OSD | OCRAM mailbox |
| Pads, options | lightweight bridge |
| Keyboard, mouse (PS/2, both ways) | serial link |
| D88 disks (slots 0, 1) and tape (slot 4), read and written | serial link |

**A writable disk lane needs the framework.** It would change no timing inside the machine: a D88 image is copied to SDRAM at the mount and written back later. It would shorten the
mount: a 1.25 MB image takes about 3.5 s on the serial link (EST, 1.4 ms a block) against about 0.7 s. The machine is held at start-up until no image has loaded for
100 ms, so a boot disk is still there in time. The request logic is untouched, so all slots can move to a new lane together.

Block numbers hold from request to acknowledge (`diskemu_mister.vhd:1051-1180`, `cmt_file.sv`, `cmt_rec.sv`), which framework fault C15 asks for. One thing for the lane's
maker: a new mount can **withdraw** a waiting write (`diskemu_mister.vhd:1113, 1140, 1169`). The serial link allows that.

## Memory plan

- **SDRAM**, 32 of 128 MB: ROMs, both RAMs, graphic planes, disk images, ADPCM, as on the DE10. **DDR**: none. **Block RAM**: below.

### SDRAM

`de25/rtl/sdramcde0cvDEMU2_a5.vhd` is a copy of upstream's controller with five edits. A round is 19 clocks of 13.176 ns with three windows (ACTIVE in slots 0, 6 and 12), CL2,
burst 2, PRECHARGE ALL. The CPU's clock enables come from the same slot counter, so no slot can be added.

| Figure | Part (-6) | Upstream | Copy |
|---|---|---|---|
| tRCD, tRP | 18, 18 ns | 26.4 | 26.4 |
| tRAS, single write | 42 | **39.5** | 52.7 |
| tWR, single and graphic writes | 15 | **13.2** | 26.4 |
| tRC | 60 | 79.1 | 79.1 |
| tRFC, slot 6 to 12 | 80 | **79.06** | 92.2 |
| Refresh | 7.8 us on average | about 6.5 us at most | about 6.6 us |
| Start-up | 200 us, 8 refreshes | 57 ms, 20 or more | the same |

- **a. Single writes**: PRECHARGE in slot 4, not 3. The masked second word is unchanged, and so is the slot of each wait.
- **b. Graphic write**: PRECHARGE in slot 10, not 9.
- **c. After a REFRESH in slot 6**, a video read in window 3 runs one clock later (13, 15, 17) and gives its data and its wait one clock later; a second REFRESH in slot 12 is
  left out. The refresh counter runs as before. It is a commit of its own (`d118d9c`): taken out, tRFC is 79.06 ns, as on the DE10.
- **d. Graphic write**: the data pins are not driven in slot 6, one clock before the write, where the chip may still hold them.
- **e. Pins.** Upstream has two output registers in a row and none on the way in: thirteen registers with enables sit on the data pins. The second output register is
  now the input register `dq_i`. So the outputs load on every clock, the input too, and all fit in the I/O cells. Commands reach the chip a
  clock earlier and data a clock later in the core: READ at the pins to `dq_i` is 3 clocks as before, and each client has its data and wait in upstream's clock.

Only `GRAPHSCR` sees edit c. By `tb/de25/pc88_gfx.py`, a hand model of its fetch loop with 80 columns in the three timings, a byte is in the line buffer at
least 447 clocks before it is shown (upstream 450), and the longest line fetch at 24 kHz is 1,636 of 3,056 clocks (1,539). With a mix of refreshes the result is the same.
It is a model, not the source.

**Phase.** 8500 ps is computed, not measured. `pc88_sdram.sh sweep`, the chip at its slowest (tAC 8 ns, tOH 2.5 ns), passes these phases of the list 3400, 5000, 5700, 6588,
7529, 8500, 9529, 10471, 11400, 12000, 12700:

| Way out and back, each | Phases that pass (ps) |
|---|---|
| 1.5 ns | 8500 to 12000 |
| 2.5 ns | 5700 to 12000 |
| 3.5 ns | 5000 to 10471 |

So 8500 passes in all three, but it is the lowest that does at 1.5 ns (the edge is at about 7.7 ns); 9529 is nearer to the middle of what is common. A chip faster than its
data sheet moves the lower edge down. The DE10's half clock, 6588 ps, fails at 1.5 ns. Sweep 6588, 7529, 8471,
9529 and 10471 ps on the board and keep the middle.

**If edit e does not meet timing** (state logic now ends at an I/O cell in one clock): keep both output registers and capture on the falling edge, half a clock before upstream's
capture. The phase window moves to about 0 to 6.8 ns; start near 3400 ps.

### Block RAM

| Entity | Form | Note |
|---|---|---|
| text RAM, fonts, line buffers, sub CPU memory, tape block | `pc88_ram1w1r`: one write, one read port, bypass | upstream shows a write at once at the read port; so does this |
| `TEXTRAM` | the framework's `a5_tdp` with the same bypass for port B | the enables hold the address outside |
| `cmt_file.sv` `blkbuf` | read at the pointer's next value | the one unregistered read of a large array |
| `fecbuf`, `sectram` | the framework's true dual port, one clock | both clocks were the same |
| `KBTBLE0`, `KBTBLN`, `RHYTHM_ROM` | the framework's ROM with an init file | |
| `SUBMEM` | upstream gives ROM FFh and RAM the FH's 00h/FFh pattern at power-up; here the blocks hold the difference from that | no 16,384-pass initial function |

`TRAMCONV`, `tracktable`, `gamma_corr` and the disk emulator's tables keep upstream's text. `gamma_corr` writes its tables on `clk_sys` and reads them on `CLK_VIDEO`: look at it in the RAM report.
An empty keyboard table or rhythm ROM builds without a word: look for the three init files in the report.

### Tape input

Tape images load and save as on the DE10. A real recorder goes to the board's ADC, header J5 (docs/DE25-ADC.md has the wiring; 3.4 V at most), read by the framework's
`sys/ltc2308.sv` under `PC88_TAPE_ADC`, which is set: switched on 2026-12-25, not tried on a board. Without the macro the input is silent.

## VHDL copies

VHDL has no preprocessor, so twelve files have a DE25 copy, made and checked by `tb/de25/pc88_vhdl.py`. After an upstream change run it with `--write`: an edit
that no longer fits stops it.

| Copy | Change |
|---|---|
| `sdramcde0cvDEMU2_a5` | "SDRAM" |
| `T80a_ce_a5`, `SUBunitsMiSTer_a5`, `PC88MiSTer_a5` | no tri-states inside the chip. Data in and out were apart already; a released bus reads as ones, as the masks at `PC88MiSTer.vhd:2358-2362` give |
| `TRAMCONV_a5` | `CHARCNT` counts to 80 in a range that ends at 79. Pro may take `CHARCNT < 80` as always true, and the row would never end. The range is 0 to 127 |
| `seekcont_a5` | a `case` without `others` is an error in Pro |
| `INTCONTS_a5`, `KANJIROM_a5`, `CRTCREGS_a5` | a generic, or a sum, as a `case` choice is not locally static, which VHDL asks for: the same tests as an `if`. Quartus 17 takes the original; Pro was not asked |
| `FDCs_a5` | `bitwidth` had twice the range of the port it drives. It is one of `int0` to `int3`, which end at `maxbwidth`, and so does it now |
| `fdcport_a5`, `diskemu_mister_a5` | a vector for a port expression; a value for a signal that nothing drives |

## Changes in the Verilog

- 20 names were used above their declaration: 11 in the top, 3 in the tape, 6 in jt12. Pro makes undriven nets of them with a warning only; those in jt12 would have
  silenced FM or ADPCM, and two of them, `opna_enable_A` and `opna_enable_B`, would have stopped both timers of the YM2608, by which most music plays.
  Those two are inside a `generate`, where `de25/tools/fwdref_scan.py` does not look; slang found them (`pc88_elab.sh`).
- `jt12_top.v`: two `generate` blocks had one name, `gen_adpcm`, which the language forbids. The YM2608's is `gen_adpcm_opna` here.
- `ps2mouse.v`: two registers had their initial value inside an `always` block, which Pro applies on every clock.
- The top: the PLL, the SDRAM clock, `lock_s`, `pCOM_CTS` tied to 0 as Quartus 17 reads it, `img_readonly` at one bit as `hps_io` has it.

## Not on this board

- The FH/MA keyboard on SNAC, as there is no user port. The option is out of the OSD and forced off, as a saved setting could still set it.
- Analog video (VGA, YC, direct video), S/PDIF and ALSA: the shell ties them off (`docs/DE25.md`). The core's 24 kHz and 15 kHz timings keep their DE10 rates
  inside the machine, and "Video timing" stays in the OSD because software sees them; the picture comes only from the HDMI scaler, not on a CRT of that rate.

## SDC

`PC88_DE25.sdc` is `PC88.sdc` in this build's names, with the same values. The PLL's clocks come from `de25/de25.sdc`.

1. Four clocks inside each Z80, whose two enables are at least 4 clocks apart; not its reset. 2. Limits on values held across the two clocks.
3. Other crossings, at one `clk_ram` clock, which is the default anyway. 4. A false path to the asynchronous clear of `lock_s`.

A name in 1 or 2 that matches nothing **ends the file with an error**; in 3 and 4 it is a critical warning, and the paths stay under the default limit. That the
error also ends the build is **not proven**, and `build.sh` does not look for it (C2). So after every build search the fit and timing logs for `PC88_DE25.sdc:`; an
error or a "no register matches" there means the timing result is not valid. Expect to correct names after the first synthesis. The shell's own crossings in `PC88.sdc` are left out: this shell is another one.

## Size (EST, nothing was fitted)

| | Core | With the shell | Of |
|---|---|---|---|
| ALM | 17,000 to 23,000 | 28,700 to 36,200 | 46,800 |
| M20K | 60 to 75 | 106 to 148 | 358 |
| DSP | under 20 | about 55 | 188 |

A first fit with a core far below 15,000 ALMs means that something was swept away: read the reports on undriven nets first.

## Checks run

On 2026-12-24, each with its PASSED line on the text as it is now. GHDL 7, Icarus 12, Verilator 5.053, yosys 0.69 with slang.

| Check | Result |
|---|---|
| `sh tb/de25/pc88_ghdl.sh` | passed: the 98 VHDL files are analysed as VHDL-93, as Quartus reads them, and `PC88MiSTer` elaborates. Only the Verilog is missing below it, and three components under a `generate` that is off |
| `sh tb/de25/pc88_elab.sh` | passed, 5 minutes: `de25_top` with this core's macros and the VHDL as netlists. No undriven, implicit, doubly driven, late or cut net but those in `pc88_elab.allow`, each with a reason |
| `sh tb/de25/pc88_elab.sh faults` | passed, 10 minutes on 8 CPUs: 6 planted faults, each found by its own message |
| `sh tb/de25/pc88_equiv.sh` | passed: yosys proves `INTCONTS`, `KANJIROM`, `CRTCREGS` and `seekcont` equal to upstream's files, and `jtopna`, `jt03`, `ps2mouse`, `cmt_rec` and `cmt_serial` equal with and without `MISTER_DE25`; 3 planted edits are not proven |
| `sh tb/de25/pc88_sdram.sh` | passed: the controller beside upstream's with random clients on a strict chip model, 4.8 million clocks in four runs, about 107,000 CPU and 163,000 video accesses. The same data and waits in the same clock, the video's at most one later. It fails, by name, with each of 4 planted faults, at 12700 ps, and with upstream's file (tRAS, tWR, tRFC) |
| `sh tb/de25/pc88_sdram.sh sweep` | passed: "Phase" above |
| `sh tb/de25/pc88_ram.sh` | passed: the block RAM forms and `cmt_file.sv` beside upstream's; 4 planted faults found |
| `python3 -I tb/de25/pc88_src.py`, `pc88_vhdl.py`, `pc88_slots.py`, `pc88_gfx.py` | passed: DE10 text, file list and nets (20 checks); 12 copies; all 8,836 pairs of rounds; the line buffer (a model) |
| `sh tb/de25/static.sh` | passed |
| `sh de25/tools/lint-a5.sh --strict` | passed with the real baseline |
| `python3 -I de25/tools/port-check.py --pre PC88_DE25` | passed, 0 findings (the framework at dddef12) |
| `tb/de25/de10_same.sh`, `sh tb/de25/all.sh quick` | not run: the first needs the Template's own commits (`pc88_src.py` covers the core's files), the second, the framework's own benches, was started and stopped after 35 minutes without a result |
| Quartus, a board | Quartus and the board: see the status at the top; anything else named here: not run |

The scripts read the ROM files' names only; the runs had no `.mif` and no `.hex` in the tree.

## Owed before the first build

Nothing. What no check covers: `GRAPHSCR` on the real controller (only a model), the tri-state copies (`T80a_ce_a5`, `SUBunitsMiSTer_a5`, `PC88MiSTer_a5`),
`TRAMCONV_a5`, `FDCs_a5`, `fdcport_a5` and the disk emulator beyond elaboration, and a running machine. A machine bench with a Z80 program of our own would cover most of them.

After the first synthesis and fit, read: every line with `PC88_DE25.sdc:` in the fit and timing logs; the recovery and removal paths from `srstn` (risk 6); implicit and undriven nets; the RAM report with its init files; "Illegal Clocks" (C3); the PLL's
real frequencies (C6); the I/O registers of all SDRAM pins (C5): `MEM*` and `dq_i` must be in the I/O cells.

## Risks

1. The SDRAM edits are simulated with random clients on a model of the chip, not with the machine and not on the chip.
2. The SDRAM clock's phase is computed; with little delay on the board, 8500 ps is only 0.8 ns inside the window.
3. Edit e puts one clock of state logic in front of the pins at 75.9 MHz; plan B is above. `TRAMCONV`, the FDC and the disk emulator have single-clock paths at that rate too.
4. Every register name in the SDC is a guess at Pro's names until the first synthesis.
5. The size is an estimate from the source; no DE10 fit report was found.
6. `srstn` is released on the falling edge of the 75.9 MHz clock (`PC88MiSTer_a5.vhd:2313-2324`, as upstream) and clears logic of the rising edge: half a clock,
   6.59 ns, for recovery in the SDRAM controller's read registers, `WRPOST`, `RAMFILL` and others. If the fit misses it, release it on the rising edge in the
   DE25 copy (an edit in `pc88_vhdl.py`). It is released once, 100 clocks after the PLL's lock, so the running machine does not change.

## Framework requests

1. Done in dddef12. `port-check.py` could not read line 1 of `sys/sys.qip` (a Tcl expression), which this core's `files.qip` lists.
2. Done in dddef12. C22: an `ltc2308` for this board's ADC.
3. Done in dddef12. C4: `port-check.py` reads the DE10 `.qsf`, where this core's only SDC is named.
4. A writable disk lane for all slots, where a request can be withdrawn: a faster mount only.
5. `de25/tools/fwdref_scan.py` should look inside `generate` blocks: it missed two names in `jt12_top.v` ("Changes in the Verilog").
6. C2, C3, C5 and C6 touch this core: a failed constraint, a register-made clock, an SDRAM register outside its I/O cell and a wrong PLL rate do not stop a build today. C20 does
   not: the core's SDC makes no clock.

## Upstream bugs (nothing was reported)

- SDRAM controller: tWR and tRAS on single writes, tWR on graphic writes, tRFC from slot 6 to slot 12 (table in "SDRAM"); the data pins are driven a clock early in a graphic write.
- `jt12_top.v`: two `generate` blocks named `gen_adpcm`; `opna_enable_A` and `_B` used above their declaration.
- `TRAMCONV.vhd:1667-1670`: `CHARCNT` leaves its declared range.
- `diskemu_mister.vhd`: `sasi_syncreq` is never driven. `PC8801SR.sv`: `pCOM_CTS` is left open, `img_readonly[3:1]` has no driver, `clk_emu` is not used.

## Board test plan

1. SDRAM phase sweep; keep the middle of the good range.
2. N88-BASIC V2, V1H, V1S and N-BASIC start at 4 and at 8 MHz, with 80 and 40 columns, 25 and 20 lines.
3. The three video timings, with a program that scrolls text over graphics: no wrong bytes at the right edge (edit c), no torn line.
4. D88: a game that boots from two disks, a protected loader, a save, SYNC, then read the image back on a PC. Time the mount.
5. YM2203 and YM2608 (OnBoard and SB2) with rhythm and ADPCM: Ys, Ys II, Sorcerian or The Scheme, compared with a DE10 by ear.
6. Tape: a .t88 and a .cmt at 600 and 1200 baud, and a recording read back.
7. Programs that use the text DMA and the graphic ALU hard: Silpheed, Thexder, Hydlide 3.
8. Keyboard in both layouts, both mouse buttons, both pads, the dictionary ROM, extended RAM at 1 MB, terminal mode.
9. A DE10 settings file with SNAC on: the PS/2 keyboard must still work.
10. Ten core reloads, then a soak of several hours in a graphic demo.

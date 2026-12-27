# PET2001 on the DE25-Nano

Status: **ported, elaborated and simulated; built (61fbdb3: 23,377 ALMs, setup slack +0.149 ns), starts on a board** ("Checks that were run").
Figures say where they come from: *simulated*, *traced* (followed by hand in the source), *computed* (arithmetic), *estimate*.

Upstream base: `cc95c29`. Framework: Template_MiSTer `de25-framework` at `dddef12` (first `152b982`), each copied unchanged in one commit. The revision is `PET2001_DE25`.
No feature is left out: system ROM loading, PRG, TAP, both dual drives (4040 and 8250), sound, CPU speeds, scandoubler effects.

## The DE10 text

Every edit of an upstream file is under `MISTER_DE25`. `tb/de25/pet_same.py` takes those parts out and compares the rest with `cc95c29` byte for byte.
The DE10 project is `PET2001.qsf`: it sets no `VERILOG_MACRO` and lists no SDC file of the core's own.

`sys/` is the framework's, newer than upstream's, and not all of its changes are under a macro. **A DE10 build from this branch is therefore not upstream's**:
the scaler (`ascal.vhd`), the composite and S-Video output (`yc_out.sv`), the I/O board's switches (`mcp23009.sv`) and the audio pins' output registers (`sys_analog.tcl`) differ.
No DE10 build was made from this branch. The DE10 release stays upstream's.

## Clocks

| Clock | DE10-Nano | Here | Difference |
|---|---|---|---|
| `clk_sys`: everything, `CLK_VIDEO` and `DDRAM_CLK` too | 56.000000 MHz | 56.000000 MHz (for example M 56, C 50 from 50 MHz) | 0 ppm |

One PLL, never retuned: `de25/core_mhz` is `56`, `de25/rtl/pll.sv` is the framework's. Nothing of the core follows the trimmable V16 input; only the HDMI pixel clock does.
Sites: NES's and SNES's. One register, `strobe_io`, works on the falling edge, as upstream: half a period is 8.9 ns.

## Memories

- **SDRAM:** not used. The pins are driven idle, clock enable low.
- **DDR (`DDRAM`):** only the TAP image, at 0x30000000. Its slower reads are tolerated: `ce_1m` stops the CPU, the VIA and the tape player together until the byte is there (`PET2001.sv`, as upstream). No `MISTER_DE25_DDRAM2`.
- **`de25/rtl/ddram_a5.sv`** is the MSX core's `ddram.sv` (upstream commit e02097a), unchanged. PET2001's own loses a request, or read data, that meets `DDRAM_BUSY`; a lost download byte leaves `ioctl_wait` up for good.
  Traced: at the tape's fast setting `ce_1m` can come every 3 clocks, and `ready` falls just in time to stop the next one. **There is no spare clock: put no register in `rd` or `ready`.**
- **Block RAM**, 79 M20K (computed from the shapes):

| RAM | Form | M20K |
|---|---|---|
| System and character ROM, 32 KB, `PET2001-BASIC4.mif` | `dpram` in `pet_ram_a5.sv`: two copies, one for each reader | 32 |
| RAM 32 KB, video RAM 1 KB | `dpram`, inferred | 17 |
| Drive ROMs: DOS 2 x 16 KB, controller 2 x 2 KB | `ieeedrv_rom` in `pet_drive_ram_a5.sv` | 18 |
| Drives: shared RAM 4 KB, track buffer 8 KB, each twice | `ieeedrv_mem`, same file | 12 |

- `ieeedrv_*` give data **two** clocks after the address, as upstream's registered outputs. `ieee_rommux` counts on it: with one clock each drive gets the other drive's ROM byte.
- The ROM's `q_a` is undefined on the clock after a write. That happens only while a system ROM loads, with the CPU in reset.
- **A `.mif` that is not found builds without an error and leaves zeros.** Read the contents of all five in the first RAM report; the system ROM is there twice.
- The RIOT RAMs are registers on both boards, because the RTL clears them in one clock.

## Quartus Prime Pro

`tb/de25/pet_scan.py` looks for these in the source; it is a text scan, not a compiler. Upstream's text has, and the DE25 text no longer has:

| Trap | Count | If missed |
|---|---|---|
| a list that ends with a comma (`status_menumask`) | 1 | an error in IEEE 1800; Quartus 17 takes it |
| a name used above its declaration | 62 (6 in `ddram.sv`) | an undriven 1-bit net: no keyboard, no disk ID, no drive LED |
| an initial value inside an `always` block | 12 | applied on every clock: the PET stays in reset, the drives get no clock |
| a type from another file (`st_ieee_bus`) | 7 files | error; now `pet_types_pkg.sv`. Its fields are `logic`, because a net cannot be `bit` |
| an output net assigned in an `always` block | 13 outputs | error 13386 |
| a `reg` driven by a port (`id_hdr`, `id_wr`, `drv_sd_buff_din`) | 3 | error 13458 |
| `drv_bus[-1]` in the unused arm for drive 0 | 1 | error |

`START_SECTOR` is a `localparam` here, not a net with two unpacked dimensions. T65 is not edited; its open inputs are tied, so nothing depends on VHDL port defaults.

## Disk drives

The controller's 6502 runs on while the core fetches a track. After a step the drive hides the head for 8.2 ms (8250) or 16.4 ms (4040), and the load starts only when that delay ends.
So on the DE10 too the head shows old data for about 4 ms, the time a track takes there. Only a side change on the 8250 loads inside the delay.
Over this board's serial link the same 7,424 bytes take about 21 ms (computed). Without a change the head would show headers of the new track over data of the old one, with a good checksum. So, under `MISTER_DE25`:

1. **The controller stands still during a load, and while a changed track is written back** (`ieeedrv_drv.sv`, `halt_ctl`). This is upstream's own `PAUSE_CTL`, off there. It stops the controller's CPU, VIA, RIOT and bit clock together, so no timeout runs. Hiding the head alone is not enough: the ROMs give up waiting for a sync after 20.5 ms.
   - `halt_ctl` changes only just after `ph2_f`. Upstream's wire could rise between `ph2_r` and `ph2_f`, and the CPU's write would be lost.
   - Not for the first load after a reset. The 4040's DOS allows the controller about 100 ms for its first job, and a host that is busy may take longer. The head reads as "no disk" until that track is there.
2. **The side takes effect after 64 us without a change, and unsaved data first** (`ieeedrv_step.sv`, `hd_t`). Before each job the 8250's ROM drops the head line for about 20 us when the job is on side 1 (its code at FC83 to FC94). Upstream uses the line at once: it loads the other side over the buffer. See "Upstream's".
   Here such a dip loads nothing, and a real change saves the old track first. There is one exception, by reading: the controller's timer interrupt (every 7.2 ms) can fall inside the dip.
   Its handler (FF3F to FFE9) keeps the line low for well over 64 us, and the core then loads the other side and comes back: two loads too many, about 42 ms, in about 0.3 % of the jobs on side 1. Unsaved data is still saved first.
   The filter was not made longer for that: until it ends, a write would still go to the old side, and that costs data, not time.
   The time the drive hides the head after a change is upstream's.
3. **The disk ID is taken only with the unit's own `sd_ack`.** Otherwise one drive can store the ID of the other's disk when both load their directory track.

Cost over the serial link, against the DE10 (computed from 4 and 21 ms a track):

| | DE10 | Here | Longer by |
|---|---|---|---|
| Load after a step: the load | 4 ms | 21 ms | 17 ms |
| Step after a write, 8250: delay or write-back, then the load | 8.2 + 4 ms | 21 + 21 ms | 30 ms |
| Step after a write, 4040 | 16.4 + 4 ms | 21 + 21 ms | 22 ms |
| Write-back with no step, half a second after a write | the controller runs on | it stands still for 21 ms | up to 21 ms |

A seek that also changes the side can load two tracks, as upstream does, and takes the 17 ms twice.
That is a delay, not wrong data. The disk lane (below) ends it: turn it on before a release.

## Host links

Set: `MISTER_DE25`, `MISTER_LW`, `MISTER_LW_PAD` (the core reads no pad; it is the set the running cores build), `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332`, `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5`.

- Downloads and the OSD go over the OCRAM mailbox. ROM and PRG bytes are taken one a strobe. For a TAP, `ioctl_wait` rises one clock after the strobe; a gap of 5 allows two.
- The four disk images and the keyboard use the serial link.
- Not set: `MISTER_LW_EVT` (no host serves it, about 150 ALMs), `MISTER_FB`, `MISTER_DE25_DDRAM2*`, `MISTER_DE25_UP`.

**Needs framework: the disk lane** (planned as `MISTER_OCRAM_DISK`). `sd_*` go straight to `hps_io`, so the core needs no edit: add the macro, commented out in `PET2001_DE25.qsf`.
It must carry 4 slots, reads and writes, up to 29 blocks of 256 bytes, with a gap of at least 3 (`sd_buff_din` follows its address by two clocks; 4 is planned).
LBA and count hold from request to acknowledge (traced: `ieeedrv_track.sv` sets them in the clock that raises the request, and only when no transfer is open).

Framework faults known at `152b982` (C numbers of its audit) that touch this core: C1, C2 and C19 (what the build does not stop on), C8 (`vsync_adjust=2`), C10 and C11 (video modes). C7, C13, C14, C20, C21 and C22 do not.

## Size, estimated

There is no fit report to start from.

| | Core | With the shell | Of |
|---|---|---|---|
| ALMs | 8,000 to 12,000 | 20,000 to 25,000 | 46,800: 42 to 54 % |
| M20K | 79 and a few line buffers | 140 to 165 | 358 |
| DSP | 0 | the shell's | 188 |

The disk lane adds 450 to 600 ALMs. If the first fit is far **below** 19,000 ALMs, look for drives that were removed before being pleased.
Timing: 17.9 ns a clock, nothing in the core is near it.

## Risks

1. Quartus Prime Pro itself has not read this text; Verilator, slang and yosys have, without a finding left in the core.
2. The localparams `NS`, `ND`, `NB` and `NBD` stand in port lists above their declaration, as upstream wrote them. `sys/hps_io.sv` does the same and is in the finished builds.
3. The drive changes under "Disk drives" are simulated with one image in one drive. Files on side 2, two units at work and an image change are not: `pet_bench.sh side` covers the step and track logic of the first two.
4. Slower track changes until the disk lane is on.
5. **Licences, for the owner, before an image is published:** `rtl/ieee_drive/M6532.sv` is CC BY-NC 4.0, non-commercial. The other files there say GPL "version 2", without "or later", while `tape.v`, `ddram.sv` and the framework are GPL 3 or later. Upstream has both questions too.

## Owed before the first build

Nothing of the core's own. `tb/de25/top.sh` is written for the Template (it wants `Template.sv`) and fails here; `pet_bench.sh top` stands in for it.
`all.sh` therefore cannot pass here; its other scripts were run one by one, see the table. `de25/tools/fetch-baseline.sh` must be run in a new clone.

## After the first fit

1. `<rev>.fwdref.txt` and the 16754 list: nothing from the core. The five `.mif` files in the RAM report.
2. The port tables of the five T65: no open input. The size of each `ieeedrv_drv` in the report by entity: the two are alike.
3. Timing met, core PLL at 56 MHz.

## Checks that were run

2026-12-25, after the import of dddef12: the text checks, port-check, lint-a5 and static.sh (17918 checks) pass. Run again and passed: `pet_bench.sh` `top`, `ram`, `tape` and `side`. The `emu` arms read no file that changed since their pass of 2026-12-24 (the core, its ROMs, the bench, the shared video files), so that pass stands. The rest below is from 2026-12-24.

| Check | Result (2026-12-24) |
|---|---|
| `pet_bench.sh top` | passed. Verilator elaborates `de25_top` with this core and its macros; slang and yosys read `emu` with T65's netlist: no undriven or doubly driven net, no loop. What may pass stands in `pet_elab.allow`, each with its reason. 8 of 8 planted faults reported |
| `pet_bench.sh ram` | passed, 200000 clocks; one clock less in the drive RAMs is caught |
| `pet_bench.sh tape` | passed at 3, 7 and 56 clocks a step with random BUSY; a client that loses requests is caught |
| `pet_bench.sh side` | passed; upstream's use of the head line loads the other side before it saves, and is caught |
| `pet_bench.sh emu` | passed in 4 arms, real ROMs: BASIC 4, a directory, a SAVE, the file's entry and data on the image. 4040 and 8250 at the serial link's speed, 8250 at the disk lane's, 4040 with a host 0.36 s late. No phase of the controller without its partner, no sync during a load. With `PAUSE_CTL(0)` 82 syncs pass during a load, and the check catches that |
| `pet_same.py` | passed: 13 changed sources, each `cc95c29`'s without the macro |
| `pet_decl.py` | passed: 337 names keep width, sign, depth and start value under the macro |
| `pet_scan.py` | passed: 0 findings in 22 files. With `--base` it finds upstream's, as in the table |
| `port-check.py --pre PET2001_DE25` | passed, 0 findings |
| `lint-a5.sh --strict`, with the baseline | passed, 30 listed, none in the core |
| `static.sh`, with the baseline | passed, 12632 checks |
| The framework's `manifest`, `parity`, `powerup`, `hdmi`, `ddr_ll T`, `lp4b S L D G`, `same16754`, `f2h_ocram`, `si5332` | passed |
| The framework's `pclk.sh`, six of eight benches | passed; `vadj` and `vadj_SLOW` not run here |
| The framework's `run.sh` | every simulated arm passed, `C53_50` and `C53_100` (nearest to 56 MHz) among them. Arm `V` fails: Verilator 5.053 warns PROCASSINIT, a style message newer than the bench, in `sys/lw_cdc.sv` and `sys/de25/hps_lw_bridge_a5.sv`, which are unchanged |
| `pll-search.py 56` | exact |
| the five `.mif` files | every address has a value; the system ROM equals `PET2001-BASIC4.rom` |

Simulated times, from power-up, with the short start-up counters of `pet_prep.py --fast`: the SAVE of a one-block file ends 2.35 s after the directory on an 8250 over the serial link, and 2.17 s after it at the disk lane's speed.

An `emu` arm takes 8 to 20 minutes and needs the real ROMs. Not run: `de10_same.sh` (it compares `sys/` with the Template's history; `sys/` here equals `152b982` byte for byte).

## Board test plan

1. BASIC 4 banner, blinking cursor, clean picture; keyboard in both cases, RUN/STOP; a PRG; sound from CB2.
2. "Load System ROM" with `roms/PET2001-BASIC1.rom` and `BASIC2.rom`, then a reset.
3. A TAP at Fast, Normal and Normal+Sound. Load the same tape ten times.
4. Upstream's `releases/Empty.d64`, `.d80` and `.d82`: directory, SAVE, LOAD, VERIFY, on units 0 and 1 of drives 8 and 9. The first access to a D80 fails on the DE10 too (ReadMe).
5. **A D82 more than half full**, so that files lie on side 2: write several files, reset, compare them. This is the case upstream loses.
6. Format a disk (`HEADER`), 4040 and 8250. Change an image while the drive is idle.
7. Images on both drives mounted at start-up, with different disk IDs. "Reset Drives". Both drives set to "Always" without an image.
8. CPU speed x8; each scandoubler effect; 1080p with `vsync_adjust` 0, 1 and 2.
9. Measure the time from `sd_rd` to the end of `sd_ack` for one track, and from `sd_wr` for a write-back. Time a SAVE of a long file on a 4040 and an 8250, against a DE10 if there is one.

## Framework requests

- The disk lane, above.
- `lint-a5.sh` rule (1): an initial value inside an `always` block is missed when its type is a typedef (`rwState` in `ieeedrv_trkgen.sv`).
- A check like (6) and (7) of `tb/de25/pet_scan.py`: nets assigned in an `always` block, and a `reg` driven by a port.
- A two-port RAM with contents for one clock. `dpram` in `pet_ram_a5.sv` uses two copies for it.

## Not on this board

Analog video. The core uses no user port, ADC, second SD card or serial port.

## Upstream's, for the record

Not reported anywhere. By reading, unless it says simulated. All are handled under `MISTER_DE25`.

- **8250, side 2: written data can be lost** (`ieeedrv_step.sv`). `track` follows the head line at once, so a side change starts loading the other side into the buffer, and `track_modified` is saved only after half a second or a step.
  The ROM drops the head line for about 20 us before each job on side 1, so a second job there within half a second of a write is enough. Simulated with `hd` used at once: the other side is read before the write.
- `ddram.sv`: a request or read data that meets `DDRAM_BUSY` is lost.
- The track buffer is read while it loads (about 4 ms on the DE10; simulated at the serial link's speed: 82 syncs in a directory and a SAVE). `PAUSE_CTL(1)` would cure it, but it can drop a write of the controller: it gates `ph2_r` and `ph2_f` one by one.
- `ieeedrv_drv.sv`: the disk ID can come from the other drive's transfer.

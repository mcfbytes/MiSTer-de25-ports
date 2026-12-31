# FM-7 on the DE25-Nano: port notes

Status: **ported, built (f9cf28a: 26,527 ALMs, setup slack +0.113 ns), starts on a board.** The port elaborates, and its simulations pass ("Checks"): the clocks of the whole machine were rewritten,
and the lockstep bench finds that rewrite equal to upstream's text at every clock. Sizes and timing below are estimates from before it.

Upstream base: `edf37e2`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged (first `152b982`). The revision is `FM-7_DE25`; the DE10-Nano's is `FM-7_MiSTer`.

## What is different from the DE10-Nano

| Feature | Here |
|---|---|
| FM-7, FM77AV, FM-8, both CPUs, all video modes, PSG and FM sound, tape at 3x and normal speed with the status bar, both drives with containers and writes, ROM sets, kanji ROM, pads, pads as keys, Caps Lock lamp, OSD | kept |
| Disk mount and disk reads | the same path as on the DE10, slower on this board's link ("Disks") |
| Analog video, secondary SD card | the board has neither; the core does not use the card |

## Clocks

One IOPLL at `IOPLL_X63_Y0_N91`: 50 MHz x 48, VCO 2400 MHz, both counters 50 (`de25/tools/pll-search.py`, exact). `de25/core_mhz` holds the two.

| Clock | DE10-Nano | Here | Use |
|---|---|---|---|
| `clk_sys` = `CLK_VIDEO` | 48 MHz | 48 MHz | everything |
| `_2MHz` | 2 MHz | not made | it has no reader |
| `clk_sdram` | `clk_sys` inverted (10,417 ps) | 48 MHz, 16,500 ps late | `SDRAM_CLK`, through `de25_sdram_clk` |

- No cascade, no retune. The trimmable V16 input drives the HDMI pixel clock only.
- The machine's rates (16, 8, 6.857, 4.8, 4 and 2 MHz, the refresh stalls, the tape turbo) are divisions of 48 MHz in `CLKCTRL.v` and `MB60H010.v`, unchanged.
- The reset passes `de25_rst_sync`, `locked` two flops in the SDRAM controller.
- `FM-7_MiSTer.sdc` is empty and in no file list; `de25/sdc_disposition` has nothing to carry over. The core's SDC makes no clock.

### Why the clocks made in logic are gone

Upstream has registers on the edges of 31 signals that come out of registers or out of address decoding, as clocks or as asynchronous sets and loads (`fm7_text.py -v` lists them). Its comments record two faults that came from them and
showed on hardware only (`core.v`, `FLAGS.v`, `PERIPHERAL.v`). Its simulator, against which it checked 395 disks, gives such a register the values **after** the `CLKSYS` edge that moved its clock.
Declared as generated clocks, the hold rule would ask the fitter for the values **before** that edge; left undeclared, placement decides. Neither is the machine upstream verified.

So each of these registers now stands on the **falling** edge of `CLKSYS` with an enable (`de25/rtl/de25_ev.sv`). Halfway through the clock everything has settled: the register takes what upstream's simulated one takes, and is stable before
the next rising edge. The core has one clock, and it can be compared with upstream edge for edge.

### The registers, one by one

Edge n is the rising `CLKSYS` edge that moves the source; n+1/2 is the falling edge after it. It was read from the source; `fm7_lock.sh` then compared the whole.

| Source | New register, line in the macro's text | Taken at | Next reader |
|---|---|---|---|
| `MCPUCLK`, `SCPUCLK_w`, edge n | `mc6809s.v:72`: `rE`, `rQ`, the count, the core's reset | n+1/2, as upstream after n | `CLKSYS` logic at n+1; both forms are settled there |
| `rE` falls, the same edge | `mc6809i.v:606`, the CPU's whole state, by `E_FALL` (`mc6809s.v`) | n+1/2 | n+1. `D` is read with E still up; see "Reads" |
| `rQ` falls | `mc6809i.v:585`: IRQ, FIRQ, NMI, HALT samples | n+1/2 | the next E fall, 3 CPU phases later |
| `NMISample2` falls | `mc6809i.v:552`: `NMILatched` | **one clock later than upstream** | the next E fall, 8 clocks later at the fastest (tape turbo) |
| `_16128KHz` = `SFTCLK` | `MB60H010.v:204,275`: `hblank_disp_sr`, `xx`, `yy` | n+1/2 | VRAM address and `sftlodn_d` at n+1 |
| `SFTCLK` | `PAL.v:232,285-305`: `grb`, the code, the 640-dot shifters | n+1/2 | `CE_PIXEL` is sampled at n+1, so the colour has half a clock (10.4 ns) to the video registers |
| `SFTCLK`, `sftlod`, `clr1..3` (asynchronous) | `PAL.v:315,333,351`: the FM77AV's 320-dot shifters | shifts at n+1/2. `sftlod` rises at n+1: loads at n+3/2 and at the next pixel edge n+7/2. The clear at the right border lands **one clock later** | the next pixel edge, 2 clocks after the clear |
| `SFTCLK` as a RAM read clock | `PAL.v` `PAL_RAM`: read at n into `raw`, `Q` at n+1/2 with the enable | the address moves on falling edges only, so the word is the same | n+1 |
| `CLK4_9`, then `m93[3]` | `CLKCTRL.v:65`; `EV0_3` is that edge itself, so the ripple adds no clock | n+1/2 | `TIMER.v:47,80,92` at the same edge |
| `_20MS` | `TIMER.v:70`: `_1s` | **one clock later** | the next `EV0_3`, 160 clocks later |
| `s0`, asynchronous load of `cmd` | `TIMER.v:47` | at the falling edge after `s0` rises, and at an `EV0_3` edge while `s0` is up | `EV0_3` |
| `SVIDEOCLK` | `CLKCTRL.v:385`: the 2 ms tick | n+1/2 | n+1 |
| `clk_tick`, asynchronous `rewind` | `t77_decode.v:109` | n+1/2 | the SDRAM and the cassette bit at n+1 |
| `WFD02n`, address decode | `KEYBOARD.v:968`: the interrupt enables, by the main CPU's `E_FALL`, the edge that ends `WFD02n` | n+1/2, with the byte still on the bus | the interrupt logic at n+1 |
| `~m10[6]`, `CN2[16]` | `PERIPHERAL.v:130,142`: printer flags. `CN2[16]` is the constant 1 | n+1/2 | reads of $FD02 |
| `MCPUCLK`, `EB` in `CLKCTRL.v`; `QB` in `MCPU.v` | dropped: `m73`, `m50_2`, `MRDYn`, `ff_q`, `REFGRVTn` have no reader | | |

**Reads.** `RDQEn` and `SRDQEn` stay down while E **or** Q is up, and E falls while Q is still up (`mc6809s.v`, `MCPU.v:58`, `SCPU.v:39`). So no read strobe moves at the edge where the CPU takes its byte, in either form.
Only the write strobes and `FD_WEn`/`FD_REn` end with E.

**One known difference.** The blanking and sync bits in $D430 and $FD12 come from `xx`/`yy`, and the cassette bit in $FD02 from the tape decoder. When one of them changes on the very `CLKSYS` edge on which a CPU's E falls, upstream's simulator reads the
new value and this form the old one, as if the read were 21 ns earlier. On the DE10-Nano that case is a race. "The compare" says how the bench treats it.

### Timing

- **The path to look at first:** CPU state (falling edge) to a block RAM's address pin (next rising edge), 10.4 ns. `ADDR` is combinational (`mc6809i.v:161`), with a 16-bit S-1 or U-1 for the stack.
  In FM77AV mode the MMR lookup or the TWR adder, the range compares and the `VRAM_OFFSET` adder follow (`AVMEM.v`), then `CRTRAM.v`'s `port_addr` and 12 VRAM blocks. Whether it closes is not known, and **an image that misses it must not be used, not even for a trial** (cure 3).
- Rising to falling and back are 10.4 ns paths. The others to watch: CPU state through the address and the chip selects to a RAM or a strobe register; RAM output through `MDATABUS_in` and the ALU into the CPU;
  `xx`/`yy` through two adders to the VRAM address; colour through `expand4` and the tape bar.
- **The first build has no timing exceptions.** Cures if they fail, in this order:
  1. raster to VRAM address: a register behind the line product;
  2. RAM output to CPU state: a setup multicycle of 2 (hold 1) is true, because the synchronous reads stand for 3 clocks or more even in the tape turbo (the byte is out at clock 5, E falls at 8.5);
  3. CPU state to RAM address: an address register at the RAM's pins, loaded once a CPU cycle: `always @(posedge CLKSYS) begin e1 <= E_FALL; if (e1) a_q <= a; end`. With E falling at clock 0 it loads at clock 2, so the path has 1.5 clocks (31.2 ns).
     In the tape turbo Q rises at clock 6 and E falls at clock 8, so write strobes and the last read are later than that. It goes on `MRAM_addr` at `u_MRAM` (`core.v`), on the three RAMs of `AVMEM.v` **together with `ram_sel_d`**, and on `port_addr` and `port_block` for the main CPU's half in `CRTRAM.v`.
     **Not on the sub CPU's VRAM port as it stands:** its write enable is the bare RnW (`SUBCRTADDR.v:27`, `CRTRAM.v:74`), up from the start of the cycle, and would write at the previous address. There `sub_write` needs `SWTQEn` first.
     It is not written: it moves reads by a clock and would need its own lockstep run, so the first timing report decides. **No multicycle on a RAM's address port:** a block RAM that sees its address move inside the setup window can lose its contents, read or write.
- Never relax a path to a write enable, to `SCPUCLK_w` (`core.v:992`) or to a strobe filter: a half-settled decode there is a false strobe.

## SDRAM

It holds the tape image, the kanji ROM ($400000) and up to three system ROM sets ($420000). Neither CPU runs from it. `de25/rtl/sdram_a5.sv` is the shared form of Sorgelig's v2.1, word for word the BK0011M port's,
with `REFRESH` 180, `WR_IDLE` 3 and `EARLY` 0. T is 20.83 ns. The chip's times are the framework's recorded data-sheet values; the data sheet was not opened for this port.

| Point | Upstream at 48 MHz | Here |
|---|---|---|
| Time between refreshes (7.81 us wanted) | 16 us busy, 32.5 us idle | at most about 369 clocks, 7.69 us |
| Refreshes at the start | 2 | 8 |
| WRITE to REFRESH | 2 T, 41.7 ns | 3 T, 62.5 ns |
| Data taken after READ | 3 T | 3 T, the same clocks for `ready` and `dout` |
| `ready` at the end of the start-up | raised with a request waiting | low until that request is done |

- **Phase:** data is taken 3 T after READ. On the strict chip model 16,000 to 18,000 ps pass at all three assumed board delays (16,000-20,000, 14,000-19,000 and 12,000-18,000); 180 degrees (10.4 ns) fails at each. 16,500 ps is a start for a sweep on the board, 17,000 the middle of the model's window.
- The address is taken with the edge of the request, as in v2.1. `SDRAM_MUX.v` shows it only then, so a download that waits behind a refresh depends on it.
- **One access at a time** (`SDRAM_MUX.v:60-71`). Upstream lets the tape's request through while a kanji word is being fetched. One clock after the grant there is no edge and the tape plays the kanji word as a pulse; a few clocks later the kanji column is wrong.
  A kanji request behind a write that still waits takes the write's address. Here a request goes out only while `ready` is up, with a clock between any two of them (without it a kanji word that waited for a tape word was the tape's: 130 of 288 meetings in `fm7_bus.sh`). The tape waits at most one kanji read and a refresh, under 30 clocks of the 144 between its ticks in turbo. Without such a meeting no clock moves.
  Left as upstream: a byte of a download that arrives during a kanji read. That word is wrong, and a second kanji request a few clocks later can take the byte's address.

## Block RAM

| RAM | Shape | M20K, estimated |
|---|---|---|
| Main RAM | 65,536 x 8 | 32 |
| FM77AV RAM, two banks, sub RAM, shared RAM | 2 of 65,536 x 8, 8,192 x 8, 1,024 x 8 | 69 |
| VRAM | 12 of 8,192 x 8, two ports that write | 48 |
| ROMs | 9 | 54 |
| Sub work RAM, console RAM, relay sounds | 4 of 2,048 x 8 | 4 |
| Disk index and sector buffers | 2 of 2,048 x 60, 2 of 2,048 x 8, 2 of 164 x 32 | 16 |
| Palettes, boot RAM | 3 of 4,096 x 4, 2 of 512 x 8 | 5 |
| `spt`, `tsizes` | 4 of 166 x 8, several writes a clock | 0-4, or registers |
| Core | | about 230 |

- **`ram_quartus`** (`de25/rtl/fm7_ram_a5.sv`): 64 KB with an output register, and a read enable that holds the byte while the CPU takes it. Agilex 5 infers no such enable, so the RAM reads on every clock and a register holds.
- **Main RAM, write strobe.** In FM-7 mode upstream writes during the whole write cycle (`RWBn`), while the address still settles. Here the strobe `WTQEn` writes (`core.v:665`), as upstream's own FM77AV mode does. The same byte is at the same address before the cycle ends:
  the strobe is at least 2 clocks long.
- **VRAM, sub CPU: written during the whole cycle, as upstream.** `SVWEn` is the bare RnW (`SUBCRTADDR.v:27`) and the plane select an address decode, so no strobe is in `sub_write` (`CRTRAM.v:74`). RnW and the address leave the CPU at one falling edge and are both settled at the next rising edge, so with
  timing met only the right cell is written. It depends on that path (see "Timing", cure 3).
- **`dpram`** is the framework's `a5_tdp`: one clock, a port that writes reads its new data. Both ports on one byte with a write is undefined on both boards. `ram_a5.vhd` is not listed: its entity `dpram` has other ports.
- **`wd1793_dpram`** is the shared text of the SVI328 port, word for word.
- **`rtl/ram.v`**: the read enable is a register outside the RAM. `SRDQEn` and `SWTQEn` are never down together, so a byte is never read and written in one clock.
- **Boot RAM** (`AVMEM.v`): upstream reads it without a clock, which no block RAM does. It is read on `CLKSYS`, as late as the RAM beside it; the address stands for 8 clocks or more. 512 bytes in place of 480; the range test is unchanged.
- **Contents:** `rtl/*.v` name `./roms/x.mem`, which lie in `rtl/roms`, and `./audio/x.mem` in the root; hence `SEARCH_PATH rtl` in the qsf. No contents were added to the repository.

## Host links

| Traffic | Path |
|---|---|
| `boot.rom` (kanji), `boot1.rom` (ROM sets), `.t77` | `MISTER_OCRAM_FIO`, `GAP` 5: `ioctl_wait` rises one clock after `ioctl_wr`, and the limit is GAP - 3 = 2 clocks |
| Pads | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Keyboard with the Caps Lock lamp, status in both directions, both disk images | the serial link |

The DE10 project sets no macro, so there is none to carry over. `MISTER_LW_EVT` is off because no host uses it, `MISTER_LW_KBM` because it is provisional, `MISTER_DE25_DDRAM2` because the core has no DDR client.
**Main has to be v0.7.8 or later**: an older one drops `boot.rom` when `boot1.rom` exists, which here means garbage in place of kanji, with no error.

### Disks

Both drives are written, and no lane of today takes a sector slot that writes. So they stay on the serial link, with the core side unchanged. At a mount the core reads the whole image before the drive is ready.
Computed with the framework's figures for the link (1.4 ms a block here, 0.27 ms on the DE10; not measured), without the host's file time:

| Image | DE10-Nano | Here |
|---|---|---|
| 345 KB | 0.25 s | 1.0 s |
| 1.6 MB container | 1.1 s | 4.8 s |

- A boot ROM that is already polling gives up after a few seconds, so a large container mounted at core start may end in BASIC. Press Reset then. The same holds after a change of "Disk n image", which reads again.

### The disk requests

Three faults in upstream's `wd1793.sv`, by reading. The first two are those of the SharpMZ port, with its cure. A block takes 1.4 ms here and a new command waits 1.0 ms (1,023 ticks) before its own request, so an old request is normally still open; on the DE10 (0.27 ms) it has normally ended.

1. The block number follows registers that a command or a scan moves while a request is up. Here `lba_q` and the buffer's page `page_q` (`wd1793.sv:142-152`) load only while no request and no acknowledge is up.
2. A Force Interrupt ($Dx) leaves `sd_rd` or `sd_wr` open, and the next command, or the scan of a new image, takes the old block's end for its own. Here a read, a write-back and the scan wait for `!sd_busy & ~sd_ack & ~|ack`.
3. A change of "Disk n image" leaves the drive ready, so a command could run into the scan: it would search a half-built table, move the scan's buffer page, or write to block 0. Here a search waits for the end of the scan, and a transfer that the change interrupts ends with "record not found".

In normal use no clock is added: `ack` is 0 one tick after `sd_busy` falls, before the next request. Left as upstream: a request that a machine reset withdraws and the host answers late, and a write that is open when the user mounts another image.

## Needs framework

| What | State | Effect |
|---|---|---|
| A lane for two sector slots that write (`MISTER_OCRAM_DISK`) | designed only | disk speed. The core needs no edit for it |

The framework's open fixes do not touch this core: it has no `sd_card` (C21), no `arcade_video`, `screen_rotate` or `video_cleaner` (C7, C14), no DDR client (C13), no ADC input (C22), no clock in an SDC of its own (C20), no UART. `hps_io`'s input `save_idle` (new in `dddef12`) stays open: it reads 0, "not known" to the host (docs/DE25.md). The checks ran again on 2026-12-25 with the framework at `dddef12`.
C15 (block number, count and direction hold from request to acknowledge) is met, see "The disk requests". C4: the DE10 project has no SDC and no macro.

## Quartus Prime Pro

| Trap | Where | What was done |
|---|---|---|
| Used before declaration | 44 names: 32 in `wd1793.sv`, 8 in the top, 2 in `core.v`, `xx`, and `command` in `sdram.sv` | declared before their use |
| Constants of one file used in another | `clocks.svh` in `CLKCTRL`, `MB60H010`, `pcm`, `t77_decode` | included in each module |
| Start value inside an `always` block | `state`, `save_we` in `sdram.sv` | the shared controller |
| Asynchronous load of data | `PAL.v`, `TIMER.v` | the clock rewrite |
| Inputs left open, an output nobody drives | `x74139` in `SDECODE.v`; `BTRDYn` in `ROMS.v` | tied; 0, as Quartus takes it on the DE10 |
| `always_ff` on registers that an `initial` block sets | 3 blocks in `TAPEBAR.sv` | plain `always` |
| `altsyncram`, `altera_pll`, `altddio_out` | the RAMs, the PLL, `SDRAM_CLK` | new files |

`jt12_top.v` uses `op_result_hd` above its declaration, in a branch this core does not build. It is left as it is.

## The DE10-Nano build

Every change is under `MISTER_DE25` or in a new file: without the macro the 21 changed RTL files are upstream's byte for byte (`tb/de25/fm7_text.py`), and `files.qip` and the DE10 project are untouched. `sys/` is the framework's, newer than the base's.
No DE10 image has been built from this branch.

## Size, estimated

| | DE10-Nano (upstream's report) | Here, with the shell | Of |
|---|---|---|---|
| ALMs | 25,104 of 41,910 (60 %) | 29,200-34,200 (62-73 %) | 46,800 |
| Block RAM | 516 of 553 M10K (93 %) | 278-293 M20K (78-82 %) | 358 |
| DSP | not published | under 25 | 188 |
| IOPLL | | 4 | 11 |

## Checks

Run on 2026-12-24 with Icarus Verilog 12, Verilator 5.053, GHDL 7 and yosys 0.69 (slang), on copies of the tree without the vendors' ROMs. Every line ended with its PASSED line for the present files.

| Check | Result |
|---|---|
| `sh tb/de25/fm7_lint.sh` | `de25_top` elaborates with this core's macros. No undriven, implicit, late-declared, multiply driven or cut net and no open input of the core, but for `fm7_lint.allow` (each entry has its reason); no combinational loop, bit by bit. 7 planted faults caught |
| `sh tb/de25/fm7_lock.sh full` with seeds 1 to 6 | **the clock rewrite equals upstream's text at every clock**: FM-7, FM77AV and FM-8, 1 s of each for each seed; the pixel path, 200 ms; the beeper, 1 s |
| `sh tb/de25/fm7_lock.sh faults` | 12 planted faults caught |
| `fm7_lock.sh run 1000 0` and `run 1000 1`, `KEEP=1`, SAME=`MB60H010,t77_decode` | equal: programs that keep and use the tape bit and the blanking bits |
| `sh tb/de25/fm7_bus.sh` | 63 commands cut inside a disk block, 288 meetings of tape, kanji and download; upstream's text fails both, a planted fault is caught |
| `sh tb/de25/fm7_ram.sh` | equal to the DE10's RAMs, 4 planted faults caught |
| `sh tb/de25/sdram_v21.sh fm7`, `sweep fm7` | the controller on the strict chip: 28,562 accesses at two board delays, longest refresh gap 7,666 ns, 13 planted faults caught. Phases under "SDRAM" |
| `sh tb/de25/fm7_upstream.sh` | 13 of upstream's own module benches on the DE10's text and 7 on the port's |
| `python3 -I -B tb/de25/fm7_text.py` | upstream's text without the macro; no register on a clock made in logic; every `.mem` file is there |
| `port-check.py --pre FM-7_DE25` | 0 findings, also with the corrected checker of the coming framework |
| `lint-a5.sh --strict` (with the baseline), `sh tb/de25/static.sh` | PASS; 12,632 checks, 0 failures |
| `de25/tools/pll-search.py 48 48@16500ps` | exact |
| Quartus, a board, `fm7_lock.sh tree` | **not run** |

What the checks changed in the core: a clock between a tape word and a kanji word at the SDRAM ("One access at a time"), `always` in place of `always_ff` in `TAPEBAR.sv`, whose registers an `initial` block sets too, and a driver for `SCSYNCn`, which nobody reads.

## Owed before the first build

Nothing that stops it. `sh tb/de25/fm7_lock.sh tree` runs the same compare on the repository's own ROMs, to the BASIC prompt with typing and a tape: four runs of roughly half an hour or more each. It adds real software to the random programs.
No simulation covers the pads, the second drive, the load of a ROM set, or the whole `emu` with the real SDRAM controller. The framework's `tb/de25/all.sh` has not been run on this tree.

- `BASE` may name a directory with upstream's `rtl/`, for a machine without this repository's history. The ROMs of `fm7_lock.sh` are made by `fm7_lock_rom.py`: random programs for both CPUs that use every device, and a disk that is read and written. A run fails if a device was hardly used.
- `make test` of upstream is not used: it calls `run_tests.sh`, which is not published and needs disk images.
- `pal_tb` and `keyboard_tb` hold for the DE10's text only. The first pulses `SFTCLK` and `SFTLODn` between two `CLKSYS` edges, which the machine never does; the second would have to drive `E_FALL`. `fm7_lock` covers both modules.
- `avmem_tb` fails on upstream's own text (it expects $FD12 without the blanking bits); the script corrects that one value in a copy.
- `tb/static.sh` is the Template's own check: it wants `Template.sv` and does not run in a core's tree.

### The compare

Both machines in `fm7_lock` use the same block RAM modules, because upstream's simulator model of the main RAM is one clock shorter than its hardware. A tape request that meets a kanji fetch differs too ("SDRAM"), so the programs read kanji only with the motor off.
The bench stops after 20 differences and prints the time and both CPU addresses. Two cases are races in upstream's text, where its answer hangs on the order of two events at one edge:

- **A bit that changes on the edge of a CPU's E** ("One known difference"). The default programs read $FD02, $FD12 and $D430 and drop the value; with `KEEP=1` they use it, and the two modules come from the port on both sides (`SAME`). A run of 500 ms on two machines with `KEEP=1` and without `SAME` did not meet it.
- **The beeper's strobe** (`TIMER.v`, $FD03 and $D403 together). It may start or end on the very edge of `CLK0_3`; or one CPU's strobe ends on the edge at which the other's begins, and upstream's simulator makes a pulse of no length there that loads the
  command, which the port does not see. The bench knows both cases by their cause, lets the buzzer alone differ until both timers hold the same state again, and prints how often: up to 10 of the first and 60 of the second in a second of a machine, and at most 2,400 of 48 million clocks with another buzzer level.
  `fm7_beep_tb` compares the module by itself: strobes off that edge are equal for a second, strobes that may meet it differ. On the DE10-Nano both are races.

Any other difference is a fault of the port until shown otherwise.

## In the first build

- The lists of undriven nets (16788) and ignored start values (16754) must be empty for the core.
- **The ROMs must have contents in the RAM summary.** An empty ROM still builds.
- One core clock, 0 unconstrained and 0 illegal clocks. A clock made by a register is a missed place.
- `output_files/FM-7_DE25.powerup.txt`, then the 20 worst paths from the rising to the falling edge and back.
- Main RAM, VRAM, palettes and boot RAM must be M20K, not registers.
- The loop report: the CPU's address is combinational, and no loop is expected.

## Risks

1. A mistake in the clock rewrite that shows in one title only. 18 s of random programs in lockstep make it unlikely; the pads and the second drive were not driven there.
2. The 10.4 ns CPU paths with 80 % of the block RAM used, CPU state to RAM address first. If that one misses, the build cannot be used and cure 3 costs another round. Cures under "Timing".
3. Slow mounts ("Disks").
4. The SDRAM phase rests on assumed board delays until a sweep on the board.

## Licence of the 6809

`rtl/mc6809i.v` and its wrapper `rtl/mc6809s.v` are Greg Miller's MC6809 (copyright 2016; https://github.com/cavnex/mc6809). The file names no licence; the author's project offers it under the standard BSD licence
(`documentation/LICENSE.md` there). The notice has to go with the source and with the binaries: `LICENSES/mc6809-BSD.txt` in [MiSTer-de25-ports](https://github.com/mcfbytes/MiSTer-de25-ports) and `NOTICE-mc6809.txt` in the release.

## Framework requests

- The disk lane for two slots that write.
- A RAM form with a read enable that holds `q`, with and without an output register; `ram_quartus` here is one. `de25_ev.sv`, if other cores have ripple clocks.
- `tb/de25/de25_stubs.sv`: a `de25_pll_core` with as many outputs as `de25/core_mhz` has entries.
- `lint-a5.sh`: names used before their declaration, and constants that only another file declares.

## Upstream, for the record

Nothing has been sent.

- `rtl/sdram.sv` refreshes 2 to 4 times too rarely at 48 MHz; its constants assume 100 MHz. Fixed here.
- `rtl/TIMER.v`: `s0 = ~(WFD03n|BUZZERn)` is up only when the main CPU writes $FD03 **and** the sub CPU reads $D403 at the same moment. Either should start the beep, so by reading the beeper almost never sounds. **Left as it is**: a cure would make the two boards differ.
- Main RAM is written during the whole write cycle in FM-7 mode. Fixed here. The sub CPU's VRAM is written the same way (`SUBCRTADDR.v`, `CRTRAM.v`). Left as it is.
- `rtl/wd1793.sv`: the three faults under "The disk requests". Fixed here.
- `rtl/SDRAM_MUX.v`: a tape request during a kanji fetch is lost or spoils the kanji word, and a kanji request can take the address of a waiting write, and a kanji request that waits for a tape word gets the tape's word. Fixed here ("SDRAM").
- The simulator's main RAM (`rtl/MRAM.v`) is one clock shorter than the hardware's.
- No timing constraint covers the CPUs' clocks, so "timing met" says nothing about them on the DE10-Nano.

## Board test plan

1. Ten cold loads each of FM-7 and FM77AV to the BASIC prompt (upstream had a fault that changed from boot to boot).
2. Typing with key repeat, Shift+2, the Caps Lock lamp, both pads, "Joypad keys".
3. A LINE and PAINT loop, and Elevator Game: outlines closed, no flood.
4. A `.t77` at 3x and at normal speed, rewind, the status bar, relay sound. Then load a tape, wait 10 minutes, and play it.
5. Disks: Thexder, Xevious (title), Ys with a disk change, Luxsor (palette reads), Woody Poco and Silpheed (FM77AV, FM timers), Deep Forest (320 dots).
6. A container with several disks and a change of "Disk n image"; a save that is still there after a power cycle. **Time the mounts against a DE10-Nano.**
7. OS-9 with boot ROM 2; the Spanish set; FM-8.
8. Kanji text after one hour (SDRAM refresh), then again with the board warm.
9. The SDRAM phase swept from 13,000 to 19,000 ps with a tester that uses this controller.
10. Reset from the OSD while a disk is read and while a tape plays.
11. A BASIC machine code loop that starts a sector read, sends $D0 to $FD18 after 0 to 3 ms, reads another sector and compares it; the same with a write on a scratch disk. Then a change of "Disk n image" while a program loads: an error in the program is right, a damaged image is not.

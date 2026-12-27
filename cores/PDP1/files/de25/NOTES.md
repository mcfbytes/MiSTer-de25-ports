# PDP-1 on the DE25-Nano: port notes

Status: **ported, built (6af5c1f: 18,048 ALMs, setup slack +0.149 ns), starts on a board.** Elaborated and simulated ("Checks"). One check fails and is a request to the
framework: the scaler's 256-byte bursts leave this picture little margin on the DDR port ("Memories").

Base: upstream b8059fe (release 20260702). Framework: Template_MiSTer `de25-framework` at dddef12, unchanged, in one commit. The revision is
`PDP1_DE25`; the DE10-Nano's is `PDP1` (`PDP1.qsf`, `files.qip`). `src/pdp1.sv`, `src/apll*`, `src/PDP1.qsf` and `src/sys/` are the 2018 project:
neither revision builds them.

## What is different from the DE10-Nano

| | |
|---|---|
| **The whole picture is shown** | 1280 x 1024. The DE10 release of July 2026 shows 1024 of the 1280 columns ("The picture window"). One commit of its own |
| Console, columns 32 to 39 | the bulbs and knobs there are drawn from the right switch ("Bit selects") |
| Sense switch 6, tested by a program, **the built-in Spacewar among them** | always reads as off; what the DE10 build reads is unknown ("Bit selects", **open**) |
| Analog and direct video | the board has none |

No feature, option or tape format is missing, and no menu line needs hiding. Everything is under `` `ifdef MISTER_DE25 `` or in new files.

### The picture window

The picture is 1280 columns wide, from count 408 to 1687 of a line: the console's ROM holds 40 words of 32 pixels, and the CRT's 1024 columns sit in
the middle, 128 further right. The 2018 releases showed all of it (`src/pdp1.sv:475`). `PDP1.sv` since 2026-07-02 ends `VGA_DE` at ``
`h_visible_offset_end ``, 1432. That number is the CRT's, which adds its 128 to it (`src/pdp1_vga_crt.v`). The scaler takes its width from `VGA_DE`,
so on the DE10-Nano's HDMI output these are lost:

- CRT: columns 896 to 1023, the right eighth of the tube, with a black border of 128 on the left;
- teletype: the last 8 of a line's 64 characters and the right edge of the paper;
- console: sense switches and flags 2 to 6, instruction bits 2 to 5, Power, Single Step, Single Instruction, Tape Feed (`images/console_bg.png`, x
  from 1024).

Here `VGA_DE` ends at `` `h_line_timing ``, 1688: 1280 columns. Line and frame timing do not change. This is read from the source; it was not looked
at on a DE10-Nano. **To have the DE10's window back, revert the commit "PDP1.sv: show the whole 1280-column picture on the DE25-Nano".**

## Clocks

| Clock | Use | DE10 | DE25 | Error |
|---|---|---|---|---|
| `clk_sys` = `CLK_50M` | CPU, main memory, keyboard, tape loader, `hps_io` | 50 MHz board clock | BF23, 50 MHz, not trimmable | 0 ppm |
| `clk_108` = `CLK_VIDEO` | the CRT, console and teletype, video counters | 108.000000 MHz | 50 x 54 / 25 = 108.000000 MHz (VCO 2700 MHz) | 0 ppm |

- The next PLL setting is 229 ppm away, so compare the generated IP with this table after `--ipgen-only`.
- No reconfiguration, second PLL, clock switch or phase. The Template's `de25/rtl/pll.sv` has the DE10 module's ports and is used unchanged.
- The sites are the ones NES was fitted with; `pll_ddr` is at `IOPLL_X121_Y6_N846`, not at the Template's site.
- A line is 1689 counts and a frame 1066: 59.98 Hz. Do not "correct" 1689 to 1688. The blur lines (1685 + 3) differ from it by one, and that is the
  DE10's picture.
- 50 MHz to 108 MHz crossings are asynchronous on both boards and not timed. The pixel, key and switch strobes are **not** two-stage synchronisers:
  one register samples the strobe, and an edge detector uses that register directly as well as its delayed copy, so an unsettled sample has one 9.26 ns
  clock to settle. This is the DE10's text, unchanged. The strobes are levels of 20 ns (seen by at least two edges) to microseconds, and their data
  stands for longer. Panel values are sampled once a frame. To harden it, put one more register in front of each strobe: everything drawn from it then
  comes one clock later, which moves no pixel, as the data still stands.
- `PDP1.sdc` holds `derive_pll_clocks` and `derive_clock_uncertainty` only: dropped (`de25/sdc_disposition`).

**108 MHz, 9.26 ns: read these paths first in the timing report.** `src/pdp1_vga_crt.v`, the loop into `rowbuff_wraddress`: `vertical_counter` through
`current_y` into 32 subtracts and compares and a priority choice. `src/pdp1_vga_console.v`: 23 `draw_element` calls in one clock, each overriding the
last. If the first fails, compute `current_y` from the counter's next value into a register, so that it holds what the wire shows now. Do not add a
stage to the taps: that moves pixels.

## Memories

**SDRAM and DDR: not used by the core.** No memory of the machine has a phase or latency question. Upstream floats the SDRAM pins; here they are wired
to two chips, so they idle with CKE low, and only DQ floats.

**The scaler does use the HPS DDR, and this picture is a heavy one for it. Open.** It stores every frame at 24 bits a pixel and reads it back, both
over the board's one shared port, in 256-byte bursts (`sys_top_de25.sv`, `ASCAL_BURST`; 2048 only in the Menu core). Computed at 1080p60:

| | 1280 columns | 1024 columns |
|---|---|---|
| Writes: a line's bytes in 15.64 us | 246 MB/s; 324 while pixels arrive | 196 MB/s; 324 |
| Reads: up to one stored line in an output line of 14.81 us | 259 MB/s | 207 MB/s |
| Together | 505 MB/s | 404 MB/s |

- The input buffer holds two bursts, and one fills in 0.79 us. A burst not taken by then is lost: a wrong block of 85 pixels. Late reads spoil the
  right end of an output line.
- Against it: a 1920 x 1080 framebuffer, 498 MB/s of reads, got only about 290 MB/s with 256-byte bursts and was clean with 2048 (`docs/DE25.md`,
  "Shown on one board"); the framework's bench asks for a latency of at most 16 clocks for it.
- For it: here only half of that is reads; `ddr_axi4` has a 1 KB write buffer, and up to four writes and four reads under way; the first word came
  after 0.36 us on average with PSX running (longest 3.4 us), against 1.5 us in the framebuffer test; and this core puts nothing else on the port
  but the sound's small reads.
- Measured in simulation (`tb/de25/pdp1_scaler.sh`: the real scaler on the real bridge, 100 MHz port, every burst answered after a fixed time):
  **with 256-byte bursts the picture is whole up to 82 clocks (0.82 us) of latency and breaks at 88; with 2048-byte bursts it holds at 200 clocks (2 us)
  and breaks at 300.** Nearest neighbour and polyphase agree at 36, 64, 100 and 150. Late lines come first, lost input bursts from 300 clocks on.
- So 256 is enough at the 0.36 us seen on average with PSX and not at the 1.5 us of the framebuffer test. Expect trouble on the board. The framework
  request below should come before a release; it does not stop the first build. The DE10's window ("The picture window") needs a fifth less, but the
  same 0.79 us a burst: it is not a cure.

**Block RAM.** `de25/rtl/pdp1_mem_a5.sv` replaces `src/memory.v`: the same eight modules and ports, without `altsyncram`, `altshift_taps` and
`lpm_divide`. Every read keeps two clocks of latency.

| Module | Shape | M20K (computed) | Form |
|---|---|---|---|
| `console_bg_image` | ROM, 40960 x 32, `console_bg.mif` | 80 | `a5_spram_sz`, output register |
| `pixel_ring_buffer` x 4 | 1024 x 256 | 52 | inferred, circular pointer |
| `line_shift_register` x 3 | 2048 x 8 | 3 | inferred, circular pointer |
| `pdp1_vga_rowbuffer` | 8192 x 8 | 4 | inferred, old data |
| `pdp1_terminal_charset` | ROM, 4096 x 16, `fiodec_charset.mif` | 4 | `a5_spram_sz`, output register |
| `pdp1_terminal_fb` | 2048 x 8 | 1 | inferred, old data |
| `pdp1_main_ram` | 4096 x 18, `spacewar.mif` | 4 | `a5_dpram_difclk`, bypass, output register |

The hand trace, edge by edge (`P(t)` is the pointer at edge `t`, and moves by one each edge):

- **Delay lines.** A chain of N registers shows the word of edge `t` after edge `t + N - 1`. Ring: written at `t` to `P(t)`; read at `t + 1022` at
  address `P + 2`, which is `P(t)` modulo 1024; in the output register after `t + 1023`. That is N = 1024. Each tap is written back one place up at
  the next edge, so tap k is 1024 x (k + 1) registers. Line: read at `t + 1683` at `P - 1683`, out after `t + 1684`: N = 1685. The read address is
  never the write address, so `no_rw_check` is safe. All words start at 0, which is what makes a place free (luma 0).
- `taps[31:0]` is the first tap and `taps[255:224]` equals `shiftout`. This is Altera's documented order, from memory; no copy of `altera_mf.v` was at
  hand. It only decides which of two pixels wins when two taps match in one clock.
- **Row buffer.** A read of the word being written gives old data, as on the DE10 (`OLD_DATA`). It can only meet a repeated write of the same byte.
- **Teletype buffer.** The DE10 declares 2000 words but addresses 2048 (the 32nd line is 1984 to 2047); its blocks have them all. Here all 2048 are
  declared.
- **Main memory** is `BIDIR_DUAL_PORT` with contents on the DE10, which this family refuses. Port B only writes, and only in RIM mode, when `rst`
  holds the CPU and `WRITE_ENABLE` is 0 (`PDP1.sv`: `write_enable` needs six bytes after RIM mode began). So one write port serves both. A word being
  written goes round the RAM and into the output register at the same clock: port A reads its own new data (`NEW_DATA`).
- **It may not get slower than two clocks.** An indirect address is set in step 75, and the sequencer returns to 63 and takes the word in step 65
  (`src/cpu.v`, `get_effective_address`). One clock more, and each level of indirection goes round once more: the answers stay right, but the
  instruction takes 12 clocks longer than on the DE10 (planted in `pdp1_cpu.sh`, and found).

**The divider.** 34 by 17 bits, two quotient bits a clock, 17 clocks. The last address is set at step 75's edge and the memory's word is out after
step 77's. AC and IO stand since the previous instruction. The answer is out after step 94's edge and is taken at step 125's. A zero divisor cannot be
used: `abs(AC) < abs(0)` is false. The DE10's latency does not matter for the same reason.

`buffer_pixel_x/y` (64 x 20 bits, five writes and two reads a clock) are registers on both boards.

## Quartus Prime Pro

| Trap | Where | Here |
|---|---|---|
| macros of another file: Pro compiles each file by itself | `PDP1.sv`, `cpu.v`, the three `pdp1_vga_*.v` use `src/definitions.v` without including it | included at the top. `keyboard.v` always did, by the bare name, so a file's own directory is searched |
| net assigned in an `always` block (13386) | the six `VGA_*` ports | registers of their own |
| names used before their declaration (16746, 16788) | 11: `clk_108`, `pll_locked`; eight console names, `bg_address` among them; the CRT's `inside_visible_area` | declared first |
| loop with a variable bound (13356) | the shift instruction, `i < num_shift` | nine turns, each under `if (i < num_shift)`. `num_shift` counts nine bits; nothing reads `i` afterwards |
| one loop variable in two `always` blocks | `i` in the CRT | a variable in each loop |
| undriven bits | `BUS_out[31:20]`; `console_switches[6]`, the Reader switch, which no key throws and the console draws | 0, as the DE10 reads them |
| Cyclone V blocks | `src/memory.v`, `rtl/pll` | replaced |

**`=` and `<=` on one register.** `src/cpu.v` writes `AC`, `IO`, `OV` and `PF` both ways. The language defines it: a later `<=` in the same clock wins
over an earlier `=`. Quartus Prime Pro 26.3 builds such text in ports that run on the board (`sys/video_freak.sv` `hinteger`; NES a73fb47 `Sachen.sv`
`prg_bank` and `JYCompany.sv` `bank_mode`), so it stays. (yosys refuses it: `pdp1_elab.py` gives yosys a copy of `cpu.v` with `=` only.) The only place where both reach one register in one clock is `PF`: a key that arrives during reset sets
`PF[1]`, and the reset must win.

**Text that looks wrong and must stay.** In the CRT's second loop the last `else` has only a comment after it, so it takes the `if (horizontal_counter
== ...)` below **into the loop**; it works, because not all eight taps match at once. "Set all flags" writes six ones into seven bits, so flag 6 stays
clear.

### Bit selects

- **Console, drawing.** The bit's number is a sum of 5-bit slices, and from column 32 on it is 32 too high: 32 to 36 in an 18-bit vector. The language
  gives X. The right number is always the sum modulo 32, so `n` has 5 bits. What the DE10 draws there is unknown, and since July 2026 not visible.
- **Console, throwing a switch.** A cursor outside its row gives a number no bit has. The language ignores that write, a tool that drops index bits
  flips another switch. Here the number is checked first.
- **CPU, `szs` of switch 6: open, and the built-in game uses it.** `sense_switches[instruction[5:3]]` reads bit 6 of a 6-bit vector. Read as 0 here,
  so the test always finds the switch off, and what a program does with the switch on cannot be reached. `spacewar.mif` has the word 640060 (`szs 60`)
  at octal 0651, where a routine returns at once if the switch is on, and at 2355; `spacewar2B.rim` and `spacewar4.1.rim` have it twice, `edc.rim` once.
  With all switches off every possible answer of the DE10 build but a constant 1 is the same. If the DE10's Quartus made it another switch's bit, one
  console switch turns that Spacewar option on there and not here. **Settle it before a release**: "Sense switches" in the test plan, or synthesise
  the line with Quartus 17.0.2; then write the answer into `sense_switches_ext`. If the DE10 reads a constant, bit 0 is the natural choice: the
  console's switch 6, which no single-switch test reads.

**Read in the first synthesis report:** no 16788 from a core file; twelve RAMs, three with contents (an empty ROM builds without an error); no ring
buffer in registers (4 x 262,144 bits would not fit); and in `PDP1_DE25.powerup.txt` none of `cpu_running` (0 = a dead machine), `start_address`,
`IOSTA`, `pass_counter`.

## Host links

| Use | Path |
|---|---|
| Paper tapes (index 1, 1 to 9 KB, **with `ioctl_wait`**) | `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` |
| Pads | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| Keyboard, menu bits | the serial link |

- **GAP 5.** Traced: the player's strobe is taken by `hps_io` one edge later, `ioctl_wr` follows at the second, the core counts at the third and
  raises `ioctl_wait` at the fourth. `lw_link_seq` ends its wait at edge 4 with GAP 4 and at edge 5 with GAP 5. At 4 one more byte slips through; the
  core keeps it, but the DE10 link never does that.
- **The tape has a deadline.** Outside RIM mode the core drops `ioctl_wait` for good one second after the last RIM byte (`PDP1.sv`, `timeout`), and
  what is left then runs past the CPU. The CPU takes 73 us a word. A small model of the tapes' loaders gives 191 ms for the longest, spacewar4.1, if
  the host is never late. So the host may be late by 0.8 s in all.
- Not set: `MISTER_LW_EVT` (no host serves it, about 150 ALMs), `MISTER_LW_KBM` (refused with `PS2DIV`), sector slots and mounts (no disks or saves),
  `MISTER_DE25_DDRAM2` (no DDR user). The DE10's one macro, `MISTER_DISABLE_ALSA`, is not read by this board's shell.

## Size (estimate)

No fit report was found for either board.

| | Core | With the shell | Of |
|---|---|---|---|
| ALMs | 6,000 to 9,000 | 17,700 to 22,200 (38 to 47 %) | 46,800 |
| M20K | 148, and 1 for the menu text | about 195 (54 %) | 358 |
| DSP | 1 or 2 (17 x 17 bits) | about 37 | 188 |

A first fit with fewer than about 180 M20K has lost a memory. An ALM count near the bare shell's (11,700 to 13,200) means logic was swept: read the
undriven-net report first.

## The DE10-Nano build

With `MISTER_DE25` off every file of the core is upstream's token for token (`tb/de25/pdp1_text.py`). `sys/` is not: the framework's is newer.
Compared as token streams with no macro set, these still differ:

| File | Difference on the DE10 |
|---|---|
| `yc_out.sv` | the Y/C and composite encoder is rewritten |
| `ascal.vhd` | the output side restarts at each vsync, wider output counters, synchronisers with a reset |
| `sys_top.v`, `sys_analog.tcl` | the analog audio pins come from an output register; the framebuffer's `LFB_*` settings are connected |
| `mcp23009.sv` | the I/O board's mode bit must be read twice before it counts |
| `hps_io.sv` | trigger and force feedback ports and replies; this core uses none |
| `arcade_video.v`, `emu_ports.vh`, `sys.qip` | not used by this core; `LFB_*` inputs; the framework's files are listed |

Treat a DE10 release from this branch as a `sys` update and test it as one.

`build_id.v` is tracked upstream and every build rewrites it. Restore it (`git checkout build_id.v`) before a commit or a text check.

## Checks

With Verilator 5.053, GHDL 7 and yosys with slang, on 2026-12-24 and 25, on this branch's text:

| Check | Result |
|---|---|
| `python3 -B tb/de25/pdp1_text.py` | pass: the changed files under 12 macro sets equal upstream's token for token; no name undeclared, used early or driven twice in the DE25 text |
| `python3 -B -I de25/tools/port-check.py --pre PDP1_DE25` | 0 findings, also with the coming framework's stricter one (`de25/de10_revision`, `de25/macro_disposition`) |
| `de25/tools/lint-a5.sh --strict --allow-missing` | pass, 30 listed |
| `tb/de25/static.sh` | 12,632 checks, 0 failures |
| `tb/de25/pdp1_elab.sh F` | pass: `de25_top` with this project's macros and files in Verilator, `emu` in slang and yosys. 63 findings, each allowed by file and name with its reason (`pdp1_elab.allow`); all 12 planted faults named. **It found one undriven bit of the core**, `console_switches[6]` |
| `tb/de25/pdp1_mem.sh` | pass: the eight memories and the divider equal models of the DE10's for 400,000 clocks; four planted faults found |
| `tb/de25/pdp1_cpu.sh` | pass: `cpu.v` in both readings, 38,823 instructions of random programs with their clock, every opcode, shift count, `xct` and indirect address; two planted faults found |
| `tb/de25/pdp1_run.sh own 40 F` | pass: the whole core with programs of our own (`pdp1_prog.py`): start-up memory, pads, keyboard, teletype, five console switches and buttons, a tape in read-in mode and 700 words read by its program. 57 frames, 22,704 dots: picture and memory equal in every frame, on all three screens and all 40 console columns; three planted faults found |
| `GAP=4 tb/de25/pdp1_run.sh own 10` | the two builds agree. One byte of each of the 700 words comes while `ioctl_wait` is high and is kept, as traced under "Host links": GAP 5 stays |
| `tb/de25/pdp1_run.sh` with the real start-up memory and tapes | **not run**: these programs do not leave the owner's PC, and its simulation places are kept for other jobs. About 4 minutes a tape with two threads, by estimate |
| `tb/de25/pdp1_scaler.sh` | **fails** for 256-byte bursts at a latency of 100 and 150 clocks, passes at 36 and 64; passes for 2048 at all four ("Memories") |

The benches compare with upstream's text on models of the Cyclone V blocks, not with what the DE10's Quartus made of it. `szs` of switch 6 is not compared.

On framework `dddef12` (2026-12-25) the benches of this table that were run before were run again, with the same results: all pass but `pdp1_scaler.sh`, which still fails with 256-byte bursts.
`GAP=4 pdp1_run.sh own 10` was not repeated.

### Owed

Nothing that stops the first build. `tb/de25/pdp1_run.sh` with Spacewar and each file of `paper_tapes/`, one at a time. Before a release: `szs` of switch 6 and the console's out-of-range reads and writes, with Quartus 17.0.2 or on a
DE10-Nano ("Bit selects"); the scaler's burst length.

There is no SDRAM controller, so no SDRAM bench is owed. `sys/` and `de25/` are the framework commit's, blob for blob, so its own benches stand for
them; `tb/de25/top.sh` and `de10_same.sh` need the Template's repository.

## Risks

1. Timing at 108 MHz in the CRT and the console.
2. The delay lines: one clock off moves every pixel or loses the trails. Simulated equal; the inferred RAMs are Quartus' to get right.
3. RAM inference of the four ring buffers (256 bits wide).
4. The scaler's share of the DDR port: 505 MB/s in 256-byte bursts, which breaks above 0.82 us of latency ("Memories"). Wrong blocks or a bad right edge would be this, not the core.
5. Sense switch 6, which Spacewar tests, until the DE10's answer is known.
6. A host that stalls for more than 0.8 s during a tape.

## Known framework faults that touch this core

Written for 152b982 and still useful for reading the first build; `dddef12`, which this port has since 2026-12-25, brings the central fixes (`docs/DE25.md`).

Being fixed in the framework, not here. The numbers are the framework audit's. **Nothing here waits for a new lane.**

| | |
|---|---|
| C1, C2 | `build.sh` can end with exit 0 on a build that missed timing or dropped a constraint: read the timing report by hand |
| C4 | `port-check.py` does not read the DE10 `.qsf`. Read by hand: one SDC (through `files.qip`), one macro, above |
| C6 | an IP that cannot make a clock takes the nearest one without an error: compare `de25_pll_core` with the clock table |
| C8 | `vsync_adjust=2` shows a tear until the output is in phase: 8 s at best, often much longer |
| C10 | after a refused video mode the new timing runs on the old pixel clock, and the screen may go dark |
| C11 | HDR, brightness, contrast, saturation, hue and game mode settings do nothing |
| C16 | the documents' shell size is too small; the estimate above does not use it |
| C23 | the board's LEDs are inverted; `LED_USER` blinks when the CPU takes a key |

Framework request: **let a core choose the scaler's burst length** (`ASCAL_BURST`) without `MENU_CORE`, which changes more than that. With 2048 bytes
half of the input buffer lasts 6.3 us instead of 0.79. Wanted before a release: `pdp1_scaler.sh` shows a limit of 0.82 us with 256
bytes and of at least 2 us with 2048.

## Upstream's, for the record

Not reported anywhere. All are on the DE10-Nano as well, and only the first two are changed here.

- `VGA_DE` ends 256 columns early since 2026-07-02 ("The picture window").
- The out-of-range bit selects ("Bit selects").
- Sense switch n of the console is bit 6 - n, and switch n of a program is bit n. So the console's 1 to 5 answer to a program's 5 to 1. The
  console's 6 answers to no single-switch test, only to `szs 70` (all switches off).
- "Set all flags" does not set flag 6.
- The tape's second is counted from the last RIM byte, not from the last byte, as the comment beside it says. A longer tape, or a halted CPU, loses
  the rest.
- `cnt` is cleared only when a download starts, so leaving RIM mode in the middle of a word shifts every later word. Perhaps this is why the README
  says that loads sometimes need two attempts.
- The teletype's buffer is declared with 2000 words and used with 2048.

## Board test plan

| What | With |
|---|---|
| Starts | Spacewar runs from the built-in memory at once; both ships, on pads and on the keyboard (WASD, IJKL), fire, hyperspace |
| Picture | 1280 x 1024 whole: the tube in the middle with a border on both sides; the teletype's 64 characters; the console with Power at the right. Both aspect settings |
| Scaler and DDR | 1080p60, console and teletype, 10 minutes each: no wrong blocks of about 85 pixels, no bad right edge, also during a tape load; bits 15:0 and 16 of `DDR_STAT` stay 0; the same at 720p |
| Phosphor | trails, blur and their green, beside a DE10-Nano if there is one; variable brightness on and off |
| Console | F4; each switch with F2, the arrows and Enter; flags and sense switches 2 to 6 above all; the cursor past both ends of each row changes nothing; Single Step, Single Instruction, Continue, Examine, Deposit, Stop, Start |
| Sense switches | the built-in Spacewar on a DE10-Nano: throw the console's six switches one at a time and write down what each changes in the game; the same here. A difference is switch 6 ("Bit selects") |
| Tapes | F10, then load each file of `paper_tapes/`, ten times each, RUN lit. Note every load that fails |
| Snowflake | hardware multiply on, brightness off, CRT wait off and on |
| Expensive Desk Calculator | hardware multiply off; 8 - 3 and Tab on the teletype |
| DDT | typing in both directions, upper case, a full line of 64, more than 32 lines |
| Minskytron, Pong | the test word set on the console |
| Reset | the three reset lines and the button during play and during a load |

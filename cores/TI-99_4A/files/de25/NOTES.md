# TI-99/4A on the DE25-Nano

Status: **ported, elaborated and simulated, built (9ee18ac: 19,168 ALMs, setup slack +0.278 ns), starts on a board**: see "Checks that were run".
Figures say where they come from: *traced* (followed by hand in the source), *model* (a small Python model of one state machine), *computed*, *estimate*, *simulated* (a script in `tb/de25`).

Upstream base: `b25e6f4`. Framework: Template_MiSTer `de25-framework` at `dddef12`, copied unchanged (first `152b982`), with `9bb2334` alone on top. The revision is `Ti994a_DE25`.
Missing against the DE10-Nano:
- **TIPI** (the Raspberry Pi interface): the board has no user port. A limit of the board, not of the port ("TIPI").
- **Cassette input**, until the framework reads this board's ADC ("Cassette input").
- What the board or the framework does not offer to any core: analog video, direct video, S/PDIF and ALSA, and the host's `hdmi_audio_96k`, `dvi_mode` and `hdmi_limited` settings (`de25/README.md`, section 10).

## The DE10 text

Four upstream sources changed: `Ti994a.sv`, `rtl/fdc1772/fdc1772.sv`, `rtl/fdc1772/floppy.v`, `rtl/mecmouse.v`. Without `MISTER_DE25` each is upstream's, byte for byte: `tb/de25/ti994a_same.py` shows it
without a simulator. VHDL has no preprocessor, so fourteen VHDL files have a copy in `de25/rtl/*_a5.vhd`; `tb/de25/ti994a_vhdl.py` holds every edit, makes the copies (`--write`) and checks them.

`sys/` is the framework's. Upstream's `Ti994a.sv` has its own port list with a 49-bit `HPS_BUS`, made for its own `sys/`. So this branch does not build for the DE10-Nano as a whole until that list is
the framework's too; the core's text for it is untouched. Upstream's `sys/audio_out.v` is gone, because the framework's `sys.qip` lists `audio_out.sv`.

The DE10 revision is `Ti994a` (`Ti994a.qsf`). It sets no active `VERILOG_MACRO` and lists no SDC of the core, nor does `files.qip`. So there is nothing to carry over.
`ALLOW_POWER_UP_DONT_CARE` is ON there and OFF here, as in every DE25 project.

## Clocks

| Clock | Use | DE10-Nano asks for | Here | Error |
|---|---|---|---|---|
| `clk_sys` | everything, by clock enables; `CLK_VIDEO` | 42.954540 MHz | 42.954545 (50 MHz x 189 / 4 / 55) | +0.13 ppm |
| `clk_sdram` | the `SDRAM_CLK` pin only | `clk_sys` inverted in the fabric | the same, 19400 ps late | +0.13 ppm |

- One fixed IOPLL on BF23's 50 MHz. The trimmable V16 input feeds the HDMI pixel clock only. No cascade, no retuning: PAL and NTSC are line counts in the VDP (313 and 262 lines).
- Every ratio is exact, because all rates are enables: VDP /4 and /8, sound chip /12, floppy controller /2, speech /84, the 9901's timer /917.
- `CLK_50M` also runs the reset counters and the ADC. Its crossings to `clk_sys` are between two clock groups, as on the DE10-Nano.
- Sites: core `IOPLL_X63_Y0_N91`, `pll_audio` `X63_Y0_N0`, `pll_ddr` `X121_Y6_N846`, `pll_pix` `X106_Y53_N346`, the ones another core has fitted with.

## SDRAM

It holds cartridges, GROMs, the system ROMs, the scratchpad and the 1 MB of SAMS memory: 32 MB of the first chip. No DDR is used.
`de25/rtl/sdram_a5.sv` is the SVI-328 port's file, which is the ColecoVision port's with four comments changed. Upstream's `rtl/sdram.sv` differs from theirs in two constants only, and the copy sets both.
T = 23.28 ns, CAS latency 2, single accesses with auto precharge, one at a time. Limits are the slowest figures seen for this family of 1.8 V parts; check them against the exact part's sheet.

| Rule | Here (traced) | Limit used |
|---|---|---|
| ACTIVE to READ or WRITE | 3 T = 69.8 ns | 18 ns |
| READ or WRITE to the next ACTIVE or REFRESH | 5 T = 116 ns or more | write recovery + tRP, 33 ns |
| ACTIVE to REFRESH; to ACTIVE | 8 T = 186 ns; 9 T, or more | 60 ns |
| REFRESH to ACTIVE | 8 T = 186 ns | 80 ns |
| a command to a bank whose precharge is pending | cannot happen: accesses do not overlap | |
| start-up | 282 us, PRECHARGE ALL, 8 refreshes, mode register 0x220, 8 T apart, BA 0 | 200 us, 2 refreshes |
| refresh | one per 328 clocks: 8192 in 62.6 ms | 64 ms |

**What changed against `rtl/sdram.sv`:** the state variable had its initial value inside the always block, which Quartus Prime Pro would apply on every clock, so the controller would never leave its start-up;
one refresh at a time (upstream does two in a row after a pause); a longer start-up; registers at the data pins.

**The CPU's deadline.** The CPU does not look at `ready`. It waits a fixed 31 states, with Turbo on as well (`optSWI`). Edges count from the one at which it registers `rd` and the address:

| Edge | Event | Upstream | Here |
|---|---|---|---|
| 2 | the controller sees `rd` | | |
| 9 | the word is there, normal case | 9 | 9 |
| | the same, worst case (model) | 25 | **18** |
| 35 | the CPU takes it, through the register `ram_di` | 9 to spare | **16 to spare** |

`ti994a_sdram.sh` confirms this table and the CPU's deadline on a strict chip model with this file's own text: 19400 ps, lane gaps 4 to 7, two spreads of board delays (simulated).
A write takes its data when `we` rises and its address at ACTIVE, up to 10 clocks later. The CPU holds both as long as in a read.

**Capture phase.** Data is taken 3 T after READ leaves. Upstream's 180 degrees (11.6 ns) should fail here. Carrying over the window another core measured on this board, the lower edge is at 15.3 to 16.8 ns
and the upper near 21.8 ns (computed). **Start: 19400 ps** (`de25/core_mhz`); sweep 15500 to 21500 on the board.
With three assumed sets of board delays 18000 to 20000 ps passes in all, 11640 ps in none (simulated; `ti994a_sdram.sh sweep`). If the phase is wrong, nothing of the machine works.

## Old memory

The board's SDRAM keeps its contents while cores are loaded and across a reboot. On 2026-12-25 one start on a board after a Mega Drive game showed the plain cyan screen, and the next start the title.

**Cause** (simulated with the whole core and a real `boot0.rom`, the SDRAM filled with that game's file): the title comes up and goes away again about half a second later. The console's scratchpad is in SDRAM at `FD300` to `FD3FF`,
and nobody writes the word at `FD3D6` (`>83D6`) at a start. The console's ROM counts it up by 2 in every frame and blanks the screen when it reaches 0: its screen saver. The game had left `FFC0` there, 32 frames before 0.
This one word decides: `FFC0` in a memory of zeros gives the cyan screen, 0 in the game's data gives the title. An odd value never blanks; an even one does after (65536 - value) / 2 frames, so most old data goes unnoticed.
A key brings the picture back. The count goes on over a reset and a second load, so the second start has 9 minutes again. The file itself arrives whole.
The first cyan screen of that day, after other cores, is taken to be the same; its memory was not recorded.

**Upstream has it too** (its `Ti994a.sv` and `rtl/sdram.sv` simulated the same way: the same picture, gone at the same point). Not run on a DE10-Nano.

**A second way.** What a start reads before anything writes it (simulated): 111 words of the scratchpad, and `104000`, which is `>4000` with no card selected; other such reads are of I/O addresses, their data unused.
At `>4000` the console looks for a card's header byte `AA`. With 8 KB of `AA02` there the title never comes, and a second start would not mend it, because the console does not write there (simulated on upstream's text). `boot0.rom` fills 0 to `FFFF`, `80000` to `8FFFF`, `B0000` to `B9FFF` and `FE000` to `103FFF`, zeros included; without it the cartridge space is old data too.

**Here** `Ti994a.sv` writes zeros to the first 2 MB once, as soon as the SDRAM is ready after the core is loaded: 1,048,576 words, 0.24 s. The machine is in reset, and `ioctl_wait` holds a file that comes earlier.
A reset later leaves the memory alone, as a console does. Cartridges above 512 KB are beyond 2 MB; the machine reads there only after one is loaded. The DE10 text does not change.

**The CPU runs before the first file.** `cpu_reset` in `ep994a.vhd` powers up at 0 and is set only after the first reset has ended, so from power-up to the end of the first file the CPU reads the SDRAM in a loop,
between the file's bytes (Quartus Prime Pro's report has its state machine power up in `do_pc_read`). No byte was lost in 16 simulated runs, but nothing guarantees that, and the file took nearly three times as long.
So the controller takes no read while a file comes in or the clearing runs.

## Downloads

`MISTER_OCRAM_FIO` sends a byte every `GAP` + 2 = 7 clocks, and a write takes 9 to 18. Upstream has no `ioctl_wait`: without one, 13 to 46 % of the bytes would be lost (model).
The wait is `ioctl_download & (clearing | sdram_we | ~sdram_ready)`. Traced: `sdram_we` is up one clock after `ioctl_wr` and `ready` falls one clock later, so there is no hole between the two; the lane allows `GAP` - 3 = 2 clocks.
It also covers the SDRAM's start-up, holds `ioctl_addr` until the controller has taken it, and holds back the end of the file, so the last byte goes to its own address.
The disk DSR's hash and `cart_size` see the bytes as upstream's do (traced). The serial link remains as the fallback: leave the FIO macros out, and keep the wait.

## Floppies and the NVRAM file

Three floppy images and the 4 KB MiniMem file, blocks of 256 bytes, read and written, over the serial link. The floppy controller waits for a sector without a time limit, so the link's speed changes loading times only.
**Needs framework: a lane for written blocks.** It will sit behind the same `sd_*` ports, so nothing in the floppy path has to change.

- **The block address is held** while a request is open (`fdc1772.sv`): upstream's follows the track and sector registers, which the CPU can write meanwhile. Traced: the request goes out in the last idle clock, with its own address.
- **Slot 3 must stay on the serial link**, or get a buffer first. It passes each byte through one SDRAM access without a way to wait. A byte needs up to 17 clocks (0.4 us); one bridge access takes 0.5 to 0.9 us (`docs/DE25.md`),
  and a byte takes several. The file survives 14 clocks between two bytes and not 12 (simulated, `ti994a_sdram.sh link`).

Four faults of upstream's NVRAM path are fixed under the macro, because they affect this board too ("Upstream's" below):

- the save compared blocks of 512 bytes; a byte's address was not held;
- the CPU was cut off from its memory in the middle of an instruction. `ep994a_a5.vhd` has one more port, `paused_o`: the transfer starts when the CPU has stopped between two instructions, or in `IDLE`.
  Upstream's CPU does not answer `hold` in `IDLE`, so with interrupts masked the transfer would never have started; the copy of `tms9900` answers it, as the chip does (traced: `IDLE` uses no memory, and `do_fetch` keeps the hold);
- a floppy block and an NVRAM block that overlapped could hang either side for good. Upstream switches one set of registers between the two. Here both sides always follow the link, each with its own ack (traced: both use the
  strobe only together with their ack). The host serves one block at a time.

What stays as upstream has it: the pause does not stop the disk. A sector that the CPU is reading or writing at that moment loses bytes ("lost data"), and a sector being written can go to the image with wrong bytes in it.
So Load NVRAM and Save NVRAM are not for use during a disk access.

## Block RAM

| RAM | Shape | M20K (estimate) | Form |
|---|---|---|---|
| Speech ROM, loaded by the host | 32K x 8 | 16 | the framework's `spram` (`de25/rtl/ram_a5.vhd`) |
| VRAM | 16K x 8 | 8 | the same |
| Floppy sector buffer | 1K x 8, two ports, one clock | 1 | `fdc1772_dpram` in `de25/rtl/fdc1772_dpram_a5.sv`, the C64 port's file |
| Cassette averager, with `TI994A_TAPE_ADC` | 512 x 12 | 1 | a ring in `Ti994a.sv`; upstream shifts 6,144 registers. The same average (traced) |
| CPU scratchpad inside `tms9900` | 128 x 16 | 0 | never written (`scratch_en` is 0), swept away |

- The framework's `spram` gives an undefined word in the clock of a write, the DE10's the new one. Nobody uses it (traced): the speech ROM is written only while the machine is in reset, and in `vdp18_cpuio` a read and a write of VRAM exclude each other.
- The sector buffer's two ports never work at the same time: the controller touches it only while no block is on its way.

## TIPI

`tipi_en` is tied to 0, the interface's inputs are 0, and `TiPi`, `TiPi CRU Base` and `Select TIPI DSR` are out of the menu. A settings file from a DE10-Nano may have the bit set; it must not reach the machine, because
TIPI at CRU 1100 switches the floppy controller off. The files and the instance stay: `tipi_en` and the `rpi_*` nets are the seam if a connector is ever found. **The owner has to accept this loss.**

## Cassette input

The board's ADC, a TLA2518, is read by the framework's `sys/ltc2308.sv` since `dddef12` (docs/DE25-ADC.md has the header and the wiring). `TI994A_TAPE_ADC` in `Ti994a_DE25.qsf` turns upstream's path on, and `de25/files_de25.qip`
lists the file. `dout` is in millivolts as on the DE10-Nano, up to 3399, so upstream's "40 above the average" keeps its meaning. Upstream has no menu row for the input. The start-up of this ADC takes 12.5 ms.
`ltc2308` is the only driver of `ADC_BUS`. Never run on a board: step 12 of the board test plan.

## The VHDL copies

| File | Edit | Why |
|---|---|---|
| `ep994a`, `vdp18_core`, `sn76489_top`, `_tone`, `_noise` | `entity work.X` for `work.X` (20) | Quartus Prime Pro is stricter; not shown that it refuses the short form |
| `ep994a`, `tispeechsyn`, `tms5220` | `entity work.X` for a name known only from a `use` clause (4) | the same |
| `ep994a`, `tispeechsyn`, `tms5220` | expressions in port maps have named signals; `is_pal_g` is a bit, not a boolean | safer at the language boundary; no change in logic |
| `ep994a` | `cpu_ram_d_o` and `cart_mask` are no latches | the CPU's data changes only when a write starts, so the plain wire carries the same words (traced); `cart_mask` for "no banks" is 0: the one 8 KB bank mirrors. **Different on purpose from the DE10-Nano**, see below |
| `ep994a` | `cru_read_bit <= null` is `'1'` | not legal VHDL for this signal. It is an unconnected bit of the Myarc controller; 1 is the value every other unconnected bit has. **What Quartus 17 made of it is not known** |
| `ep994a` | the keyboard row is computed in 3 bits | rows 5 to 7 come from a negative integer, which must wrap |
| `ep994a` | constants as wide as what they are compared with; plain `else` where the last condition is the opposite of the first | no change in logic |
| `ep994a` | one port more, `paused_o` | "Floppies and the NVRAM file" |
| `tms9900` | the state machine's reset is taken by the clock | it loaded `hold`, a signal, asynchronously. This device has no such register |
| `tms9900` | `IDLE` answers `hold` | "Floppies and the NVRAM file" |
| `tms9900` | the multiplier's component has its `done` port | the Verilog has it |
| `tms5220`, `plc10_speech_synthetizer` | the synthesiser runs on `clk_i` with an enable, one clock in 84 | `Clk512kHz` was a register used as a clock, without a constraint |
| `tms5220` | `LastAdr` is loaded by the clock; the FIFO's index has 4 bits; no slices of function results | an asynchronous load of a signal; an index out of range that had to wrap |
| `tms5220`, `tms6100` | a comparison for `or_reduce` | no core has yet used `std_logic_misc` with Pro |
| `cv_por`, `vdp18_ctrl`, `sn76489_clock_div`, `ep994a` | `pragma translate_off` regions gone | nothing depends on how Pro reads the pragma |
| `vdp18_hor_vert` | the line counter is loaded by the clock during reset | PAL or NTSC decides its first value at run time |

- *`cart_mask`.* It matters for Paged378 and Paged379 only. After an 8 KB file from "ROM only" (index 2) upstream's latch always holds x"00F" (traced: `cart_size` passes through 0 at the start of the download, which gives 8),
  so a bank write selects one of 16 banks, 15 of which are not in the file. For an M99 file with one ROM block it holds whatever came before, x"FFF" after power-up. A real one-bank cartridge mirrors, as here.
- *Resets.* `cpu_reset` and `real_reset` are registers on the same clock, so only the first clock of a reset differs, and the release does not (traced).
- *`holda` in a reset.* It is `hold` in both texts; upstream's follows it at once, the copy's at the next clock (simulated). Nothing uses it then.
- *Speech.* The enable is up in the clock in which `Clk512kHz` would rise. The synthesiser's inputs move many clocks before or after that. If a reset ends in the very clock after the synthesiser moved to its next ROM bit, one extra bit is clocked: harmless.

`rtl/spram.vhd`, `fpga/src/scratchpad.vhd`, `rtl/sdram.sv` and `rtl/pll*` are replaced. `rtl/dpram16_8.vhd`, `rtl/sprom.v` and `fpga/src/tms9919.vhd` are in upstream's `files.qip`, but nothing uses them; they are left out.

## Other edits

- 133 names in the four sources were used before their declaration, some constants among them. Pro makes such a name an undriven 1-bit net without an error. They are declared at the top; `de25/tools/fwdref_scan.py` finds none left.
  By hand: the names that reach `sdram` and `video_freak` through `.*` are all ports of `emu`.
- 25 nets that always blocks assign are variables. `sd_lba`, `sd_rd`, `sd_wr` and `sd_buff_din` had their slots 0 to 2 from the console and slot 3 from an always block: slot 3 comes from registers of its own (`nv_*`).
- `Ti994a.sv` drives VHDL ports of the exact width at five places where upstream does not: `cart_type_i`, `cart_8k_banks`, `tape_audio_en`, `img_wp`, and `wren` of the speech ROM. What Pro does with a wrong width there is not known,
  so `ti994a_lint.sh` fails on one.
- Six variables were set with both `=` and `<=` (`mecmouse.v`, `floppy.v`). All use `<=`; nothing in the same block reads them later (traced).
- Resets: `reset` and `download_reset` mix terms of two clocks and clear registers asynchronously. They pass two flip-flops on `clk_sys`. The PLL's `locked` passes two on `CLK_50M`.
- `video_mixer`'s input `HDMI_FREEZE` is tied to 0; upstream leaves it open.
- `CONF_STR` field 1 carries `SYS_LW_CAPS`.

## Links and macros

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, its link, picture and sound, `vsync_adjust=2` |
| `MISTER_LW_PAD` | the two joysticks |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `MISTER_OCRAM_FIO_GAP=5` | the menu, and all ROM downloads |
| `TI994A_TAPE_ADC` | the cassette input from the ADC |

Keyboard, its lights, mouse, disks, the NVRAM file and the cartridge type set from an M99 file use the serial link. Not used: `MISTER_LW_EVT` (no host serves it), `MISTER_FB`, `MISTER_DE25_DDRAM2*` (no DDR), `MISTER_DE25_UP`.
`Ti994a_DE25.sdc`: false paths into the two synchronisers of `locked`, and a multicycle (setup 8, hold 7) inside the speech synthesiser, whose registers load once in 84 clocks.

## Size, estimated

No fit report or published figure of the DE10-Nano build was found. The shell is 11,700 to 13,200 ALMs; the CPU, VDP, sound, speech, the floppy controller with four drive models and the video helpers add 5,000 to 9,000.

| | Estimate | Of |
|---|---|---|
| ALMs | 17,000 to 22,000 | 46,800: 36 to 47 % |
| M20K | 80 to 95 | 358: 22 to 27 % |
| DSP | 38 to 48 | 188 |

**A first fit below about 14,000 ALMs means logic was swept away**, not good luck. Timing should be easy at 23.3 ns.
The paths to read first: the CPU's ALU to its state, the floppy controller's 12-by-8-bit divider, and that the multicycle covers the speech arithmetic.

## The framework audit's points

From the audit of 2026-12-24, against `152b982`; `dddef12` has the framework's fixes. Nothing is patched here. `hps_io`'s input `save_idle` (new in `dddef12`) stays open: it reads 0, "not known" to the host (docs/DE25.md).

| Item | This core |
|---|---|
| C22: ADC | "Cassette input" above |
| C15: LBA, count and direction must hold from request to ack | met, see "Floppies and the NVRAM file" |
| C1, C2, C3, C6, C17, C18, C19: `build.sh` can end well on a bad build | applies: read the timing, SDC and IP messages by hand (below) |
| C5: nobody checks the SDRAM pins' I/O registers | applies: a step of its own after the first fit (below) |
| C8: `vsync_adjust=2` | PAL is 50.16 Hz, about 3,200 ppm above a 50 Hz mode and outside the trim's 2,000 ppm: it never locks there. NTSC (59.92 Hz) is inside |
| C10, C11, C23, C26, C27, C31: refused modes, HDMI settings, LEDs inverted, link and PLL recovery | common to all cores |
| C4: macros and SDC of the DE10 project | checked: there are none |
| C7, C14, C21; C9; C12, C29, C30; C13, C25, C28, C32; C20; C24 | not touched: no such module, below 60 Hz, no sector or mount slot, no DDR, no clock of its own, no serial port |

## Risks

1. The SDRAM phase. Only a board can settle it; the window should be several ns wide.
2. Quartus Prime Pro reading something its own way, without an error. In the first synthesis report look for undriven or implicit nets (accept no 16788, 16746 or 16749 in a core file), latches, and in the
   power-up report `state` of `sdram`, `por_cnt_q`, `RomAdrIn` and `GPA` of the synthesiser.
3. The mixed-language edges: `ep994a` (VHDL) holds `fdc1772`, `tipi_top` and `multiplier` (Verilog) as components, and `Ti994a.sv` holds `ep994a` and `spram` (VHDL). See in the report that all are there with their ports connected.
4. `sdram_a5.sv` has never been in a built core. The ColecoVision and SVI-328 ports share it: run their benches too.
5. The floppy controller, the mouse and the keyboard have been elaborated and their declarations compared with upstream's, not simulated.
6. `cru_read_bit` with the Myarc controller, and the two latches: where this build could differ from what the DE10-Nano's happens to do.
7. The system ROMs are not free, and the machine shows nothing without `994aROM.BIN` and `994AGROM.BIN`.

## The checks, and what is owed

GHDL, Verilator, yosys with slang and Icarus must be on PATH; the SDRAM bench can use a container for Icarus instead (`DE25_TB_IMAGE`).

```
tb/de25/ti994a_same.py; tb/de25/ti994a_vhdl.py      # the DE10 text is upstream's; the VHDL copies are the originals with their edits
tb/de25/ti994a_decl.py [show|faults]                # the moved declarations keep width, sign, depth and start value
sh tb/de25/ti994a_ghdl.sh                           # the VHDL list, elaborated; no latch
sh tb/de25/ti994a_lint.sh [all|faults|adc]          # de25_top with this core and its macros; what passes is named in ti994a_lint.allow
sh tb/de25/ti994a_units.sh                          # four units beside upstream's text (17 minutes)
sh tb/de25/ti994a_sdram.sh [runs|controls|faults|link|sweep]   # controller and Ti994a.sv's memory parts on a strict chip (2 minutes)
sh tb/de25/ti994a_start.sh [boot FILE]              # the whole core started on old data; with a boot0.rom up to the title screen
```

Owed:
- What Quartus 17 makes of `cru_read_bit <= null` (a test entity of a few lines in that version).
- The framework's own benches (`tb/de25/all.sh`) belong to the Template's tree and cannot pass here: `top.sh` does not compile with this core's files, `de10_same.sh` needs the Template's history,
  and an hour was not enough for `run.sh`. The framework's files are those of `dddef12` with `9bb2334`.
- The build with `de25/tools/build.sh`, and `port-check.py --post`.

## After the first fit, before any board run

1. **The SDRAM pins' I/O registers**, before the phase sweep: in the fit report's pin tables all 16 `SDRAM_DQ` rows must show an input, an output and an output enable register, and every driven address, bank, mask and
   command pin an output register. `SDRAM_CLK`, `SDRAM_CKE` and `SDRAM_nCS` have none by design. Without them the phase changes from build to build.
2. Timing met in the final `sta.rpt`, no unconstrained clock, and no critical warning from an SDC file (`Ti994a_DE25.sdc` has three of its own, for names it does not find). Do not trust the script's exit code alone.
3. The core PLL's frequency and phase as asked for: 42.954545 MHz, 19400 ps.
4. The points under "Risks" 2 and 3, and the size by entity.

## Checks that were run

All ran on 2026-12-25 with the framework at `dddef12` and the ADC on. After the clearing and `9bb2334` all ran again except `ti994a_units.sh`, whose sources did not change.

| Check | Result |
|---|---|
| `ti994a_same.py`, `ti994a_vhdl.py` | passed: the four changed sources without the macro are `b25e6f4`'s; 14 copies |
| `ti994a_decl.py` | passed: 424 names, 28 differ on purpose, each with its reason; 4 planted faults found |
| `ti994a_ghdl.sh` | passed: 29 files, no latch in `ep994a` |
| `ti994a_lint.sh` | passed: no error, and no implicit, undriven, doubly driven or cut net, latch or loop in the core beyond `ti994a_lint.allow`; 12 planted faults found, each by its own message |
| `ti994a_units.sh` | passed: the averager over 6000 samples; `vdp18_hor_vert` over 12 million clocks; `tms9900` over 3 million clocks of random code with 143 resets; the speech unit, 2190 samples of three models. 7 planted faults found |
| `ti994a_sdram.sh` | passed: 8 runs of 11,000 reads each, NVRAM both ways with floppy blocks in between; 6 edits of `Ti994a.sv` shown to be needed; 11 planted faults found |
| `ti994a_start.sh` | passed: 10 starts on old data at gaps 4 to 7: the file is whole, zeros below 2 MB, nothing changed above; 3 planted faults found, the text without the clearing among them |
| `ti994a_start.sh boot` | passed with a real `boot0.rom`: the same title screen on memory full of `0000`, `FFC0`, `AA02` and random words; without the clearing `FFC0` ends in the plain screen |
| `ti994a_sdram.sh link`, `sweep` | figures under "SDRAM" and "Floppies" |
| `port-check.py --pre Ti994a_DE25` | passed, 0 findings; also with the newer script that reads `de25/de10_revision` |
| `lint-a5.sh --strict` | passed, 30 listed, with Altera's baseline in place |
| `tb/de25/static.sh` | passed: 17919 checks, the HPS pins among them |
| `de25/tools/fwdref_scan.py` over the core's Verilog, with and without `TI994A_TAPE_ADC` | none (133 before the port). Four in three framework files: `gamma_corr`, `hq2x`, `scandoubler` |
| framework files against `dddef12` | the same |

The speech comparison lets the synthesiser's filter wrap at 10 and 19 bits in both texts, as hardware does; a simulator would stop there.
An SDRAM address taken one clock early would do no harm: it is on the port a clock before it is needed. Two clocks early is one of the planted faults.

## Board test plan

The tester supplies the ROMs, cartridges and disks.

0. After a Mega Drive game with 2 MB (Landstalker) load the menu, then this core: the title must stand for more than a minute. Load a core with other data in between and repeat.
1. The SDRAM phase, first (after the I/O register check above): a RAM tester around this controller, 15500 to 21500 ps; then the middle of the window into `de25/core_mhz`.
2. System ROM and GROM, the title screen, TI BASIC. Every key, above all those of rows 5 to 7; Alpha Lock and its light.
3. Cartridges: a plain one with GROM, Paged378, Paged379, one above 512 KB, MBX; an 8 KB file as Paged378 and as Paged379, whose bank writes must change nothing; an M99 file, which must set the cartridge type. `boot.rom` and `boot1.rom` at start.
4. Parsec with speech, 5200 and 5220; speech from Extended BASIC.
5. MiniMem: load a file of random bytes, save it to another, compare all 4096 bytes. Several times, also while a program runs, and in a program that sits in `IDLE` after `LIMI 0`: the transfer must run and end.
   On copies of the disks: also while a Myarc sector read is under way. The program may see a disk error; the disk and a second transfer must work afterwards.
6. A SAMS test program over the whole 1 MB.
7. TI floppy controller, single density; Myarc, double density and 80 tracks. Read, write and format, on copies; two drives in turn; Turbo speed.
8. P-Code.
9. PAL and NTSC, all scandoubler settings, vertical crop, `vsync_adjust=2` in NTSC.
10. Turbo; both joysticks and their swap; the three mouse modes.
11. Reset & Detach; then a settings file from a DE10-Nano with TIPI on at CRU 1100: the floppies must still work.
12. `OLD CS1` from a cassette player.

## Framework requests

- A lane for written blocks of 256 bytes.
- The ADC work's list of cores should say for this one: set `TI994A_TAPE_ADC` and list `sys/ltc2308.sv`.
- `sys/scandoubler.v` leaves `hq2x`'s input `mono` open; it is read only with `HALF_DEPTH`, which is 0 here.
- `lint-a5.sh` rule (1) does not see an initial value inside an always block when the variable has a typedef'd type (`state_t state = STATE_STARTUP;` in `rtl/sdram.sv`).
- `sys/gamma_corr.sv`, `sys/hq2x.sv` and `sys/scandoubler.v` use registers above their declaration. They have built like that in other cores; the build's own list of allowed names does not hold them.
- `sdram_a5.sv` and `fdc1772_dpram_a5.sv` are now in several cores: they could live in one place.

## Upstream's, for the record

Not reported anywhere. Read in the source, not run. All are handled under `MISTER_DE25` or in the copies.

- **NVRAM save** (`Ti994a.sv:757`): the counter is compared with `nv_buff_addr+(sd_lba[3]*512)`, but the blocks are 256 bytes (`BLKSZ(1)`). After the first block it never matches again, so bytes 256 to 4095 of the file are all the same byte.
  Writing 256 for 512 is not enough: the 9-bit `nv_buff_addr` stands at 256 at the end of a block and would match one byte too early. Here the address is `{sd_lba[3][3:0], nv_buff_addr[7:0]}`, as in the load.
- **NVRAM load:** the controller takes the address at ACTIVE, but `sd_buff_addr` moves on two clocks after the strobe. If a refresh is under way, the byte goes to the next address and its own keeps the old value. It can hit the first byte after a pause, so mostly the first of a block.
- **NVRAM load and save** take the SDRAM away from the CPU at once, while the CPU stops only at its next instruction. The instruction under way reads stale words and loses its writes.
- **NVRAM and floppy together:** `sd_data_path` gives `fd_*` or `nv_*` the link and freezes the other. If the switch falls into an open block, that side's ack stays high, its machine never leaves `SD_READ` or `SD_WRITE` (no reset reaches it),
  and the floppy or the NVRAM transfer, with the CPU's pause, hangs until the core is loaded again. During a floppy write the rest of the block is one byte repeated.
- `tms9900.vhd`: `IDLE` does not answer `hold`.
- `fdc1772.sv`: `sd_lba` can move while a request is open.
- `cart_mask` and `cpu_ram_d_o` are latches ("The VHDL copies" says what `cart_mask` holds); `cru_read_bit <= null`; `Clk512kHz` is a register used as a clock, without a constraint.
- No `ioctl_wait`: downloads rely on the host being slow.
- The start depends on what the SDRAM held ("Old memory" above): a plain cyan screen when `>83D6` happens to be near its end.
- `ep994a.vhd`: `cpu_reset` has no value until the first reset ends, so the CPU runs before and during the first file.
- The erase of "Reset & Detach" begins at address 1, so byte 0 stays (read in the source).
- `rtl/sdram.sv`: `SDRAM_CLK` is `~clk_sys` through the fabric, not a DDR output register.

# Arcadia 2001 on the DE25-Nano: port notes

**Status, 2026-12-29: built with Quartus Prime Pro 26.3, timing met, and run on a DE25-Nano (starts, sound, controls).** Size: 14,274 / 46,800 ( 31 % ) ALMs, 57 / 358 ( 16 % )
M20K blocks. The framework is Template_MiSTer 424dffe. The sticks are the pad's right stick. In Alien Invaders the launcher drifts to the right; the original core has the same known fault.
Everything below was written before the first build. Where it says "not built", "not run on a board" or "152b982", it describes that time.

Before the first build, 2026-12-24: Status: **ported, elaborated and simulated; not built, not run on a board.** No Quartus run of any kind has been made on this
branch. Every size figure is an estimate.

Base: upstream `b18a02f`. Framework: Template_MiSTer `de25-framework` at `152b982`, copied unchanged in one commit.
Project: `arcadia_DE25`. Marks: READ (in the source), CALCULATED, INFERRED, EST.

The core is small: one clock, no SDRAM, no DDR, no saves. Nothing of it is dropped, and no menu option is hidden: none
needs hardware this board lacks. Analog video, which this board does not have, is the only output that is missing.

## Clock

| Clock | Use | DE10 setting | Here | Error | Counters |
|---|---|---|---|---|---|
| `clksys` | everything: CPU, video, sound, `hps_io`, `CLK_VIDEO` | 35.454539 MHz | 35.454545 MHz | +0.18 ppm | 50 x 39 / 1 / 55, VCO 1950 MHz |
| `clksys_ntsc` | nothing | 28.636359 MHz | not made | | |

- `de25/core_mhz` holds the line. The reference is the board's 50 MHz at BF23, never the trimmable V16. One PLL, no cascade, no
  reconfiguration, no region switch (`ntsc_pal` is tied to 1, and `sgs2637.vhd` overrides both of its tables with one raster).
- The rates that follow are the DE10's: pixel 4.4318 MHz, 228 x 313 dots, 19.438 kHz, **62.10 Hz**, CPU 1.10795 MHz (CALCULATED).
- **62.10 Hz and HDMI.** With `vsync_adjust=0` the output runs at its own rate, as on the DE10. With `vsync_adjust` 1 or 2, the standard
  1080p raster (2200 x 1125) would need 153.7 MHz. The framework's pixel PLL stops at 148.5 MHz and refuses the request: the old pixel
  clock stays. The frame's timing words are applied all the same (audit C10, `sys/de25/sys_top_de25.sv:967-980`, READ). If they are the ones
  already in use, the picture goes on at the old rate; if the same frame also changes the raster (another mode for this frame rate, or
  `vscale_mode` 4 and up), the new timing runs on the old clock and **the screen can go dark**. 720p needs 76.9 MHz and fits, and so does a 1080p mode with reduced blanking (2080 x 1111: 143.5 MHz) (CALCULATED).

## Memory plan

| RAM | Shape | Form here | M20K (EST) |
|---|---|---|---|
| Cartridge | 16K x 8, a CPU port and a download port | the framework's `dpram` | 8 |
| RAM of the video chip | 1K x 8, a CPU port and a picture port | the framework's `dpram` | 1 |
| Character ROM | 512 x 8 constant, registered read | upstream's text | 1, or logic |
| Return stack | 8 x 15 | upstream's text | 0 |

- `dpram` (`de25/rtl/ram_a5.*`) is the form the NES port was released with, so its mapping to M20K is known. Upstream's own text is a shared
  variable for one RAM, and for the other a write inside a process with an asynchronous reset; if either went to registers it would
  cost thousands of ALMs.
- The two write ports of the cartridge RAM stay two, so nothing about a CPU write during a download changes.
- **What a port reads in the clock of its own write** is the new byte here and the old one in upstream's text. The CPU cannot
  tell. A write is made in one clock; the CPU takes its next byte at the next `ack`, 32 clocks later, and the RAM reads the held
  address again on every clock between (`arcadia_core.vhd:405`, `sgs2650.vhd:218`, READ). `tb/de25/arcadia_core.sh` has the two answers
  on its two sides and finds no difference.
- **What the picture port reads when the CPU writes the same byte in the same clock** is open on both boards (`no_rw_check` upstream too).
- Both RAMs start at zero on both boards, and a reset clears neither.
- **SDRAM and DDR are not used.** The SDRAM pins are driven idle with `SDRAM_CKE` low, so both chips ignore every command. There is no
  SDRAM timing, phase or refresh question, and no DDR latency question.

## Host links and macros

| Macro | Reason |
|---|---|
| `MISTER_DE25`, `MISTER_LW` | the board and its link; required |
| `MISTER_LW_PAD` | pads and sticks over the bridge. The core reads the **right** sticks, which this tier carries (`sys/hps_io.sv:1163`) |
| `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | picture, sound, the scaler's DDR; `vsync_adjust=2` |
| `MISTER_OCRAM`, `MISTER_OCRAM_OSD` | the mailbox; the OSD's rows |
| `MISTER_OCRAM_FIO`, `_GAP=5` | the cartridge file. The core takes a byte on any clock and never raises `ioctl_wait`; 5 is the NES port's value |

Not set: `MISTER_LW_EVT` (no host uses it), `MISTER_LW_OSD` (the host refuses it here), the sector and mount slots (nothing to mount or
save), `MISTER_DE25_DDRAM2` and `MISTER_FB` (no DDR client).

**From the DE10 project.** The DE10 revision is `arcadia` (`arcadia.qsf`; `arcadia_Q13.qsf` is the old Quartus 13 one). It sets no active
macro and no `VHDL_INPUT_VERSION`, so there is none to carry over, and it lists no SDC of the core. `arcadia.sdc` is in the repository but in no
project file; it holds `derive_pll_clocks` and `derive_clock_uncertainty` only. The core makes no clock of its own: all rates are enables.

The keyboard (`ps2_key`) and the status word stay on the serial link. The core loads any menu index as a cartridge, as on the DE10.

## What changed in the text

### `arcadia.sv`, all under `MISTER_DE25`

1. The port list is `sys/emu_ports.vh`; upstream's own list lacks this framework's ports and has a 46-bit `HPS_BUS`.
2. `status`, `clksys` and `reset` are declared above their first use. Quartus Prime Pro can make an undriven net of a name used
   earlier, and without `clksys` the core has no clock.
3. One-output `pll`; SDRAM idle; SD pins driven; `LED_USER` 0 (no driver upstream); the second set of `VGA_SL`, `VGA_F1` and `VGA_SCALER`
   assignments out; `ioctl_dout` 8 bits wide; `ioctl_index` and `ioctl_addr` cut to the VHDL ports' widths.
4. The LW window in field 1 of `CONF_STR`.

`tb/de25/arcadia_de10_same.sh` shows that the DE10 text is upstream's, token for token.

### VHDL copies

VHDL has no preprocessor, so three files have a copy in `de25/rtl/`, listed in the originals' place. `tb/de25/arcadia_copies.sh`
compares each with upstream's file; the recorded differences are in `tb/de25/arcadia_copies/`.

| Copy | Change | Why |
|---|---|---|
| `arcadia_core_a5.vhd` | the lines `vga_de<=vga_dei ...` and `vga_argb<=vga_argb ...` are out | second drivers, below |
| | `keypanel`: `"00000" &` on both sides of the `OR` | 8 bits `OR` 3 bits is Error 13825. Quartus 17 extends the short side with zeros (measured on another core's `or`) |
| | cartridge RAM as `dpram` | above |
| | `ivec` tied to 0; ten signals nothing uses are out | a net without a driver can stop the build (Warning 16788). `int` is 0, so `ivec` is never read |
| `sgs2637_a5.vhd` | video RAM as `dpram` | above |
| | three picture addresses by `to_signed` in place of `to_unsigned`; `xxx_ad`, without a load, is out | negative integers, below |
| `sgs2650_a5.vhd` | none in the logic | |
| all three | the trace processes, their files and strings are out | text for simulators, two `FILE` lines of it outside upstream's `synthesis_off` |

**The second drivers.** Upstream drives `vga_de` from the video chip and also from a register of `vga_dei`, which nothing drives. It drives
`vga_argb` from the video chip and also from a register that only holds itself. Neither second driver carries information, and the
DE10 image shows a picture, so Quartus 17 must be using the video chip's (INFERRED, no Quartus 17 report was read). Do not "repair" this by
sending the chip's DE through the register: that moves DE one clock past `ce_pixel`, and the picture by one dot.

**Negative integers.** Left of the text window and above it, the picture's RAM address is computed from a negative integer. Quartus Prime Pro drops the
sign bit of an integer given to `to_unsigned`; both tools treat `to_signed` alike. It matters even outside the window: in colour mode 1
(`r_cm`) bit 7 of the byte read there selects the background colour (`sgs2637.vhd`, `WHEN 3`). `to_signed(..., 10)` gives the ten bits that
Quartus 17 builds. The other `to_unsigned` sites are never negative where their value is used (READ).

Swept and clean: every VHDL `case` is complete; no other unequal widths; no `std_logic` generic set from Verilog; no Cyclone V
primitive but the PLL; no `.mif` or `.hex`; no initial value inside an `always` block; no latch or combinational loop seen.

## The DE10 build of this branch

The framework's `sys/sys_top.v` connects the `LFB_*` ports, which upstream's `arcadia.sv` does not have yet. The rule here is that the DE10
text of `arcadia.sv` stays upstream's, so elaborating `arcadia.qsf` here is an error: **build DE10 images from upstream's own tree, not from this branch.** Using
`sys/emu_ports.vh` for both boards would lift this; that is the usual edit when a core updates `sys/`.

## Size (EST, no fit report exists)

| | Core | Whole image | Device |
|---|---|---|---|
| ALMs | 1,500 to 3,000 | 13,200 to 16,200 | 46,800 |
| M20K | about 11 | about 65 | 358 |
| DSP | 0 | 29 to 35 | 188 |

The framework's share is 11,700 to 13,200 ALMs in the released images. Read the first fit against this. Thousands of ALMs more: a RAM went into registers. About the framework alone: the core was swept.

## Checks

| Check | Result |
|---|---|
| `tb/de25/arcadia_de10_same.sh` | passed, 26 checks |
| `tb/de25/arcadia_copies.sh` | passed |
| `de25/tools/lint-a5.sh --strict` | passed on a scratch copy with the vendor baseline in place; without the baseline it reports only its absence |
| `tb/de25/static.sh` | passed, 10,712 checks |
| `python3 -I de25/tools/port-check.py --pre arcadia_DE25` | **fails**, 1 finding, see the next section; on a scratch copy with the corrected tool (Template branch `de25-fix-tools`) it passes with 0 |
| `tb/de25/arcadia_vhdl.sh tb/out/de25/vhdl` | passed: the VHDL list is legal VHDL-93, and every net has one driver |
| `tb/de25/arcadia_top.sh` | passed: `de25_top` elaborates with this core's macros and file list; slang and yosys find no late, undriven or doubly driven net in `emu`, VHDL included |
| `tb/de25/arcadia_top.sh F` | passed: 10 planted faults, each found |
| `tb/de25/arcadia_core.sh` (4 minutes) | passed: 12 cartridges, 5.3 million clocks of picture, 55,346 colour changes, 876 sound changes, 0 differences |
| `tb/de25/arcadia_core.sh F` (3 minutes) | passed: 8 planted faults, each found, and the unfaulted text passes at that length |
| Quartus, a board | not run |

The simulator scripts need GHDL, and `arcadia_top.sh` also Verilator 5 and yosys with slang, on the PATH. No fault of the port was found; the scripts themselves needed these corrections:

- GHDL's netlist has a port named `int`, a word of SystemVerilog: it is now read as Verilog-2005 (`.v05`).
- `arcadia_vhdl.sh` hid GHDL's warnings when it succeeded. An undriven net or one with two drivers is now a failure.
- `arcadia_top.sh` only listed nets that are cut or widened. They now fail; the allowances name `ar` and `status` of `arcadia.sv`, and the inputs of
  `hps_io` that belong to features this core has not.
- Verilator reports neither a name used above its declaration nor a net that two `assign`s drive. slang and yosys now read `emu` a second
  time; the allowances are names of the framework's `sys/hps_io.sv` and the loop variable of `ram_a5.sv`.
- `arcadia_core_tb.vhd` compared too little: its cartridges were random bytes, which made no sound, and it reset the console every
  40,000 clocks. Two of three cartridges are now programs that write the video chip and show on the screen what they read.

### `build.sh` stops at once: `port-check.py` and `files.qip`

`port-check.py --pre` reads the DE10's `files.qip`. This core's `files.qip` includes `sys/sys.qip`, whose first line picks a PLL file by the Quartus
version, in a form the reader refuses. `build.sh` stops on the failure. Nothing in the port is wrong, and the DE25 build does not use that
file. The corrected tool reads it, and wants the DE10 revision's name in `de25/de10_revision`, which is there. Until the framework skips `sys/` there, build in a **separate clone** and take the line out there. Do not commit it, and do not do it
in the working clone: `arcadia_de10_same.sh` rightly fails while `files.qip` differs.

```sh
git clone . ../Arcadia-build && cd ../Arcadia-build
sed -i '/sys\/sys\.qip/d' files.qip
python3 -I de25/tools/port-check.py --pre arcadia_DE25     # must say 0 findings
```

## What is still open before the first build

Only the framework's corrected `port-check.py` (above).

What a PASS of `arcadia_core.sh` does not prove. The script edits upstream's side first, because a simulator cannot run it as it is: the second drivers of
`vga_de` and `vga_argb` are removed, the unequal `OR` is widened with zeros, and a negative integer is wrapped as `to_signed` does. That Quartus 17 builds
those three the same way rests on the reasoning above. The noise register starts at 1 on **both** sides, so that the bench exercises the noise path; it
starts at 0 in the build. Only a Quartus 17 netlist, or a board beside a DE10-Nano, can confirm these.

There is no SDRAM controller in this core, so there is no SDRAM bench. After the first synthesis, read in this order:

1. `<rev>.fwdref.txt`: no 16788 line for this core;
2. the RAM summary: 8 M20K for the cartridge;
3. messages about several drivers;
4. the ALM count against "Size".

## Risks

1. **The second drivers** (above): that Quartus 17 uses the video chip's is inferred. Sign: a picture one dot off, or none.
2. **Simulation text in the packages.** `base_pack.vhd` is upstream's: it has two procedures with a `wait` that nothing calls now, and
   `--pragma synthesis_off` regions, a spelling `sys/ascal.vhd` uses in released images. If Quartus Prime Pro refuses it, make a fourth copy.
3. **`vsync_adjust` 1 or 2 with standard 1080p** is refused at 62.10 Hz, and until C10 is fixed the screen can go dark ("Clock").
4. **Many games have faults on the DE10 too** (README, "Known Issues"). Judge this build against a DE10-Nano, not against the console.

## Framework requests

1. (Corrected on the Template's branch `de25-fix-tools`, not merged here.) `port-check.py`: skip `sys/` entries, or the version-dependent line, when it reads the DE10's `files.qip`. Other cores whose `files.qip`
   includes `sys/sys.qip` meet the same stop.
2. A picture above 60 Hz at 1080p (audit C9): this core needs 153.7 MHz at the standard raster, against the limit of 148.5 MHz, so the host has to
   shorten the blanking. `vsync_adjust=2` also waits for the low-lag fix (C8).
3. A refused mode must not change the timing (audit C10). This core meets the refusal at its own frame rate ("Clock").

Faults that touch every core with a picture, this one too: the HDMI chip ignores HDR, brightness, contrast, saturation, hue, sync polarity and
similar settings, and 2560x1440 has no valid picture (C11); the eight LEDs are inverted (C23).

Not touched: `arcade_video`, `video_cleaner`, `screen_rotate`, `sd_card`, the DDR clients, the sector slots, the ADC and the UART faults
(C7, C13, C14, C15, C21, C22, C24, C25). The core uses none of them. It makes no clock of its own (C3, C20).
The build tool's faults (C1, C2, C17, C18) apply to any build: read the timing and critical warnings by hand.

## Upstream bugs (nobody was contacted)

1. **The noise register has no start value. Owner's decision.** `sgs2637.vhd:242`: a 32-bit XOR feedback register (`:758`) without a value or a
   reset. At 0 it stays 0, and `r_rng` adds nothing to the sound (`:767`).
   - **Here: as upstream's text, so it is 0 and there is no noise.** A port must build what Quartus 17 builds, not what the console does.
   - The DE10 image is very probably silent too (INFERRED): in the PSX core's Quartus 17.0.2 netlist, with the same power-up setting as `arcadia.qsf:32`,
     all 42,664 registers power up low. This core's DE10 image has not been measured.
   - To settle it: board test 8, or a Quartus 17 build of upstream's tree and `grep -i lfsr output_files/arcadia.map.rpt` (a register stuck at 0 is
     listed as removed). If the DE10 does make noise, this build is wrong until the register is seeded.
   - To have noise, as an improvement on the DE10 or because the DE10 has it: `SIGNAL lfsr : uv32 := x"00000001";` in the copy (commit `3facee8`, reverted since),
     then `tb/de25/arcadia_copies.sh --record`.
   - Synthesis will report the 32 `lfsr` bits as stuck and remove them. That is expected.
2. **CPU writes damage the cartridge RAM. Owner's decision; left as on the DE10.** `arcadia_core.vhd:481` writes every CPU write into it; the address
   test is commented out, and `mio` is not looked at (it goes to a signal nothing reads, `:420`).
   - *Screen writes.* `ad_rom` (`:407`) puts CPU 1800-1AFF and 2800-2AFF in the same cells, so a write to the video chip's RAM or registers overwrites file
     offsets 1800-1AFF of an 8 KB cartridge. This may explain several "Known Issues" of the README (INFERRED).
   - *I/O writes.* `WRTC` and `WRTD` put address 0 on the bus with `wr` up and `mio` down (`sgs2650.vhd:243-248`), and `WRTE` puts its operand there
     (`:285-290`). They overwrite cell 0, or one of cells 00-FF, in a cartridge of any size.
   - Candidate fix in the copy, for both: `wcart<=wr AND req AND ack AND mio AND NOT sel_uvi;`. `NOT sel_uvi` alone leaves the I/O writes in. The keypad's
     range 1900-197F is not in `sel_uvi`; a game that writes there would need that range excluded too. No read at 1800-1AFF
     returns those cells (`:372-377`), only one at 2800-2AFF does. Not simulated.
3. `files.qip` names `rtl/base/ovo.vhd` and `jtag.cdf`, which are not in the repository.
4. The double drivers and the unequal `OR` above.

## Board test plan

Each step beside a DE10-Nano with upstream's image where that is possible.

1. The menu opens, the core's name and options are there; load a 4 KB game (Cat Trax, for example; file sizes were not checked): picture, colours, sound.
2. The left and right edge of the picture, dot by dot, against the DE10 (risk 1). HDMI at 1080p with `vsync_adjust=0`, then 720p with 1 and 2.
   Standard 1080p with 1 or 2 is refused: the old rate, or a dark screen until C10 is fixed, is the known fault and not the core's.
3. An 8 KB game, then a 4 KB game loaded over it, then a reset from the menu.
4. Jump Bug and Spiders: both are in the swap tables, so right controls show that every byte arrived once and in order.
5. Start, Select and Option from **both** pads (the `OR`). All twelve keypad keys of both players from the keyboard.
6. Circus (stick, "Auto-Center" off) and Ocean Battle: the right stick, then "D-Pad Analog Emulation". "Swap Joystick XY", "Swap Controllers".
7. "Pause Core on OSD" on and off.
8. A game with noise effects (explosions) on both boards, to learn what the DE10 does. Expected: no noise on either ("Upstream bugs", 1).
9. A game of the README's "Known Issues" list: the same fault as on the DE10.

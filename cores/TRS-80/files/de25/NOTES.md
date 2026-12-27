# TRS-80 on the DE25-Nano: port notes

Status: **ported, elaborated and simulated, built (4668cb9: 19,897 ALMs, setup slack +0.163 ns), starts on a board.**
What the checks showed is under "Checks"; everything else comes from reading the source or is an estimate, and says which.

Base: upstream bec5f72 (release 20251209). Framework: Template_MiSTer `de25-framework` at 152b982, unchanged, in one commit.
The revision is `TRS-80_DE25`; the DE10-Nano's is `TRS-80` (`TRS-80.qsf`). It sets no active `VERILOG_MACRO` and no `SDC_FILE`, and `files.qip` names no
`SDC_FILE`, so nothing had to be carried over. With `MISTER_DE25` off, every core file is upstream's token for token (`tb/de25/trs80_text.py`).

## Framework update, 2026-12-25

`sys/`, `sys/de25/`, `de25/` and the framework's benches are now `de25-framework` at `dddef12`, in one commit; where these notes name `152b982`, they tell the history.
`hps_io` has a new input there, `save_idle` (DE25 only). It stays open: the host reads "not known" (`docs/DE25.md`, SAVE_STAT). The UART lane is in it, but stays off (`MISTER_DE25_UART`): the kernel's part of it is not merged.
Run again on this framework, with the results the tables below give: `trs80_ghdl.sh`, `trs80_top.sh` with its faults, `trs80_units.sh`, `trs80_save.sh`, `trs80_lock.sh`, `trs80_text.py`, `port-check.py --pre` and `lint-a5.sh --strict --allow-missing`.

## What is different from the DE10-Nano

| Item | State |
|---|---|
| RS-232 (ports E8-EB) and MIDI/80 (ports 08, 09) | the logic is complete, the host side **waits for the UART lane, whose part in the kernel is not merged**. Until then the lines are idle and Main shows no serial menu. The core's transmitter still empties, so programs do not hang |
| MT32-pi | not possible: the board has no user port. Its menu lines are hidden, and `mt32_disable` is forced so that a saved option cannot switch it on |
| Floppy speed | the same rules, but the sectors come over the serial link until the framework has its disk lane. Calculated: a 256-byte sector takes about 7 % longer at 1x and about 70 % longer at 12x. The controller waits for the block, so nothing is lost |
| Analog and direct video | not on this board. "Scandoubler Fx" acts on the HDMI picture and stays |
| All else | the same: CPU speeds, cassette files, CMD and BASIC files, four JV1 drives, Omikron CP/M, savestates, skin, sound, joysticks |

Three faults of upstream's text would be worse on this board, so they are repaired here, under `MISTER_DE25` only: savestates, the BASIC loader and the disk block address (below).

**When the UART lane is in the framework:** uncomment `MISTER_DE25_UART=1` in `TRS-80_DE25.qsf`. The menu's `UART31250:...,MIDI` token returns (`TRS-80.sv`, `CONF_STR`). Nothing else changes.
The core makes its bit rates from its own clock, so they are the DE10's. Then run `trs80_top.sh` again.

**When the disk lane is in:** add its macro with a gap of 2: `sd_buff_din` follows the address by one clock, from a block RAM on `clk_sys`. The core needs no change: the address holds, and `sd_blk_cnt` is 0 for each drive.

## Clocks

One PLL from the 50 MHz board clock at BF23, never retuned. Nothing takes the trimmable V16 input.

| Clock | Use | DE10 asks for | DE25 | Error |
|---|---|---|---|---|
| `clk_sys` | the machine, `hps_io`, `CLK_VIDEO`, `DDRAM_CLK` | 42.578000 MHz | 42.578125 MHz (M 109, N 2, C 64) | +2.94 ppm |

- That is a quarter of a second a day, below a crystal's tolerance. A cascade of two PLLs would reach -0.01 ppm and is not worth one.
- CPU speeds are clock enables: /24, /12, /8 and /2 (1.77, 3.55, 5.32 and 21.29 MHz). The pixel enable is /4, 10.6445 MHz: 673 x 264 clocks, 59.911 Hz (calculated).
- `hsync` and `vsync` are made on the falling edge (`videoctrl.vhd`): half-clock paths of 11.7 ns.
- `audiomix` crosses into `CLK_AUDIO` without a synchroniser, as on the DE10.

## Memories

**SDRAM: not used.** Upstream floats the pins; here they are wired to two chips, so they are driven to idle levels with CKE low, and only DQ floats. No bench is owed for it.

**DDR: savestates only.** Four slots of 64 KB at 0x3E000000, single 64-bit words, with the CPU held. No `DDRAM2`. A load waits for each word: 6,277 reads, about 1.8 ms more than on the DE10 (calculated from 457 ns against 172 ns a read).

**Block RAM**, all on `clk_sys`, read data one clock after the address:

| RAM | Size | M20K, estimated |
|---|---|---|
| main memory, cassette and ROM (`trs80.vhd`) | 128K x 8, both ports write | 64 |
| skin picture, `rtl/skin4.mif` (`videoctrl.vhd`) | 64K x 32 | 128, or 96 if synthesis drops the low byte, which is FF in every word and never read |
| character ROM (`videoctrl.vhd`, a signal with a value) | 4K x 8 | 2, or logic |
| screen | 1K x 8 | 1 or 2 |
| Omikron ROM, sector buffer, serial FIFOs | 2K x 8, 512 x 8, 128 x 8, 32 x 9 | 4 |
| Total | | 167 to 200 |

- `de25/rtl/dpram_a5.sv` is `rtl/dpram.v`'s module. The screen RAM needs the old word when the raster reads what the CPU writes in the same clock, as upstream; M20K gives no such promise. So 10 address bits get
  the SNES port's form: a write lands one clock late and is forwarded meanwhile. The other RAMs use the framework's `a5_tdp`: their ports never meet on one word (main memory's port A works with the CPU held, or above
  64K; the serial FIFOs compare their pointers; the sector buffer is filled before it is read; the Omikron ROM is written only by a download).
- `de25/rtl/sprom_a5.vhd` is `rtl/sprom.vhd`'s entity on the framework's `a5_spram_sz`.
- `ram_a5.vhd` is not listed: its `dpram` has other generics.

## Quartus Prime Pro

| Trap | Where | Here |
|---|---|---|
| names used before their declaration (Warnings 16746, 16788) | 69: `TRS-80.sv` 28, `fdc1771.sv` 29, `floppy.v` 10, `ym2149.sv` 2 | declared first; a `wire` with a value becomes an `assign` where upstream declares it |
| a net assigned in an `always` block (13386) | 14: seven in `TRS-80.sv`, seven in `fdc1771.sv` with its three UI outputs | `logic` or `output reg` |
| initial value inside an `always` block (16754) | `keyboard.sv`, `old_reset` | without the value, which powers up as 0 too |
| a register loaded asynchronously from a signal | `TRS-80.sv`, `prev_execute_addr` and `menumask` | the block's reset is synchronous |
| blocking and non-blocking writes to one register | `cmd_loader.sv`, `block_type` | non-blocking; nothing reads it in the same clock |
| a value read in `always_comb` before it is set | `fdc1771.sv`, `s5` in the type I branch | written from the sources of `s1`, `s2`, `s4` and `s6`: the settled value |
| port widths | joysticks 16 to 8, `img_size` 64 to 32, `img_readonly` 1 to 4, `clk_div` integer to 8 bits | written out, as Quartus 17 joins them |
| VHDL `case` without `others` (13630); port map expressions; vectors of unequal length compared | `trs80.vhd` 2, 5 and 1; `videoctrl.vhd` 1 port map; `micro_rs232.vhd` 1 port map and 7 comparisons | the copies below |
| `and` of 9 bits and 4 (13825); an instance without `entity` | `T80.vhd` 1 and 3, `T80pa.vhd` 1 | the copies below |
| `altsyncram`, `altera_pll` | `sprom.vhd`, `rtl/pll` | `sprom_a5.vhd`, `de25/rtl/pll.sv` |

**VHDL copies.** VHDL has no preprocessor. `T80_a5.vhd` and `T80pa_a5.vhd` with `tb/de25/t80_vhdl.py` are the Laser 310 port's, unchanged. `trs80_a5.vhd`, `videoctrl_a5.vhd` and `micro_rs232_a5.vhd` are made and checked by
`tb/de25/trs80_vhdl.py`: 32 listed edits, each found exactly once in upstream's text.

**Kept as upstream has them**, because repairing them would change the machine: `floppy_drive=="1111"` compares with a text string and is never true; `step_delay_ms` is a one-bit input of `floppy.v` and gets even numbers, so the step time is always 0;
`img_readonly` reaches drive 0 only.

## Traced by hand

The benches under "Checks" cover the savestates, the loader and the disk controller; the reasoning is kept here.

**Savestates.** Upstream's save engine raises a request and changes the data one clock later, without looking at BUSY. `ddram.sv` copies address and data only when BUSY is low, so a wait there saves wrong bytes. Here BUSY rises whenever four commands
are open or the scaler has the port. In `trs80_a5.vhd`:

- State 0a (line 1424) samples the eighth byte and raises the request, as upstream, but the address stays and `ss_next` holds the next state. State 0b (1456) waits for `ready`, which `ddram.sv` pulses in the clock where it takes the write, then steps the address.
- The RAM's output is one clock behind its address. In 0a the address is already that of the next word's first byte, so that byte stands on the output for as long as 0b lasts, and state 03 or 10 samples it, as upstream.
- The end tests (`x"4000"`, `x"0000"`) see the address before the step, as upstream. State 17 (1444) does the same for the main memory.
- States 30 to 33 (1493-1520), the registers, each wait in state 34. No state is left to `others`, which would free the CPU.
- State 22 waits for the read of the count. No `ready` of a write can reach it: each was consumed in 0b.
- `ddram.sv` (line 77) takes read data also while BUSY is high.

**BASIC loader.** The mailbox player sends the next word only after 5 clocks in a row with the wait low (`sys/lw_lane.sv`, `lw_link_seq`). Upstream raises the wait before the first byte, finds none at M1, drops it for one clock and starts again, so a
`.BAS` file would never load (also in a small Python model: 0 of 1000 runs). Here `cmd_loader.sv` holds the host only once the first byte is in hand, then waits for M1 (line 185). The byte's strobe reaches the wait three clocks later, before the
player's fifth, so the second byte cannot pass. After a wrong first byte the loader waits in this state for the end of the file, because it takes only the byte at address 0. An empty file ends it too. A CMD file whose first byte comes in the clock of `GET_TYPE0` is no longer lost (219).

**Disk block address.** The host reads the address some time after the request, and it must hold until the acknowledge ends. Upstream's follows the CPU's track and sector registers. In `fdc1771.sv`:

- `sd_lba_now` is upstream's expression (166-190); the end-of-disk test (886) uses it. `sd_lba` is loaded from it with each request (1088, 1096).
- Holding alone would hand a replaced command the old block: force interrupt, new sector, new read, all before the first answer. So when a block ends while the controller waits for a different one, it is asked for (1107).
- The same after a write (1121): upstream takes the write's end for the new command's read and hands out the old buffer.
- Both ask again only if the drive now selected has an image (`floppy_present`, 218). A program or a reset can deselect all drives in the few clocks before `sd_card_read` falls. A request
  then sets no `sd_rd` bit, no acknowledge comes, and no reset clears `sd_state`: disks would hang until the core is loaded again. The state now goes back to idle there, as upstream's.

**`s5`.** In the type I branch upstream reads `s1`, `s2`, `s4` before the block sets them. Quartus 17 settles on their final values: `~fd_index`, `fd_track0` and `!floppy_present || RNF`. The line now has those.

**Reset block.** Every source of `reset` except the board's own is a register on `clk_sys` and lasts many clocks, so the synchronous form differs by one clock at most.

## Host links

| Use | Path |
|---|---|
| ROM, cassette, CMD and BASIC files | `MISTER_OCRAM_FIO`, gap 5 |
| four floppies (slots 1 to 4), keyboard, status | the serial link |
| joysticks | `MISTER_LW_PAD` |
| OSD | `MISTER_OCRAM_OSD` |
| savestates | the DDR; Main reads and writes the slots there |

| Macro | Why |
|---|---|
| `MISTER_DE25`, `MISTER_LW`, `MISTER_DE25_VIDEO`, `MISTER_DE25_SI5332` | the board, the link, the picture with the DDR, the HDMI clock's trim |
| `MISTER_LW_PAD`, `MISTER_OCRAM`, `MISTER_OCRAM_OSD`, `MISTER_OCRAM_FIO`, `_GAP=5` | the lanes above. The loader is deaf for one clock between two blocks; the gap covers it |
| not `MISTER_DE25_UART` | the kernel's part of the lane is not merged |
| not `MISTER_LW_EVT`, not `MISTER_LW_KBM` | no host serves the first; the second is provisional |
| not `MISTER_FB`, not `MISTER_DE25_DDRAM2*` | not used by the core |

## Size, estimated

No fit report of this core is at hand for either board.

| | Core | With the shell (11,700 to 13,200 ALMs) | Of |
|---|---|---|---|
| ALMs | 6,000 to 9,000 | 17,700 to 22,200 | 46,800 |
| M20K | 167 to 200, and about 10 for the video lines | 223 to 256 | 358 |
| DSP | up to 12 | 47 | 188 |

## Checks

All passing on 2026-12-24. The tools must be on `PATH`: GHDL 7, Verilator 5.053, yosys with slang.

| Check | Result |
|---|---|
| `python3 -B tb/de25/trs80_text.py` | 7 changed files equal upstream's with the macro off. In the DE25 text, with and without `MISTER_DE25_UART`, no name is undeclared, used early, never written or driven twice, and every port exists. 115 nets have upstream's expression. Without the macro it finds upstream's 69 early names |
| `python3 -I -B tb/de25/t80_vhdl.py`, `trs80_vhdl.py` | five copies are upstream's text with the listed edits |
| `python3 -I -B de25/tools/port-check.py --pre TRS-80_DE25` | 0 findings, also with the framework's newer checker (it reads `de25/de10_revision`) |
| `de25/tools/lint-a5.sh --strict` | pass with the baseline, and with `--allow-missing` without it; no finding in the core |
| `tb/de25/static.sh` | 10,712 checks, 0 failures |
| `tb/de25/trs80_ghdl.sh` | the nine VHDL files analyse, and `trs80` elaborates |
| `tb/de25/trs80_top.sh` | `de25_top` with this core's macros and files, without and with `MISTER_DE25_UART`: no implicit, undriven, doubly driven or cut net, latch or open input in the core. Verilator, slang, and yosys on `emu` with the VHDL's netlist |
| `tb/de25/trs80_top.sh F` | nine planted faults, each named by the message it must cause |
| `tb/de25/trs80_units.sh` | screen RAM in lockstep with upstream's, 400,000 clocks; loader, 400 BASIC and 400 CMD files; disk controller, 13 requests. Four texts that must fail do: one forwarding path cut (5,693 errors), upstream's loader (816), upstream's controller (4), a controller that asks with no drive selected (a sector never comes) |
| `tb/de25/trs80_save.sh` | a savestate loaded and saved again on a port with random waits up to 5 us: 0 errors. An engine that does not wait: 5,151 |
| `tb/de25/trs80_lock.sh` | the whole machine with upstream's `trs80.vhd`, `videoctrl.vhd`, `micro_rs232.vhd` against the copies, on a random Z80 program: every output equal on each of 12 million clocks in four settings (all CPU speeds, Omikron, serial rates 110 to MIDI). Five planted faults seen |

`trs80_top.allow` names the 25 findings that are upstream's or framework text and lose nothing, each with its reason. The script also allows, by file and name, `sys/` text that uses a name above its declaration
(`hps_io.sv`, `hq2x.sv`, `scandoubler.v`, `gamma_corr.sv`, `video_mixer.sv`, `mt32pi.sv`): framework files, not changed here.

Not covered by any bench: "Erase memory and reset", the real `hps_io`, the disks in the whole machine, the skin's picture (its RAM reads 0 in the benches), and a boot of a real ROM (none may be in the repository).
In `trs80_lock.sh` the CPU copy, the Verilog and the RAMs are the DE25's on both sides. `tb/de25/top.sh` and `de10_same.sh` need the Template's repository; `trs80_text.py` takes the second's place for the core's files.

### Read after the first synthesis and fit

- No Warning 16788 from a core file, and none added to `de25/tools/fwdref16788.allow`.
- The RAM summary: main memory 64 blocks, the skin with `rtl/skin4.mif` (its depth is 65,280 of 65,536 words), the character ROM. If the last is logic, that is about 32 Kbit of it: give it a ROM form.
- `de25_pll_core` at 42.578125 MHz.
- The timing report itself, not only the script's exit code. The first suspects are the 17 dividers by `clk_div` in `floppy.v` and `fdc1771.sv`: 32 bits in one clock of 23.5 ns. If they fail, a table does it, because
  `clk_div` is only 1, 2, 3 or 12 (values in the next table).
- `TRS-80_DE25.powerup.txt` must not list `rate`, `sec_state`, `current_track`, `omkr_ctr` or `ss_state`.

| `clk_div` | 1 | 2 | 3 | 12 |
|---|---|---|---|---|
| `INDEX_PULSE_CYCLES` | 851560 | 425780 | 283853 | 70963 |
| `SPIN_UP_CLKS`, `SPIN_DOWN_CLKS` | 425780 | 212890 | 141926 | 35481 |
| `CLK_EN` | 42578 | 21289 | 14192 | 3548 |

## Risks

1. Something Quartus Prime Pro or GHDL reads in a way Verilator, slang and yosys do not, above all where VHDL and Verilog instantiate each other.
2. The dividers, above.
3. The skin's `.mif` in the framework's RAM form, 128 blocks: not built by any port yet.
4. `trs80.vhd` clears the cassette's registers asynchronously from plain logic (`dn_go` and not `loader_download`), as on the DE10. If cassettes misbehave, register that signal in the copy.

## Known framework faults that touch this core

Being fixed in the framework, not here. Do not take these for faults of the port. The numbers are the framework audit's.

| | What to expect, and what to do |
|---|---|
| C1, C2, C3, C6, C17, C18, C19 | the build scripts and checkers can pass a build that missed timing, dropped a constraint, got another PLL frequency or lost a register's start value. Read the reports by hand |
| C4 | `port-check.py` at 152b982 does not read the DE10 `.qsf`. Read by hand here: no SDC, no macro |
| C15 | the block address must hold: done in the core |
| C24 | repaired: CTS and DSR read 1, "no modem", without the lane. The core only shows them in a status register |

## Framework requests

- The UART lane (`MISTER_DE25_UART`), needed for RS-232 and MIDI/80: its part in the kernel.
- The disk lane (`MISTER_OCRAM_DISK`), for the disk speed at 12x.
- `docs/DE25.md`: a core whose `emu` has its own port list needs `sys/emu_ports.vh` on the DE25, and once `sys/` is replaced its DE10 build stops at the ports that list lacks (`LFB_*`). See the last section but one.
- A Verilog `dpram` with `DATA` and `ADDR` and a choice of the old word on a collision, and an `sprom` entity, in `ram_a5`.
- The `de25_top` elaboration script: each port carries nearly the same copy.

## The DE10 build of this branch

Upstream's `emu` has its own port list, kept as it is with the macro off. The framework's newer `sys/` has more ports (`LFB_*`) in `sys_top.v`, so **a DE10 build from this branch stops there**. Upstream's branch still builds.
To build both from here, use `sys/emu_ports.vh` on the DE10 too; that changes the DE10 text and is the owner's choice.

## Upstream's, for the record

Not reported anywhere. All are the same on the DE10-Nano. The first three are repaired here for the DE25 only.

- Savestates ignore BUSY: a save can hold wrong bytes.
- The BASIC loader can lose the first byte, and then does nothing.
- The disk block address follows the CPU's registers while a request is open, and a command that replaces a write takes the write's end for its own.
- By reading only: if the drive is deselected in the very clock in which `sd_card_read` or `sd_card_write` rises, `SD_IDLE` raises no request bit and then waits for ever (`fdc1771.sv` 1085-1099). One clock wide and the same on both boards, so left as it is.
- `img_readonly` reaches drive 0 only, and is one bit for all drives. A read-only image in drives 1 to 3 looks writable.
- `step_delay_ms` is one bit wide in `floppy.v`: no step time. `floppy_drive=="1111"` is never true.
- The clean-up at the end of `cmd_loader.sv` compares all 16 bits of the index, so it never acts for BASIC files.
- By reading only, not verified: writes to port 08 (MIDI/80) have no edge detection in `micro_rs232.vhd`, so one OUT may queue its byte more than once, and one IN may empty the whole receive FIFO.

## Board test plan

The image goes to `_Computer/`; files go to `games/TRS-80/`. `BOOT.ROM` is the user's.

| What | With |
|---|---|
| Starts | "MEMORY SIZE?" or READY without a disk; the keyboard in both layouts; a line of BASIC |
| Picture | three colours, overscan, flicker, lower case, 32 columns, the skin; ten minutes at 1080p60 |
| Cassette | a `.CAS` game with the plain ROM, and with the patched one |
| Programs | a `.CMD` game with each of the three start methods; **a `.BAS` file**, ten times in a row; "Erase memory and reset" |
| Disks | boot TRSDOS or LDOS from drive 0; copy files between four drives; write, reset, read back; at 1x and at 12x. A read-only image |
| Savestates | 40 or more saves and loads over all four slots in a running game at 1080p, looking for wrong characters on the screen |
| Omikron CP/M | with `boot1.rom` and a CP/M disk |
| Sound and joysticks | a game with cassette-port sound, one with the PSG, each joystick type |
| CPU speeds | 1x, 2x, 3x, 12x, with a disk access at each |
| Serial, after the UART lane | a terminal program at 300 and 9600 baud, and a MIDI/80 program |

A black screen points at the PLL or the screen RAM. A drive that never answers points at `rate` in `floppy.v`. Wrong characters after a load point at the save engine.

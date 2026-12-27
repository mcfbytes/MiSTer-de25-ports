# Super Cassette Vision on the DE25-Nano: port notes

Status: ported, elaborated and simulated; **built (1ec83e9: 14,502 ALMs, setup slack +0.228 ns), starts on a board**. "Checks" lists what ran and what did not.
The framework is the Template's `de25-framework` branch at dddef12, in commits of its own. The base is upstream's 16e5bf7.

The DE10-Nano text is upstream's: every change to a core source is under `` `ifdef MISTER_DE25 `` or in a file only the DE25 build lists
(`tb/de25/scv_de10_same.sh` proves it).

## Decisions

- **Everything is kept.** The core uses no SDRAM, no DDR, no saves and no user port, so nothing is dropped and no menu line is hidden. The board
  has no analog video output; the menu has no option for one.
- **The cartridge stays in block RAM,** as upstream has it: no wait state, no SDRAM controller to tune.
- **The unused SDRAM is deselected** (nCS, nRAS, nCAS, nWE at 1, CKE and clock at 0). Upstream leaves the pins at `'Z`; on this board a floating
  output port resolves to 0 and would select the chip.
- **`pbi_reg` in the sound chip is tied to 0.** Upstream reads it and never drives it, and Quartus 17 makes such a net 0.

### The DE10 build

Upstream's `emu` port list and `sys/` are older than the framework's: `HPS_BUS` is `[48:0]` there and 46 bits here, and `scv.sv` has no
`LFB_*` or `HDMI_BOB_DEINT` port. This branch has the framework's `sys/`, and takes `sys/emu_ports.vh` under `MISTER_DE25` only, so that the DE10
text stays upstream's to the letter. A DE10 image from this branch therefore needs upstream's `sys/` back first:

```sh
git checkout 16e5bf7 -- sys     # then build scv.qpf with Quartus 17 as usual; do not commit it
```

**Owner's choice:** to include `sys/emu_ports.vh` on both boards, as newer cores do. The DE10 would then build from the shared `sys/`, at the
price of one deliberate change to the DE10 text (the port list, and a driver for `HDMI_BOB_DEINT`).

## Clocks

| Output | Use | Wanted | Reached | Error |
|---|---|---|---|---|
| `outclk_0` | `clk_sys`, `CLK_VIDEO`: the whole core | 315/11 = 28.636363... MHz, twice the console's crystal | 28.636363... MHz | 0 ppm |

- 50 MHz x 63 / 1 = 3150 MHz, divided by 110 (`de25/tools/pll-search.py`; the IP may choose other counters with the same result). `de25/core_mhz`
  holds the line. Integer mode, no reconfiguration, no PAL mode upstream.
- The reference is the 50 MHz board clock at BF23. Nothing in the core takes the trimmable V16 input. PLLs: 4 (`pll_ddr`, `pll_pix`, `pll_audio`,
  the core's), at the Template's sites. `pll_ddr` may stay beside the SDRAM pads, because this core does not use them.
- The CPU (2 MHz), sound (6 MHz) and pixel (4.090909 MHz) rates are clock enables from `clkgen` (`rtl/scv/scv.sv`): exact ratios, as on the DE10.
- Picture: 260 x 263 dots, 59.826 Hz, 15.734 kHz.
- `scv.sdc` holds only `derive_pll_clocks` and `derive_clock_uncertainty`, so it is dropped (`de25/sdc_disposition`). There is no exception: every path
  of the core has the full 34.9 ns, now that the one falling-edge write is gone.

**The CPU's four phases.** The proofs below rest on their spacing in `clk_sys` clocks, counted from `clkgen`'s arithmetic over 20000 clocks:

| From | cp2n | cp1p | cp1n | cp2p |
|---|---|---|---|---|
| to the next phase in that order | 3 or 4 | 3 or 4 | 3 or 4 | 3 or 4 |

So cp2n to cp1p is at least 3 clocks, and cp1p to cp2p at least 7.

## Block RAM

M20K figures are estimates by shape.

| Memory | Shape | Form here | M20K |
|---|---|---|---|
| Cartridge ROM (`cart_rom.sv`) | 128K x 8 | upstream's shape, plain read, `M20K` | 64 |
| Cartridge RAM (`cart_ram.sv`) | 8K x 8 | `scv_a5_spram` | 4 |
| Boot ROM (`upd7801.sv`, `rom`) | 4K x 8 | **registered read** | 2 |
| CPU internal RAM (`upd7801.sv`, `wram`) | 128 x 8 | `scv_a5_wram` | 1 |
| CPU decode table (`upd7800.sv`, `ird_lut`) | 2048 x 15 | **registered read** | 2 |
| Microcode, nanocode | 1076 x 10, 191 x 54 | upstream's text | 3 |
| Video RAM, two chips (`rtl/scv/scv.sv`) | 2K x 8 each | `scv_a5_vram` | 2 |
| Background, sprite memory (`bgm`, `oam`) | 128 x 32, 4 byte lanes, each | `scv_a5_spram` | 8 |
| Active sprite memory, characters (`oam2`, `chr`) | 128 x 32, 1K x 8 | upstream's text | 2 |
| Sprite line buffers (`olb_row`) | 2 of 64 x 32, 8 lanes of 4 bits | `scv_a5_spram` | 16 |
| Sound ROM (`upd1771c.sv`) | 512 x 16 | upstream's shape, `M20K` | 1 |
| Sound RAM | 4 of 16 x 8 | upstream's text (registers or MLAB) | 0 |
| **Core** | | | **about 105** |

Why each new form gives the core the DE10's data, traced by hand and then confirmed by the lockstep (see "Checks"). File names are those of the table; line numbers are this branch's.

1. **Boot ROM.** Upstream's read is asynchronous, which no M20K has. As registers it would be 32,768 of them.
   - The address is `aor`, which changes only at cp1p (`upd7800.sv:548-561`) or while the CPU is held in reset. The data is one clock later than upstream's.
   - The data bus is sampled at phases only: at cp2p into `idl_d` (`:365-367`), and while `cp2` is low, live, by cp1p loads (`dor` `:565-570`, `uabi` `:718-728`,
     `aor`). The nearest sampling edge after a change of `aor` is cp2p, 7 clocks later or more; the next cp1p is 14 or more.
   - `ai` and `bi` (`:646-657`) load on every clock, and are used at cp2n (`co`, `:689-713`). By then the source is `idl_d`.
   - One clock is used of at least 7. The CPU's own RAM next to it has had this one-clock read upstream all along.
2. **CPU internal RAM.** Upstream writes on the falling edge, half a clock after the inputs change, and reads on the next rising edge, so that read sees the new
   byte. `scv_a5_wram` writes on that rising edge and forwards the byte. Address, data and strobe are registers of `clk_sys` or logic after them, steady for
   the whole clock. So the writes are the same ones in the same order, and the read data is the same **on every clock**, with no margin used.
3. **CPU decode table.** Upstream's read is asynchronous; here it is one clock later.
   - `ir` changes only at cp2n, or in reset (`upd7800.sv:501-520`).
   - `ird` is used at cp1p (`uaddr`, `:898, :914`), at cp2n (`m1_overlap` `:812-817`, `no_skip` `:1003`, and `sefm` for `psw`) and through `cl_lts` at cp2n and cp2p. The
     nearest is cp1p, 3 clocks or more after cp2n.
   - `cl_lts` also steers `ai` and `bi`, which load on every clock. `ird` can only turn `ULTS_RF` into `ULTS_NONE` there (`:934-950`), never `ULTS_AI` or `ULTS_BI`.
4. **Video RAM.** Upstream writes a two-port RAM and ties the second port off. Quartus Prime Pro refused that shape with a live read enable in the PSX port and
   built registers. `scv_a5_vram` is port 1 alone: `rtl/scv/scv.sv` drives `nOE = ~nvwe`, so a clock reads or writes, never both. The output holds through
   writes and unselected clocks as upstream's `d` does: the same **on every clock**.
5. **Sprite line buffers.** Upstream's 4-bit write lanes are not a byte lane an M20K has. Each lane is now a memory of its own.
   - The buffer is read, and cleared in odd rows, at one address: `we = CE & row[0]` (`epochtv1.sv:1106`). `olb_rd` takes `olb_rbuf` at that same CE edge
     (`:963-967`), so it gets the word read one clock before the clear. CE is one clock in 7 and the address moves only at CE, so that read was undisturbed.
   - The word the RAM returns for the clearing clock is replaced on the next clock, 6 before anything takes it.
   - They are M20Ks, not MLABs: the analyser has no path from an inferred `no_rw_check` MLAB's write to a read in the next clock.
6. **Background and sprite memories.** Byte lanes on one shared port, now four memories each. A written lane's own read-out is don't-care here (upstream: the old byte):
   - `bgm`: the CPU has the port only in the clock after CE (`:524`). What it reads goes to `bgm_rbuf_cpu`, never to the picture's register (`:296-301`).
     A CPU read lasts 28 clocks or more, and each CE reads the word again before `cpu_do` is final.
   - `oam`: read by the CPU (the same argument) and by the copy, which runs only in rows where the CPU is locked out (`:391, :452`).
7. **Cartridge RAM.** The output is used only while the read strobe is low (`cart.sv`, `ram_db_oe`), and it is read again on every clock. A read strobe can begin on the
   edge that ends a write; the next sampling edge is 3 clocks or more away.
8. **Cartridge, boot and sound ROMs** are written only by a download, which holds the console in reset. Upstream's `CSB ? 8'hxx : mem[A]` is a plain read here, so that
   no tool builds a clear from the X.

Quartus Prime Pro makes registers of an array declared inside a generate loop (warnings 24257, 24136), so `scv_a5_lane` holds the array and `scv_a5_spram`'s loop
only repeats that module.

Left as upstream wrote them: `oam2` and `chr` (one write address, one read address, one clock, old data: both tools infer that) and the microcode.

## Quartus Prime Pro: what was changed

| Trap | Where | Under `MISTER_DE25` |
|---|---|---|
| Names of a package used without an import | `scv.sv`, `cart_id.sv`, `cart_mapper.sv` | `import scv_pkg::*` |
| Names used above their declaration | 22 in `upd1771c.sv`, `status` in `scv.sv` | declared first; the line that declared one becomes its `assign` |
| 2-state types (`bit`) on input ports | `scv_pkg.sv` | `logic`: an input port is a net, and IEEE 1800 allows only 4-state nets |
| Initial value on a combinational variable | `joykey.sv` | left out |
| `assert` with `$fatal` in clocked code | `upd7800.sv` | left out |
| `'Z` inside the chip | `epochtv1.sv` (`DB_O`, `VD_O`) | the plain value: each has one driver, and its readers have an enable of their own |
| Undriven net that is read | `upd1771c.sv` (`pbi_reg`) | 0 |
| Nets with no driver and no reader | `apu_ncs`, `a` (`upd7801.sv`), `cl_abi_sp`, `int_ns_cond` | left out: `build.sh` stops on Warning 16788 (a net without a driver) |
| Registers with only an `initial` value | `cl_abl_aor`, `cl_abh_aor`, `cl_clrs` (`upd7800.sv`) | `assign` of the same 0 |
| An `initial` block and an `always_ff` on one register | 13 blocks in `epochtv1.sv`, `upd7800.sv`, `clkgen` | `always` in place of `always_ff`: IEEE 1800 allows an `always_ff` register no other writer |
| Cyclone V PLL | `rtl/pll*` | `de25/rtl/pll.sv` |

Not present in the source: initial values inside `always` blocks, `M10K` attributes, `output reg` on an instance's port, nets assigned in `always`, loops over 5,000, VHDL.

## Host links

| Traffic | Carrier here |
|---|---|
| `boot.rom` (index 0, 6 KB), cartridges (index 1, 8 to 128 KB) | OCRAM mailbox, ring 1 (`MISTER_OCRAM_FIO`) |
| OSD rows | OCRAM mailbox (`MISTER_OCRAM_OSD`) |
| Pads | lightweight bridge (`MISTER_LW_PAD`) |
| Keyboard, status bits | serial link |

- **`MISTER_OCRAM_FIO_GAP` stays at 4,** the default. The core takes a byte in one clock and never raises `ioctl_wait`.
- **A download that loses or doubles a byte shows at once:** the mapper is chosen from the size (the last address) and a sum of all bytes. A wrong sum gives a RAM cartridge no RAM.

Macros set, and why: `MISTER_DE25`, `MISTER_LW` (required), `MISTER_LW_PAD` (pads), `MISTER_DE25_VIDEO` (picture, sound),
`MISTER_DE25_SI5332` (`vsync_adjust=2`, moves the HDMI clock only), `MISTER_OCRAM`, `_OSD`, `_FIO` (above). Not set: `MISTER_LW_EVT` (125 to 183 ALMs for events that no host serves and this
core never raises: `scv.sv` connects no `status_set`, `info_req`, upload or block-request port of `hps_io`; the SNES port builds without it), sector and mount slots (no disc, no save),
`MISTER_DE25_DDRAM2` (no DDR client), `MISTER_DUAL_SDRAM` (it stops the build), the DE10's `EPOCHTV1_HIDE_OVERSCAN` (no source line reads it).

DE10 revisions: `scv.qsf` (Quartus 17; its only active macro is `EPOCHTV1_HIDE_OVERSCAN`) and `scv_Q13.qsf` (no active macro). Neither names an SDC file of its own: `scv.sdc` comes from `files.qip`.

## Size

No fit report of the DE10 build was found: these are estimates, and 30 % of error would not surprise.

| | Core (`emu`, with `hps_io`) | The shell | Together | Device |
|---|---|---|---|---|
| ALMs | 3,500 to 6,000 | 11,700 to 13,200 | about 15,200 to 19,200 (32 to 41 %) | 46,800 |
| M20K | about 105 | 46 to 73 | 151 to 178 (42 to 50 %) | 358 |
| DSP | 0 | 31 to 37 | 31 to 37 (up to 20 %) | 188 |

The shell figures are from the finished ports' fits. The closest one, SNES (the same macros but for the download gap), has a shell of 12,906 ALMs, so expect the upper half of the range.

Read the first synthesis report for these signs:

- **A memory became registers:** more than 25,000 ALMs in all, or a cartridge ROM that is not 64 M20K.
- **A block was swept away:** the total cannot show this, because the shell alone is about 12,000 ALMs. Look in "Resource Utilization by Entity" instead. Each of these must be there, with
  several hundred ALMs and at least the registers given (rough minimums, added up from the declarations, RAMs not counted):

| Entity | Path under `emu` | Registers, at least |
|---|---|---|
| `upd7800` (CPU) | `scv\|cpu\|core` | 250 |
| `epochtv1` (video) | `scv\|vdc` | 250 |
| `upd1771c` (sound) | `scv\|apu` | 120 |

## Checks

**Rerun on 2026-12-25 with the framework at dddef12, all passed:** elaboration with planted faults, the whole console in lockstep with the DE10 text (6 programs, 300 code runs, planted faults), the RAM forms, the text and static checks; all of them after the RAM lanes got a module of their own.

| Check | Result |
|---|---|
| `port-check.py --pre SCV_DE25` | passed, 0 findings |
| `lint-a5.sh --strict`, with the vendor baseline | PASS, 30 listed, none in the core |
| `tb/de25/static.sh` | PASS, 12632 checks |
| `tb/de25/scv_de10_same.sh` | PASSED, 50 checks, no allowlist |
| A text scan of the DE25 text for undeclared names, names above their declaration, and undriven nets | none left that is read; the same scan finds all 23 early uses in upstream's text |
| `sh tb/de25/scv_top.sh` | **PASS** (2026-12-24): `de25_top` elaborates with the qsf's macros and files; in the core's files no undriven, implicit, doubly driven or cut net left unexplained; 5 planted faults and 1 control found |
| `sh tb/de25/scv_ram.sh` | **PASS** (2026-12-24): the RAM forms equal upstream's text on every one of 200,000 clocks (but for a lane written in that very clock, which is don't-care); 2 planted faults found |
| `sh tb/de25/scv_lockstep.sh` | **PASS** (2026-12-24, 5 minutes): see below |
| `tb/de25/top.sh` (the framework's own top-level bench, for the Template), Quartus synthesis, fit, timing; any board | **not run** |

**The lockstep** runs the whole console from upstream's text and from this one, with wrong data wherever a RAM's answer is don't-care, and compares picture, sound, both chips' buses and
the sound chip's program counter on every clock.
- 6 made-up programs of 4,000,000 clocks (about 8 frames each; 32K, 128K and 8K mappers, cartridge RAM, sprites, both palettes, all overscan masks): the same.
- 300 runs of random legal code of 600,000 clocks: the same. They run 839 of the 848 opcodes (not reached: 101 409 440 450 46C 4DF 509 540 550) and all 512 words of the sound program.
- Margin of the two reads that became registered, measured on one of the 6 programs by making them later still: the boot ROM may come 26 clocks later without a change (28 are found), the decode table 1 clock
  later (2 are found). The second is the figure the proof gives: 3 clocks from cp2n to cp1p, of which the port uses one.

No fault of the core was found by these runs; only the scripts were corrected. What they do not cover: a real game or console ROM, and a download through `hps_io`
(the bench writes the ROMs at `scv`'s own port, one byte in 4 clocks).

The scripts need GHDL, Verilator 5, yosys with slang, Icarus Verilog 12, a C++ compiler and python3; none needs a game or console file. Without upstream's history, give its files in `DE25_TB_BASEDIR`.

**Allowances of `scv_top.sh`,** each one file and one name (`scv_top_check.py`): inputs of `hps_io` that upstream leaves open, open outputs, 11 harmless widths of upstream's text, 18 early names in `sys/hps_io.sv`, and
the variables of two functions in `upd7800.sv` that yosys calls doubly driven, because the functions are static and called from two blocks.

Use Verilator for the console, not Icarus: `upd7800.sv` calls functions in `always @*` that read signals outside their arguments, and an event-driven simulator misses those changes
(synthesis does not).

There is no SDRAM bench, because the core has no SDRAM controller.

## Risks

1. **The lockstep used made-up programs only.** They agree on every clock, but no real game has run on this text.
2. **A memory built as registers.** Signs under "Size".
3. **The timer's start value.** `tm` (`upd7800.sv:1149`) has a power-up value of FFF and no reset. If Agilex 5 ignored it, `tm` would be 0 and the masked timer flag would set early. Look for
   `tm` in `output_files/SCV_DE25.powerup.txt`. The other non-zero values (`mk`, `mb`, `mc`, `resg`, `rd_ext`, `wr_ext`) are set by reset too.
4. **The microcode's include files.** `upd7800.sv` includes them by bare name; `SCV_DE25.qsf` adds `SEARCH_PATH rtl/scv/upd7800`.

## Framework requests

1. `lint-a5.sh` and `port-check.py` leave `de25/tools/__pycache__/`, which `de25/.gitignore` does not list. It must not be committed.

Nothing is missing from `sys/` for this core.

### Known framework faults (audit of 2026-12-24) and this core

They are being fixed in the framework, not here.

| Fault | What it means here |
|---|---|
| C8: `vsync_adjust=2` goes to one frame buffer before it is in phase | **Touches it.** The trim is about 2,000 ppm, so the picture may tear for 8 s or longer after each start of the mode. Board test 7 allows for it |
| C6: the PLL IP may take the nearest clock without an error | **Touches it:** this is the only clock. After the ipgen step, look for "Actual outclk frequency N differs from requested setting" for `de25_pll_core`: with any N other than 28.63636 MHz, do not go on to the compile |
| C1, C2, C3: a missed timing or a failed constraint may not stop `build.sh` | Read by hand on the first build: the timing verdict in `sta.rpt`, critical warnings that name an SDC file, and unconstrained clocks (must be 0) |
| C4: `port-check.py` reads the DE10 `.qsf` from dddef12 on | `de25/de10_revision`, `de25/macro_disposition`; see the DE10 revisions under "Host links" |
| C5: SDRAM pins without I/O registers are not reported | Does not matter: the SDRAM is deselected with constants. A future check must accept that |
| C16, S1: shell size, `MISTER_LW_EVT` | Followed under "Size" and "Host links" |
| C10, C11, C17, C18, C23, C27, C31: refused video modes, HDMI picture settings, build script, LEDs, PLL lock and retry | The same as for every core |
| C19: a register stuck at its initial value is only listed | `lint-a5.sh --strict` finds none in the core; read the 16754 lines of the first build too |
| C9: 1080p follows no core faster than 60 Hz | Does not apply: 59.826 Hz needs 148.07 MHz at 2200 x 1125, under the 148.5 MHz limit |
| C7, C14: `arcade_video`, `video_cleaner`, `screen_rotate` | Do not apply: none is used |
| C12, C15, C21, C29, C30: sector and mount slots, `sd_card` | Do not apply: no disc and no save |
| C13, C25, C28: DDR ports and `DDRAM2`; C32: core-owned framebuffer | Do not apply: the core has no DDR client and no framebuffer |
| C20: clocks from the core's own SDC; C26: a stopped `clk_sys` | Do not apply: one PLL clock, never reconfigured, and no core SDC |
| C22, C24: cassette ADC, serial port | Do not apply: neither is read |

## Upstream bugs found (nobody was contacted)

1. `upd1771c.sv`: `pbi_reg` has no driver, so the sound chip's `IN PB` instruction reads 0. `pbi` was probably meant. Whether the -017 ROM uses that instruction is not known. Both boards read 0.
2. `rominit.sv:41`: the sound ROM's select is also on during the first 4 KB of `boot.rom`. The real sound data comes last and overwrites it, so a complete file is fine; a cut-off one leaves CPU code there.
3. `cart_id.sv`: the comment above Pole Position II says 8K RAM; the code picks 4K, which is right.

## Board test plan

`boot.rom` is built from the console's three ROM files as `Readme.md` says.

1. No cartridge, `boot.rom` alone: the console's own screen, steady HDMI. Then the menu: both palettes, the three overscan masks, the aspect ratios.
2. One game of each size, mapper on "automatic": 8K, 16K, 32K, 64K, 128K. Load a second game without leaving the core.
3. Cartridge RAM, on "automatic": Pole Position II (128K + 4K); BASIC Nyuumon, Dragon Slayer, Pop & Chips or Shogi Nyuumon (32K + 8K). A wrong mapper here means a lost or doubled download byte.
4. Sprites: Astro Wars, Doraemon, Lupin III, Elevator Fight, Nebula. Look for dots left over from the line before (the line buffers) and compare the dropouts with a DE10-Nano's: some are the console's own.
5. Sound: music, noise and speech, against a DE10-Nano recording. A game that stops where a sound should start points at the sound chip's answer (`apu_ack`).
6. Controls: two pads, both triggers together (start), SELECT keys from pad and keyboard, CL and EN, F1 (pause).
7. One hour of one game with `vsync_adjust=2`, at 59.83 Hz. Until the framework has its fix for C8, a tear in the first minute or so is the framework's, not the port's: note how long it takes to
   settle, and judge the picture after that. If it never settles, repeat with `vsync_adjust=1`, which must not tear.

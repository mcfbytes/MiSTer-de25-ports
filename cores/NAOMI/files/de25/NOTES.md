# NAOMI on the DE25-Nano: trial import

The core is decoryah's NAOMI at 0810391 (20261229). The framework is Template_MiSTer 5c409db, in a commit of its own; the commit after it puts the core's
own changes in the DE10's `sys/` back. **State of 2026-12-30: this revision fits (44,160 ALMs, 355 M20K), meets timing at 90 MHz (seed 3, +0.169 ns) and runs on a board: Power Stone's demo;
the 73.6 MHz revision before it also Capcom vs. SNK. Judged by pictures only: sound, speed and the other games are not checked.**

The MRAs in `mra/` have corrected default buttons: Main leaves unused buttons (`-`) out of the names, not out of the defaults, so Start and Coin had no
button or a wrong one. As upstream's README says, change `NaomiDV1` to `NaomiHDMI` in them for this build.

The DE25 text is the Atomiswave port's (its `de25/NOTES.md` says why each part is as it is), merged file by file with the NAOMI's `rtl/`. What differs:

- **Macros**: `NAOMI=1`, `MISTER_DISABLE_DC_BLOCKER=1` as in `Naomi.qsf`; no `AW_DSP` (the core's sound has none). `AW_HDMI_ONLY` and `AW_NO_SHADOWMASK` as there.
- **Sizes**: 16 MB of video memory, so 65,536 marks a set (`aw_a5_marks #(.AW(16))`) and 11-bit texture tags (`aw_a5_1w2r #(.W(11))`: two quad-port blocks a pair).
- **The SH-4's adders** are upstream's, already one chain in the NAOMI. The four magnitude compares are one subtraction, proven for every operand by `tb/de25/aw_math.sh`.
- **The copy at load** (`de25/rtl/aw_rom_copy.sv`) moves words 0x0800000 to 0x2C00000 of the core's window, 288 MB: header, BIOS and cartridge.

- **The tile core loads a tile ahead** (`rtl/aw2d_core.sv`, `ls`): the next tile's header, list and sort run while the last primitives of the drawn one
  are walked. At this memory's 19 clocks it needs about 5 % fewer clocks than the DE10's text at its 14 (eight random scenes, every pixel the same). The lists are
  complete before a picture is drawn, and a game sees "render done" by its own timer, so only the speed changes.
- **The CPU's default is 90 MHz** and signed off (`Naomi_DE25.sdc`); 73.6 MHz is the menu's second choice. A cache miss takes longer than on the DE10 at either clock
  (393 against 357 ns, simulated); at 90 MHz the rest makes up for it.

Checks run: `lint-a5.sh`, `port-check.py --pre`, `tb/de25/aw_de10_same.sh` (the DE10 text unchanged against 0810391), `tb/de25/aw_ram.sh`, `tb/de25/aw_math.sh`,
upstream's tile core bench with and without `MISTER_DE25`. Not run: the framework's own benches.

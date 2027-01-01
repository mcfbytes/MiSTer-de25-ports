# Core clocks: DE25-Nano against DE10-Nano

ppm = (DE25 / DE10 - 1) x 1,000,000. frames/h = frame rate x 3600 x ppm / 1,000,000. Calculated from PLL settings, not measured. What a crystal's tolerance adds: [How exact is a clock?](README.md#how-exact-is-a-clock)
Where a core has several modes, the row holds the one with the largest difference. "at 50 Hz" and "at 60 Hz" are nominal rates, used where the core's own rate was not established.

| core | machine clock | DE10 MHz | DE25 MHz | ppm | frame rate (Hz) | frames/h | other modes and clocks | source |
|---|---|---|---|---|---|---|---|---|
| 3DO | clk_vid (video) | 49.0908 | 49.090909 | +2.2204 | at 60 Hz | +0.4796 |  | [3DO](cores/3DO/files/de25/NOTES.md) |
| Entex Adventure Vision | clk_sys | 11 | 11 | 0 | - | 0 |  | [AdventureVision](cores/AdventureVision/files/de25/NOTES.md) |
| Atari 7800 | clk_sys, PAL | 14.18758 | 14.1875 | -5.6387 | at 50 Hz | -1.0150 | NTSC same | [Atari7800](cores/Atari7800/files/de25/NOTES.md) |
| AY-3-8500 (Pong on a chip) | clk_sys | 48 | 48 | 0 | - | 0 |  | [AY-3-8500](cores/AY-3-8500/files/de25/NOTES.md) |
| Philips CD-i | clk_sys | 30 | 30 | 0 | - | 0 |  | [CDi](cores/CDi/files/de25/NOTES.md) |
| Fairchild Channel F | clk_sys | 3.579545 | 3.5795454545 | +0.1270 | at 60 Hz | +0.0274 |  | [ChannelF](cores/ChannelF/files/de25/NOTES.md) |
| ColecoVision, SG-1000 | clk_sys | 42.666 | 42.666667 | +15.6331 | 59.53 | +3.3503 |  | [ColecoVision](cores/ColecoVision/files/de25/NOTES.md) |
| VTech CreatiVision | clk_sys | 42.954545 | 42.954545 | 0 | - | 0 |  | [CreatiVision](cores/CreatiVision/files/de25/NOTES.md) |
| Game & Watch | clk_sys | 98.3203125 | 98.320292 | -0.2085 | at 60 Hz | -0.0450 | video output clock is the same (54 MHz) | [GameAndWatch](cores/GameAndWatch/files/de25/NOTES.md) |
| Game Boy, Game Boy Color | clk_sys | 33.554432 | 33.5544303797 | -0.0483 | 59.73 | -0.0104 |  | [Gameboy](cores/Gameboy/files/de25/NOTES.md) |
| Intellivision | clk_sys, NTSC | 42.95454 | 42.9545454545 | +0.1270 | at 60 Hz | +0.0274 | PAL: see the port notes | [Intv](cores/Intv/files/de25/NOTES.md) |
| Mega Drive / Genesis, Master System | clk_53m, PAL | 53.2034238757 | 53.2034161491 | -0.1452 | at 50 Hz | -0.0261 | NTSC +0.13 | [MegaDrive](cores/MegaDrive/files/de25/NOTES.md) |
| Neo Geo | clk, AES and CD | 96.671316 | 96.6713176 | +0.0166 | at 60 Hz | +0.0036 | MVS: same | [NeoGeo](cores/NeoGeo/files/de25/NOTES.md) |
| Magnavox Odyssey 2 / Videopac | clk, PAL G7000/G7400 | 35.468952 | 35.46875 | -5.6951 | at 50 Hz | -1.0251 | Odyssey2 NTSC +0.40; C52 and Jopac same | [Odyssey2](cores/Odyssey2/files/de25/NOTES.md) |
| Pokémon Mini | clk_sys | 32 | 32 | 0 | - | 0 |  | [PokemonMini](cores/PokemonMini/files/de25/NOTES.md) |
| RCA Studio II | clk_sys | 7.040229 | 7.040229 | 0 | - | 0 |  | [StudioII](cores/StudioII/files/de25/NOTES.md) |
| Epoch Super Cassette Vision | clk_sys | 28.636364 | 28.636364 | 0 | - | 0 |  | [SuperCassetteVision](cores/SuperCassetteVision/files/de25/NOTES.md) |
| Watara Supervision | clk_sys | 16 | 16 | 0 | - | 0 |  | [SuperVision](cores/SuperVision/files/de25/NOTES.md) |
| TurboGrafx-16 / PC Engine | clk_sys | 42.954545 | 42.954545 | 0 | - | 0 |  | [TurboGrafx16](cores/TurboGrafx16/files/de25/NOTES.md) |
| Interton VC 4000 | clksys | 35.454539 | 35.4545454545 | +0.1821 | at 60 Hz | +0.0393 |  | [VC4000](cores/VC4000/files/de25/NOTES.md) |
| Virtual Boy | clk_sys | 40 | 40 | 0 | - | 0 |  | [VirtualBoy](cores/VirtualBoy/files/de25/NOTES.md) |
| WonderSwan, WonderSwan Color | clk_sys | 36.864 | 36.864 | 0 | - | 0 |  | [WonderSwan](cores/WonderSwan/files/de25/NOTES.md) |
| Master System, Game Gear | clk_sys, PAL | 53.2034238757 | 53.2034050179 | -0.3544 | at 50 Hz | -0.0638 | NTSC +0.13 | [SMS](cores/SMS/files/de25/NOTES.md) |
| Neo Geo Pocket, Neo Geo Pocket Color | clk_sys | 49.152 | 49.152 | 0 | - | 0 |  | [NGPC](cores/NGPC/files/de25/NOTES.md) |
| Super Game Boy | clk_sys, NTSC | 21.47727 | 21.4772727273 | +0.1270 | at 60 Hz | +0.0274 | PAL +0.05 | [SGB](cores/SGB/files/de25/NOTES.md) |
| Game Boy Advance | clk_sys | 100.663296 | 100.666667 | +33.4879 | 59.73 | +7.2008 |  | [GBA](cores/GBA/files/de25/NOTES.md) |
| Mega CD / Sega CD | clk_sys, NTSC | 53.693175 | 53.6931818182 | +0.1270 | at 60 Hz | +0.0274 | PAL +0.075 | [MegaCD](cores/MegaCD/files/de25/NOTES.md) |
| Atari Jaguar | clk_sys | 106.363636 | 106.363636 | 0 | - | 0 |  | [Jaguar](cores/Jaguar/files/de25/NOTES.md) |
| Atari Lynx | clk_sys | 64 | 64 | 0 | - | 0 |  | [AtariLynx](cores/AtariLynx/files/de25/NOTES.md) |
| Bally Astrocade | clk_sys | 14.31818 | 14.3181818182 | +0.1270 | at 60 Hz | +0.0274 |  | [Astrocade](cores/Astrocade/files/de25/NOTES.md) |
| Bit Corporation Gamate | clk_sys | 17.732 | 17.732 | 0 | - | 0 |  | [Gamate](cores/Gamate/files/de25/NOTES.md) |
| Emerson Arcadia 2001 | clksys | 35.454539 | 35.4545454545 | +0.1821 | 62.10 | +0.0407 |  | [Arcadia](cores/Arcadia/files/de25/NOTES.md) |
| Sega Saturn | clk_sys, NTSC 320 | 53.7481999 | 53.75 | +33.4914 | at 60 Hz | +7.2341 | NTSC 352 -1.3; PAL same | [Saturn](cores/Saturn/files/de25/NOTES.md) |
| Sega Saturn, with an SDRAM module on JP2 | clk_sys, NTSC 320 | 53.7481999 | 53.75 | +33.4914 | at 60 Hz | +7.2341 | NTSC 352 -1.3; PAL same | [Saturn](cores/Saturn/files/de25/NOTES.md) |
| Super Nintendo / Super Famicom | clk, NTSC build | 21.47727 | 21.4772727273 | +0.1270 | at 60 Hz | +0.0274 | the release has the NTSC clocks only | [SNES](cores/SNES/files/de25/ROUTEA-NOTES.md) |
| Nintendo 64 | VCLK (video), PAL | 49.65653 | 49.655172 | -27.3479 | at 50 Hz | -4.9226 | NTSC +3.2, MPAL -18; CPU clock same (62.5 MHz) | [N64](cores/N64/files/de25/ROUTEA-NOTES.md) |
| NES / Famicom | clk, PAL and Dendy | 26.601712 | 26.602564 | +32.0280 | 50.01 | +5.7662 | NTSC same | [NES](cores/NES/files/docs/DE25-NES.md) |
| PlayStation | clk_vid (video), PAL | 53.203425 | 53.205128 | +32.0092 | at 50 Hz | +5.7617 | NTSC +0.13; CPU clock clk_1x +0.06 | [PSX](cores/PSX/files/de25/NOTES.md) |
| Acorn Atom | clk_sys | 32 | 32 | 0 | - | 0 |  | [AcornAtom](cores/AcornAtom/files/de25/NOTES.md) |
| Altair 8800 | clk_sys | 20 | 20 | 0 | - | 0 |  | [Altair8800](cores/Altair8800/files/de25/NOTES.md) |
| Amstrad CPC 6128 | clk_sys | 64 | 64 | 0 | - | 0 |  | [Amstrad](cores/Amstrad/files/de25/NOTES.md) |
| Amstrad PCW | clk_sys | 64 | 64 | 0 | - | 0 |  | [Amstrad-PCW](cores/Amstrad-PCW/files/de25/NOTES.md) |
| Apple I | clk_sys | 25 | 25 | 0 | - | 0 |  | [Apple-I](cores/Apple-I/files/de25/NOTES.md) |
| Apple IIe | clk_sys | 14.318181 | 14.318181 | 0 | - | 0 |  | [Apple-II](cores/Apple-II/files/de25/NOTES.md) |
| Apple IIgs | clk_sys | 14.318181 | 14.318181 | 0 | - | 0 |  | [Apple-IIgs](cores/Apple-IIgs/files/de25/NOTES.md) |
| Mattel Aquarius | clk_sys | 57.272727 | 57.272727 | 0 | - | 0 |  | [Aquarius](cores/Aquarius/files/de25/NOTES.md) |
| Acorn Archimedes | video clock, VGA modes | 50.35 | 50.350877193 | +17.4219 | 59.94 | +3.7594 | CPU clk_sys and other video modes same | [Archie](cores/Archie/files/de25/NOTES.md) |
| Atari ST/STe | clk_32 | 32.084967 | 32.0849702 | +0.0997 | at 60 Hz | +0.0215 | clk_96 (SDRAM, Viking video) -0.12 | [AtariST](cores/AtariST/files/de25/NOTES.md) |
| BK0011M | clk_sys | 96 | 96 | 0 | - | 0 |  | [BK0011M](cores/BK0011M/files/de25/NOTES.md) |
| Commodore 128 | clk_sys, PAL | 31.527955 | 31.527778 | -5.6141 | at 50 Hz | -1.0105 | NTSC +0.15 | [C128](cores/C128/files/de25/NOTES.md) |
| Commodore 16 and Plus/4 | clk_sys, PAL | 28.375168 | 28.375 | -5.9207 | at 50 Hz | -1.0657 | NTSC +0.13 | [C16](cores/C16/files/de25/NOTES.md) |
| Commodore 64 | clk_sys, PAL | 31.527955 | 31.527778 | -5.6141 | at 50 Hz | -1.0105 | NTSC +0.15 | [C64](cores/C64/files/de25/NOTES.md) |
| TRS-80 Color Computer 2, Dragon 32 | clk_sys | 57.272727 | 57.272727 | 0 | - | 0 |  | [CoCo2](cores/CoCo2/files/de25/NOTES.md) |
| TRS-80 Color Computer 3 | clk_sys | 57.272727 | 57.272727 | 0 | - | 0 |  | [CoCo3](cores/CoCo3/files/de25/NOTES.md) |
| Coleco Adam | clk_sys | 42.666 | 42.666667 | +15.6331 | 59.53 | +3.3503 |  | [ColecoAdam](cores/ColecoAdam/files/de25/NOTES.md) |
| Enterprise 64/128 | clk_sys | 32 | 32 | 0 | - | 0 |  | [Enterprise](cores/Enterprise/files/de25/NOTES.md) |
| Fujitsu FM-7 | clk_sys | 48 | 48 | 0 | - | 0 |  | [FM-7](cores/FM-7/files/de25/NOTES.md) |
| Jupiter Ace | clk_sys | 52 | 52 | 0 | - | 0 |  | [Jupiter](cores/Jupiter/files/de25/NOTES.md) |
| VTech Laser 310 | clk_sys | 42.954545 | 42.954545 | 0 | - | 0 |  | [Laser310](cores/Laser310/files/de25/NOTES.md) |
| Macintosh LC | clk_vid (video), 640x480 | 25.175 | 25.175439 | +17.4379 | at 60 Hz | +3.7666 | 512x384 +7.2; CPU clk_sys same (32.5 MHz) | [MacLC](cores/MacLC/files/de25/NOTES.md) |
| Macintosh Plus | clk_sys | 31.3344 | 31.3344 | 0 | - | 0 |  | [MacPlus](cores/MacPlus/files/de25/NOTES.md) |
| MSX | clk_core | 21.47727 | 21.4772727273 | +0.1270 | at 60 Hz | +0.0274 |  | [MSX](cores/MSX/files/de25/NOTES.md) |
| Oric-1, Oric Atmos | clk_sys | 24 | 24 | 0 | - | 0 |  | [Oric](cores/Oric/files/de25/NOTES.md) |
| NEC PC-8801 mkII SR | clk_ram | 75.892857 | 75.892857 | 0 | - | 0 |  | [PC88](cores/PC88/files/de25/NOTES.md) |
| IBM PCjr | clk_28_636 | 28.636364 | 28.636364 | 0 | - | 0 |  | [PCjr](cores/PCjr/files/de25/NOTES.md) |
| IBM PC/XT | clk_28_636 | 28.636364 | 28.636364 | 0 | - | 0 |  | [PCXT](cores/PCXT/files/de25/NOTES.md) |
| IBM PC/XT with EGA | clk_28_636 | 28.636364 | 28.636364 | 0 | - | 0 |  | [PCXT-EGA](cores/PCXT-EGA/files/de25/NOTES.md) |
| DEC PDP-1 | clk_sys | 50 | 50 | 0 | - | 0 |  | [PDP1](cores/PDP1/files/de25/NOTES.md) |
| Commodore PET 2001 | clk_sys | 56 | 56 | 0 | - | 0 |  | [PET2001](cores/PET2001/files/de25/NOTES.md) |
| Sinclair QL | clk_sys | 84 | 84 | 0 | - | 0 |  | [QL](cores/QL/files/de25/NOTES.md) |
| Sharp MZ | clk_sys | 70.9376 | 70.9375 | -1.4097 | 60.04 | -0.3047 | all modes | [SharpMZ](cores/SharpMZ/files/de25/NOTES.md) |
| Spectravideo SVI-328 | clk_sys | 42.954545 | 42.95454545 | +0.0105 | 59.92 | +0.0023 |  | [SVI328](cores/SVI328/files/de25/NOTES.md) |
| Tandy 1000 | clk_28_636 | 28.636364 | 28.636364 | 0 | - | 0 |  | [Tandy1000](cores/Tandy1000/files/de25/NOTES.md) |
| TI-99/4A | clk_sys | 42.95454 | 42.9545454545 | +0.1270 | 59.92 | +0.0274 | PAL mode uses the same clock | [TI-99_4A](cores/TI-99_4A/files/de25/NOTES.md) |
| TRS-80 Model I | clk_sys | 42.578 | 42.578125 | +2.9358 | 59.91 | +0.6332 |  | [TRS-80](cores/TRS-80/files/de25/NOTES.md) |
| ZX Evolution TS-Conf | clk_sys | 84 | 84 | 0 | - | 0 |  | [TSConf](cores/TSConf/files/de25/NOTES.md) |
| Commodore VIC-20 | clk_sys, PAL | 35.468944 | 35.46875 | -5.4696 | at 50 Hz | -0.9845 | NTSC +0.40 | [VIC20](cores/VIC20/files/de25/NOTES.md) |
| Sharp X68000 | CLK_VIDEO (video), 15/24 kHz | 38.86363 | 38.866397 | +71.1977 | at 60 Hz | +15.3787 | 31 kHz -10; CPU clock same (40 MHz) | [X68000](cores/X68000/files/de25/NOTES.md) |
| Sinclair ZX80/ZX81 | clk_sys | 52 | 52 | 0 | - | 0 |  | [ZX81](cores/ZX81/files/de25/NOTES.md) |
| ZX Spectrum Next | clk_sys | 28 | 28 | 0 | - | 0 |  | [ZXNext](cores/ZXNext/files/de25/NOTES.md) |
| Amiga (Minimig-AGA) | clk_sys, PAL | 28.37515994 | 28.37516404 | +0.1445 | at 50 Hz | +0.0260 | NTSC +0.13 | [Minimig-AGA](cores/Minimig-AGA/files/de25/NOTES.md) |
| Memory test | CLK_VIDEO (video) | 27 | 27 | 0 | - | 0 |  | [MemTest](cores/MemTest/patches/README.md.patch) |
| Menu (MiSTer's start screen) | clk_sys | 100 | 100 | 0 | - | 0 |  | [Menu](cores/Menu/files/de25/NOTES.md) |
| Sega NAOMI | machine and video | 81 | 81 | 0 | - | 0 |  | [NAOMI](cores/NAOMI/files/de25/NOTES.md) |
| Irem M72 | CLK_32M, 57 Hz option | 33.150183 | 33.152174 | +60.0600 | 57 | +12.3243 | 55, 50 and 60 Hz settings same | [IremM72](cores/IremM72/files/de25/NOTES.md) |
| Irem M92 | core clock | 40 | 40 | 0 | - | 0 |  | [IremM92](cores/IremM92/files/de25/NOTES.md) |
| Midway MCR1 | clk_sys | 40 | 40 | 0 | - | 0 |  | [MCR1](cores/MCR1/files/de25/NOTES.md) |
| Midway MCR2 | clk_sys | 40 | 40 | 0 | - | 0 |  | [MCR2](cores/MCR2/files/de25/NOTES.md) |
| Midway MCR3 | clk_sys | 40 | 40 | 0 | - | 0 |  | [MCR3](cores/MCR3/files/de25/NOTES.md) |
| Midway MCR3 Mono | clk_sys | 40 | 40 | 0 | - | 0 |  | [MCR3Mono](cores/MCR3Mono/files/de25/NOTES.md) |
| Midway MCR3 Scroll | clk_sys | 40 | 40 | 0 | - | 0 |  | [MCR3Scroll](cores/MCR3Scroll/files/de25/NOTES.md) |
| Namco Galaga | clk_sys | 18 | 18 | 0 | - | 0 |  | [Galaga](cores/Galaga/files/de25/NOTES.md) |
| Namco Pac-Man hardware | clk_sys | 24.324 | 24.3240003 | +0.0123 | at 60 Hz | +0.0027 |  | [Pacman](cores/Pacman/files/de25/NOTES.md) |
| Nintendo Donkey Kong hardware | clk_sys | 24.573864 | 24.573864 | 0 | - | 0 |  | [DonkeyKong](cores/DonkeyKong/files/de25/NOTES.md) |
| NMK16 hardware: Afega, Gunnail, Macross2 and Raphero boards | clk_sys | 40 | 40 | 0 | - | 0 |  | [NMK16](cores/NMK16/files/de25/NOTES.md) |
| Psikyo 68EC020 hardware | clk_sys | 85.909091 | 85.909091 | 0 | - | 0 |  | [Psikyo](cores/Psikyo/files/de25/NOTES.md) |
| Raiden | clk_sys | 80 | 80 | 0 | - | 0 |  | [Raiden](cores/Raiden/files/de25/NOTES.md) |
| Sammy Atomiswave | machine and video | 81 | 81 | 0 | - | 0 |  | [Atomiswave](cores/Atomiswave/files/de25/NOTES.md) |
| Taito F2 | clk_sys | 53.372 | 53.371997 | -0.0562 | at 60 Hz | -0.0121 |  | [TaitoF2](cores/TaitoF2/files/de25/NOTES.md) |
| Taito Z | clk_sys | 53.372 | 53.371997 | -0.0562 | at 60 Hz | -0.0121 |  | [TaitoZ](cores/TaitoZ/files/de25/NOTES.md) |
| Toaplan 1 | clk_sys | 70 | 70 | 0 | - | 0 |  | [Toaplan1](cores/Toaplan1/files/de25/NOTES.md) |
| Toaplan 2 | clk_sys | 81 | 81 | 0 | - | 0 |  | [Toaplan2](cores/Toaplan2/files/de25/NOTES.md) |
| Toaplan 2 with V25 | clk_sys | 81 | 81 | 0 | - | 0 |  | [ToaplanV25](cores/ToaplanV25/files/de25/NOTES.md) |
| Williams Defender hardware | clk_sys | 6 | 6 | 0 | - | 0 |  | [Defender](cores/Defender/files/de25/NOTES.md) |
| Williams Robotron hardware | clk_sys | 12 | 12 | 0 | - | 0 |  | [Robotron](cores/Robotron/files/de25/NOTES.md) |
| Air Buster | clk_sys | 48 | 48 | 0 | - | 0 |  | [AirBuster](cores/AirBuster/files/de25/NOTES.md) |
| Appoooh, Robo Wres 2001 | CLK_50M | 50 | 50 | 0 | - | 0 |  | [Appoooh](cores/Appoooh/files/de25/NOTES.md) |
| Big Fight | clk_sys | 50 | 50 | 0 | - | 0 |  | [BigFight](cores/BigFight/files/de25/NOTES.md) |
| Daikaiju no Gyakushu | clk_sys | 48 | 48 | 0 | - | 0 |  | [Daikaiju](cores/Daikaiju/files/de25/NOTES.md) |
| Data East 8-bit boards | clk_sys | 48 | 48 | 0 | - | 0 |  | [DEC8](cores/DEC8/files/de25/NOTES.md) |
| Dr. Micro | CLK_50M | 50 | 50 | 0 | - | 0 |  | [DrMicro](cores/DrMicro/files/de25/NOTES.md) |
| Escape Kids | clk_sys | 48 | 48 | 0 | - | 0 |  | [EscapeKids](cores/EscapeKids/files/de25/NOTES.md) |
| Heavy Unit | clk_sys | 48 | 48 | 0 | - | 0 |  | [HeavyUnit](cores/HeavyUnit/files/de25/NOTES.md) |
| I, Robot | video board | 20 | 20 | 0 | - | 0 |  | [irobot](cores/irobot/files/de25/NOTES.md) |
| Ikari III (twin stick) | clk_sys | 72 | 72 | 0 | - | 0 |  | [IkariIII](cores/IkariIII/files/de25/NOTES.md) |
| Konami PWB351024A: The Main Event, Devastators | clk_sys | 48 | 48 | 0 | - | 0 |  | [PWB351024A](cores/PWB351024A/files/de25/NOTES.md) |
| Mad Motor | clk_sys | 60 | 60 | 0 | - | 0 |  | [MadMotor](cores/MadMotor/files/de25/NOTES.md) |
| Mad Planets (twin stick) | clk_sys | 40 | 40 | 0 | - | 0 |  | [MadPlanets](cores/MadPlanets/files/de25/NOTES.md) |
| NARC | clk_sys | 24.158653 | 24.158653 | 0 | - | 0 |  | [NARC](cores/NARC/files/de25/NOTES.md) |
| S.P.Y. - Special Project Y | clk_sys | 48 | 48 | 0 | - | 0 |  | [SPY](cores/SPY/files/de25/NOTES.md) |
| SAR - Search And Rescue (twin stick) | clk_sys | 72 | 72 | 0 | - | 0 |  | [SearchAndRescue](cores/SearchAndRescue/files/de25/NOTES.md) |
| Seta 68000 boards | clk_sys | 96 | 96 | - | - | - | no release yet; the port source gives no difference | [Seta](cores/Seta/files/de25/NOTES.md) |
| Seta DownTown hardware | clk_sys | 96 | 96 | 0 | - | 0 |  | [SetaDowntown](cores/SetaDowntown/files/de25/NOTES.md) |
| Sheriff | clk_sys | 50.4 | 50.4 | 0 | - | 0 |  | [Nintendo8080](cores/Nintendo8080/files/de25/NOTES.md) |
| Smash T.V. | clk_sys | 24.158653 | 24.158653 | 0 | - | 0 |  | [SmashTV](cores/SmashTV/files/de25/NOTES.md) |
| Steel Force, Mortal Race | clk_sys | 45.6 | 45.6 | 0 | - | 0 |  | [SteelForce](cores/SteelForce/files/de25/NOTES.md) |
| SunA 8-bit: Hard Head, Hard Head 2, Brick Zone | clk_sys | 24 | 24 | 0 | - | 0 |  | [Suna8bit](cores/Suna8bit/files/de25/NOTES.md) |
| Taito SJ: Front Line, The Tin Star, Wild Western | clk_sys | 48 | 48 | 0 | - | 0 |  | [FrontLine](cores/FrontLine/files/de25/NOTES.md) |
| The Simpsons | clk_sys | 48 | 48 | 0 | - | 0 |  | [Simpsons](cores/Simpsons/files/de25/NOTES.md) |
| ThunderJaws | clk_sys | 42.954545 | 42.954545 | 0 | - | 0 |  | [ThunderJaws](cores/ThunderJaws/files/de25/NOTES.md) |
| Time Soldiers (twin stick) | clk_sys | 72 | 72 | 0 | - | 0 |  | [TimeSoldiers](cores/TimeSoldiers/files/de25/NOTES.md) |
| Total Carnage | clk_sys | 24.158653 | 24.158653 | 0 | - | 0 |  | [SmashTV](cores/SmashTV/files/de25/NOTES.md) |
| Tumble Pop hardware | clk_sys | 48 | 48 | 0 | - | 0 |  | [TUMBLE](cores/TUMBLE/files/de25/NOTES.md) |
| Universal Mr. Do's Castle hardware | clk_sys | 49.152 | 49.152 | 0 | - | 0 |  | [DoCastle](cores/DoCastle/files/de25/NOTES.md) |
| Xybots | clk_sys | 57.272727 | 57.272727 | 0 | - | 0 |  | [Xybots](cores/Xybots/files/de25/NOTES.md) |
| jt1942 | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jt1943 | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jt88game | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtajax | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtaliens | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtarblst | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtbiocom | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtblkout | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtbtiger | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtbubl | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtcal50 | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtcastle | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtcircus | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtcommnd | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtcomsc | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtcontra | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtcop | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtcps1 | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtcps15 | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtcps2 | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtdd | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtdd2 | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtddrbl | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtexed | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtflane | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtflstory | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtfround | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtgae1 | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtgaiden | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtgng | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtgrad3 | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtgunsmk | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtkarnov | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtkchamp | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtkicker | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtkiwi | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtkunio | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtlabrun | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtmidres | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtmikie | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtmx5k | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtninja | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtoutrun | clk, JTFRAME pll6293 | 50.347222 | 50.347222 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtpaclan | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtpang | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtparoda | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtpinpon | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtpktgal | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtriders | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtroadf | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtroc | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtroller | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtrumble | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jts16 | clk, JTFRAME pll6293 | 50.347222 | 50.347222 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jts16b | clk, JTFRAME pll6293 | 50.347222 | 50.347222 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jts18 | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtsarms | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtsbaskt | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtsectnz | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtsf | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtshanon | clk, JTFRAME pll6293 | 50.347222 | 50.347222 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtshouse | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtsimson | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtskykid | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtslyspy | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtthundr | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jttmnt | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jttoki | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jttora | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jttrack | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jttrojan | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jttwin16 | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtvigil | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtwc | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtwwfss | clk, JTFRAME pll6000 | 48 | 48 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |
| jtyiear | clk, JTFRAME pll6144 | 49.147727 | 49.147727 | 0 | - | 0 |  | [pll.tbl](https://github.com/mcfbytes/jtcores/blob/de25/modules/jtframe/target/de25/pll.tbl) |

# MiSTer cores for the DE25-Nano

Ports of [MiSTer](https://github.com/MiSTer-devel) cores to the **Terasic DE25-Nano** (Agilex 5). They run with the
[DE25-Nano image of Buildroot_MiSTer](https://github.com/mcfbytes/Buildroot_MiSTer); they do not run on a DE10-Nano.

**Everything here is early test software.** The table says what was tried on the board. "Starts" means that the core shows
the right picture or runs a game or program; its sound, controls and saves may still have faults. Please report faults
[here](../../issues), not to the authors of the original cores.

The work is that of the original cores' authors. This repository only adds what the other board needs.

## Install

Take the newest release of a core and copy its **two** files, `.rbf` and `.json`, into the folder in the table. Keep their
names: the `.json` names the `.rbf`. Games are not included, and neither are the ROM or BIOS files
that the original core loads from the card; they go where that core wants them. Some cores have system ROMs built in, as the
original MiSTer cores do.

### Automatic updates

The MiSTer Downloader (`Scripts/update.sh`) keeps these cores up to date when `/media/fat/downloader.ini` has this section:

```ini
[MiSTer]
filter = !cores !mister-firmware !unstable !dualsdram !mra
update_linux = false

[de25_nano_cores]
db_url = https://mcfbytes.github.io/MiSTer-de25-ports/g1/db.json
filter = all
```

Keep the `[MiSTer]` lines: other MiSTer databases hold files for the DE10-Nano, and without these lines they replace the
DE25-Nano's own. The games of the arcade cores (MRA files) come with the cores. More, and what to do with a card that has no `Scripts` folder:
[Updates on the DE25-Nano](https://github.com/mcfbytes/Buildroot_MiSTer/blob/master/docs/user/de25-updates.md).

## Cores

The update list holds 213 core files: 130 arcade, 44 computer, 38 console and 1 utility. The tables have 210 released cores:
the NMK16 row stands for four files, the Menu is in the tables but not in the list, and
[ZX Spectrum](https://github.com/MikhailZhukov/ZX-Spectrum_MISTer), a release by its own author, is in the list but not in the tables.

The column "speed vs. DE10" compares the clock that sets each core's speed and frame rate with the same core's clock on the DE10-Nano.
1 ppm is about 0.2 frames per hour at 60 Hz; + means that the DE25-Nano is faster. It is calculated from the PLL settings, not measured on a board,
and each board's crystal has its own tolerance, usually far larger: see [How exact is a clock?](#how-exact-is-a-clock) at the end. For a core with several modes the column has the
largest difference: on the NES and the PlayStation, for example, it applies to PAL only, and NTSC is within 0.2 ppm. Figures and modes: [de25-clocks.md](de25-clocks.md).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/clocks-dark.svg">
  <img src="img/clocks-light.svg" width="820" alt="Cores by clock difference from the DE10-Nano: same clock 168, under 1 ppm 21, 1 to 10 ppm 9, 10 to 20 ppm 4, 20 to 40 ppm 6, over 40 ppm 2">
</picture>

The picture counts the released cores in the tables below. `img/clocks.py` draws it again from de25-clocks.md.

Original hardware varies too: a standard crystal sold today may be ±50 ppm off when new, and ±50 ppm more over temperature. 208 of the 210 cores are within ±50 ppm of the DE10-Nano. The two outside are the
Sharp X68000 (+71 ppm, 15 and 24 kHz picture modes only) and Irem M72 (+60 ppm, 57 Hz option only). A future core can get one difficult clock to within 5.3 ppm, usually far closer, by using two PLLs in a row; a core
with several such clocks may keep an error of tens of ppm on the others. More: [How exact is a clock?](#how-exact-is-a-clock), [the mathematics](clock-math.md) and, for porting, [how to fit a set of clocks](clock-fitting.md).

### Consoles and handhelds

| core | folder on the card | tried on the board | original | speed vs. DE10 | port |
|---|---|---|---|---|---|
| [3DO](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-3do-20261225) | `_Console` | starts | [3DO](https://github.com/MiSTer-devel/3DO_MiSTer/tree/2cf05834f4ad5eb1cea52d7c01157295c383d5ff) | +2.2 ppm, +0.48 frames/h | [notes](cores/3DO/files/de25/NOTES.md) |
| [Entex Adventure Vision](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-adventurevision-20261225) | `_Console` | starts | [AdventureVision](https://github.com/MiSTer-devel/AdventureVision_MiSTer/tree/aaae2791a633dc87b86f350f8137c9b81c00d80d) | same | [notes](cores/AdventureVision/files/de25/NOTES.md) |
| [Atari 7800](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-atari7800-20261225) | `_Console` | starts, sound, controls | [Atari7800](https://github.com/MiSTer-devel/Atari7800_MiSTer/tree/7bd1fde6a0c17afcbff4c6a22536432bd16d7a29) | -5.6 ppm, -1.0 frames/h | [notes](cores/Atari7800/files/de25/NOTES.md) |
| [AY-3-8500 (Pong on a chip)](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-ay-3-8500-20261225) | `_Console` | starts | [AY-3-8500](https://github.com/MiSTer-devel/AY-3-8500-MiSTer/tree/258823577868d6b039cd2d2f226cc08898ac5f5a) | same | [notes](cores/AY-3-8500/files/de25/NOTES.md) |
| [Philips CD-i](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-cdi-20261225) | `_Console` | starts | [CDi](https://github.com/MiSTer-devel/CDi_MiSTer/tree/5f4cc9efa64591e2410844391f9fa2ffba645ca5) | same | [notes](cores/CDi/files/de25/NOTES.md) |
| [Fairchild Channel F](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-channelf-20261225) | `_Console` | starts | [ChannelF](https://github.com/MiSTer-devel/ChannelF_MiSTer/tree/173e094ccc1864124e97bccfd54361ac44513dde) | +0.13 ppm, +0.027 frames/h | [notes](cores/ChannelF/files/de25/NOTES.md) |
| [ColecoVision, SG-1000](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-colecovision-20261225) | `_Console` | starts | [ColecoVision](https://github.com/MiSTer-devel/ColecoVision_MiSTer/tree/af4d36f3440a2b77f75944ad931f8f58622d12a6) | +16 ppm, +3.4 frames/h | [notes](cores/ColecoVision/files/de25/NOTES.md) |
| [VTech CreatiVision](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-creativision-20261225) | `_Console` | starts | [CreatiVision](https://github.com/MiSTer-devel/CreatiVision_MiSTer/tree/6d1b2ff52892873702de39c9ab0d01e8373fdb99) | same | [notes](cores/CreatiVision/files/de25/NOTES.md) |
| [Game & Watch](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-gameandwatch-20261225) | `_Console` | starts, controls | [GameAndWatch](https://github.com/MiSTer-devel/GameAndWatch_MiSTer/tree/482e2a15e6de62fc5c77d7fd05f5d1069d60b1d0) | -0.21 ppm, -0.045 frames/h | [notes](cores/GameAndWatch/files/de25/NOTES.md) |
| [Game Boy, Game Boy Color](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-gameboy-20261225) | `_Console` | starts, sound, controls | [Gameboy](https://github.com/MiSTer-devel/Gameboy_MiSTer/tree/f6796f3a021db61f804c3151678941ce4d74a3b9) | -0.048 ppm, -0.010 frames/h | [notes](cores/Gameboy/files/de25/NOTES.md) |
| [Intellivision](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-intv-20261225) | `_Console` | starts | [Intv](https://github.com/MiSTer-devel/Intv_MiSTer/tree/808bbcb4acf30950b7c33144571be2fc95a3498c) | +0.13 ppm, +0.027 frames/h | [notes](cores/Intv/files/de25/NOTES.md) |
| [Mega Drive / Genesis, Master System](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-megadrive-20261226) | `_Console` | starts, sound, controls | [MegaDrive](https://github.com/MiSTer-devel/MegaDrive_MiSTer/tree/c6efd166c6fb960d82eafba8de8451b73ecaab40) | -0.15 ppm, -0.026 frames/h | [notes](cores/MegaDrive/files/de25/NOTES.md) |
| [Neo Geo](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-neogeo-20261225) | `_Console` | starts, sound | [NeoGeo](https://github.com/MiSTer-devel/NeoGeo_MiSTer/tree/ffaab14cd6cc8683bcf88b710cb7d52934f0ec68) | +0.017 ppm, less than 0.01 frames/h | [notes](cores/NeoGeo/files/de25/NOTES.md) |
| [Magnavox Odyssey 2 / Videopac](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-odyssey2-20261225) | `_Console` | starts | [Odyssey2](https://github.com/MiSTer-devel/Odyssey2_MiSTer/tree/3ea6a6119e7d55e3c485f77e51c7d083ec2e1f7e) | -5.7 ppm, -1.0 frames/h | [notes](cores/Odyssey2/files/de25/NOTES.md) |
| [Pokémon Mini](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-pokemonmini-20261225) | `_Console` | starts | [PokemonMini](https://github.com/MiSTer-devel/PokemonMini_MiSTer/tree/4c0baf3008f33b192a548d20a5d2995384020685) | same | [notes](cores/PokemonMini/files/de25/NOTES.md) |
| [RCA Studio II](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-studioii-20261225) | `_Console` | starts | [StudioII](https://github.com/MiSTer-devel/StudioII_MiSTer/tree/767d914c027ea83201ae9ac7aec03b9aec0fac6c) | same | [notes](cores/StudioII/files/de25/NOTES.md) |
| [Epoch Super Cassette Vision](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-supercassettevision-20261225) | `_Console` | starts, controls | [SuperCassetteVision](https://github.com/MiSTer-devel/SuperCassetteVision_MiSTer/tree/16e5bf752cac87baceeb39bc9cd3264f4f9be93e) | same | [notes](cores/SuperCassetteVision/files/de25/NOTES.md) |
| [Watara Supervision](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-supervision-20261225) | `_Console` | starts | [SuperVision](https://github.com/MiSTer-devel/SuperVision_MiSTer/tree/1f02b7b6250ba5f9571f61552f46b3ec5e692cbf) | same | [notes](cores/SuperVision/files/de25/NOTES.md) |
| [TurboGrafx-16 / PC Engine](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-turbografx16-20261226) | `_Console` | starts, sound, controls; open: [the sound chip's LFO](cores/TurboGrafx16/files/de25/NOTES.md#vhdl), not yet compared with the DE10-Nano | [TurboGrafx16](https://github.com/MiSTer-devel/TurboGrafx16_MiSTer/tree/604c8c720826a8114d42942a3836eafb3d6675c9) | same | [notes](cores/TurboGrafx16/files/de25/NOTES.md) |
| [Interton VC 4000](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-vc4000-20261225) | `_Console` | starts | [VC4000](https://github.com/MiSTer-devel/VC4000_MiSTer/tree/2d12fc027a99b080af09668695fd0e32df7e071e) | +0.18 ppm, +0.039 frames/h | [notes](cores/VC4000/files/de25/NOTES.md) |
| [Virtual Boy](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-virtualboy-20261225) | `_Console` | starts | [VirtualBoy](https://github.com/MiSTer-devel/VirtualBoy_MiSTer/tree/d0baa2f59d1ace195796f3b4f9993c6ebb6cdb4e) | same | [notes](cores/VirtualBoy/files/de25/NOTES.md) |
| [WonderSwan, WonderSwan Color](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-wonderswan-20261225) | `_Console` | starts | [WonderSwan](https://github.com/MiSTer-devel/WonderSwan_MiSTer/tree/c964245dcc99e430c38bbdc39de6db840a691f75) | same | [notes](cores/WonderSwan/files/de25/NOTES.md) |
| [Master System, Game Gear](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-sms-20261228) | `_Console` | starts, sound, controls | [SMS](https://github.com/MiSTer-devel/SMS_MiSTer/tree/bb77fbd8deca57e384d276e0ddb0454ee0242d32) | -0.35 ppm, -0.064 frames/h | [notes](cores/SMS/files/de25/NOTES.md) |
| [Neo Geo Pocket, Neo Geo Pocket Color](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-ngpc-20261228) | `_Console` | starts, sound, controls | [NGPC](https://github.com/MiSTer-devel/NGPC_MiSTer/tree/238299fd4c128406d506daa787e5b6abf92915ad) | same | [notes](cores/NGPC/files/de25/NOTES.md) |
| [Super Game Boy](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-sgb-20261228) | `_Console` | starts, sound, controls | [SGB](https://github.com/MiSTer-devel/SGB_MiSTer/tree/128954b1756d47c592e162abf3d9e24c500ed374) | +0.13 ppm, +0.027 frames/h | [notes](cores/SGB/files/de25/NOTES.md) |
| [Game Boy Advance](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-gba-20261228) | `_Console` | starts, sound, controls | [GBA](https://github.com/MiSTer-devel/GBA_MiSTer/tree/93790a023395bbd90e5eaf4dfb2cb5910afd55f5) | +33 ppm, +7.2 frames/h | [notes](cores/GBA/files/de25/NOTES.md) |
| [Mega CD / Sega CD](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-megacd-20261228) | `_Console` | starts, sound, controls | [MegaCD](https://github.com/MiSTer-devel/MegaCD_MiSTer/tree/a3a3da81d04b22533def34f26eb9d748be9d2d0c) | +0.13 ppm, +0.027 frames/h | [notes](cores/MegaCD/files/de25/NOTES.md) |
| [Atari Jaguar](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-jaguar-20261228) | `_Console` | starts, sound, controls | [Jaguar](https://github.com/MiSTer-devel/Jaguar_MiSTer/tree/f6c847f02059179bc4feb5aa4fdb25f951d4ca39) | same | [notes](cores/Jaguar/files/de25/NOTES.md) |
| [Atari Lynx](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-atarilynx-20261228) | `_Console` | starts, sound, controls | [AtariLynx](https://github.com/MiSTer-devel/AtariLynx_MiSTer/tree/fa30cfcf67c2464f2ef83a88561a8b42f13f02d2) | same | [notes](cores/AtariLynx/files/de25/NOTES.md) |
| [Bally Astrocade](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-astrocade-20261228) | `_Console` | starts, sound, keypad on a keyboard | [Astrocade](https://github.com/MiSTer-devel/Astrocade_MiSTer/tree/5173e5078933769095813ce8edb7fd2f574755cf) | +0.13 ppm, +0.027 frames/h | [notes](cores/Astrocade/files/de25/NOTES.md) |
| [Bit Corporation Gamate](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-gamate-20261228) | `_Console` | starts, sound, controls | [Gamate](https://github.com/MiSTer-devel/Gamate_MiSTer/tree/8966eaa296e442b1bf5632a0079141807ad669ae) | same | [notes](cores/Gamate/files/de25/NOTES.md) |
| [Emerson Arcadia 2001](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-arcadia-20261228) | `_Console` | starts, sound, controls | [Arcadia](https://github.com/MiSTer-devel/Arcadia_MiSTer/tree/b18a02f43b116b21b57f25e0d608e2b321a7f501) | +0.18 ppm, +0.041 frames/h | [notes](cores/Arcadia/files/de25/NOTES.md) |
| [Sega Saturn](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-saturn-20261230) | `_Console` | starts, controls | [Saturn](https://github.com/MiSTer-devel/Saturn_MiSTer/tree/964714a0655ca10321c735da2dfb7d828d9966e0) | +33 ppm, +7.2 frames/h | [notes](cores/Saturn/files/de25/NOTES.md); the port here is newer, the release has its own exact source |
| [Sega Saturn, with an SDRAM module on JP2](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-saturn-dual-20261230) | `_Console` | starts, as `Saturn_DualSDRAM`. Does not replace the single build if you have no module | [Saturn](https://github.com/MiSTer-devel/Saturn_MiSTer/tree/964714a0655ca10321c735da2dfb7d828d9966e0) | +33 ppm, +7.2 frames/h | [notes](cores/Saturn/files/de25/NOTES.md) |
| [Super Nintendo / Super Famicom](https://github.com/mcfbytes/SNES_MiSTer/releases/tag/de25-snes-20261225) | `_Console` | starts, sound, controls | [SNES](https://github.com/MiSTer-devel/SNES_MiSTer/tree/03fd65267b8fade7436e4680778dc0ed846985cc) | +0.13 ppm, +0.027 frames/h | [notes](cores/SNES/files/de25/ROUTEA-NOTES.md) |
| [Nintendo 64](https://github.com/mcfbytes/N64_MiSTer/releases/tag/de25-n64-20261230) | `_Console` | starts, controls, saves; sound with the release before | [N64](https://github.com/MiSTer-devel/N64_MiSTer/tree/5725381706e0710c1eb6d38b46f6675fc05a12ce) | -27 ppm, -4.9 frames/h | [notes](cores/N64/files/de25/ROUTEA-NOTES.md) |
| [NES / Famicom](https://github.com/mcfbytes/NES_MiSTer/releases/tag/de25-nes-20261226) | `_Console` | starts, sound, controls, saves | [NES](https://github.com/MiSTer-devel/NES_MiSTer/tree/ea777285778d91c05ae4001e61acd490985960da) | +32 ppm, +5.8 frames/h | [notes](cores/NES/files/docs/DE25-NES.md) |
| [PlayStation](https://github.com/mcfbytes/PSX_MiSTer/releases/tag/de25-psx-20261230) | `_Console` | starts, controls, saves; sound with the release before | [PSX](https://github.com/MiSTer-devel/PSX_MiSTer/tree/63e2dd67b9524312af0c26c0ea8280f1ec010e96) | +32 ppm, +5.8 frames/h | [notes](cores/PSX/files/de25/NOTES.md) |

Two of these need a word more:

- **Nintendo 64:** no cheats on the DE25-Nano. The original core's README lists them, but
  the memory they change is on another chip here, which Main does not reach. The menu has no cheat entries.
- **PlayStation:** needs the Main of the DE25 image [`de25-test-20261226`](https://github.com/mcfbytes/Buildroot_MiSTer/releases/tag/de25-test-20261226)
  or later. Controllers, the menu, the disc and the memory cards use only this framework's fast paths here, so an older or
  another Main may start the core and leave them dead.

### Computers

| core | folder on the card | tried on the board | original | speed vs. DE10 | port |
|---|---|---|---|---|---|
| [Acorn Atom](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-acornatom-20261225) | `_Computer` | starts | [AcornAtom](https://github.com/MiSTer-devel/AcornAtom_MiSTer/tree/83e204883a92d4662e9b86c8c0fae59cadf14813) | same | [notes](cores/AcornAtom/files/de25/NOTES.md) |
| [Altair 8800](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-altair8800-20261225) | `_Computer` | starts | [Altair8800](https://github.com/MiSTer-devel/Altair8800_Mister/tree/a142e9f74b73094c13adca8b9b7d476a3f18d449) | same | [notes](cores/Altair8800/files/de25/NOTES.md) |
| [Amstrad CPC 6128](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-amstrad-20261225) | `_Computer` | starts | [Amstrad](https://github.com/MiSTer-devel/Amstrad_MiSTer/tree/6c2c39b6607fc870f5b60ca893c40fb9c873c81f) | same | [notes](cores/Amstrad/files/de25/NOTES.md) |
| [Amstrad PCW](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-amstrad-pcw-20261225) | `_Computer` | starts | [Amstrad-PCW](https://github.com/MiSTer-devel/Amstrad-PCW_MiSTer/tree/08fe13ce46042edd062eb550862436cc7641dcee) | same | [notes](cores/Amstrad-PCW/files/de25/NOTES.md) |
| [Apple I](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-apple-i-20261225) | `_Computer` | starts | [Apple-I](https://github.com/MiSTer-devel/Apple-I_MiSTer/tree/56159e3bbbb6b450853edf18cdf55ea019daab4a) | same | [notes](cores/Apple-I/files/de25/NOTES.md) |
| [Apple IIe](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-apple-ii-20261225) | `_Computer` | starts | [Apple-II](https://github.com/MiSTer-devel/Apple-II_MiSTer/tree/ffc248a0bfa032696de3b4d315e77bc7881b4a42) | same | [notes](cores/Apple-II/files/de25/NOTES.md) |
| [Apple IIgs](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-apple-iigs-20261226) | `_Computer` | starts | [Apple-IIgs](https://github.com/MiSTer-devel/Apple-IIgs_MiSTer/tree/7adecdeaabd8bf00598bd8007f01fa2cc3bfbc63) | same | [notes](cores/Apple-IIgs/files/de25/NOTES.md) |
| [Mattel Aquarius](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-aquarius-20261225) | `_Computer` | starts | [Aquarius](https://github.com/MiSTer-devel/Aquarius_MISTer/tree/78a8a44488a8b9b9e8715d591e57a9355c981361) | same | [notes](cores/Aquarius/files/de25/NOTES.md) |
| [Acorn Archimedes](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-archie-20261231) | `_Computer` | starts, hard disk and floppy | [Archie](https://github.com/MiSTer-devel/Archie_MiSTer/tree/f12623a9f2dbb080fdf5f0302ad715b375633c92) | +17 ppm, +3.8 frames/h | [notes](cores/Archie/files/de25/NOTES.md) |
| [Atari ST/STe](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-atarist-20261225) | `_Computer` | starts | [AtariST](https://github.com/MiSTer-devel/AtariST_MiSTer/tree/9c66425f55d17262993d668399c63c56efc8f18d) | +0.10 ppm, +0.022 frames/h | [notes](cores/AtariST/files/de25/NOTES.md) |
| [BK0011M](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-bk0011m-20261225) | `_Computer` | starts | [BK0011M](https://github.com/MiSTer-devel/BK0011M_MiSTer/tree/dbb4ffd35dfc7305e4bdf35b90ec194f8a1e7694) | same | [notes](cores/BK0011M/files/de25/NOTES.md) |
| [Commodore 128](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-c128-20261225) | `_Computer` | starts | [C128](https://github.com/MiSTer-devel/C128_MiSTer/tree/cbc0aa4913f7390aec1a21e9493bd60449896094) | -5.6 ppm, -1.0 frames/h | [notes](cores/C128/files/de25/NOTES.md) |
| [Commodore 16 and Plus/4](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-c16-20261225) | `_Computer` | starts | [C16](https://github.com/MiSTer-devel/C16_MiSTer/tree/0f48b996c286347ff4ecf96bcde66348d40f22a3) | -5.9 ppm, -1.1 frames/h | [notes](cores/C16/files/de25/NOTES.md) |
| [Commodore 64](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-c64-20261225) | `_Computer` | starts | [C64](https://github.com/MiSTer-devel/C64_MiSTer/tree/ba3d7934d4e1720af0115244e34425f0e2e8f4b5) | -5.6 ppm, -1.0 frames/h | [notes](cores/C64/files/de25/NOTES.md) |
| [TRS-80 Color Computer 2, Dragon 32](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-coco2-20261225) | `_Computer` | starts | [CoCo2](https://github.com/MiSTer-devel/CoCo2_MiSTer/tree/976a83bb4ff5329a96a31a8d47a277bcd9851c4c) | same | [notes](cores/CoCo2/files/de25/NOTES.md) |
| [TRS-80 Color Computer 3](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-coco3-20261225) | `_Computer` | starts | [CoCo3](https://github.com/MiSTer-devel/CoCo3_MiSTer/tree/8b8cf72d1fb4de1d05345de8d5b92ec2d500fcd2) | same | [notes](cores/CoCo3/files/de25/NOTES.md) |
| [Coleco Adam](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-colecoadam-20261225) | `_Computer` | starts | [ColecoAdam](https://github.com/MiSTer-devel/ColecoAdam_MiSTer/tree/a674b351430840bc16ea51525945ac5dd0eb68d7) | +16 ppm, +3.4 frames/h | [notes](cores/ColecoAdam/files/de25/NOTES.md) |
| [Enterprise 64/128](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-enterprise-20261225) | `_Computer` | starts | [Enterprise](https://github.com/MiSTer-devel/Enterprise_MiSTer/tree/86ed4fd6ac659cad58ce4d1c40042d02db98fa64) | same | [notes](cores/Enterprise/files/de25/NOTES.md) |
| [Fujitsu FM-7](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-fm-7-20261225) | `_Computer` | starts | [FM-7](https://github.com/MiSTer-devel/FM-7_MiSTer/tree/edf37e26673854c47e7ace5ce76052c04d1c1dec) | same | [notes](cores/FM-7/files/de25/NOTES.md) |
| [Jupiter Ace](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-jupiter-20261225) | `_Computer` | starts | [Jupiter](https://github.com/MiSTer-devel/Jupiter_MiSTer/tree/7873bdae683ae2956da068556ccf7a11c6dfb575) | same | [notes](cores/Jupiter/files/de25/NOTES.md) |
| [VTech Laser 310](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-laser310-20261225) | `_Computer` | starts | [Laser310](https://github.com/MiSTer-devel/Laser310_MiSTer/tree/333acf25f43ddd8d1aa1a7041468032e5813250a) | same | [notes](cores/Laser310/files/de25/NOTES.md) |
| [Macintosh LC](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-maclc-20261225) | `_Computer` | starts | [MacLC](https://github.com/MiSTer-devel/MacLC_MiSTer/tree/0b6db885a8554ba060aeb6a415fd2f8760387682) | +17 ppm, +3.8 frames/h | [notes](cores/MacLC/files/de25/NOTES.md) |
| [Macintosh Plus](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-macplus-20261225) | `_Computer` | starts | [MacPlus](https://github.com/MiSTer-devel/MacPlus_MiSTer/tree/abfd64a1029b88f97963000666010ce6b04b186f) | same | [notes](cores/MacPlus/files/de25/NOTES.md) |
| [MSX](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-msx-20261225) | `_Computer` | starts | [MSX](https://github.com/MiSTer-devel/MSX_MiSTer/tree/0aac8a51d36db9fb8ea3cf8cafa68131946982bb) | +0.13 ppm, +0.027 frames/h | [notes](cores/MSX/files/de25/NOTES.md) |
| [Oric-1, Oric Atmos](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-oric-20261225) | `_Computer` | starts | [Oric](https://github.com/MiSTer-devel/Oric_MiSTer/tree/c4cf449821b8a3bf2e3538739248ae29d30b8733) | same | [notes](cores/Oric/files/de25/NOTES.md) |
| [NEC PC-8801 mkII SR](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-pc88-20261225) | `_Computer` | starts | [PC88](https://github.com/MiSTer-devel/PC88_MiSTer/tree/44d2f531037015aaf1802ac0214e326e57207724) | same | [notes](cores/PC88/files/de25/NOTES.md) |
| [IBM PCjr](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-pcjr-20261225) | `_Computer` | starts | [PCjr](https://github.com/MiSTer-devel/PCjr_MiSTer/tree/0c3e124bd36ae9b013036eadec0bb84bc2f5a377) | same | [notes](cores/PCjr/files/de25/NOTES.md) |
| [IBM PC/XT](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-pcxt-20261231) | `_Computer` | starts, hard disk and floppy | [PCXT](https://github.com/MiSTer-devel/PCXT_MiSTer/tree/bd02ffabf1f45bf4a19efbfd482f86188229c67d) | same | [notes](cores/PCXT/files/de25/NOTES.md) |
| [IBM PC/XT with EGA](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-pcxt-ega-20261231) | `_Computer` | starts, hard disk and floppy | [PCXT-EGA](https://github.com/MiSTer-devel/PCXT-EGA_MiSTer/tree/c6b4dc8107bade3f41d94599720bd82706331c4e) | same | [notes](cores/PCXT-EGA/files/de25/NOTES.md) |
| [DEC PDP-1](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-pdp1-20261225) | `_Computer` | starts | [PDP1](https://github.com/MiSTer-devel/PDP1_MiSTer/tree/b8059feb429dd4a3b87c538e677b8caadef4c99b) | same | [notes](cores/PDP1/files/de25/NOTES.md) |
| [Commodore PET 2001](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-pet2001-20261225) | `_Computer` | starts | [PET2001](https://github.com/MiSTer-devel/PET2001_MiSTer/tree/cc95c2975649c2b878c5d46e50c48d01dc7a97f7) | same | [notes](cores/PET2001/files/de25/NOTES.md) |
| [Sinclair QL](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-ql-20261225) | `_Computer` | starts | [QL](https://github.com/MiSTer-devel/QL_MiSTer/tree/1844a2a9d9eaaa50c5dd34a3520cb07c5e27dfd6) | same | [notes](cores/QL/files/de25/NOTES.md) |
| [Sharp MZ](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-sharpmz-20261225) | `_Computer` | starts | [SharpMZ](https://github.com/MiSTer-devel/SharpMZ_MiSTer/tree/67d5d92fdb9e1ed3b973e94c17d598b6dce7adb7) | -1.4 ppm, -0.30 frames/h | [notes](cores/SharpMZ/files/de25/NOTES.md) |
| [Spectravideo SVI-328](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-svi328-20261225) | `_Computer` | starts | [SVI328](https://github.com/MiSTer-devel/SVI328_MiSTer/tree/b61a72fdc0b9b99f26e11f6bfa85fb1b7a5b46e3) | +0.010 ppm, less than 0.01 frames/h | [notes](cores/SVI328/files/de25/NOTES.md) |
| [Tandy 1000](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-tandy1000-20261231) | `_Computer` | starts, hard disk and floppy | [Tandy1000](https://github.com/MiSTer-devel/Tandy1000_MiSTer/tree/f160597ba465a2c35c0e1115a2e21bb41401be90) | same | [notes](cores/Tandy1000/files/de25/NOTES.md) |
| [TI-99/4A](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-ti-99-4a-20261225) | `_Computer` | starts | [TI-99_4A](https://github.com/MiSTer-devel/TI-99_4A_MiSTer/tree/b25e6f40c48671580ca09eb54502f10496136bec) | +0.13 ppm, +0.027 frames/h | [notes](cores/TI-99_4A/files/de25/NOTES.md) |
| [TRS-80 Model I](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-trs-80-20261225) | `_Computer` | starts | [TRS-80](https://github.com/MiSTer-devel/TRS-80_MiSTer/tree/bec5f720fabb0c930d8173a27779f4582c649b4e) | +2.9 ppm, +0.63 frames/h | [notes](cores/TRS-80/files/de25/NOTES.md) |
| [ZX Evolution TS-Conf](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-tsconf-20261225) | `_Computer` | starts | [TSConf](https://github.com/MiSTer-devel/TSConf_MiSTer/tree/a625a30910bea31baaa3511d74ceec070547e8eb) | same | [notes](cores/TSConf/files/de25/NOTES.md) |
| [Commodore VIC-20](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-vic20-20261225) | `_Computer` | starts | [VIC20](https://github.com/MiSTer-devel/VIC20_MiSTer/tree/4386b362bf2ee31f5de432dc01f3302aa7fd502e) | -5.5 ppm, -0.98 frames/h | [notes](cores/VIC20/files/de25/NOTES.md) |
| [Sharp X68000](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-x68000-20261225) | `_Computer` | starts; open: [some text RAM reads](cores/X68000/files/de25/NOTES.md#open-questions-for-the-owner) take longer than on the DE10-Nano | [X68000](https://github.com/MiSTer-devel/X68000_MiSTer/tree/4ed1454d6ae6e04249e46a5cfe269399f307c9cc) | +71 ppm, +15 frames/h | [notes](cores/X68000/files/de25/NOTES.md) |
| [Sinclair ZX80/ZX81](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-zx81-20261225) | `_Computer` | starts | [ZX81](https://github.com/MiSTer-devel/ZX81_MiSTer/tree/9b24af6d924f9032ddd4a7dee9cd52ba97d41bd2) | same | [notes](cores/ZX81/files/de25/NOTES.md) |
| [ZX Spectrum Next](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-zxnext-20261225) | `_Computer` | starts | [ZXNext](https://github.com/MiSTer-devel/ZXNext_MISTer/tree/7daebd1983ec4d04f4d22541d2f52d92badbbe5f) | same | [notes](cores/ZXNext/files/de25/NOTES.md) |
| [Amiga (Minimig-AGA)](https://github.com/mcfbytes/Minimig-AGA_MiSTer/releases/tag/de25-minimig-20261230) | `_Computer` | starts, controls | [Minimig-AGA](https://github.com/MiSTer-devel/Minimig-AGA_MiSTer/tree/484b1b9042684a97decaa1f4caea3f916484e580) | +0.14 ppm, +0.026 frames/h | [notes](cores/Minimig-AGA/files/de25/NOTES.md) |

### Utilities

| core | folder on the card | tried on the board | original | speed vs. DE10 | port |
|---|---|---|---|---|---|
| [Memory test](https://github.com/mcfbytes/MemTest_MiSTer/releases/tag/de25-memtest-20261225) | `_Utility` | runs, no errors | [MemTest](https://github.com/MiSTer-devel/MemTest_MiSTer/tree/86f89561b325d329ab96dfa6097d895e79ded36a) | same | [notes](cores/MemTest/patches/README.md.patch) |
| [Menu (MiSTer's start screen)](https://github.com/mcfbytes/Menu_MiSTer/releases/tag/de25-menu-20261226) | the top folder | runs | [Menu](https://github.com/MiSTer-devel/Menu_MiSTer/tree/fa0127c77c2ddb80e3aaf77fb73fb2c725f2e879) | same | [notes](cores/Menu/files/de25/NOTES.md) |

The releases of SNES, N64, NES, PlayStation, Amiga, the memory test and the Menu are in repositories of their own, where these
ports began; the links in the tables go there. Their source is that repository at the release's tag, and the same port is here.

### Arcade

An arcade core needs its game files (`.mra`) as well. They are in the release, as a zip for the card's top folder; the ROMs are not.
"Starts" means here that one or more games start and show the right picture; the release says which ones were tried.
"Build to follow" means that the port's source is here and its release is not yet.

| core | folder on the card | tried on the board | original | speed vs. DE10 | port |
|---|---|---|---|---|---|
| [Sega NAOMI](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-naomi-20261230) | `_Arcade/cores` | starts, controls | [Arcade-Naomi](https://github.com/decoryah/Arcade-Naomi_MiSTer/tree/0810391b0b7f863c40198bbc5bf69a8b272d0fae) | same | [notes](cores/NAOMI/files/de25/NOTES.md) |
| [Irem M72](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-iremm72-20261230) | `_Arcade/cores` | starts | [Arcade-IremM72](https://github.com/MiSTer-devel/Arcade-IremM72_MiSTer/tree/e54dee5387f41d05ef1ed77040105b9c31d54af0) | +60 ppm, +12 frames/h | [notes](cores/IremM72/files/de25/NOTES.md) |
| [Irem M92](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-iremm92-20261230) | `_Arcade/cores` | starts | [Arcade-IremM92](https://github.com/MiSTer-devel/Arcade-IremM92_MiSTer/tree/68a4683e237eafca02e3df56dd84bacc255fba55) | same | [notes](cores/IremM92/files/de25/NOTES.md) |
| [Midway MCR1](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-mcr1-20261230) | `_Arcade/cores` | starts | [Arcade-MCR1](https://github.com/MiSTer-devel/Arcade-MCR1_MiSTer/tree/16216779fd849f37b5541339790a7452817a77d0) | same | [notes](cores/MCR1/files/de25/NOTES.md) |
| [Midway MCR2](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-mcr2-20261230) | `_Arcade/cores` | starts | [Arcade-MCR2](https://github.com/MiSTer-devel/Arcade-MCR2_MiSTer/tree/6a8c78f91229339306834d53bebf3434aefedf61) | same | [notes](cores/MCR2/files/de25/NOTES.md) |
| [Midway MCR3](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-mcr3-20261230) | `_Arcade/cores` | starts | [Arcade-MCR3](https://github.com/MiSTer-devel/Arcade-MCR3_MiSTer/tree/1ec8944c939ba5fcb4bcdfc5dd3e051a6273d141) | same | [notes](cores/MCR3/files/de25/NOTES.md) |
| [Midway MCR3 Mono](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-mcr3mono-20261230) | `_Arcade/cores` | starts | [Arcade-MCR3Mono](https://github.com/MiSTer-devel/Arcade-MCR3Mono_MiSTer/tree/6c82a4bc9a830b05a94a780c0c3091167b98a9b8) | same | [notes](cores/MCR3Mono/files/de25/NOTES.md) |
| [Midway MCR3 Scroll](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-mcr3scroll-20261230) | `_Arcade/cores` | starts | [Arcade-MCR3Scroll](https://github.com/MiSTer-devel/Arcade-MCR3Scroll_MiSTer/tree/725684873349f8586ffcf79e5dfcf81581efa112) | same | [notes](cores/MCR3Scroll/files/de25/NOTES.md) |
| [Namco Galaga](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-galaga-20261230) | `_Arcade/cores` | starts | [Arcade-Galaga](https://github.com/MiSTer-devel/Arcade-Galaga_MiSTer/tree/7f89f576c68a7a09dbd2d3377e3350341c890915) | same | [notes](cores/Galaga/files/de25/NOTES.md) |
| [Namco Pac-Man hardware](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-pacman-20261230) | `_Arcade/cores` | starts | [Arcade-Pacman](https://github.com/MiSTer-devel/Arcade-Pacman_MiSTer/tree/6b5ccb08145eadb31912b43d53a93ed522ab34b2) | +0.012 ppm, less than 0.01 frames/h | [notes](cores/Pacman/files/de25/NOTES.md) |
| [Nintendo Donkey Kong hardware](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-donkeykong-20261230) | `_Arcade/cores` | starts | [Arcade-DonkeyKong](https://github.com/MiSTer-devel/Arcade-DonkeyKong_MiSTer/tree/737a576b0b5510a71f0aea68a3d5b5560ed5d468) | same | [notes](cores/DonkeyKong/files/de25/NOTES.md) |
| [NMK16 hardware: Afega, Gunnail, Macross2 and Raphero boards](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-nmk16-20261230) | `_Arcade/cores` | starts | [Arcade-NMK16](https://github.com/MiSTer-devel/Arcade-NMK16_MiSTer/tree/568ebe7d74a12b5f3aa95664c6d2edc9d95d2d16) | same | [notes](cores/NMK16/files/de25/NOTES.md) |
| [Psikyo 68EC020 hardware](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-psikyo-20261230) | `_Arcade/cores` | starts | [Arcade-Psikyo](https://github.com/MiSTer-devel/Arcade-Psikyo_MiSTer/tree/e2f717e110f9c113e46d949072c81c4b5e966965) | same | [notes](cores/Psikyo/files/de25/NOTES.md) |
| [Raiden](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-raiden-20261230) | `_Arcade/cores` | starts | [Arcade-Raiden](https://github.com/MiSTer-devel/Arcade-Raiden_MiSTer/tree/4e2952d7d271195219ad44aa174d3f2c9881d9f3) | same | [notes](cores/Raiden/files/de25/NOTES.md) |
| [Sammy Atomiswave](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-atomiswave-20261230) | `_Arcade/cores` | starts | [Arcade-Atomiswave](https://github.com/decoryah/Arcade-Atomiswave_MiSTer/tree/9f85fb038bfd3a707f11132ac2b83646e114e3c2) | same | [notes](cores/Atomiswave/files/de25/NOTES.md) |
| [Taito F2](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-taitof2-20261230) | `_Arcade/cores` | starts | [Arcade-TaitoF2](https://github.com/MiSTer-devel/Arcade-TaitoF2_MiSTer/tree/9438df98f1ea826c5398db43587992def0124603) | -0.056 ppm, -0.012 frames/h | [notes](cores/TaitoF2/files/de25/NOTES.md) |
| [Taito Z](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-taitoz-20261230) | `_Arcade/cores` | starts | [Arcade-TaitoZ](https://github.com/MiSTer-devel/Arcade-TaitoZ_MiSTer/tree/5d4ac336bb570b5238ad3e6c4738b01e16a0dabc) | -0.056 ppm, -0.012 frames/h | [notes](cores/TaitoZ/files/de25/NOTES.md) |
| [Toaplan 1](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-toaplan1-20261230) | `_Arcade/cores` | starts | [Arcade-Toaplan1](https://github.com/MiSTer-devel/Arcade-Toaplan1_MiSTer/tree/9f536cebe9ef141638f9ddc9b8d7a82290f586f1) | same | [notes](cores/Toaplan1/files/de25/NOTES.md) |
| [Toaplan 2](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-toaplan2-20261230) | `_Arcade/cores` | starts | [Arcade-Toaplan2](https://github.com/MiSTer-devel/Arcade-Toaplan2_MiSTer/tree/8ac10fad4256e25199c5a850b479ab9d102b3880) | same | [notes](cores/Toaplan2/files/de25/NOTES.md) |
| [Toaplan 2 with V25](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-toaplanv25-20261230) | `_Arcade/cores` | starts | [Arcade-ToaplanV25](https://github.com/MiSTer-devel/Arcade-ToaplanV25_MiSTer/tree/ed81eeb9294de14b54781b52733943c03a3e86dd) | same | [notes](cores/ToaplanV25/files/de25/NOTES.md) |
| [Williams Defender hardware](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-defender-20261230) | `_Arcade/cores` | starts | [Arcade-Defender](https://github.com/MiSTer-devel/Arcade-Defender_MiSTer/tree/42bfefc8ab777a3ab3de3d48f8688c4564095246) | same | [notes](cores/Defender/files/de25/NOTES.md) |
| [Williams Robotron hardware](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-robotron-20261230) | `_Arcade/cores` | starts | [Arcade-Robotron](https://github.com/MiSTer-devel/Arcade-Robotron_MiSTer/tree/a83916f9c054ff7c1e9dc9746cc2a1b2bebe69cf) | same | [notes](cores/Robotron/files/de25/NOTES.md) |

#### Meathax's cores

The originals are by [Meathax](https://github.com/meathax/meatsauce), who has given permission to publish these ports. Please report faults of the
DE25-Nano's version here, not to Meathax. The game files go into `_Arcade/_Meatcores`, as in Meathax's own list.

| core | folder on the card | tried on the board | original | speed vs. DE10 | port |
|---|---|---|---|---|---|
| [Air Buster](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-airbuster-20261230) | `_Arcade/cores` | starts | [AirBuster](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/AirBuster) by Meathax | same | [notes](cores/AirBuster/files/de25/NOTES.md) |
| [Appoooh, Robo Wres 2001](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-appoooh-20261230) | `_Arcade/cores` | starts | [appoooh](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/appoooh) by Meathax | same | [notes](cores/Appoooh/files/de25/NOTES.md) |
| [Big Fight](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-bigfight-20261230) | `_Arcade/cores` | starts, sound, coin and start | [BigFight](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/BigFight) by Meathax | same | [notes](cores/BigFight/files/de25/NOTES.md) |
| [Daikaiju no Gyakushu](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-daikaiju-20261230) | `_Arcade/cores` | starts | [Daikaiju](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/Daikaiju) by Meathax | same | [notes](cores/Daikaiju/files/de25/NOTES.md) |
| [Data East 8-bit boards](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-dec8-20261230) | `_Arcade/cores` | starts, sound, coin and start | [DEC8](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/DEC8) by Meathax | same | [notes](cores/DEC8/files/de25/NOTES.md) |
| [Dr. Micro](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-drmicro-20261230) | `_Arcade/cores` | starts | [drmicro](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/drmicro) by Meathax | same | [notes](cores/DrMicro/files/de25/NOTES.md) |
| [Escape Kids](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-escapekids-20261230) | `_Arcade/cores` | starts, controls | [escapekids](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/escapekids) by Meathax | same | [notes](cores/EscapeKids/files/de25/NOTES.md) |
| [Heavy Unit](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-heavyunit-20261230) | `_Arcade/cores` | starts | [HeavyUnit](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/HeavyUnit) by Meathax | same | [notes](cores/HeavyUnit/files/de25/NOTES.md) |
| [I, Robot](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-irobot-20261230) | `_Arcade/cores` | starts, sound, coin and start | [irobot](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/irobot) by Meathax | same | [notes](cores/irobot/files/de25/NOTES.md) |
| [Ikari III (twin stick)](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-ikariiii-20261230) | `_Arcade/cores` | starts | [IkariIII](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/IkariIII) by Meathax | same | [notes](cores/IkariIII/files/de25/NOTES.md) |
| [Konami PWB351024A: The Main Event, Devastators](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-pwb351024a-20261230) | `_Arcade/cores` | starts; an earlier build: sound, coin and start | [KonamiPWB351024A](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/KonamiPWB351024A) by Meathax | same | [notes](cores/PWB351024A/files/de25/NOTES.md) |
| [Mad Motor](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-madmotor-20261230) | `_Arcade/cores` | starts | [MadMotor](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/MadMotor) by Meathax | same | [notes](cores/MadMotor/files/de25/NOTES.md) |
| [Mad Planets (twin stick)](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-madplanets-20261230) | `_Arcade/cores` | starts, controls | [MadPlanets](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/MadPlanets) by Meathax | same | [notes](cores/MadPlanets/files/de25/NOTES.md) |
| [NARC](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-narc-20261230) | `_Arcade/cores` | starts, controls | [narc](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/narc) by Meathax | same | [notes](cores/NARC/files/de25/NOTES.md) |
| [S.P.Y. - Special Project Y](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-spy-20261230) | `_Arcade/cores` | starts; an earlier build: sound, coin and start | [SPY](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/SPY) by Meathax | same | [notes](cores/SPY/files/de25/NOTES.md) |
| [SAR - Search And Rescue (twin stick)](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-searchandrescue-20261230) | `_Arcade/cores` | starts | [SearchAndRescue](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/SearchAndRescue) by Meathax | same | [notes](cores/SearchAndRescue/files/de25/NOTES.md) |
| Seta 68000 boards (build to follow) | `_Arcade/cores` | not tried yet | [Seta](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/Seta) by Meathax | no release yet | [notes](cores/Seta/files/de25/NOTES.md) |
| [Seta DownTown hardware](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-setadowntown-20261230) | `_Arcade/cores` | starts | [SetaDowntown](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/SetaDowntown) by Meathax | same | [notes](cores/SetaDowntown/files/de25/NOTES.md) |
| [Sheriff](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-nintendo8080-20261230) | `_Arcade/cores` | starts | [sheriff](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/sheriff) by Meathax | same | [notes](cores/Nintendo8080/files/de25/NOTES.md) |
| [Smash T.V.](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-smashtv-20261230) | `_Arcade/cores` | starts, controls | [smashtv](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/smashtv) by Meathax | same | [notes](cores/SmashTV/files/de25/NOTES.md) |
| [Steel Force, Mortal Race](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-steelforce-20261230) | `_Arcade/cores` | starts | [SteelForce](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/SteelForce) by Meathax | same | [notes](cores/SteelForce/files/de25/NOTES.md) |
| [SunA 8-bit: Hard Head, Hard Head 2, Brick Zone](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-suna8bit-20261230) | `_Arcade/cores` | starts | [Suna8bit](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/Suna8bit) by Meathax | same | [notes](cores/Suna8bit/files/de25/NOTES.md) |
| [Taito SJ: Front Line, The Tin Star, Wild Western](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-frontline-20261230) | `_Arcade/cores` | starts | [FrontLine](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/FrontLine) by Meathax | same | [notes](cores/FrontLine/files/de25/NOTES.md) |
| [The Simpsons](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-simpsons-20261230) | `_Arcade/cores` | starts, controls | [Simpsons](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/Simpsons) by Meathax | same | [notes](cores/Simpsons/files/de25/NOTES.md) |
| [ThunderJaws](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-thunderjaws-20261230) | `_Arcade/cores` | starts | [ThunderJaws](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/ThunderJaws) by Meathax | same | [notes](cores/ThunderJaws/files/de25/NOTES.md) |
| [Time Soldiers (twin stick)](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-timesoldiers-20261230) | `_Arcade/cores` | starts | [TimeSoldiers](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/TimeSoldiers) by Meathax | same | [notes](cores/TimeSoldiers/files/de25/NOTES.md) |
| [Total Carnage](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-totalcarnage-20261230) | `_Arcade/cores` | starts | [smashtv](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/smashtv) by Meathax | same | [notes](cores/SmashTV/files/de25/NOTES.md) |
| [Tumble Pop hardware](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-tumble-20261230) | `_Arcade/cores` | starts | [TUMBLE](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/TUMBLE) by Meathax | same | [notes](cores/TUMBLE/files/de25/NOTES.md) |
| [Universal Mr. Do's Castle hardware](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-docastle-20261230) | `_Arcade/cores` | starts, sound, coin and start | [mrdo](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/mrdo) by Meathax | same | [notes](cores/DoCastle/files/de25/NOTES.md) |
| [Xybots](https://github.com/mcfbytes/MiSTer-de25-ports/releases/tag/de25-xybots-20261230) | `_Arcade/cores` | starts | [Xybots](https://github.com/meathax/meatsauce/tree/00383ea96e0ba72af8039b32b895a952eec2d832/cores/Xybots) by Meathax | same | [notes](cores/Xybots/files/de25/NOTES.md) |

#### Jotego's cores

The originals are by [Jotego](https://github.com/jotego/jtcores) (Jose Tejada and contributors). These are unofficial builds: please report faults
of the DE25-Nano's version here, not to Jotego. They are in [one release](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230),
except cop, midres and slyspy, which are in [another](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-huc6280-20261230): files of their
HuC6280 processor name no licence of their own. Each release has one zip of game files; its notes list the cores and the game that was
started with each. They go into `_Arcade/cores` too. The source is in
[our fork](https://github.com/mcfbytes/jtcores/tree/de25), not in this repository.

All of them have the DE10-Nano's clock: 53 run from 48 MHz, which any PLL makes exactly, and the PLLs of the other 23 are integer ones on the DE10-Nano too.

| core | folder on the card | tried on the board | original | speed vs. DE10 | port |
|---|---|---|---|---|---|
| [jt1942](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: 1942 (Revision B) | [1942](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/1942) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/1942) |
| [jt1943](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: 1943 Kai Midway Kaisen (Japan) | [1943](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/1943) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/1943) |
| [jt88game](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: '88 Games | [88game](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/88game) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/88game) |
| [jtajax](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Ajax | [ajax](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/ajax) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/ajax) |
| [jtaliens](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Aliens (World set 1) | [aliens](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/aliens) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/aliens) |
| [jtarblst](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Arbalester | [arblst](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/arblst) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/arblst) |
| [jtbiocom](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Bionic Commando (Euro) | [biocom](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/biocom) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/biocom) |
| [jtblkout](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Block Out (set 1) | [blkout](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/blkout) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/blkout) |
| [jtbtiger](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Black Tiger | [btiger](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/btiger) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/btiger) |
| [jtbubl](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Bubble Bobble (Japan, Ver 0.1) | [bubl](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/bubl) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/bubl) |
| [jtcal50](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Caliber 50 (Ver. 1.01) | [cal50](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/cal50) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/cal50) |
| [jtcastle](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Haunted Castle (version M) | [castle](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/castle) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/castle) |
| [jtcircus](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Circus Charlie (level select, set 1) | [circus](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/circus) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/circus) |
| [jtcommnd](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Commando (World) | [commnd](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/commnd) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/commnd) |
| [jtcomsc](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Combat School (joystick) | [comsc](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/comsc) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/comsc) |
| [jtcontra](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Contra (US - Asia, set 1) | [contra](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/contra) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/contra) |
| [jtcop](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-huc6280-20261230) | `_Arcade/cores` | starts: Robocop (World, revision 4) | [cop](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/cop) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/cop) |
| [jtcps1](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: 1941 Counter Attack (World 900227) | [cps1](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/cps1) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/cps1) |
| [jtcps15](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Cadillacs and Dinosaurs (World 930201) | [cps15](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/cps15) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/cps15) |
| [jtcps2](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: 1944 The Loop Master (Europe 000620) | [cps2](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/cps2) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/cps2) |
| [jtdd](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Double Dragon (World set 1) | [dd](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/dd) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/dd) |
| [jtdd2](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Double Dragon II The Revenge (World) | [dd2](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/dd2) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/dd2) |
| [jtddrbl](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Double Dribble | [ddrbl](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/ddrbl) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/ddrbl) |
| [jtexed](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Exed Exes | [exed](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/exed) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/exed) |
| [jtflane](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Fast Lane | [flane](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/flane) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/flane) |
| [jtflstory](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Bronx (bootleg of Cycle Shooting) | [flstory](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/flstory) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/flstory) |
| [jtfround](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: The Final Round (version M) | [fround](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/fround) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/fround) |
| [jtgae1](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Big Karnak (ver. 1.0, checksum 1e38c94) | [gae1](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/gae1) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/gae1) |
| [jtgaiden](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Raiga - Strato Fighter (US) | [gaiden](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/gaiden) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/gaiden) |
| [jtgng](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Ghosts'n Goblins (World set 1) | [gng](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/gng) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/gng) |
| [jtgrad3](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Gradius III (World, version R) | [grad3](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/grad3) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/grad3) |
| [jtgunsmk](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Gun.Smoke (World, 1985-11-15) | [gunsmk](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/gunsmk) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/gunsmk) |
| [jtkarnov](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Atomic Runner Chelnov (World) | [karnov](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/karnov) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/karnov) |
| [jtkchamp](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Karate Champ (US) | [kchamp](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/kchamp) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/kchamp) |
| [jtkicker](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Kicker | [kicker](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/kicker) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/kicker) |
| [jtkiwi](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Arkanoid - Revenge of DOH (World) | [kiwi](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/kiwi) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/kiwi) |
| [jtkunio](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Renegade (US) | [kunio](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/kunio) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/kunio) |
| [jtlabrun](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Trick Trap (World) | [labrun](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/labrun) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/labrun) |
| [jtmidres](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-huc6280-20261230) | `_Arcade/cores` | starts: Midnight Resistance (World, set 1) | [midres](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/midres) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/midres) |
| [jtmikie](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Mikie | [mikie](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/mikie) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/mikie) |
| [jtmx5k](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: MX5000 | [mx5k](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/mx5k) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/mx5k) |
| [jtninja](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Bad Dudes vs. Dragonninja (US, revision 1) | [ninja](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/ninja) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/ninja) |
| [jtoutrun](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Out Run (sitdown-upright, Rev B) | [outrun](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/outrun) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/outrun) |
| [jtpaclan](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Pac-Land (World) | [paclan](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/paclan) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/paclan) |
| [jtpang](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Block Block (World 911219 Joystick) | [pang](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/pang) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/pang) |
| [jtparoda](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Parodius Da! Shinwa kara Owarai e (World, set 1) | [paroda](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/paroda) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/paroda) |
| [jtpinpon](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Konami's Ping-Pong | [pinpon](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/pinpon) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/pinpon) |
| [jtpktgal](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Pocket Gal (Japan) | [pktgal](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/pktgal) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/pktgal) |
| [jtriders](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Golfing Greats (World, version L) | [riders](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/riders) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/riders) |
| [jtroadf](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Hyper Sports | [roadf](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/roadf) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/roadf) |
| [jtroc](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Roc'n Rope | [roc](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/roc) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/roc) |
| [jtroller](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Rollergames (US) | [roller](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/roller) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/roller) |
| [jtrumble](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: The Speed Rumbler (set 1) | [rumble](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/rumble) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/rumble) |
| [jts16](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Ace Attacker (Japan, S16A) [FD1094 317-0060] | [s16](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/s16) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/s16) |
| [jts16b](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Altered Beast (set 8) (8751 317-0078) | [s16b](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/s16b) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/s16b) |
| [jts18](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Alien Storm (World, 2 Players) (FD1094 317-0154) | [s18](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/s18) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/s18) |
| [jtsarms](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Hyper Dyne Side Arms (World, 861129) | [sarms](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/sarms) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/sarms) |
| [jtsbaskt](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Super Basketball (version I, encrypted) | [sbaskt](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/sbaskt) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/sbaskt) |
| [jtsectnz](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Section Z (US) | [sectnz](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/sectnz) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/sectnz) |
| [jtsf](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Street Fighter (US, set 1) | [sf](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/sf) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/sf) |
| [jtshanon](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Super Hang-On (sitdown-upright) (unprotected) | [shanon](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/shanon) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/shanon) |
| [jtshouse](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Bakutotsu Kijuutei | [shouse](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/shouse) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/shouse) |
| [jtsimson](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: The Simpsons (4 Players World, set 1) | [simson](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/simson) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/simson) |
| [jtskykid](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Dragon Buster | [skykid](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/skykid) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/skykid) |
| [jtslyspy](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-huc6280-20261230) | `_Arcade/cores` | starts: Boulder Dash - Boulder Dash Part 2 (World) | [slyspy](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/slyspy) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/slyspy) |
| [jtthundr](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Alien Sector | [thundr](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/thundr) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/thundr) |
| [jttmnt](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Teenage Mutant Ninja Turtles (World 4 Players, version X) | [tmnt](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/tmnt) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/tmnt) |
| [jttoki](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Toki (World, set 1) | [toki](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/toki) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/toki) |
| [jttora](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: F-1 Dream | [tora](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/tora) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/tora) |
| [jttrack](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Track & Field | [track](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/track) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/track) |
| [jttrojan](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Avengers (US, rev. D) | [trojan](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/trojan) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/trojan) |
| [jttwin16](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Vulcan Venture (new) | [twin16](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/twin16) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/twin16) |
| [jtvigil](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Vigilante (World, Rev E) | [vigil](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/vigil) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/vigil) |
| [jtwc](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Gridiron Fight (World) | [wc](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/wc) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/wc) |
| [jtwwfss](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: WWF Superstars (Europe) | [wwfss](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/wwfss) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/wwfss) |
| [jtyiear](https://github.com/mcfbytes/jtcores/releases/tag/de25-jtcores-20261230) | `_Arcade/cores` | starts: Yie Ar Kung-Fu (version I) | [yiear](https://github.com/jotego/jtcores/tree/8eb37139863520b478a80d3e1f486da5433585c6/cores/yiear) by Jotego | same | [fork](https://github.com/mcfbytes/jtcores/tree/de25/cores/yiear) |

## What is in this repository

No copy of the cores, only the difference. `cores/<Core>` holds

- `port.json`: the exact commit of the original core (with its folder, if the original repository holds several cores) and of the
  [DE25 framework](https://github.com/mcfbytes/Template_MiSTer/tree/de25-framework), and the Git tree that must come out,
- `patches/`: one patch for each original file that changed,
- `files/`: the new files. `files/de25/NOTES.md` explains the port,
- `derived.json` in some cores: memory contents that the tool makes from the original project's own files.

```sh
./port compose C64 /path/to/new/folder    # the complete source of a core (needs Python 3 and Git)
./port check                              # compose all of them and compare
```

A composed core is built with `de25/tools/build.sh` and Quartus Prime Pro 26.3 (your own licence); `docs/DE25.md` in the composed
folder describes it. Each release also carries the composed source as an archive.

To add a core or fix one, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Licences

Each core keeps the licence of its original project; most are GPL-2.0-or-later or GPL-3.0. Some files name no licence; the
`NOTES.md` of the arcade ports lists what each file says. The new files are GPL-3.0-or-later
unless they say otherwise ([COPYING.GPL3](COPYING.GPL3)). Some original files allow **non-commercial use only**, among them files in
Amstrad PCW, TRS-80 Color Computer 2, Dragon 32, VTech Laser 310, Mega Drive / Genesis, Master System, MSX, NES / Famicom, Commodore PET 2001, TRS-80 Model I, Sinclair ZX80/ZX81, Nintendo Donkey Kong hardware: do not sell these cores or devices with them.

In Commodore VIC-20 the original's files by MikeJ and Wolfgang Scherr forbid commercial use and say that the code must be run on Replay hardware only; the original project ships the same files.

Files by Dar say "Educational use only" and do not allow a synthesized file to be passed on together with ROMs. They are in Namco Galaga, Williams Defender
and Robotron, and Midway MCR1, MCR2, MCR3, MCR3 Mono and MCR3 Scroll. Our releases hold no ROMs: do not put these cores and ROMs into one package.

The notices and licence texts of the parts by other authors (Z80, 6502, 6809 and 8088 processors, sound chips and more), with the cores that
hold them, are in [LICENSES/THIRD-PARTY-NOTICES.txt](LICENSES/THIRD-PARTY-NOTICES.txt); keep that file with a core that you pass on.

Most of Meathax's cores have no licence file in the original. They are published here with Meathax's permission.

## How exact is a clock?

The Agilex 5 of the DE25-Nano has no fractional PLL like the DE10-Nano's Cyclone V. Its core clocks come from integer PLLs, so some cores run a few
ppm (parts per million) faster or slower than on the DE10-Nano ([the table](#cores)). This section compares those offsets with the variation that every quartz crystal
has, in the original machines and on both boards.

**In short:** the original's clock was never one number, but a range around one. A common crystal may be 50 ppm off when it is new, and temperature and age come on top.
Of the released cores in the tables, 189 of 210 are less than 1 ppm from the DE10-Nano's setting, and the largest offset is 71 ppm.

### From the crystal to the core

Both boards have a clock generator chip that makes the FPGA's fixed 50 MHz [1, 2]. The core's PLL multiplies and divides that:

- **DE10-Nano:** a fractional PLL gets practically any frequency that is asked for.
- **DE25-Nano:** an integer PLL gets ratios of whole numbers. Many are exact, for example 50 MHz x 189 / 440 = 21.477273 MHz, the NTSC clock of the Super Nintendo. Others are only close.

Neither PLL knows whether its 50 MHz are right. A crystal's error passes through a multiplication unchanged in ppm [3]: if the crystal is 20 ppm fast, every core on that
board is 20 ppm fast, whatever PLL it has. So a fractional PLL hits the *number* exactly, but not the *frequency*. Neither board's manual gives a tolerance for its 50 MHz [1, 2].

### Where the variation comes from

| Cause | Size | Source |
|---|---|---|
| **Manufacturing**, at 25 °C | ±50 ppm for the standard grade of a common crystal; ±10 ppm for the best grade on offer | [4] |
| **Temperature** | ±50 ppm more over 0 to 70 °C for the standard grade | [4] |
| **Ageing** | up to ±5 ppm in the first year [4]; it slows down with time, and can go up or down [3] | [3, 4] |
| **The circuit around it** | the capacitors at the crystal pull its frequency, in one example by 45 ppm per picofarad | [5] |
| **A ceramic resonator instead of quartz** | the Super Nintendo's sound chip: nominally 32,000 Hz, up to 32,182 Hz reported from real consoles, which is +5,700 ppm | [6] |
| **The maker's own choice** | PAL PSone: one crystal for everything, which puts the CPU at about 67.713 MHz instead of 67.7376 MHz, or -357 ppm | [7] |
| *For comparison: the DE25-Nano's PLL settings* | *0 for 168 of 210 cores, at most 71 ppm* | [de25-clocks.md](de25-clocks.md) |

The crystal in [4] is a part sold today. We have no data sheets of the crystals in the original machines. The PSone's figure is calculated from the ratios in [7], which
marks them with a question mark.

### What that means for two boards, or two consoles

- Two machines with standard crystals can differ by up to 100 ppm when new and at the same temperature. If the errors are spread evenly over ±50 ppm, two of them
  differ by more than 33 ppm in 45 % of all cases. 33 ppm is the offset of the Saturn (NTSC, 320 pixels) and the Game Boy Advance here.
- The same holds for two DE10-Nanos, if their crystals are of that grade: the same core, the same PLL setting, two different speeds.
- 33 ppm is 0.12 seconds or 7 frames in an hour, and 0.06 cents in pitch (a semitone has 100).

### Two boards, measured

On 2026-12-31 we compared the clock of one DE10-Nano and one DE25-Nano with the time servers of Cloudflare and Google, for about 40 minutes each:

| Board | Its clock | A core with the "same clock" gains or loses in an hour |
|---|---|---|
| DE10-Nano | 17.7 ppm slow | 3.8 frames behind |
| DE25-Nano | 4.7 ppm slow | 1.0 frame behind |

So these two boards are 13 ppm apart before any PLL setting counts: a core with exactly the same setting runs 13 ppm faster on this DE25-Nano than on this DE10-Nano. Of the
210 cores, 198 have a smaller offset than that. Counted from the ideal frequency, the Saturn's NTSC 320 mode is 29 ppm fast on this DE25-Nano and 18 ppm slow on this DE10-Nano.

These are one board of each kind, on one day. Another pair can come out the other way round. Both are well inside ±50 ppm. The two servers agreed within 0.2 ppm. What was measured is the
processor's timer (`CLOCK_MONOTONIC_RAW`), whose clock comes from the same clock generator chip as the FPGA's 50 MHz [1, 2].

### What it does not show

- **An offset is not excused by a tolerance; it is added to it.** A crystal's error is different on every board, while a PLL's offset is the same on all of them. That is why the table lists
  every one, and why we look for closer settings where there are any.
- **Some machines may have been better than the standard grade.** NESdev lists the NES at 21.477272 MHz ± 40 Hz, about 2 ppm, without saying how that was found [8].
- **The ratio of two clocks is a separate question.** Where a machine makes all its clocks from one crystal, their ratio is exact however wrong the crystal is. The PlayStation core here keeps
  its CPU clock within 0.1 ppm but has its PAL video clock 32 ppm fast, so the ratio between them is 32 ppm off too.
- **The right frequency alone does not make a core accurate.** Memory timing and the logic itself matter as much. Each core's notes say what is known.
- The cores' offsets are calculated from the PLL settings, not measured.

### All of it on one scale

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/clock-math-ranges-dark.svg">
  <img src="img/clock-math-ranges-light.svg" width="820" alt="Clock variation in ppm: a new standard crystal plus or minus 50, temperature 50 more, ageing 5; DE10-Nano measured -17.7, DE25-Nano -4.7; cores from -27 to +71, with 189 of 210 within 1">
</picture>

The orange row is what the DE25-Nano's PLLs add. How close an integer PLL can get, what the worst case is (1,610 ppm with one PLL, 5.3 ppm with two in a row) and what that means for future cores:
[How close can an integer PLL get?](clock-math.md)

### Sources

1. Terasic, *DE10-Nano User Manual*, section 3.5 "Clock Circuitry" ([copy](https://download.kamami.pl/p564537-p564536-DE10-Nano_User_manual.pdf)).
2. Terasic, *DE25-Nano User Manual*, revision B, section 3.5 "Clock Circuitry" (in the board's resource package).
3. John R. Vig, *Quartz Crystal Resonators and Oscillators: A Tutorial*, U.S. Army CECOM, January 2000, pages 4-7 (ageing) and 4-38 (multiplication) ([PDF](https://www.am1.us/wp-content/uploads/Documents/U11625_VIG-TUTORIAL.pdf)).
4. Abracon, *ABLS* crystal data sheet ([PDF](https://abracon.com/Resonators/ABLS.pdf)).
5. STMicroelectronics, *AN2867: Guidelines for oscillator design*, section 3.7 ([PDF](https://www.st.com/resource/en/application_note/an2867-oscillator-design-guide-for-stm8afals-stm32-mcus-and-mpus-stmicroelectronics.pdf)).
6. Tom's Hardware, *SNES consoles appear to run faster with age*, 2025 ([article](https://www.tomshardware.com/video-games/nintendo/snes-consoles-appear-to-run-faster-with-age-apu-frequency-increased-by-up-to-182-hz-after-35-years)). Reports sent in by owners, not a controlled measurement.
7. PSX-SPX, *Pinouts - CLK Pinouts* ([page](https://psx-spx.consoledev.net/pinouts/)).
8. NESdev Wiki, *Cycle reference chart* ([page](https://www.nesdev.org/wiki/Cycle_reference_chart)).

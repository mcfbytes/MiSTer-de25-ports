# Contributing a port

Ports of more cores are welcome, and so are fixes to the ones here. This page says what a pull request needs.

**Say first what you are working on.** Open an [issue](../../issues) with the name of the core. Some ports are in work and not
visible here yet, and this keeps two people from doing the same one.

## What a port must have passed

1. **Timing is met.** `de25/tools/build.sh` finishes without an error, with Quartus Prime Pro 26.3.
2. **`./port check <Core>` passes** in this repository (see below).
3. **It ran on a real DE25-Nano**, and you saw the picture, heard the sound and used the controls. Say in the pull request which
   games or programs you tried, and what does not work yet. A known fault is fine if it is written down.

## Making the port

Start from the original core's repository and the
[DE25 framework](https://github.com/mcfbytes/Template_MiSTer/tree/de25-framework):

- [de25/README.md](https://github.com/mcfbytes/Template_MiSTer/blob/de25-framework/de25/README.md): how a core gets a DE25 build
- [docs/DE25.md](https://github.com/mcfbytes/Template_MiSTer/blob/de25-framework/docs/DE25.md): what the board and Main expect
- [porting lessons](https://github.com/mcfbytes/Buildroot_MiSTer/blob/master/docs/de25-porting-lessons.md): traps we have met

A finished port shows how it looks in the end: `./port compose C64 /path/to/new/folder`.

Three rules:

- **The core stays as accurate as on the DE10-Nano.** Keep its clocks and its memory timing as seen by the game.
- **The original DE10-Nano build does not change.** Put differences in the original files under `` `ifdef MISTER_DE25 ``.
- **Leave `sys/` and the framework's part of `de25/` as they are.** A fault there belongs in the framework: open an issue for it.

Write down what you did in `de25/NOTES.md`: clocks, memory, what was tested, what was not.

## Bringing it here

This repository holds only the difference from the original core. The tool makes it from your finished clone. Commit everything in
the clone first; its `origin` must be the original project, with `origin/HEAD` set (`git remote set-head origin -a`).

```sh
./port export <Core> /path/to/your/clone <framework commit, all 40 digits>
./port check <Core>
```

`<Core>` is the folder name under `cores/`. The framework commit is the one your port was made with, and it must be on GitHub.

`export` also puts the notices of parts by other authors into `LICENSES/parts.json` and writes `LICENSES/THIRD-PARTY-NOTICES.txt` from it.
Read what it prints: a new part needs a name, author and address there (then `LICENSES/notices.py write`).

The pull request then contains `cores/<Core>`, these two files if they changed, and nothing else. We add the line in the README and in `cores.json`.

## What must not be in it

- **Built files** (`.rbf`, `.sof`, `.jic`). We build the released core ourselves from the source in the pull request, so that every
  download matches source that was checked.
- **Games, ROMs or BIOS files**, also inside a memory image. The tool refuses binary files. If the original project has a memory
  image that must be converted, ask in the issue; `derived.json` exists for that.
- **Files from Altera or Quartus** beyond what the framework has, and nothing from your licence.

## Licence

Your new files are GPL-3.0-or-later unless you say otherwise in them. Changes to an original file stay under that file's licence.
Check that the original project has a licence that allows passing on a changed version, or ask its author for permission and say so in the
pull request; without one of the two we cannot take the port.

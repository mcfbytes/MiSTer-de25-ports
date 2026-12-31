# The update database

`gen-db.py` makes the database that the stock [MiSTer Downloader](https://github.com/MiSTer-devel/Downloader_MiSTer)
reads on a DE25-Nano. `.github/workflows/db.yml` publishes it at

    https://mcfbytes.github.io/MiSTer-de25-ports/g1/db.json

The reasons and the tests are in Buildroot_MiSTer: `docs/decisions/0040-de25-core-updates-stock-downloader.md` and
`docs/de25-updates.md`.

## A new version of a core

1. Change the core's entry in `cores.json` (file, tag, the two hashes; `repo` when another repository of ours releases
   it). Only ZX-Spectrum, a release by its author with other file names, has its entry in `channel.json`.
2. `db/release.py pack <Core> <folder>`: the folder holds the `.rbf`, the `.json` and the source archive, and for an
   arcade core `<name>-MRAs_<date>.zip`. It checks them, adds `<file>.zip` and `SHA256SUMS`, writes the zip's hash into `cores.json` and prints the `gh release
   create` command.
   `LICENSES/THIRD-PARTY-NOTICES.txt` goes in too; `port export` keeps that file.
3. Publish the release first, then push to `main`. The run starts only when `cores.json`, `db/` or the workflow
   changes. It fails when a file is not there yet; the old database then stays.

A core that is taken out of these files is removed from the users' cards by their next update.

To try it here: `db/gen-db.py --cache .cache _site`. Every `.rbf` and `.json` is downloaded, compared with its
SHA-256, its manifest and the HPS IO hash of the board's flash image; one wrong file stops the run.

## `channel.json`

- `generation`: the `1` in `/g1/`. It stands for what a card must have: the flash image (`hps_io_hash`) and a Main
  that can run these cores.
- `hps_io_hash`: the hash that every core of this generation carries.
- `form`: `files` or `zips`, see below.
- `main`: see below.
- `cores`: single cores of other repositories, with `repo`; with `zip` and `member` when the release is one zip.

When cores need another flash image or a newer Main than the cards have: copy the last published `db.json` to
`old/g1.json` and the published files that it names to `old/games/` and `old/notices/`, raise `generation`, and publish. Cards that ask for `/g1/` keep what they have; new cards ask for
`/g2/`. The releases that an old database names must stay.

## Main

`main_list.py` makes `g<generation>/main.txt`, which release of Main the cards install. It takes the newest release
that has the DE25-Nano's file, by itself: the workflow looks twice a day, and also at every push. So a release of Main
needs no step here. The file, its `.sha256` and GitHub's own digest must agree, and it must be a 64-bit ARM program.

- **Hold one back**: `"hold": "v0.8.8"` under `main` in `channel.json` means "at most this one". Set it *before* you
  release a Main that needs a newer card, or the cards of this generation get it within 12 hours.
- The other lines are the older releases. A card replaces only a file that is in the list, so never remove one.
- A new generation: also copy the last published `main.txt` to `old/g1.txt`.

GitHub stops a schedule after 60 days without activity in the repository; it sends a mail before.

## Games

The release of an arcade core has a zip `<name>-MRAs_<date>.zip` with its games (MRA files), under the paths that they
have on the card. `gen-db.py` finds it in the release's `SHA256SUMS`, so `cores.json` does not name it. Several cores
may share one release and one zip. The run stops when a game wants a core that is not in its release, when an arcade
core has no game, and when two releases have the same game.

The games are published one by one, as `games/<MD5>.mra` beside the database, and not as zips. Downloader 2.4 notes the
new content of a file from a zip even when the zip could not be fetched. A core's name has its date in it, so the file
is missing and comes with the next run; an MRA file keeps its name, and the old content would stay for good.

## Notices

The database has the card's `THIRD-PARTY-NOTICES.txt` too: authors, licences and sources of Main, the Menu, the cores and the
filters. An update that brings a new core so brings its notice, and Jotego's `NOTICES.txt` stays with the cores as their licences ask.
`notices.py` puts it together as a new card has it: the parts in `notices/`, and the `NOTICES.txt` of every release that has one.

- `notices/` are copies from Buildroot_MiSTer. `db/notices.py <its folder>` fetches them; run it before a new card is published.
- **A new version of a core** needs nothing here: file name, release and ported commit come from `cores.json` and `port.json`.
- **A new core** needs its entry in `notices/30-cores.txt`: without one, `gen-db.py` stops. Buildroot's `scripts/gen-de25-cores.py`
  writes it; then run `db/notices.py`. Do that too when an author or a licence changes.

## Two files or one zip

Each core can reach the card as two files or out of one zip. A zip holds the `.json` and the `.rbf`, uncompressed and
with fixed times, so the same files give the same zip on any machine.

`"form": "files"` is set because of a gap in Downloader 2.4: when a zip cannot be fetched, it deletes the old version
of the core all the same, and the core is gone until the next update. With two files the old version stays. When the
Downloader has a fix for that:

1. `db/release.py add-zips <folder>` makes the zips for the releases that have none and prints the upload commands. It
   uploads nothing. Each release gets two more files, `<file>.zip` and `<file>.zip.sha256`; its `SHA256SUMS` stays as
   it is.
2. Upload them, then set `"form": "zips"` and push. Cards change over without fetching anything again.

## Set up once

Settings → Pages → Source: **GitHub Actions**. Until then the workflow's last step fails.

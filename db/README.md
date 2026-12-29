# The update database

`gen-db.py` makes the database that the stock [MiSTer Downloader](https://github.com/MiSTer-devel/Downloader_MiSTer)
reads on a DE25-Nano. `.github/workflows/db.yml` publishes it at

    https://mcfbytes.github.io/MiSTer-de25-ports/g1/db.json

The reasons and the tests are in Buildroot_MiSTer: `docs/decisions/0040-de25-core-updates-stock-downloader.md` and
`docs/de25-updates.md`.

## A new version of a core

1. Publish the release first. The run fails when a file is not there yet; the old database then stays.
2. Change the core's entry in `cores.json`. A core that is released elsewhere (NES, SNES, N64, PSX, Minimig, MemTest,
   ZX-Spectrum) has its entry in `channel.json`.
3. Push to `main`. The run starts only when `cores.json`, `db/` or the workflow changes.

A core that is taken out of these files is removed from the users' cards by their next update.

To try it here: `db/gen-db.py --cache .cache _site`. Every `.rbf` and `.json` is downloaded, compared with its SHA-256,
its manifest and the HPS IO hash of the board's flash image; one wrong file stops the run.

## `channel.json`

- `generation`: the `1` in `/g1/`. It stands for what a card must have: the flash image (`hps_io_hash`) and a Main that
  can run these cores.
- `hps_io_hash`: the hash that every core of this generation carries.
- `cores`: the cores of other repositories, with `repo`; with `zip` and `member` when the release is one zip.

When cores need another flash image or a newer Main than the cards have: copy the last published `db.json` to
`old/g1.json`, raise `generation`, and publish. Cards that ask for `/g1/` keep what they have; new cards ask for `/g2/`.
The releases that an old database names must stay.

## Set up once

Settings → Pages → Source: **GitHub Actions**. Until then the workflow's last step fails.

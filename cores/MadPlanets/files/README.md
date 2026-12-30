# Mad Planets

A MiSTer arcade core for Gottlieb's Mad Planets with twin-stick controls, and for the other games of the same boards. It is based on a public Q*bert core.
ROMs are not included.

## DE25-Nano

Status: **built, timing met, and run on a DE25-Nano.** The project is `MadPlanets_DE25`, for Quartus Prime Pro 26.3 ([de25/README.md](de25/README.md)).

- The DE10-Nano's clocks, menu, DIP switches, controls, pause, score saving and rotated picture are all there.
- This board has HDMI only. The machine runs at 61.4 Hz, so `vsync_adjust` 1 and 2 need 720p; with standard 1080p use `vsync_adjust=0`.

Decisions, checks, risks and the licences of the parts are in [de25/NOTES.md](de25/NOTES.md).

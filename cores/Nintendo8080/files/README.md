# Sheriff (Nintendo 8080 hardware)

A MiSTer core for Nintendo's arcade game Sheriff (1979), from `meathax/meatsauce`. ROMs are not included.

## DE25-Nano

Status: **built, timing met, and run on a DE25-Nano.** The project is `Nintendo8080_DE25`, for Quartus Prime Pro 26.3 ([de25/README.md](de25/README.md)).

- The DE10-Nano's clock, controls, DIP switches, score saving, CRT effects and turned picture are all there.
- This board has HDMI only: there is no analog video output, so the menu's CRT Adjust group is not shown.
- This source runs Sheriff only. HeliFire, Space Fever, Space Launcher and SF-HiSplitter need a newer source than upstream has published.

Decisions, checks, risks and the licences of the parts are in [de25/NOTES.md](de25/NOTES.md).

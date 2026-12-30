# Mr. Do's Castle hardware (Universal)

A MiSTer core for Universal's arcade board of Mr. Do's Castle (1983), Do! Run Run, Mr. Do's Wild Ride, Jumping Jack, Kick Rider, Super Pierrot,
Indoor Soccer and American Soccer, from `meathax/meatsauce`. ROMs are not included.

## DE25-Nano

Status: **built, timing met, and run on a DE25-Nano.** The project is `DoCastle_DE25`, for Quartus Prime Pro 26.3 ([de25/README.md](de25/README.md)).

- The DE10-Nano's clock, controls, DIP switches, CRT effects, CRT scale and turned picture are all there. The released MRA files are used unchanged.
- This board has HDMI only: there is no analog video output, so the menu's CRT V offset is not shown.
- It has no user port, so the DB15 joystick option is not shown.

Decisions, checks, risks and the licences of the parts are in [de25/NOTES.md](de25/NOTES.md).

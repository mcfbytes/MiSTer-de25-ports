#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine, rtl/apple1.v and below, with the repository's own ROM contents and no keyboard: Reset, then a
# text file that starts Integer BASIC. Twice: the DE10 text and the MISTER_DE25 text.
#   lockstep  the picture, the syncs, the serial line and the program counter in every clock: the same checksum
#   screen    WozMon's backslash, "E000R", "E000: 4C" and BASIC's ">" are written, in that order
# Two planted faults of the DE25 text (the text buffer read one address off, a RAM that takes no write) must fail "screen".
# The contents are named as boards/MiSTer/Apple-I.sv names them; a wrong path or an empty ROM fails "screen".
# With "own" the contents are tb/de25/apple1_rom.py's, whose program also tests the RAM and the colour registers.
# usage: tb/de25/apple1_system.sh [own]   (needs verilator 5, python3)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
. tb/de25/apple1_lib.sh
F=$(sed -n 's/^set_global_assignment -name VERILOG_FILE  *\[file join [^ ]* \.\.\/\([^ ]*\) \]$/\1/p' de25/files_de25.qip)
[ "$(echo "$F" | wc -l)" = 16 ] || bad "de25/files_de25.qip: 16 Verilog files expected"
# the parameters, out of the top level's own text
python3 -I - > "$O/names.vh" <<'PYEOF'
import re
s = open('boards/MiSTer/Apple-I.sv').read()
p = re.search(r'\napple1 #\((.*?)\n\) apple1 \(', s, re.S).group(1)
assert len(re.findall(r'\.\w+_FILENAME\("roms/[\w.]+"\)', p)) == 5, 'five file names expected'
print(p)
PYEOF
if [ "${1:-}" = own ]; then
	python3 -B -I tb/de25/apple1_rom.py "$O/roms"
	sed -i "s#\"roms/#\"$O/roms/#" "$O/names.vh"
	[ "$(grep -c "\"$O/roms/" "$O/names.vh")" = 5 ] || bad "our own contents are not named"
fi
mkdir -p "$O/src"
for f in $F; do mkdir -p "$O/src/$(dirname "$f")"; sed '/\$display/d' "$f" > "$O/src/$f"; done
list() { for f in $F; do [ "$f" = "${1:-}" ] && echo "$2" || echo "$O/src/$f"; done; }
sed 's/ascii_q <= ascii_data\[text_byte\[15:0\]\]/ascii_q <= ascii_data[text_byte[15:0] + 16'"'"'d1]/' "$O/src/rtl/ascii_input.v" > "$O/off1.v"
sed 's/if (w_en) ram_data/if (1'"'"'b0) ram_data/' "$O/src/rtl/ram.v" > "$O/ram0.v"
! cmp -s "$O/off1.v" "$O/src/rtl/ascii_input.v" || bad "planted fault off1 changes nothing"
! cmp -s "$O/ram0.v" "$O/src/rtl/ram.v" || bad "planted fault ram0 changes nothing"
# shellcheck disable=SC2046
{
vtb de10 "$O" apple1_system_tb "-I$O" tb/de25/apple1_system_tb.sv $(list) || true
vtb de25 "$O" apple1_system_tb "-I$O -DMISTER_DE25" tb/de25/apple1_system_tb.sv $(list) || true
vtb off1 "$O" apple1_system_tb "-I$O -DMISTER_DE25" tb/de25/apple1_system_tb.sv $(list rtl/ascii_input.v "$O/off1.v") || true
vtb ram0 "$O" apple1_system_tb "-I$O -DMISTER_DE25" tb/de25/apple1_system_tb.sv $(list rtl/ram.v "$O/ram0.v") || true
}
[ $fail = 0 ] || for a in off1 ram0; do grep -q '^BENCH BAD the screen' "$O/$a.log" || bad "the planted fault $a is not seen"; done
finish
grep -v '^BENCH char' "$O/de25.log"
grep -q '^BENCH OK' "$O/de10.log" || bad "screen, DE10: $(grep BAD "$O/de10.log")"
grep -q '^BENCH OK' "$O/de25.log" || bad "screen, DE25: $(grep BAD "$O/de25.log")"
cmp "$O/de10.log" "$O/de25.log" || bad "lockstep: the DE25 text differs from the DE10 text"
for a in off1 ram0; do grep -q '^BENCH BAD the screen' "$O/$a.log" || bad "the planted fault $a is not seen"; done
finish

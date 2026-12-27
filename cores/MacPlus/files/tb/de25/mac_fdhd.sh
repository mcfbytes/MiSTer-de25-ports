#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The FDHD drive path as the DE25-Nano builds it, clock by clock beside upstream's: rtl/fdhd_cell_drive.sv and the three
# se30_* files it uses, read with MISTER_DE25, and again without it under other module names. Needs iverilog 12 or later.
# usage: bash tb/de25/mac_fdhd.sh [F]   F: also three broken copies of flp_cellbuf.sv; all runs at once, 6 processes   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
w=${DE25_TB_OUT:-tb/out/de25}/mac_fdhd; mkdir -p "$w"
src="rtl/fdhd_cell_drive.sv rtl/se30_fdhd.v rtl/se30_flp_encoder.v rtl/se30_flp_decoder.v"
python3 -B -I - "$w" $src <<'PYEOF'
import re, sys
sys.path.insert(0, 'tb/de25')
from macplus_same import evaluate
t = b'\n'.join(evaluate(open(f, 'rb').read(), False) for f in sys.argv[2:]).decode('latin1')
for m in ('fdhd_cell_drive', 'se30_fdhd', 'se30_flp_encoder', 'se30_flp_decoder'):
    t, n = re.subn(r'(?m)^(\s*(?:module\s+)?)%s\b(?=\s*(?:#|\(|encoder|decoder|drive|$))' % m, r'\1o_' + m, t)
    if not n: sys.exit('mac_fdhd: FAIL, no module ' + m)
open(sys.argv[1] + '/upstream.sv', 'w', encoding='latin1').write(t)
PYEOF
run() { # CFG, flp_cellbuf.sv or a copy of it, a name for the files; the last line is PASS or FAIL
	# shellcheck disable=SC2086
	iverilog -g2012 -DMISTER_DE25 -Ptb.CFG="$1" -s tb -o "$w/$3.out" tb/de25/mac_fdhd_tb.sv $src "$2" \
		de25/rtl/ram_a5.sv "$w/upstream.sv" 2> "$w/$3.err" || { cat "$w/$3.err"; echo FAIL; return 0; }
	vvp -n "$w/$3.out"
}
fault() { # name, CFG, sed expression: the copy must run to its end and differ from upstream
	n=f${1%% *}; sed -E "$3" de25/rtl/flp_cellbuf.sv > "$w/$n.sv"
	cmp -s de25/rtl/flp_cellbuf.sv "$w/$n.sv" && { echo "fault $1: MISSED, the edit found nothing"; return; }
	run "$2" "$w/$n.sv" "$n" > "$w/$n.log"
	if grep -q '^differs' "$w/$n.log" && grep -q '^FAIL' "$w/$n.log"; then echo "fault $1: caught, $(grep -o 'clocks that differ.*' "$w/$n.log")"; else echo "fault $1: MISSED"; fi
}
for c in 0 1 2; do run $c de25/rtl/flp_cellbuf.sv cfg$c > "$w/log$c" & done
if [ "${1:-}" = F ]; then
	fault "1 a write clears its neighbours" 0 "s/merged = \(rmw \& ~q0m\)/merged = (8'd0)/" > "$w/fault1" &
	fault "2 the drive reads the wrong bit" 1 "s/ram_qa\[a_ix\]/ram_qa[~a_ix]/" > "$w/fault2" &
	fault "3 the queue's bytes go astray"   2 "s/ra = c16_en \? q0a : a_byte/ra = c16_en ? {q0a[15:1], 1'b0} : a_byte/" > "$w/fault3" &
fi
wait
rc=0
for c in 0 1 2; do cat "$w/log$c"; [ "$(tail -1 "$w/log$c")" = PASS ] || rc=1; done
if [ "${1:-}" = F ]; then cat "$w/fault1" "$w/fault2" "$w/fault3"; [ "$(cat "$w"/fault[123] | grep -c ': caught')" = 3 ] || rc=1; fi
[ $rc = 0 ] && echo "mac_fdhd${1:+ $1}: PASS" || echo "mac_fdhd${1:+ $1}: FAIL"
exit $rc

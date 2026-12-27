#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The AY-3-8500 core's DE10 text by tb/de25/de10_same.sh's method: AY-3-8500.sv and rtl/ay38500NTSC.v, preprocessed by
# Icarus with MISTER_DE25 undefined, give the base's token stream, and another one with it defined. They test no other
# macro (tb/de25/ay_text.py, "same", checks that, and that no other DE10 file outside sys/ changed). Both sides read
# this tree's sys/ and build_id.v.
# usage: tb/de25/ay_de10_same.sh [BASE]   (default 2588235, the upstream commit of this port; needs iverilog)
# env:   DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
BASE=${1:-2588235}
O=${DE25_TB_OUT:-tb/out/de25}/ay_same
command -v iverilog >/dev/null || { echo "ay_de10_same.sh: needs iverilog" >&2; exit 2; }
mkdir -p "$O"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
fail=0
for f in AY-3-8500.sv rtl/ay38500NTSC.v; do
	b=$O/${f##*/}
	git show "$BASE:$f" > "$b"
	iverilog -g2012 -E -I"$O" -I. -o "$b.base" "$b"
	iverilog -g2012 -E -I"$O" -I. -o "$b.de10" "$f"
	iverilog -g2012 -E -I"$O" -I. -DMISTER_DE25 -DMISTER_LW -o "$b.de25" "$f"
	python3 -I - "$f" "$b" <<'PYEOF' || fail=1
import re, sys
f, b = sys.argv[1:]
T = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S', re.S)
t = [[x for x in T.findall(open(b + s, errors='replace').read()) if x[:2] not in ('//', '/*')] for s in ('.base', '.de10', '.de25')]
ok = t[0] == t[1] and t[1] != t[2] and len(t[0]) > 500
n = next((i for i in range(min(len(t[0]), len(t[1]))) if t[0][i] != t[1][i]), min(len(t[0]), len(t[1])))
print('ok   %s: the base\'s %d tokens' % (f, len(t[0])) if ok else 'FAIL %s: from token %d: base %s / here %s%s' %
      (f, n, t[0][n:n + 8], t[1][n:n + 8], '' if t[1] != t[2] else ' (MISTER_DE25 changes nothing)'))
sys.exit(not ok)
PYEOF
done
[ $fail = 0 ] && echo "ay_de10_same: PASSED (base $BASE)" || { echo "ay_de10_same: FAILED"; exit 1; }

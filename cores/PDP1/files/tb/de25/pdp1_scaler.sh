#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The framework's ascal_ddr.sh with this core's picture as the input: 1280 x 1024 at 108 MHz, 1689 x 1066, shown at 1080p60
# in 5:4. Works on a copy of sys/ and of the bench; the framework's files stay as they are. Fails if an output line
# comes late or an input burst is lost, at 256-byte bursts (this board's shell) or 2048 (de25/NOTES.md, "Memories").
# Known: the 256-byte arms FAIL at latencies 100 and 150, a request to the framework; the 2048-byte arms pass.
# usage: tb/de25/pdp1_scaler.sh [ARM ...]   (pdp-nn1-256 pdp-poly3-256 pdp-nn1-2048 pdp-poly3-2048; default all)
#        needs what ascal_ddr.sh needs   env: DE25_TB_OUT, and ascal_ddr.sh's (ASCAL_DDR_LATS here "36 64 100 150", _JOBS 2)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pdp1_scaler; rm -rf "$O"; mkdir -p "$O/tb/de25"
cp -r sys "$O/sys"
python3 -I - "$O/tb/de25" <<'PYEOF'
import re, shutil, sys
def patch(name, old, new):
    t = open('tb/de25/' + name).read()
    assert t.count(old) == 1, 'pdp1_scaler: %s has changed' % name
    open(sys.argv[1] + '/' + name, 'w').write(t.replace(old, new))
patch('ascal_ddr_tb.sv', '\tif (inp == "hd") begin\n', '''\tif (inp == "pdp") begin
\t\tin_w = 1280; in_h = 1024; in_htot = 1689; in_vtot = 1066; i_half_ps = 4630; i_cediv = 1;
\t\tw_hmin = 285; w_hmax = 1634;
\tend
\tif (inp == "hd") begin
''')
arms = ''.join('pdp-%s-%d|%d|+mode=%d +inp=pdp +nframes=4\n' % (n, b, b, m) for b in (256, 2048) for n, m in (('nn1', 8), ('poly3', 12)))
patch('ascal_ddr.sh', 'ARMS_ALL="', 'ARMS_ALL="' + arms)
# with a Verilator on PATH no container is needed: the same command, and that Verilator's own runtime
if shutil.which('verilator'):
    f = sys.argv[1] + '/ascal_ddr.sh'
    t = open(f).read()
    for old, new in ((r'docker run --rm [^\n]* sh -c "', 'sh -c "'), (r'cp -r /usr/share/verilator/\*', 'cp -r $(verilator --getenv VERILATOR_ROOT)/*')):
        t, n = re.subn(old, lambda _: new, t)
        assert n == 1, 'pdp1_scaler: ascal_ddr.sh has changed'
    open(f, 'w').write(t)
PYEOF
[ $# -gt 0 ] || set -- pdp-nn1-256 pdp-poly3-256 pdp-nn1-2048 pdp-poly3-2048
LATS=${ASCAL_DDR_LATS:-36 64 100 150}
unset ASCAL_DDR_OUT
ASCAL_DDR_LATS=$LATS ASCAL_DDR_JOBS=${ASCAL_DDR_JOBS:-2} sh "$O/tb/de25/ascal_ddr.sh" "$@"
R=$O/tb/out/ascal_ddr fail=0
if grep -q 'UNDERRUN\|NO RESULT\|OUT OF RANGE\|rerr' "$R/table.txt"; then echo "FAIL pdp1_scaler: see the table"; fail=1; fi
# The picture is static, so a lost input burst can leave last frame's equal data: count the bursts written, 15 or 2 a line.
for a in "$@"; do
	case $a in *-256) n=15360;; *) n=2048;; esac
	for l in 2 $LATS; do
		w=$(cut -d' ' -f5 "$R/run/$a-$l/tb.txt" 2>/dev/null || echo 0)
		[ "${w:-0}" -ge $((n - 20)) ] || { echo "FAIL pdp1_scaler: $a at latency $l wrote ${w:-0} input bursts of $n"; fail=1; }
	done
done
[ $fail = 0 ] && echo "pdp1_scaler: PASSED" || { echo "pdp1_scaler: FAILED"; exit 1; }

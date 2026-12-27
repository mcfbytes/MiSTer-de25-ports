#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/rtc.v (the clock and the PRAM), read with MISTER_DE25 and without, clock by clock; then broken copies of it, each of
# which must fail. Needs iverilog 12 or later.   usage: bash tb/de25/mac_rtc.sh   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
w=${DE25_TB_OUT:-tb/out/de25}/mac_rtc; mkdir -p "$w"
python3 -B -I - "$w" <<'PYEOF'
import re, sys
sys.path.insert(0, 'tb/de25')
from macplus_same import evaluate
t, n = re.subn(r'\bmodule rtc\b', 'module o_rtc', evaluate(open('rtl/rtc.v', 'rb').read(), False).decode('latin1'))
if n != 1: sys.exit('mac_rtc: FAIL, no module rtc')
open(sys.argv[1] + '/upstream.v', 'w', encoding='latin1').write(t)
PYEOF
run() { iverilog -g2012 -DMISTER_DE25 -s tb -o "$w/a.out" tb/de25/mac_rtc_tb.sv "$1" "$w/upstream.v" 2> "$w/err" || { cat "$w/err"; return 1; }; vvp -n "$w/a.out"; }
run rtl/rtc.v | tee "$w/log"
grep -q '^PASS$' "$w/log" || { echo "mac_rtc: FAIL (the faults were not tried)"; exit 1; }
rc=0
fault() { # name, sed expression
	sed -E "$2" rtl/rtc.v > "$w/f.v"
	cmp -s rtl/rtc.v "$w/f.v" && { echo "fault $1: the edit found nothing"; rc=1; return; }
	run "$w/f.v" > "$w/flog" || true
	if grep -q '^differs' "$w/flog" && grep -q '^FAIL$' "$w/flog"; then echo "fault $1: caught"; else echo "fault $1: MISSED"; rc=1; fi
}
fault "one default lost"             "s/ram\[8'h09\] = 8'h88/ram[8'h09] = 8'h00/"
fault "a serial write lost"          "s/^	if \(ser_we\) begin/	if (ser_we \&\& ser_addr != 8'h12) begin/"
fault "the byte read a clock early"  "s/if \(rd_pend == 1\)/if (rd_pend == 2)/"
fault "an image byte lost"           "s/^	if \(host_we\) begin/	if (host_we \&\& host_addr != 8'h55) begin/"
[ $rc = 0 ] && echo "mac_rtc: PASS" || echo "mac_rtc: FAIL"
exit $rc

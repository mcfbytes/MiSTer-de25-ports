#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/cd_audio.sv's bin2bcd, 0 to 99: the DE25-Nano's text must be right; upstream's, which loses the tens, must be seen as wrong.
# usage: sh tb/de25/mlc_bcd.sh   env: DE25_TB_OUT; needs iverilog
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mlc_bcd; mkdir -p "$O"
for m in 1 0; do
	python3 -B -I - "$m" > "$O/t$m.sv" <<'PYEOF'
import re, sys
sys.path.insert(0, 'tb/de25')
from mlc_boxes import evaluate
t = evaluate(open('rtl/cd_audio.sv', 'rb').read(), sys.argv[1] == '1').decode('latin1')
f = re.findall(r'function \[7:0\] bin2bcd;.*?endfunction', t, re.S)
if len(f) != 1: sys.exit('FAIL mlc_bcd: %d functions' % len(f))
print('module t; %s\ninteger i, bad = 0; initial begin for(i = 0; i < 100; i = i + 1) if(bin2bcd(i[7:0]) !== (i / 10) * 16 + i %% 10) bad = bad + 1;\n'
      '$display("%%0d of 100 wrong, 95 is %%h", bad, bin2bcd(8\'d95)); end endmodule' % f[0])
PYEOF
	iverilog -g2012 -o "$O/t$m" "$O/t$m.sv"; vvp -n "$O/t$m" > "$O/t$m.log"; echo "MISTER_DE25=$m: $(cat "$O/t$m.log")"
done
grep -q '^0 of 100 wrong, 95 is 95' "$O/t1.log" && grep -q '^90 of 100 wrong' "$O/t0.log" && echo "mlc_bcd: PASS" || { echo "mlc_bcd: FAIL"; exit 1; }

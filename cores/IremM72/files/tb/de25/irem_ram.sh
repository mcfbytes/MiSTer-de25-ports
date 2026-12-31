#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The changed RAMs, DE25 text beside DE10 text (irem_ram_tb.sv), then planted faults that must each be seen.
# The DE10 side of ram.sv is its own simulation branch (VERILATOR): altsyncram itself is not simulated.
# usage: tb/de25/irem_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/irem_ram
mkdir -p "$O"
python3 -I - "$O" <<'PY'
import re, subprocess, sys
O = sys.argv[1]
def pre(f, *d):
    return subprocess.run(['iverilog', '-E', '-g2012', *d, '-o', '/dev/stdout', f], capture_output=True, text=True, check=True).stdout.replace('\r', '')
def modules(t):
    return {m.group(1): m.group(0) for m in re.finditer(r'^module\s+(\w+).*?^endmodule', t, re.S | re.M)}
for side, d in (('de25', ['-DMISTER_DE25']), ('de10', [])):
    sim = [] if side == 'de25' else ['-DVERILATOR']
    ms = {}
    ms.update(modules(pre('rtl/dpramv.sv', *d)))
    ms.update({k: v for k, v in modules(pre('rtl/ram.sv', *d, *sim)).items() if k.startswith('dualport_ram')})
    ms['line_buffer'] = modules(pre('rtl/sprite.sv', *d))['line_buffer']
    t = '\n'.join(ms.values()) + '\n'
    # Icarus: line_buffer uses names above their declaration and keeps variables inside its blocks
    lb = ms['line_buffer']
    decl = []
    def take(pat):
        global t_lb
        for m in re.findall(pat, t_lb, re.M):
            decl.append(m.strip())
        t_lb = re.sub(pat, '', t_lb, flags=re.M)
    t_lb = lb
    take(r'^reg\s+scan_buffer;\n'); take(r'^reg\s+\[9:0\] scan_pos = 0;\n'); take(r'^wire \[9:0\] scan_pos_nl[^\n]*\n')
    take(r'^reg\s+\[7:0\] line_pixel;\n'); take(r'^reg\s+\[9:0\] line_position;\n'); take(r'^reg\s+line_write = 0;\n')
    take(r'^wire \[7:0\] scan_0[^\n]*\n'); take(r'^reg\s+\[7:0\] scan_0, scan_1;\n')
    h = t_lb.index('\n);') + 3
    t = t.replace(lb, t_lb[:h] + '\n' + '\n'.join(decl) + t_lb[h:])
    if side == 'de10':
        for n in ms:
            t = re.sub(r'\b%s\b(?!_)' % n, n + '_de10', t)
    open('%s/%s.sv' % (O, side), 'w').write('`timescale 1ns/1ps\n' + t)
PY
run() {   # NAME DE25FILE
	iverilog -g2012 -s irem_ram_tb -o "$O/$1.vvp" de25/rtl/ram_a5.sv "$2" "$O/de10.sv" tb/de25/irem_ram_tb.sv > "$O/$1.err" 2>&1 \
		|| { head -20 "$O/$1.err"; echo "FAIL irem_ram: $1 does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
}
fail=0
run same "$O/de25.sv"
tail -3 "$O/same.log"
grep -q '^PASS' "$O/same.log" || fail=1
fault() {   # NAME WHAT SED
	sed -E "$3" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv"
	if grep -q '^FAIL' "$O/$1.log"; then echo "ok   fault $1 ($2)"; else echo "FAIL fault $1 ($2) was not seen"; fail=1; fi
}
fault clear "the line buffer is not cleared behind the scan"  "s/\.wren_a\(!scan_buffer && CE_PIX\)/.wren_a(1'b0)/"
fault late  "one more register behind the line buffer"        "s/scan_0 <= scan_0_fast;/scan_0 <= ~scan_0_fast;/"
fault hold  "a port's read data does not hold"                "s/q_a = en_a_d \? ram_qa : hold_a;/q_a = ram_qa;/"
fault bytes "byte enables ignored"                            "s/wren_a & byteena_a\[g\]/wren_a/"
fault lanes "port A writes its bytes into each other's lane"  "s/data_a\[g\*8 \+: 8\]/data_a[(1-g)*8 +: 8]/"
fault laneb "port B reads its bytes from each other's lane"   "s/q_b\[g\*8 \+: 8\]/q_b[(1-g)*8 +: 8]/"
[ $fail = 0 ] && echo "irem_ram: PASS" || { echo "irem_ram: FAIL"; exit 1; }

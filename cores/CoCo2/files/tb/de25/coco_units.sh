#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The parts whose structure differs from the DE10 text, on random or directed traffic (coco_units_tb.sv):
#   ram    cass_dpram and coco_hexram_a5 against upstream's cass_dpram and cas_dpram
#   ff40   fdc.sv's two $FF40 blocks as each build reads them, side by side, with INTRQ rising and falling at any clock
#   lba    wd1793.sv's block address from request to the end of the ack, with the side changed meanwhile
# Two planted faults must be found: no INTRQ mask in ff40, and no hold in lba.
# usage: tb/de25/coco_units.sh   needs verilator 5 (with --timing) on PATH; env DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "coco_units.sh: needs verilator" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/coco_units; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd); fail=0
python3 -B -I - "$O" <<'EOP'
import re, sys
O = sys.argv[1]
def arm(text, de25):
    out, st = [], [True]
    for l in text.split('\n'):
        m = re.match(r'`(ifdef|ifndef|else|endif)\b\s*(\w*)', l)
        if not m: out += [l] if all(st) else []
        elif m[1] == 'else': st[-1] = not st[-1]
        elif m[1] == 'endif': st.pop()
        else:
            assert m[2] == 'MISTER_DE25', l
            st.append(de25 == (m[1] == 'ifdef'))
    return '\n'.join(out) + '\n'
def cut(t, a, b):
    assert t.count(a) == 1 and t.count(b) == 1, (a, b)
    return t[t.index(a):t.index(b)]
f = open('rtl/fdc.sv').read()
regs = cut(f, "wire\t[3:0]\tDRIVE_SEL_EXT_PRE", '// Control signals for the wd1793')
head = '''(input CLK, RESET_N, dragon, FF40_CLK, FF40_ENA, selected_INTRQ, input [7:0] DATA_IN, output [15:0] o);
reg [7:0] DRIVE_SEL_EXT; reg MOTOR, WRT_PREC, DENSITY;
%s HALT_EN;
wire HALT_EN_RST = RESET_N & ~selected_INTRQ;
assign o = {drive_index, DRIVE_SEL_EXT, MOTOR, WRT_PREC, DENSITY, HALT_EN};
'''
new = arm(regs, True)
bad = new.replace('assign HALT_EN = halt_en_q & ~selected_INTRQ;', 'assign HALT_EN = halt_en_q;')
assert bad != new
def mod(name, kind, body):
    h = (head % kind).replace('assign o =', 'reg [2:0] drive_index;\nassign o =')
    d = 'reg\t\t[2:0]\tdrive_index;'
    assert body.count(d) == 1
    return 'module %s %s%sendmodule\n' % (name, h, body.replace(d, ''))
open(O + '/ff40.sv', 'w').write(mod('ff40_up', 'reg', arm(regs, False)) + '`ifdef BAD_FF40\n' + mod('ff40_a5', 'wire', bad)
                                + '`else\n' + mod('ff40_a5', 'wire', new) + '`endif\n')
c = open('rtl/Cassette_Write.sv').read()
m = re.findall(r'module cass_dpram.*?endmodule', c, re.S); assert len(m) == 1
open(O + '/up.sv', 'w').write(m[0].replace('module cass_dpram', 'module cass_dpram_up').replace('always_ff@', 'always @') + '\n')
w = open('rtl/wd1793.sv').read(); a = 'assign sd_lba    = lba_h;'
assert w.count(a) == 1
open(O + '/wd1793_live.sv', 'w').write(w.replace(a, 'assign sd_lba    = lba_now;'))
EOP
V="verilator --binary --timing -j 1 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -DMISTER_DE25 --top-module coco_units_tb"
run() { # NAME, PASS or FAIL wanted, wd1793 source, options
	n=$1; want=$2; w=$3; shift 3
	# shellcheck disable=SC2086
	$V "$@" --Mdir "$O/$n" tb/de25/coco_units_tb.sv "$O/ff40.sv" "$O/up.sv" rtl/cassetteoverlay/bram.sv de25/rtl/ram_a5.sv \
		de25/rtl/coco_ram_a5.sv de25/rtl/wd1793_dpram_a5.sv "$w" > "$O/$n.build" 2>&1 || { tail -30 "$O/$n.build"; echo "FAILED: coco_units, $n did not build"; exit 1; }
	"$O/$n/Vcoco_units_tb" > "$O/$n.log" 2>&1 || true
	if grep -q '^PASS' "$O/$n.log"; then got=PASS; else got=FAIL; fi
	echo "$n ($want wanted): $(grep -E '^(PASS|FAIL)' "$O/$n.log" | tail -1)"
	[ $got = "$want" ] && grep -q '^PASS\|^FAIL' "$O/$n.log" || fail=1
}
run port PASS rtl/wd1793.sv
run fault_intrq FAIL rtl/wd1793.sv -DBAD_FF40
run fault_hold FAIL "$O/wd1793_live.sv"
[ $fail = 0 ] && echo "PASSED: coco_units" || { echo "FAILED: coco_units"; exit 1; }

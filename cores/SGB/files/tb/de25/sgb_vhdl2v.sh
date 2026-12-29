#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25 build lists it, turned into Verilog by GHDL for the benches: $O/nl.sv holds SNES, GBse,
# gbc_snd, CEGen, ascal, eReg_SavestateV (by hand) and the RAM entities, one netlist per shape behind a wrapper.
# usage: tb/de25/sgb_vhdl2v.sh OUT_DIR [merge]   (needs python3 and GHDL 7; 5.0.1 refuses DSP.vhd)
set -eu
cd "$(dirname "$0")/../.."
O=${1:?usage: tb/de25/sgb_vhdl2v.sh OUT_DIR}
mkdir -p "$O/gh" "$O/nl"
if [ "${2:-}" != merge ]; then # merge: only write nl.sv again from the netlists there
GF="--std=08 -frelaxed -fsynopsys --workdir=$O/gh"
# shellcheck disable=SC2046,SC2086
ghdl -a $GF $(sed -n 's/^set.*VHDL_FILE.*qip_path) \([^ ]*\) \].*/de25\/\1/p' de25/files_de25.qip) > "$O/gh/a.log" 2>&1 ||
	{ grep -A2 error "$O/gh/a.log"; exit 1; }
syn() { # NAME [generics] ENTITY
	o=$1; shift
	# shellcheck disable=SC2086
	ghdl --synth $GF --latches --out=verilog "$@" > "$O/nl/$o.v" 2> "$O/nl/$o.err" || { echo "FAIL $o"; grep error "$O/nl/$o.err"; exit 1; }
}
dif() { o=$1 e=$2; shift 2; syn "$o" -gaddr_width_a="$1" -gdata_width_a="$2" -gaddr_width_b="$3" -gdata_width_b="$4" ${5:+"-gmem_init_file=$5"} "$e"; }
for e in SNES GBse gbc_snd CEGen; do syn $e $e; done
for w in 17 16 15; do syn d$w -gaddr_width=$w -gdata_width=8 dpram; done
dif f16 dpram_dif 16 8 15 16; dif f11 dpram_dif 11 8 10 16; dif f7 dpram_dif 7 8 7 8
dif f8 dpram_dif 8 8 7 16 bootroms/sgb_boot.mif
dif c13 dpram_difclk 13 8 13 8; dif c7 dpram_difclk 7 8 7 8
syn s12 -gaddr_width=12 -gdata_width=8 -gmem_init_file=src/savestates.mif spram
# the framework's scaler, with the generics tb/de25/top.sh gives it
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
fi
python3 -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]; N = O + '/nl/'
KEEP = ('SNES', 'GBse', 'gbc_snd', 'CEGen')
out, tops = [], {}
def mif(path, dst, n):
    w = [0] * n; body = False
    for l in open(path):
        l = l.split('--')[0].strip().rstrip(';')
        if re.match(r'(CONTENT\s*)?BEGIN', l, re.I): body = True; continue
        m = re.match(r'(\[?)([0-9A-Fa-f]+)(?:\.\.([0-9A-Fa-f]+)\])?\s*:\s*(.*)$', l)
        if not body or not m: continue
        a = int(m.group(2), 16); v = [int(x, 16) for x in m.group(4).split()]
        for k in range(a, (int(m.group(3), 16) if m.group(3) else a + len(v) - 1) + 1): w[k] = v[(k - a) % len(v)]
    assert any(w), path
    open(dst, 'w').write('\n'.join('%02x' % x for x in w) + '\n')
mif('bootroms/sgb_boot.mif', N + 'f8.hex', 256); mif('src/savestates.mif', N + 's12.hex', 4096)
for o in KEEP + ('d17', 'd16', 'd15', 'f16', 'f11', 'f7', 'f8', 'c13', 'c7', 's12'):
    s = open(N + o + '.v').read()
    names = re.findall(r'^module\s+(\S+)', s, re.M); tops[o] = o if o in KEEP else o + '__' + names[-1]
    for n in sorted(names, key=len, reverse=True):
        if n not in KEEP: s = re.sub(r'(?<![\w.])' + re.escape(n) + r'(?!\w)', o + '__' + n, s)
    if o in ('f8', 's12'):  # Quartus's ram_init_file
        s, k = re.subn(r'^(.*\breg \[7:0\] (\w+)\[\d+:0\] ?;.*)$', lambda m: m.group(1) + '\n  initial $readmemh("%s", %s);' % (N + o + '.hex', m.group(2)), s, flags=re.M)
        assert k == 1, (o, k)
    out.append(s)
IO = '''input tri1 enable_a, input tri0 wren_a, input tri1 cs_a, input wire [A-1:0] address_a, input tri0 [DA-1:0] data_a, output wire [DA-1:0] q_a,
 input tri1 enable_b, input tri0 wren_b, input tri1 cs_b, input tri0 [B-1:0] address_b, input tri0 [DB-1:0] data_b, output wire [DB-1:0] q_b);
generate '''
C = ''.join(',.%s_%s(%s_%s)' % (p, x, p, x) for x in 'ab' for p in ('enable', 'wren', 'cs', 'address', 'data', 'q'))
G4 = '#(parameter addr_width_a=8, data_width_a=8, addr_width_b=8, data_width_b=8, parameter mem_init_file=" ", localparam A=addr_width_a, B=addr_width_b, DA=data_width_a, DB=data_width_b)'
END = '$error("no netlist of this shape"); endgenerate\nendmodule\n'
cond = lambda t: 'if (A==%d && DA==%d && B==%d && DB==%d)' % t
out.append('module dpram #(parameter addr_width=8, data_width=8, parameter mem_init_file=" ", localparam A=addr_width, B=addr_width, DA=data_width, DB=data_width) (input wire clock, ' + IO +
    ''.join('%s %s r(.clock(clock)%s); else ' % (cond((w, 8, w, 8)), tops['d%d' % w], C) for w in (17, 16, 15)) + END)
out.append('module dpram_dif ' + G4 + ' (input wire clock, ' + IO +
    ''.join('%s %s r(.clock(clock)%s); else ' % (cond(t), tops[o], C) for o, t in (('f16', (16, 8, 15, 16)), ('f11', (11, 8, 10, 16)), ('f7', (7, 8, 7, 8)), ('f8', (8, 8, 7, 16)))) + END)
out.append('module dpram_difclk ' + G4 + ' (input wire clock0, clock1, ' + IO +
    ''.join('%s %s r(.clock0(clock0),.clock1(clock1)%s); else ' % (cond((w, 8, w, 8)), tops['c%d' % w], C) for w in (13, 7)) + END)
out.append('module spram #(parameter addr_width=8, data_width=8, parameter mem_init_file=" ") (input wire clock, input wire [addr_width-1:0] address, input tri0 [data_width-1:0] data, input tri1 enable, input wire wren, output wire [data_width-1:0] q, input tri1 cs);\n' +
    tops['s12'] + ' r(.clock(clock),.address(address),.data(data),.enable(enable),.wren(wren),.q(q),.cs(cs));\nendmodule\n')
out.append('''module eReg_SavestateV #(parameter index=0, Adr=0, upper=0, lower=0, parameter [63:0] def=0) (input wire clk,
 input wire [63:0] BUS_Din, input wire [9:0] BUS_Adr, input wire BUS_wren, input wire BUS_rst, output reg [63:0] BUS_Dout,
 input wire [upper:lower] Din, output reg [upper:lower] Dout);
initial Dout = def[upper:lower];
always @(posedge clk) if (BUS_rst) Dout <= def[upper:lower]; else if (BUS_Adr == Adr + index && BUS_wren) Dout <= BUS_Din[upper:lower];
always @* begin BUS_Dout = 64'd0; if (BUS_Adr == Adr + index) BUS_Dout[upper:lower] = Din; end
endmodule
''')
open(O + '/nl.sv', 'w').write('\n'.join(out))
print('sgb_vhdl2v: %d netlists in %s/nl.sv' % (len(tops), O))
PYEOF

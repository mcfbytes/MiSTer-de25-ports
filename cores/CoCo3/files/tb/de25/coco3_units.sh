#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The parts whose structure differs from the DE10 text, each beside upstream's own text, taken out of the sources here:
# mc6809glb.v's NMI latch, fdc.sv's and sdc_top.sv's halt bit, the VDAC table, the line buffer and the cassette RAM. The
# altera_syncram is a model of its simple dual-port form, whose contents come from rtl/VDAC.mif.
# usage: tb/de25/coco3_units.sh   needs iverilog on PATH; env DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in iverilog vvp; do command -v $t >/dev/null || { echo "coco3_units.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/coco3_units; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd); fail=0
python3 -I - "$O" <<'EOP'
import re, sys
O = sys.argv[1]
def one(pat, s, f=re.S):
    m = re.findall(pat, s, f)
    if len(m) != 1: sys.exit('FAIL: %d matches of %r' % (len(m), pat))
    return m[0]
out = []
# the NMI latch: both forms between the registers they share
s = open('rtl/mc6809glb/mc6809glb.v').read()
new, old = one(r"`ifdef MISTER_DE25\n(// The latch on MASTER.*?)`else\n(always @\(negedge NMISample2.*?)`endif\n", s)
new = re.sub(r"`ifdef MISTER_DE25\n|`endif\n|reg rnRESET=0;[^\n]*\n|// Declared before[^\n]*\n", '', new)
for name, body, decl in (('nmi_new', new, 'wire NMILatched;'), ('nmi_old', old, 'reg NMILatched = 1;')):
    out.append('''module %s(input MASTER, E, nNMI, nRESET, NMIClear_nxt, input [15:0] s_nxt, output q);
reg NMISample = 1, NMISample2 = 1, NMIClear = 0, NMIMask = 1, rnRESET = 0; reg [15:0] s = 0; %s
wire wNMIClear = NMIClear; assign q = NMILatched;
always @(negedge MASTER) if (E) NMISample <= nNMI;
always @(negedge MASTER) if (E) begin
	rnRESET <= nRESET; NMISample2 <= NMISample;
	if (rnRESET == 1) begin s <= s_nxt; NMIClear <= NMIClear_nxt; if (s != s_nxt) NMIMask <= 1'b0; end
	else begin NMIMask <= 1'b1; NMIClear <= 1'b0; end
end
%s
endmodule
''' % (name, decl, body))
# the halt bit
for f, n in (('fdc', 'fdc'), ('sdc_top', 'sdc')):
    s = open('rtl/%s.sv' % f).read()
    new, old = one(r"`ifdef MISTER_DE25\n(// INTRQ clears the bit.*?)`else\n(always @\(negedge FF40_CLK or negedge HALT_EN_RST\).*?)`endif\n", s)
    for name, body, decl in ((n + '_new', new, 'wire HALT_EN;'), (n + '_old', old, 'reg HALT_EN = 0; wire HALT_EN_RST = RESET_N & ~selected_INTRQ;')):
        out.append('module %s(input FF40_CLK, RESET_N, FF40_ENA, sdc_always, selected_INTRQ, input [7:0] DATA_IN, output q);\n%s\nassign q = HALT_EN;\n%sendmodule\n' % (name, decl, body))
open(O + '/cut.v', 'w').write('\n'.join(out))
mif = open('rtl/VDAC.mif').read()
v = {int(a, 16): d for a, d in re.findall(r'(?m)^\s*([0-9A-Fa-f]+)\s*:\s*([0-9A-Fa-f]+)\s*;', mif)}
if sorted(v) != list(range(256)): sys.exit('FAIL: rtl/VDAC.mif: not 256 words')
open(O + '/vdac.hex', 'w').write('\n'.join(v[i] for i in range(256)) + '\n')
EOP
iverilog -g2012 -s coco3_units_tb -DVDAC_HEX="\"$O/vdac.hex\"" -o "$O/u.vvp" tb/de25/coco3_units_tb.sv "$O/cut.v" de25/rtl/ram_a5.sv de25/rtl/coco3_ram_a5.sv
vvp -n "$O/u.vvp" > "$O/u.log"; cat "$O/u.log"
grep -q '^PASS' "$O/u.log" || fail=1
# controls: each edit must make a difference
ctl() { # NAME FILE SED WHAT
	sed "$3" "$2" > "$O/c.v"; cmp -s "$2" "$O/c.v" && { echo "FAIL control $1: the edit matched nothing"; fail=1; return; }
	cut=$O/cut.v; ram=de25/rtl/coco3_ram_a5.sv; if [ "$2" = "$cut" ]; then cut=$O/c.v; else ram=$O/c.v; fi
	iverilog -g2012 -s coco3_units_tb -DVDAC_HEX="\"$O/vdac.hex\"" -o "$O/c.vvp" tb/de25/coco3_units_tb.sv "$cut" de25/rtl/ram_a5.sv "$ram"
	vvp -n "$O/c.vvp" > "$O/c.log"
	if grep -q '^FAIL .*differences' "$O/c.log" && grep -q "^differs: $4" "$O/c.log"; then echo "ok   control $1: $(grep -m1 '^FAIL' "$O/c.log")"
	else echo "FAIL control $1: no difference in $4"; tail -2 "$O/c.log"; fail=1; fi
}
ctl nmi_old_mask "$O/cut.v" 's/NMILatched_r <= NMIMask_new;/NMILatched_r <= NMIMask;/' 'NMI'
ctl nmi_no_clear "$O/cut.v" 's/assign NMILatched = NMILatched_r | wNMIClear;/assign NMILatched = NMILatched_r;/' 'NMI'
ctl halt_no_mask "$O/cut.v" 's/assign HALT_EN = halt_en_q & ~selected_INTRQ;/assign HALT_EN = halt_en_q;/' 'fdc'
ctl vdac_no_enable de25/rtl/coco3_ram_a5.sv 's/always @(posedge clk) if (ce) begin/always @(posedge clk) begin/' 'VDAC'
ctl tape_late de25/rtl/coco3_ram_a5.sv 's/\.clock1(~CLK)/.clock1(CLK)/' 'cassette'
[ $fail = 0 ] && echo "PASSED: coco3_units" || { echo "FAILED: coco3_units"; exit 1; }

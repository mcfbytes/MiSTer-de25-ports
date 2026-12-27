#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Proves with yosys that a DE25 copy of a VHDL file is the same logic as upstream's file, register by register: the copies whose
# edits only change how something is written. Then the same for the Verilog under MISTER_DE25. Three planted edits must not be proven.
# Not here: the SDRAM controller (pc88_sdram.sh) and the three copies whose ports changed (T80a_ce, SUBunitsMiSTer, PC88MiSTer).
# GHDL does not take upstream's text for the reasons that the copies exist: its case choices are given here as the generics' values,
# and seekcont's case gets an empty `others`, which no value of 0 and 1 reaches.
# usage: tb/de25/pc88_equiv.sh   env: DE25_TB_OUT; needs ghdl and yosys on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl yosys; do command -v $t >/dev/null || { echo "pc88_equiv.sh: needs $t on PATH" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/pc88_equiv.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
G="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared"; fail=0
net() { # DIRECTORY ENTITY FILE EDIT: the entity as Verilog
	mkdir -p "$1"; w=$1; e=$2
	LC_ALL=C tr -cd '\11\12\40-\176' < "$3" | sed 's/\bvmode\b/vmode_n/gI' | sed "$4" > "$w/s.vhd"
	ghdl -a $G --workdir="$w" "$w/s.vhd" > "$w/log" 2>&1 || { cat "$w/log"; return 1; }
	ghdl --synth $G --latches --workdir="$w" --out=verilog "$e" > "$w/nl.v" 2>> "$w/log" || { grep error "$w/log"; return 1; }
	grep -q '^module' "$w/nl.v"
}
same() { # NAME: true when $out/NAME/up and $out/NAME/a5 are proven equal
	for x in up a5; do
		# GHDL numbers its own nets, and the same number is another net on the other side. A register gets the name of the VHDL
		# signal it is assigned to, every other number its side's letters, so that equiv_make pairs what belongs together
		python3 -I - "$out/$1/$x/nl.v" $x <<'PYEOF'
import re, sys
f, side = sys.argv[1:]
s = open(f).read()
regs = list(re.findall(r'(?m)^\s*reg\s+(?:\[[^]]+\]\s*)?(n\d+\w*);', s))
name = {}
for v, n in re.findall(r'(?m)^\s*assign (\w+) = (n\d+\w*);', s):
    if re.match(r'n\d', v): continue
    parts = re.search(r'(?m)^\s*assign %s = \{([^}]*)\};' % n, s)             # a signal of several registers
    for k, r in enumerate(re.split(r',\s*', parts.group(1)) if parts else [n]):
        if r in regs: name.setdefault(r, '%s__r%d' % (v.lower(), k))
# the rest (VHDL variables) by their order. A wrong pair could only fail: each pair is proven, and the ports too
for k, r in enumerate(x for x in regs if x not in name): name[r] = 'anon__r%d' % k
open(f, 'w').write(re.sub(r'\bn\d+\w*', lambda m: name.get(m.group(0), side + '_' + m.group(0)), s))
PYEOF
		yosys -q -p "read_verilog $out/$1/$x/nl.v; hierarchy -auto-top; proc; flatten; memory_map; async2sync; rename -top $x; write_rtlil $out/$1/$x.il" > "$out/$1/$x.log" 2>&1 ||
			{ tail -3 "$out/$1/$x.log"; return 2; }
	done
	yosys -p "read_rtlil $out/$1/up.il; read_rtlil $out/$1/a5.il; equiv_make up a5 eq; hierarchy -top eq; opt -share_all; equiv_struct; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" \
		> "$out/$1/log" 2>&1
}
n=0
while IFS='|' read -r name entity up a5 read edit; do
	n=$((n + 1)); d=$out/$name
	mkdir -p "$d"
	if [ -n "$edit" ]; then
		sed "$edit" "$a5" > "$d/planted.vhd"; ! cmp -s "$a5" "$d/planted.vhd" || { echo "FAIL $name: the edit matched nothing"; fail=1; continue; }
		a5=$d/planted.vhd
	fi
	{ net "$d/up" $entity "$up" "$read" && net "$d/a5" $entity "$a5" ''; } || { echo "FAIL $name: GHDL"; fail=1; continue; }
	r=0; same "$name" || r=$?
	if [ -z "$edit" ]; then
		if [ $r = 0 ]; then echo "ok   $name: $(grep -o 'Found [0-9]* \$equiv cells' "$d/log" | tail -1), all proven"
		else echo "FAIL $name: not proven"; tail -8 "$d/log"; fail=1; fi
	elif grep -q 'unproven \$equiv' "$d/log"; then echo "ok   $name: $(grep -m1 -o 'Found.*unproven.*' "$d/log")"
	else echo "FAIL $name: no unproven cell"; tail -8 "$d/log"; fail=1; fi
done <<'EOL'
INTCONTS|INTCONTS|rtl/INTCONTS.vhd|de25/rtl/INTCONTS_a5.vhd|s/when CNTADR =>/when x"e4" =>/;s/when MSKADR =>/when x"e6" =>/|
KANJIROM|KANJIROM|rtl/KANJIROM.vhd|de25/rtl/KANJIROM_a5.vhd|s/when BASEADR =>/when x"e8" =>/;s/when BASEADR+x"01" =>/when x"e9" =>/|
CRTCREGS|CRTCREGS|rtl/VIDEO/CRTCREGS.vhd|de25/rtl/CRTCREGS_a5.vhd|s/when CMDADR =>/when x"51" =>/;s/when DATADR=>/when x"50" =>/|
seekcont|seekcont|rtl/FDC/seekcont.vhd|de25/rtl/seekcont_a5.vhd|/tdo(3)<=tdi(3);/a when others =>|
INTCONTS_fault|INTCONTS|rtl/INTCONTS.vhd|de25/rtl/INTCONTS_a5.vhd|s/when CNTADR =>/when x"e4" =>/;s/when MSKADR =>/when x"e6" =>/|s/elsif(ADR=MSKADR)/elsif(ADR=CNTADR)/
CRTCREGS_fault|CRTCREGS|rtl/VIDEO/CRTCREGS.vhd|de25/rtl/CRTCREGS_a5.vhd|s/when CMDADR =>/when x"51" =>/;s/when DATADR=>/when x"50" =>/|s/elsif(ADR=DATADR)/elsif(ADR\/=CMDADR)/
EOL
# the Verilog with guarded edits: each module's text as the DE10 build reads it against the DE25 build's, with all that is below it
V=$(sed -n 's/^set_global_assignment -name \(SYSTEM\)*VERILOG_FILE *\[file join \$::quartus(qip_path) \.\.\/\(rtl\/[^ ]*\) *\].*/\2/p' de25/files_de25.qip)
mkdir "$out/v"
for f in $V; do mkdir -p "$out/v/$(dirname "$f")"; cp "$f" "$out/v/$f"; done
# names only: slang refuses the DE10 text's second block called gen_adpcm, and ps2mouse's two registers moved out of a block without a name
sed -i 's/use_adpcm==2 ) begin: gen_adpcm$/&_opna/' "$out/v/rtl/sound/jt12/hdl/jt12_top.v"
sed -i 's/^always @(posedge clk) begin/& : b/' "$out/v/rtl/ps2mouse.v"
V=$(echo "$V" | tr '\n' ' ')rom.v		# the rhythm ROM: any function of its address will do here
echo 'module RHYTHM_ROM(input [12:0] address, input clock, input rden, output reg [7:0] q); always @(posedge clock) if (rden) q <= address[12:5] ^ address[7:0]; endmodule' > "$out/v/rom.v"
# op_result_hd is used in a generate block above its declaration outside: slang makes a new, undriven net of it there, which Quartus 17 does
# not. Both readings get the declaration above; it is one line, 14 bits wide in both places
python3 -I - "$out/v/rtl/sound/jt12/hdl/jt12_top.v" <<'PYEOF'
import re, sys
s = open(sys.argv[1]).read()
s, a = re.subn(r"`ifdef MISTER_DE25\n(wire    \[13:0\]  op_result_hd;)[^\n]*\n`endif\n", r"\1\n", s)
s, b = re.subn(r"`ifndef MISTER_DE25\nwire    \[13:0\]  op_result_hd;\n`endif\n", "", s)
assert a == b == 1
open(sys.argv[1], 'w').write(s)
PYEOF
moves() { # NAME TOP: true when both readings are proven equal
	mkdir -p "$out/$1"
	for x in up a5; do
		[ $x = up ] && D=-DPC88_DE10 || D=-DMISTER_DE25
		(cd "$out/v" && yosys -m slang -q -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 $D --top $2 $V; proc; flatten; memory; async2sync; rename -top $x; write_rtlil $out/$1/$x.il") \
			> "$out/$1/$x.log" 2>&1 || { grep -m3 ERROR "$out/$1/$x.log" || tail -3 "$out/$1/$x.log"; return 2; }
	done
	[ $2 != ps2mouse ] || sed -i 's/\\b\.\(state\|timer\)\>/\\\1/g' "$out/$1/up.il"
	yosys -p "read_rtlil $out/$1/up.il; read_rtlil $out/$1/a5.il; equiv_make up a5 eq; hierarchy -top eq; opt -share_all; equiv_struct; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" \
		> "$out/$1/log" 2>&1
}
for t in jtopna jt03 ps2mouse cmt_rec cmt_serial; do
	n=$((n + 1))
	if moves $t $t; then echo "ok   $t: $(grep -o 'Found [0-9]* \$equiv cells' "$out/$t/log" | tail -1), all proven"
	else echo "FAIL $t: not proven"; tail -8 "$out/$t/log" 2>/dev/null || :; fail=1; fi
done
n=$((n + 1))
python3 -I - "$out/v/rtl/sound/jt12/hdl/jt12_top.v" <<'PYEOF'
import re, sys
s = open(sys.argv[1]).read()
b = 'wire opna_enable_B = enable_irq_B & flag_mask[1];'
assert s.count(b) == 2
open(sys.argv[1], 'w').write(s.replace(b, b.replace('[1]', '[0]'), 1))     # the first one is the DE25 build's
PYEOF
if moves jtopna_fault jtopna; then echo "FAIL jtopna_fault: proven"; fail=1
elif grep -q 'unproven \$equiv' "$out/jtopna_fault/log"; then echo "ok   jtopna_fault: $(grep -m1 -o 'Found.*unproven.*' "$out/jtopna_fault/log")"
else echo "FAIL jtopna_fault: no unproven cell"; fail=1; fi
[ $fail = 0 ] && echo "PASSED: pc88_equiv, $n rows" || { echo "FAILED: pc88_equiv"; exit 1; }

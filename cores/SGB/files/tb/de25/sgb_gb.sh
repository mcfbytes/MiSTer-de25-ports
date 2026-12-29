#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Game Boy with its RAMs on clk_sys (DE25) beside the DE10's text with its gated RAM clocks (sgb_gb_tb.sv), both on
# the CPU and sound GHDL makes from the core's VHDL, at the three speeds; then planted faults in the RAM form.
# usage: tb/de25/sgb_gb.sh   env: DE25_TB_OUT (default tb/out/de25; keeps v2v/nl.sv), SGB_GB_FRAMES (default 12)
set -eu
cd "$(dirname "$0")/../.."
T=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$T/gb"; T=$(cd "$T" && pwd); O=$T/gb
[ -s "$T/v2v/nl.sv" ] || sh tb/de25/sgb_vhdl2v.sh "$T/v2v"
python3 -I tb/de25/sgb_gb_rom.py "$O/rom.hex" "$O/boot.hex"
G=rtl/chip/SGB/GB
FILES="$G/megaswizzle.sv $G/timer.v $G/sprites.v $G/sprites_extra.v $G/sprites_extra_store.v $G/hdma.v $G/link.v $G/gb.v rtl/cheatcodes.sv"
# A: the DE10 text, its modules renamed; reset_r's gated clock as the enable Quartus 17 makes of it (SGB.qsf:
# SYNTH_GATED_CLOCK_CONVERSION; the conversion does not reach RAM blocks, so theirs stay gated)
sed -f tb/de25/sgb_video_v.sed $G/video.v > "$O/video.v"
FILES="$O/video.v $FILES"
: > "$O/de10.sv"
# (megaswizzle.sv and cheatcodes.sv, whose DE10 text writes nets, serve both)
for f in $FILES; do case $f in *megaswizzle*|*cheatcodes*) continue;; esac; iverilog -g2012 -E -o "$O/x" "$f"; cat "$O/x" >> "$O/de10.sv"; echo >> "$O/de10.sv"; done
python3 -I - "$O/de10.sv" <<'PYEOF'
import re, sys
s = open(sys.argv[1]).read()
for m in sorted(set(re.findall(r'^\s*module\s+(\w+)', s, re.M)) | {'dpram_difclk', 'dpram_dif'}):
    s = re.sub(r'(?m)^(\s*(?:module\s+)?)%s\b(?=\s*(#|\(|\w+\s*\(|$))' % m, r'\g<1>%s_de10' % m, s)
s, n = re.subn(r'always\s*@\s*\(posedge clk\) begin\n\s*reset_r <= reset;', 'always @(posedge clk_sys) if (ce) begin\n\treset_r <= reset;', s); assert n == 1
assert s.count('clk_cpu = clk_sys & ce_cpu') == 1
open(sys.argv[1], 'w').write(s)
PYEOF
fails=0
build() { # NAME RAM_FILE
	verilator --binary --timing -j 2 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -DMISTER_DE25=1 --top-module sgb_gb_tb \
		--Mdir "$O/$1" -o sim tb/de25/sgb_gb_tb.sv "$O/de10.sv" $FILES "$T/v2v/nl.sv" "$2" > "$O/$1.build" 2>&1 || { tail -n 20 "$O/$1.build"; return 1; }
}
sim() { "$O/$1/sim" +rom="$O/rom.hex" +boot="$O/boot.hex" +frames="$2" +div="$3" +seed="$4" > "$O/$1_$3_$4.log" 2>&1 || :; grep -q '^PASS' "$O/$1_$3_$4.log"; }
F=${SGB_GB_FRAMES:-12}
build good de25/rtl/sgb_ram_a5.sv || { echo "FAIL the bench does not build"; exit 1; }
for a in "0 1" "1 2" "2 3"; do
	# shellcheck disable=SC2086
	set -- $a
	if sim good "$F" "$1" "$2"; then echo "ok   speed $1:"; else echo "FAIL speed $1:"; fails=$((fails + 1)); fi
	grep -v '^- ' "$O/good_$1_$2.log" | head -n 14 | sed 's/^/       /'
done
# planted faults, in sgb_ram_a5.sv's sgb_a5_gate: the same run must show a difference
nf=0
for name in no_forward enable_only; do
	nf=$((nf + 1))
	python3 -I - "$name" "$O/f.sv" <<'PYEOF'
import sys
s = open('de25/rtl/sgb_ram_a5.sv').read()
A = '.addr_a(addr_a), .d_a(d_a), .we_a(we_a & ce_a), .q_a(q)'
R = {'no_forward': [('assign q_a = we_a ? d_a : q;', 'assign q_a = q;')],
     # the whole port behind the enable, as if Quartus 17 did convert a RAM's gated clock
     'enable_only': [('wire [DW-1:0] q;', 'wire [DW-1:0] q; reg [AW-1:0] ah = 0; always @(posedge clk) if (ce_a) ah <= addr_a;'),
                     (A, A.replace('.addr_a(addr_a)', '.addr_a(ce_a ? addr_a : ah)'))]}
for a, b in R[sys.argv[1]]:
    assert s.count(a) == 1, (a, s.count(a)); s = s.replace(a, b)
open(sys.argv[2], 'w').write(s)
PYEOF
	build "f_$name" "$O/f.sv" || { echo "FAIL fault $name: does not build"; fails=$((fails + 1)); continue; }
	sim "f_$name" "$F" 0 1 || :
	if ! grep '^differences' "$O/f_${name}_0_1.log" | grep -q '[1-9]'; then echo "FAIL fault $name: no difference seen"; fails=$((fails + 1))
	else echo "ok   fault $name: caught ($(grep '^differences' "$O/f_${name}_0_1.log"))"; fi
done
[ $fails -eq 0 ] && echo "PASSED: sgb_gb, $nf planted faults caught" || { echo "FAILED: sgb_gb ($fails)"; exit 1; }

#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The block RAM forms in lock step with what they replace: four VHDL entities (pc88_ram_tb.vhd, GHDL) and cmt_file.sv's
# block buffer (pc88_cmt_tb.sv, Icarus). A copy with its bypass or its hold taken out must fail.
# usage: tb/de25/pc88_ram.sh   env: DE25_TB_OUT; needs GHDL >= 4 and Icarus >= 12 on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl iverilog vvp; do command -v $t >/dev/null || { echo "pc88_ram.sh: needs $t on PATH" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/pc88_ram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
F="--std=08 -fsynopsys -frelaxed -fexplicit -Wno-hide"; fail=0
vhdl() { # DIRECTORY COPY: true when it passes
	mkdir -p "$1/up"		# a directory a library: both have an addressmap_pkg, and so the same object file
	# the four entities of the copy: the others need the framework's VHDL, which pc88_ghdl.sh reads
	python3 -I - "$2" > "$1/copy.vhd" <<'PYEOF'
import re, sys
t = open(sys.argv[1]).read()
for p in re.split(r'(?m)^(?=library ieee;)', t):
    if re.search(r'(?m)^entity (TEXTRAM|graphbuf|font8ram|SUBMEM) is', p): sys.stdout.write(p)
PYEOF
	for f in rtl/addressmap_MiSTer_pkg.vhd rtl/TEXTRAM.vhd rtl/VIDEO/graphbuf.vhd rtl/Font/font8ram.vhd rtl/SUBunit/submem.vhd; do
		LC_ALL=C tr -cd '\11\12\40-\176' < "$f" > "$1/up/$(basename "$f")"
		ghdl -a $F --work=up --workdir="$1/up" "$1/up/$(basename "$f")" || return 2
	done
	for f in "$1/up/addressmap_MiSTer_pkg.vhd" "$1/copy.vhd" tb/de25/pc88_ram_tb.vhd; do ghdl -a $F --workdir="$1" -P"$1/up" "$f" || return 2; done
	(cd "$1" && ghdl -e $F --workdir="$1" -P"$1/up" pc88_ram_tb && ghdl -r $F --workdir="$1" -P"$1/up" pc88_ram_tb) > "$1/log" 2>&1 || :
	cat "$1/log"; grep -q 'PASS$' "$1/log"
}
cmt() { # DIRECTORY SOURCE
	mkdir -p "$1"
	iverilog -g2012 -E -o "$1/up.sv" rtl/cmt_file.sv && sed -i 's/^module cmt_file\b/module cmt_file_up/' "$1/up.sv"
	iverilog -g2012 -E -DMISTER_DE25 -o "$1/de25.sv" "$2"
	iverilog -g2012 -s pc88_cmt_tb -o "$1/v" tb/de25/pc88_cmt_tb.sv "$1/up.sv" "$1/de25.sv" de25/rtl/pc88_ram_a5.sv || return 2
	vvp -n "$1/v" > "$1/log"; cat "$1/log"; grep -q '^PASS' "$1/log"
}
C=de25/rtl/pc88_ram_a5.vhd
vhdl "$out/ok" $C || { fail=1; echo "FAIL the VHDL entities"; }
cmt "$out/c" rtl/cmt_file.sv || { fail=1; echo "FAIL cmt_file"; }
n=0
while IFS='|' read -r what file expr; do
	n=$((n + 1)); sed "$expr" $file > "$out/f$n"
	! cmp -s $file "$out/f$n" || { fail=1; echo "FAIL fault $what: the edit matched nothing"; continue; }
	case $file in *.vhd) k=vhdl;; *) k=cmt;; esac
	r=0; $k "$out/d$n" "$out/f$n" > "$out/l$n" 2>&1 || r=$?
	if [ $r = 1 ] && grep -q "differs" "$out/l$n"; then echo "ok   fault $what: $(grep -m1 'differs' "$out/l$n")"; else fail=1; echo "FAIL fault $what: exit $r, and no difference named"; tail -3 "$out/l$n"; fi
done <<EOF
no bypass in TEXTRAM|$C|s/^\tq_b<=byp_q when byp='1' else ram_qb;/\tq_b<=ram_qb;/
no hold in graphbuf|$C|s/nxt<=rdaddress when ce='1' else hold;/nxt<=rdaddress;/
power-up pattern of SUBMEM|$C|s/"001" | "011" | "100" | "110"/"001" | "011" | "101" | "110"/
rptr_next without its step|rtl/cmt_file.sv|s/rptr_next = rptr + 1'd1;/rptr_next = rptr;/
EOF
[ $fail = 0 ] && echo "PASSED: pc88_ram" || { echo "FAILED: pc88_ram"; exit 1; }

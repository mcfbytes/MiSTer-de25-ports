#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The turned picture's writer (de25/rtl/psikyo_rotate_a5.sv) beside the DE10 text of the framework's screen_rotate, at this core's
# pixel rates (tb/de25/psikyo_rotate_tb.sv): both DDR ports must lose nothing, also with HQ2x; the framework's own form, one write a
# dot, keeps up with the fast port only; past its limit this one must lose too, and each planted fault must fail.
# usage: tb/de25/psikyo_rotate.sh   needs iverilog; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
V=sys/arcade_video.v N=de25/rtl/psikyo_rotate_a5.sv
out=${DE25_TB_OUT:-tb/out/de25}/psikyo_rotate; mkdir -p "$out"; out=$(cd "$out" && pwd)
sed -n '/^module screen_rotate/,/^endmodule/p' "$V" | tr -d '\r' > "$out/mod.v"
# the DE10's text under another name: registers start at 0 as in the device and, for Icarus, are declared first
iverilog -E -o "$out/de10.v" "$out/mod.v"
sed -i -e '/^`/d' -e 's/^module screen_rotate *$/module screen_rotate_de10/' -e '/^\t*reg [^=]*;/{s/ *,/ = 0,/g;s/;/ = 0;/}' "$out/de10.v"
{ sed -n '1,/^);/p' "$out/de10.v"; grep '^reg ' "$out/de10.v"; grep '^wire ' "$out/de10.v"; sed '1,/^);/d' "$out/de10.v" | grep -v '^reg \|^wire '; } > "$out/r0.v"
grep -q screen_rotate_de10 "$out/r0.v" || { echo "FAIL: no screen_rotate in $V"; exit 1; }
# the framework's DE25 form, for the arm that must lose: Icarus wants the start values written
sed -E '/^\t*reg +(\[[^]=]*\] *)?[a-z_0-9]+( *, *[a-z_0-9]+)* *;/{s/ *,/ = 0,/g;s/;/ = 0;/}' "$out/mod.v" > "$out/fw.v"
build() { iverilog -g2012 -DMISTER_DE25=1 -DDUT="$2" "-DTWO=$4" -s psikyo_rotate_tb -o "$out/$1.vvp" tb/de25/psikyo_rotate_tb.sv "$out/r0.v" "$3" > "$out/$1.err" 2>&1 || { cat "$out/$1.err"; echo "FAIL $1: does not build"; exit 1; }; }
# shellcheck disable=SC2086
go() { vvp -n "$out/$1.vvp" $2 > "$out/log" 2>&1 || :; r=$(grep -m1 '^PASS\|^FAIL' "$out/log" || echo "no verdict: $(tail -1 "$out/log")"); }
fail=0; f=0
build t psikyo_rotate_a5 "$N" ", .two_screen(1'b0)"; build w screen_rotate "$out/fw.v" ""
while IFS='|' read -r want b name args; do
	go "$b" "$args"
	case $want:$r in ok:PASS*|loses:FAIL*' 0 changed while held, 0 outside, 0 framebuffer'*) echo "ok   $name ($want) $r";; *) echo "FAIL $name (wanted: $want) $r"; fail=1;; esac
done <<'F'
ok|t|7.2 MHz, 37 ns|+fx=0 +tw=37000 +stall=1
ok|t|14.3 MHz, 37 ns|+fx=1 +tw=37000 +stall=1
ok|t|28.6 MHz, HQ2x, 37 ns|+fx=2 +tw=37000 +stall=1
ok|t|28.6 MHz, HQ2x, 50 ns, the margin|+fx=2 +tw=50000 +stall=1
ok|t|28.6 MHz, HQ2x, 37 ns, an odd number of lines and of dots|+fx=2 +tw=37000 +lines=121 +act=319
ok|t|7.2 MHz, 37 ns, an odd number of lines and of dots|+fx=0 +tw=37000 +lines=121 +act=319
ok|t|28.6 MHz, HQ2x, 72 ns, the plain port|+fx=2 +tw=72000 +stall=1
loses|t|28.6 MHz, HQ2x, 150 ns, past its limit|+fx=2 +tw=150000
ok|w|the framework's form, 28.6 MHz, HQ2x, 37 ns|+fx=2 +tw=37000 +stall=1
loses|w|the framework's form, 28.6 MHz, HQ2x, 72 ns|+fx=2 +tw=72000
F
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" "$N" > "$out/f.v"
	if cmp -s "$N" "$out/f.v"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	build f psikyo_rotate_a5 "$out/f.v" ", .two_screen(1'b0)"; go f "+fx=1 +tw=37000 +stall=1 +lines=121 +act=319"
	case $r in FAIL*) echo "ok   fault $name: $r";; *) echo "FAIL fault $name: not caught, $r"; fail=1;; esac
done <<'F'
no_busy|s/| ~DDRAM_BUSY/| 1'b1/g
wrong_buffer|s/w_fb    <= i_fb/w_fb    <= o_fb/
halves|s/{w_data, mate} : {mate, w_data}/{mate, w_data} : {w_data, mate}/
last_line|s/ \& ~last;/;/
odd_dot|s/else if(w_end \& held_v)/else if(1'b0)/
buffer_late|s/w_pair  <= have;/w_pair  <= 1'b1;/
F
[ $fail = 0 ] && echo "PASSED: psikyo_rotate, $f planted faults caught" || { echo "FAILED: psikyo_rotate"; exit 1; }

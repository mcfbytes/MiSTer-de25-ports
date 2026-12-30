#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DDR port of the turned picture and of Journey's music (rtl/ddram.sv, de25/rtl/mcr3_ddr_a5.sv, de25/rtl/mcr_rotate_a5.sv)
# with a port that is busy (mcr3_ddr_tb.sv); the DE10's text must fail there; each planted fault must fail.
# usage: tb/de25/mcr3_ddr.sh   needs iverilog; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mcr3_ddr; mkdir -p "$O"; O=$(cd "$O" && pwd)
A=de25/rtl/mcr3_ddr_a5.sv
# screen_rotate's DE10 text under another name: registers start at 0 as in the device and, for Icarus, are declared first
sed -n '/^module screen_rotate/,/^endmodule/p' sys/arcade_video.v | tr -d '\r' > "$O/mod.v"
iverilog -E -o "$O/de10.v" "$O/mod.v"
sed -i -e '/^`/d' -e 's/^module screen_rotate *$/module screen_rotate_de10/' -e '/^\t*reg [^=]*;/{s/ *,/ = 0,/g;s/;/ = 0;/}' "$O/de10.v"
{ sed -n '1,/^);/p' "$O/de10.v"; grep '^reg ' "$O/de10.v"; grep '^wire ' "$O/de10.v"; sed '1,/^);/d' "$O/de10.v" | grep -v '^reg \|^wire '; } > "$O/r0.v"
grep -q screen_rotate_de10 "$O/r0.v" || { echo "FAIL: no screen_rotate"; exit 1; }
tr -d '\r' < rtl/ddram.sv > "$O/d.sv"
# Icarus: registers inside an always block static and 0, the acknowledge 0, as in the device
ZERO='s/^\t\treg  *\(\[[0-9:]*\] *\)\?\(.*\);/&/; s/output reg    s_ack/output reg    s_ack = 0/; s/^\treg  *\(old_de, old_hs\);/\treg old_de = 0, old_hs = 0;/; s/reg  *s_wr1, s_wr2, s_rd1, s_rd2;/reg s_wr1 = 0, s_wr2 = 0, s_rd1 = 0, s_rd2 = 0;/; s/reg \[11:0\] pcnt;/reg [11:0] pcnt = 0;/; s/reg \[11:0\] hbl;/reg [11:0] hbl = 0;/; s/\(ram_addr, s_addr_r\);/\1 = 0;/; s/^reg  *ram_\(wr\|rd\);/reg ram_\1 = 0;/; s/^reg  *s_act;/reg s_act = 0;/'
iverilog -E -g2012 -DMISTER_DE25=1 -o "$O/a5.sv" "$O/d.sv"
iverilog -E -g2012 -o "$O/up.sv" "$O/d.sv"
for f in a5 up; do sed "$ZERO" "$O/$f.sv" | sed '/^`/d; 1i `timescale 1ns/1ps' > "$O/$f.v"; done
# the DE10's text whole: its own arbiter around its own screen_rotate, whose open flip is 0 in the device; the nets before their use
sed -i -e 's/^module ddram *$/module ddram_de10/' -e 's/^screen_rotate screen_rotate *$/screen_rotate_de10 screen_rotate/' -e "s/\.rotate_ccw(rotate_ccw),/.rotate_ccw(rotate_ccw), .flip(1'b0),/" "$O/up.v"
python3 -I - "$O/up.v" <<'P'
import re, sys
t = open(sys.argv[1]).read()
m = re.search(r'wire \[28:0\] f_addr;.*?wire +f_wr;\n', t, re.S)
r = re.search(r'reg  +s_act = 0;.*?reg +\[1:0\] ram_bc = 0;\n', t, re.S) or re.search(r'reg s_act = 0;.*?ram_bc = 0;\n', t, re.S)
d = m.group(0) + re.sub(r'assign[^;]*;\n', '', r.group(0))
t = t.replace(m.group(0), '').replace(r.group(0), 'assign s_dout = s_dout_r;\n')
i = t.index('screen_rotate_de10 screen_rotate')
open(sys.argv[1], 'w').write(t[:i] + d + t[i:])
P
build() { n=$1; d=$2; shift 2; iverilog -g2012 "-DDUT=$d" -s mcr3_ddr_tb -o "$O/$n.vvp" tb/de25/mcr3_ddr_tb.sv "$O/r0.v" de25/rtl/mcr_rotate_a5.sv "$@" > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL $n: does not build"; exit 1; }; }
# shellcheck disable=SC2086
go() { timeout 600 vvp -n "$O/$1.vvp" $2 > "$O/log" 2>&1 || :; r=$(grep -m1 '^PASS\|^FAIL' "$O/log" || echo "no verdict: $(tail -1 "$O/log")"); }
fail=0 f=0
build t ddram "$O/a5.v" "$A"; build w ddram_de10 "$O/up.v"
while IFS='|' read -r want b name args; do
	go "$b" "$args"
	case $want:$r in ok:PASS*|loses:FAIL*) echo "ok   $name ($want) $r" ;; *) echo "FAIL $name (wanted: $want) $r"; fail=1 ;; esac
done <<'F'
ok|w|the DE10's text, a port that is never busy|+fx=1
ok|t|the same with this board's text|+fx=1
ok|t|10 MHz, 37 ns, stalls|+fx=0 +tw=37000 +stall=1
ok|t|20 MHz, 37 ns, stalls, 150 clocks to a word|+fx=1 +tw=37000 +stall=1 +lat=150
ok|t|40 MHz, HQ2x, 37 ns, stalls|+fx=2 +tw=37000 +stall=1
loses|w|the DE10's text, 20 MHz, 37 ns, stalls|+fx=1 +tw=37000 +stall=1
F
while IFS='|' read -r name file expr; do
	f=$((f + 1)); case $file in arb) s=$A ;; *) s="$O/a5.v" ;; esac
	sed "$expr" "$s" > "$O/f.sv"; cmp -s "$s" "$O/f.sv" && { echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; }
	case $file in arb) build f ddram "$O/a5.v" "$O/f.sv" ;; *) build f ddram "$O/f.sv" "$A" ;; esac
	go f "+fx=1 +tw=37000 +stall=1"
	case $r in FAIL*) echo "ok   fault $name: $r" ;; *) echo "FAIL fault $name: not caught, $r"; fail=1 ;; esac
done <<'F'
busy_ignored|arb|s/| ~DDRAM_BUSY;/| 1'b1;/
read_lost|arb|s/^\tif (s_rd | s_wr) {q_rd, q_wr} <= {s_rd, s_wr};/\tif ((s_rd | s_wr) \& free) {q_rd, q_wr} <= {s_rd, s_wr};/
picture_not_told|arb|s/assign f_busy = ~free | q_v;/assign f_busy = ~free;/
one_word|arb|s/{6'd0, q_bc}/8'd1/
picture_address|arb|s/q_v ? q_addr : f_addr/q_rd ? q_addr + 29'd1 : f_addr/
next_word_early|ddram|s/cache_addr <= next_caddr;/cache_addr <= next_caddr + 1'd1;/
F
[ $fail = 0 ] && echo "PASSED: mcr3_ddr, $f planted faults caught" || { echo "FAILED: mcr3_ddr"; exit 1; }

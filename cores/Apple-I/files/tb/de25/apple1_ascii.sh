#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The text loader, rtl/ascii_input.v: the DE10 text and the MISTER_DE25 text under the same downloads, resets and CPU.
#   random  40 downloads of 1 to 640 bytes, a tick every 40 clocks (4000 in the core): the logs must be equal
#   long    files of 8193, 65535 and 65536 bytes: the DE25 text gives each byte once but the last (de25/NOTES.md,
#           "Upstream's"); the DE10 text does so for the first two, and repeats the third
#   pending a second file with no reset before it: both texts give the first file's last byte first
# Two planted faults (the RAM read one address off, a 16-bit count) must each be caught by the bench's own verdict.
# usage: tb/de25/apple1_ascii.sh   (needs verilator 5)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
. tb/de25/apple1_lib.sh
sed '/\$display/d; s/#(4000) cdiv/#(40) cdiv/' rtl/ascii_input.v > "$O/dut.v"
grep -q '#(40) cdiv' "$O/dut.v" || bad "the divider's edit"
sed 's/ascii_q <= ascii_data\[text_byte\[15:0\]\]/ascii_q <= ascii_data[text_byte[15:0] + 16'"'"'d1]/' "$O/dut.v" > "$O/off1.v"
sed 's/reg \[16:0\] text_byte/reg [15:0] text_byte/' "$O/dut.v" > "$O/cnt16.v"
for f in off1 cnt16; do ! cmp -s "$O/dut.v" "$O/$f.v" || bad "planted fault $f changes nothing"; done
T=tb/de25/apple1_ascii_tb.sv
vtb r_de10 "$O" apple1_ascii_tb "-DRANDOM" $T "$O/dut.v" || true
vtb r_de25 "$O" apple1_ascii_tb "-DRANDOM -DMISTER_DE25" $T "$O/dut.v" || true
vtb r_off1 "$O" apple1_ascii_tb "-DRANDOM -DMISTER_DE25" $T "$O/off1.v" || true
vtb l_de10 "$O" apple1_ascii_tb "" $T "$O/dut.v" || true
vtb l_de25 "$O" apple1_ascii_tb "-DMISTER_DE25" $T "$O/dut.v" || true
vtb l_cnt16 "$O" apple1_ascii_tb "-DMISTER_DE25" $T "$O/cnt16.v" || true
[ $fail = 0 ] || finish
[ "$(wc -l < "$O/r_de10.log")" -gt 1000 ] || bad "random: too few events"
cmp "$O/r_de10.log" "$O/r_de25.log" || bad "random: the DE25 text differs from the DE10 text"
! cmp -s "$O/r_de25.log" "$O/r_off1.log" || bad "random: the planted read fault is not seen"
grep -c '^BENCH OK' "$O/l_de25.log" | grep -qx 3 || bad "long, DE25: $(grep BAD "$O/l_de25.log" || echo no verdict)"
for a in l_de10 l_de25; do grep -q '^BENCH PENDING OK' "$O/$a.log" || bad "$a: $(grep PENDING "$O/$a.log" || echo no verdict)"; done
R='^BENCH BAD 65536 bytes: [0-9]* read, 0 wrong, ready 1$'   # every byte right, and then no end
for n in 8193 65535; do grep -q "^BENCH OK $n " "$O/l_de10.log" || bad "long, DE10: $n"; done
grep -q "$R" "$O/l_de10.log" || bad "long: the DE10 text's 16-bit count is expected to repeat"
grep -q "$R" "$O/l_cnt16.log" || bad "long: the planted 16-bit count is not seen"
finish

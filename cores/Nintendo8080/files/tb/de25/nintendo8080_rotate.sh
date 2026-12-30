#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The framework's screen_rotate (sys/arcade_video.v) at this core's pixel rates (tb/de25/nintendo8080_rotate_tb.sv): the port
# de25/NOTES.md chooses must lose nothing, the normal one must lose pixels with HQ2x, and each planted fault must fail.
# usage: tb/de25/nintendo8080_rotate.sh [FILE]   FILE instead of sys/arcade_video.v, for a framework not merged yet
# env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
V=${1:-sys/arcade_video.v}
grep -q 'wq_lost' "$V" || { echo "NOT RUN: nintendo8080_rotate, $V has no DE25 form (framework fixes C7 and C14)"; exit 1; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/nintendo8080_rotate.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -f "$out"/* && rmdir "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
sed -n '/^module screen_rotate/,/^endmodule/p' "$V" | tr -d '\r' > "$out/mod.v"
# the DE10's text under another name: registers start at 0 as in the device and, for Icarus, are declared first
run "iverilog -E -o $out/de10.v $out/mod.v"
sed -i -e '/^`/d' -e 's/^module screen_rotate *$/module screen_rotate_de10/' -e '/^\t*reg [^=]*;/{s/ *,/ = 0,/g;s/;/ = 0;/}' "$out/de10.v"
{ sed -n '1,/^);/p' "$out/de10.v"; grep '^reg ' "$out/de10.v"; grep '^wire ' "$out/de10.v"; sed '1,/^);/d' "$out/de10.v" | grep -v '^reg \|^wire '; } > "$out/r0.v"
grep -q screen_rotate_de10 "$out/r0.v" || { echo "FAIL: no screen_rotate in $V"; exit 1; }
# Quartus and the bench start registers at 0; Icarus needs it written for the ones without a value
dut() { sed -E '/^\t*reg +(\[[^]=]*\] *)?[a-z_0-9]+( *, *[a-z_0-9]+)* *;/{s/ *,/ = 0,/g;s/;/ = 0;/}' "$1" > "$2"; }
build() { run "iverilog -g2012 -DMISTER_DE25=1 -s nintendo8080_rotate_tb -o $out/$1.vvp tb/de25/nintendo8080_rotate_tb.sv $out/r0.v $2" > "$out/$1.err" 2>&1 || { cat "$out/$1.err"; echo "FAIL $1: does not build"; exit 1; }; }
go() { run "vvp -n $out/$1.vvp $2" > "$out/log" 2>&1 || :; r=$(grep -m1 '^PASS\|^FAIL' "$out/log" || echo "no verdict: $(tail -1 "$out/log")"); }
fail=0; f=0
dut "$out/mod.v" "$out/dut.v"; build t "$out/dut.v"
while IFS='|' read -r want name args; do
	go t "$args"
	case $want:$r in ok:PASS*|loses:FAIL*' 0 wrong, 0 changed while held, 0 framebuffer'*) echo "ok   $name ($want) $r";; *) echo "FAIL $name (wanted: $want) $r"; fail=1;; esac
done <<'F'
ok|1x, normal port, 72 ns|+fx=0 +tw=72000 +stall=1
ok|2x, normal port, 72 ns|+fx=1 +tw=72000 +stall=1
loses|HQ2x, normal port, 72 ns|+fx=2 +tw=72000
ok|HQ2x, fast port, 29 ns|+fx=2 +tw=29000 +stall=1
ok|HQ2x, fast port, 37 ns, the slowest measured|+fx=2 +tw=37000 +stall=1
ok|HQ2x, 41 ns, the margin|+fx=2 +tw=41000 +stall=1
F
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" "$out/dut.v" > "$out/f.v"
	if cmp -s "$out/dut.v" "$out/f.v"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	build f "$out/f.v"; go f "+fx=2 +tw=29000 +stall=1"
	case $r in FAIL*) echo "ok   fault $name: $r";; *) echo "FAIL fault $name: not caught, $r"; fail=1;; esac
done <<'F'
no_busy|s/| ~DDRAM_BUSY/| 1'b1/g
short_queue|s/WQB = 9/WQB = 2/
wrong_buffer|s/{i_fb, ram_addr\[22:2\]/{o_fb, ram_addr[22:2]/
F
[ $fail = 0 ] && echo "PASSED: nintendo8080_rotate, $f planted faults caught" || { echo "FAILED: nintendo8080_rotate"; exit 1; }

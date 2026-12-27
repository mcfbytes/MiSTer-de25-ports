#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The EEPROM's and the save sector's RAM on one clock against the DE10's two-clock form (ws_ram_tb.sv), then with the
# host's side a word off, which must fail. Needs iverilog 12 (or DE25_TB_IMAGE, an image that has it).
set -eu
cd "$(dirname "$0")/../.."
if [ -z "${DE25_TB_INNER:-}" ] && ! iverilog -V 2>/dev/null | grep -q 'version 12'; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "ws_ram.sh: needs Icarus Verilog 12, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/ws_ram.sh
fi
w=$(mktemp -d "${TMPDIR:-/tmp}/ws_ram.XXXXXX"); trap 'rm -rf "$w"' EXIT
# a5_tdp alone: the rest of ram_a5.sv instantiates altera_syncram
sed -n '/^module a5_tdp/,/^endmodule/p' de25/rtl/ram_a5.sv > "$w/a5_tdp.sv"
sed 's/mem\[address_b\]\[i\*BSIZE +: BSIZE\];/mem[address_b ^ 1][i*BSIZE +: BSIZE];/' "$w/a5_tdp.sv" > "$w/bad.sv"
cmp -s "$w/a5_tdp.sv" "$w/bad.sv" && { echo "ws_ram: FAIL (the fault's edit found nothing)"; exit 1; }
rc=0
iverilog -g2012 -s tb -o "$w/t" tb/de25/ws_ram_tb.sv "$w/a5_tdp.sv"; vvp -n "$w/t" | tee "$w/log"; 
grep -q '^PASS$' "$w/log" || { echo "ws_ram: FAIL (the fault was not tried)"; exit 1; }
iverilog -g2012 -s tb -o "$w/f" tb/de25/ws_ram_tb.sv "$w/bad.sv"; vvp -n "$w/f" > "$w/log"
if grep -q '^FAIL$' "$w/log"; then echo "fault: caught"; else echo "fault: MISSED"; rc=1; fi
[ $rc = 0 ] && echo "ws_ram: pass" || echo "ws_ram: FAIL"
exit $rc

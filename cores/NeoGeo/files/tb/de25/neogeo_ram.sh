#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The RAM forms of de25/rtl/dpram_a5.sv against the DE10's rtl/mem/dpram.v (neogeo_ram_tb.sv), and a planted fault.
# usage: tb/de25/neogeo_ram.sh   needs iverilog, or DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/neogeo_ram; mkdir -p "$O"; O=$(cd "$O" && pwd)
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$O:$O" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
sed 's/^module \(dpram\|spram\|cpram\)\b/module \1_de10/; s/^dpram #/dpram_de10 #/' rtl/mem/dpram.v > "$O/de10.v"
bench() { run "iverilog -g2012 -o $O/$1.vvp -s tb tb/de25/neogeo_ram_tb.sv $O/de10.v $2 && vvp -n $O/$1.vvp" > "$O/$1.log" 2>&1 || :; grep -q '^PASS ' "$O/$1.log"; }
f=0
bench port de25/rtl/dpram_a5.sv || f=1; tail -3 "$O/port.log"
sed 's/q_b <= data_b;/q_b <= mem[address_b];/' de25/rtl/dpram_a5.sv > "$O/fault.sv"
if bench fault "$O/fault.sv"; then echo "FAIL fault own_write_reads_old: not caught"; f=1; else echo "ok   fault own_write_reads_old: caught"; fi
if [ $f = 0 ]; then echo "PASSED: neogeo_ram"; else echo "FAILED: neogeo_ram"; exit 1; fi

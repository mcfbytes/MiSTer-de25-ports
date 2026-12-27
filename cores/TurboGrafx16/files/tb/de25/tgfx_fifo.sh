#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Benches de25/rtl/tgfx_fifo_a5.{sv,vhd} against Intel's models of the megafunctions they replace (tgfx_fifo_tb.sv).
# usage: tb/de25/tgfx_fifo.sh ALTERA_MF_V [CLOCKS]   (altera_mf.v: Intel's simulation library, not in this repository)
# Needs iverilog and GHDL (the VHDL entities become Verilog for iverilog). env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
mf=${1:?usage: tb/de25/tgfx_fifo.sh ALTERA_MF_V [CLOCKS]}
out=$(mktemp -d "${TMPDIR:-/tmp}/tgfx_fifo.XXXXXX"); trap 'rm -rf "$out"' EXIT
ghdl -a --std=08 --workdir="$out" de25/rtl/tgfx_fifo_a5.vhd
for e in cdda_fifo cdsubc_fifo scsi_fifo; do
	ghdl --synth --std=08 --workdir="$out" --out=verilog $e > "$out/$e.v" 2> "$out/$e.err" || { cat "$out/$e.err"; exit 1; }
	u=$(echo $e | tr a-z A-Z); sed -i "s/^module $e\$/module $u/" "$out/$e.v"
done
iverilog -g2012 -o "$out/tb.vvp" -s tgfx_fifo_tb tb/de25/tgfx_fifo_tb.sv de25/rtl/tgfx_fifo_a5.sv "$out"/*.v "$mf" 2>&1 |
	grep -v 'coerced to inout\|sorry: constant selects\|timescale' || true
vvp -n "$out/tb.vvp" +n="${2:-400000}" | grep -v '^VCD\|finish called' | tee "$out/log"
[ "$(grep -c '^PASS' "$out/log")" = 3 ] && echo "tgfx_fifo: PASS" || { echo "tgfx_fifo: FAIL"; exit 1; }

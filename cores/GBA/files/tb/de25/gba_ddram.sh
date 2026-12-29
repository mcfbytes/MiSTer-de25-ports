#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/ddram.sv as the DE25-Nano builds it: the 2x picture's writes gathered into bursts (de25/rtl/gba_fbw.sv), beside
# savestate and cartridge traffic. Needs iverilog.
set -eu
cd "$(dirname "$0")/../.."
w=${TMPDIR:-/tmp}/gba_ddram.$$; mkdir -p "$w"; trap 'rm -rf "$w"' EXIT
iverilog -g2012 -DMISTER_DE25 -s tb -o "$w/a.out" tb/de25/gba_ddram_tb.sv rtl/ddram.sv de25/rtl/gba_fbw.sv
vvp -n "$w/a.out" | tee "$w/log"
if grep -q '^PASS$' "$w/log"; then echo "gba_ddram: pass"; else echo "gba_ddram: FAIL"; exit 1; fi

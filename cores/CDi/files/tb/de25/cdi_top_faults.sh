#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Faults planted in a copy of the tree, one at a time: tb/de25/cdi_top.sh must fail there, and with the message named.
# usage: tb/de25/cdi_top_faults.sh   (about 30 s each; needs what cdi_top.sh needs)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/cdi_top_faults; mkdir -p "$O"; O=$(cd "$O" && pwd)
fail=0
fault() {   # NAME FILE SED MESSAGE
	rm -rf "${O:?}/$1"; mkdir -p "$O/$1/tb"
	cp -r CDi.sv CDi_DE25.qsf de25 mem rtl sys "$O/$1/"; cp -r tb/de25 "$O/$1/tb/"
	sed -e "$3" "$2" > "$O/$1/$2"
	cmp -s "$2" "$O/$1/$2" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	( unset DE25_TB_OUT; sh "$O/$1/tb/de25/cdi_top.sh" ) > "$O/$1.log" 2>&1 && { echo "FAIL fault $1 was not seen"; fail=1; return; }
	if grep -q "^FAIL.*$4" "$O/$1.log"; then echo "ok   fault $1: $(grep -m1 "^FAIL.*$4" "$O/$1.log" | cut -c1-150)"
	else echo "FAIL fault $1: failed, but not with '$4'"; grep -m5 FAIL "$O/$1.log"; fail=1; fi
	rm -rf "${O:?}/$1"
}
fault undriven rtl/vmpeg/vmpeg.sv "s/assign done_out = 1'b0;//" "UNDRIVEN.*done_out"
fault doubled  CDi.sv 's/^    assign DDRAM2_CLK = clk_mpeg;/&\n    assign DDRAM2_CLK = clk_sys;/' "dd2_clk"
fault early    CDi.sv 's/^    assign DDRAM2_CLK = clk_mpeg;/    assign DDRAM2_CLK = clk_mpeg \&\& later;\n    wire later = 1;/' "'later' used before its declaration"
fault narrow   CDi.sv 's/assign DDRAM2_ADDR = ddr_host.addr;/assign DDRAM2_ADDR = {5'"'"'d6, ddr_host.addr[20:0]};/' "WIDTHEXPAND CDi.sv"
fault latch    rtl/dual_ad7528.sv '/^            default: begin/,/^            end/d' "loop in module dual_ad7528"
[ $fail = 0 ] && echo "cdi_top_faults: PASS" || { echo "cdi_top_faults: FAIL"; exit 1; }

#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/lynx_ram_a5.sv against Intel's altsyncram model with rtl/dpram.vhd's parameters (lynx_ram_tb.sv), then two
# planted faults. usage: tb/de25/lynx_ram.sh ALTERA_MF_V [CLOCKS]   (altera_mf.v: Intel's simulation library, not in
# this repository). Needs iverilog; env: TMPDIR
set -eu
cd "$(dirname "$0")/../.."
mf=${1:?usage: tb/de25/lynx_ram.sh ALTERA_MF_V [CLOCKS]}
O=$(mktemp -d "${TMPDIR:-/tmp}/lynx_ram.XXXXXX"); trap 'rm -rf "$O"' EXIT
run() {   # NAME DUT CLOCKS
	iverilog -g2012 -Plynx_ram_tb.N="$3" -s lynx_ram_tb -o "$O/$1.vvp" tb/de25/lynx_ram_tb.sv "$2" "$mf" > "$O/$1.err" 2>&1 ||
		{ cat "$O/$1.err"; echo "FAIL lynx_ram: $1 does not compile"; exit 1; }
	timeout 600 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
}
fail=0
run good de25/rtl/lynx_ram_a5.sv "${2:-200000}"
grep -v 'finish called' "$O/good.log"; grep -q '^PASS' "$O/good.log" || fail=1
run base de25/rtl/lynx_ram_a5.sv 20000
grep -q '^PASS' "$O/base.log" || { echo "FAIL lynx_ram: the unfaulted run of the faults' length does not pass"; fail=1; }
fault() {   # NAME WHAT SED
	sed -e "$3" de25/rtl/lynx_ram_a5.sv > "$O/$1.sv"
	cmp -s de25/rtl/lynx_ram_a5.sv "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv" 20000
	if grep -q '^PASS' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1; else echo "ok   fault $1 ($2) fails"; fi
}
fault hold "no hold between enables"     's/assign q_a = was_a ? raw_a : hold_a;/assign q_a = raw_a;/'
fault gate "writes without the enable"   's/wire wr_a = we_a \& en_a;/wire wr_a = we_a;/'
[ $fail = 0 ] && echo "lynx_ram: PASS" || { echo "lynx_ram: FAIL"; exit 1; }

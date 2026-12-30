#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# sat_ram.sh ALTERA_MF_V [scratch dir]: the Saturn core's DE25 RAM forms (de25/rtl/sat_ram_a5.sv) in lockstep with the
# altsyncram, altdpram and scfifo they stand for. ALTERA_MF_V is Quartus's own eda/sim_lib/altera_mf.v (not in the repo).
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd)
MF=${1:?usage: sat_ram.sh ALTERA_MF_V [scratch dir]}
W=${2:-$here/tb/de25/work/sat_ram}; mkdir -p "$W"
run() { # NAME FORMS [DEFINE]
	"${IVERILOG:-iverilog}" -g2012 ${3:-} -s sat_ram_tb -o "$W/$1.vvp" "$MF" "$here/de25/rtl/ram_a5.sv" "$2" "$here/tb/de25/sat_ram_tb.sv"
	"${VVP:-vvp}" -n "$W/$1.vvp" > "$W/$1.log" 2>&1 || :
}
S=$here/de25/rtl/sat_ram_a5.sv
run good "$S"; grep -q '^PASS' "$W/good.log" || { tail -20 "$W/good.log"; exit 1; }
grep '^PASS' "$W/good.log"
run quartus "$S" -DALTERA_RESERVED_QIS; grep -q '^PASS' "$W/quartus.log" || { tail -20 "$W/quartus.log"; exit 1; }
sed 's/^PASS/PASS as Quartus reads it:/' "$W/quartus.log" | grep '^PASS'
fault() { # NAME SED
	sed "$2" "$S" > "$W/$1.sv"; cmp -s "$S" "$W/$1.sv" && { echo "FAIL $1 changed nothing"; exit 1; }
	run "$1" "$W/$1.sv"
	if grep -q '^PASS' "$W/$1.log"; then echo "FAIL planted fault $1 not seen"; exit 1; fi
	echo "PASS planted fault $1 seen: $(grep -m1 shape "$W/$1.log")"
}
fault byte_enable 's/if (be\[i\]) m2_mem/if (be[0]) m2_mem/'
fault read_clock  's/assign rclk = clock1/assign rclk = clock0/'
fault fifo_early  's/wr_q} - /wrreq} - /'
fault mlab_bank   's/assign q\[k\*BW +: BW\] = rdaddress\[widthad-1\]/assign q[k*BW +: BW] = wraddress[widthad-1]/'
fault mlab_enable 's/if (we) mlab_mem/if (1) mlab_mem/'
fault mlab_powerup "s/mlab_mem\[i\] = {W{1'b0}}/mlab_mem[i] = {W{1'b1}}/"

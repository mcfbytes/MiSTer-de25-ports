#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/cpu/irobot_async_byte_ram.sv in lockstep with upstream's altsyncram text (irobot_ram_tb.sv), on irobot_altsyncram.v and, with a path,
# on Intel's own model; then planted faults that must be seen.
# usage: tb/de25/irobot_ram.sh [ALTERA_MF_V]   (Icarus 12; altera_mf.v is Intel's simulation library, not in this repository)
#   env: DE25_TB_OUT, BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/irobot_ram; mkdir -p "$O"
F=rtl/cpu/irobot_async_byte_ram.sv; fail=0; n=0
git show "${BASE:-master}:$F" > "$O/base.sv"
# Icarus knows only the parameters that a module has: Intel's has no address_reg_a, and Quartus registers that address in any case
pre() { iverilog -g2012 -E "$@"; }
pre -DIROBOT_QUARTUS=1 -o "$O/up0.v" "$O/base.sv"; sed 's/^module irobot_/module up_irobot_/; /address_reg_a/d' "$O/up0.v" > "$O/up.sv"
go() {   # NAME FILE ALTSYNCRAM
	iverilog -g2012 -DMISTER_DE25=1 -s irobot_ram_tb -o "$O/$1.vvp" tb/de25/irobot_ram_tb.sv "$O/up.sv" "$2" de25/rtl/ram_a5.sv "$3" > "$O/$1.err" 2>&1 ||
		{ grep -m5 error "$O/$1.err"; echo "FAIL irobot_ram: $1 does not build"; exit 1; }
	vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 < /dev/null || true
}
go model $F tb/de25/irobot_altsyncram.v; sed 's/^/model: /' "$O/model.log" | tail -4; grep -q '^PASS' "$O/model.log" || fail=1
if [ -n "${1:-}" ]; then go intel $F "$1"; grep 'differs\|^PASS\|^FAIL' "$O/intel.log" | sed "s/^/Intel's: /"; grep -q '^PASS' "$O/intel.log" || fail=1
else echo "note: Intel's altera_mf.v was not given, that run is not made"; fi
while IFS='~' read -r name expr; do
	n=$((n + 1)); sed "$expr" $F > "$O/f.sv"
	if cmp -s "$O/f.sv" $F; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	go f "$O/f.sv" tb/de25/irobot_altsyncram.v
	if grep -q '^FAIL irobot_ram' "$O/f.log"; then echo "ok   fault $name: $(grep '^FAIL' "$O/f.log")"; else echo "FAIL fault $name: not seen"; fail=1; fi
done <<'EOF2'
port~s/\.wren_b(device_we)/.wren_b(1'b0)/
crossed~s/\.q_a(cpu_rdata)/.q_a(device_rdata)/;s/\.q_b(device_rdata)/.q_b(cpu_rdata)/
own_write~s/wr_rd_data <= wr_en ? wr_data : mem_wr\[wr_addr\]/wr_rd_data <= mem_wr[wr_addr]/
copy~s/if (wr_en) mem_wr\[wr_addr\] <= wr_data;/if (wr_en \&\& wr_addr[0]) mem_wr[wr_addr] <= wr_data;/
stage~s/rd_data <= q;/rd_data <= mem[rd_addr];/
EOF2
[ $fail = 0 ] && echo "PASSED: irobot_ram, $n planted faults seen" || { echo "FAILED: irobot_ram"; exit 1; }

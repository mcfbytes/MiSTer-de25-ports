#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's RAMs on the DE25 (de25/rtl/fm7_ram_a5.sv, rtl/ram.v) in lockstep with the DE10 build's (tb/de25/fm7_ram_tb.sv), and planted faults.
# usage: tb/de25/fm7_ram.sh   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/fm7_ram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
# the DE10's dpram as upstream's simulator reads it, its ram, and the port's ram with the macro
{ sed 's/^module dpram /module dpram_de10 /' rtl/wd1793_dpram.v; echo '`undef MISTER_DE25'; tr -d '\r' < rtl/ram.v | sed 's/^module ram$/module ram_de10/'
  echo '`define MISTER_DE25'; } > "$out/de10.sv"
[ "$(grep -c '^module .*_de10' "$out/de10.sv")" = 2 ] || { echo "FAIL fm7_ram: the DE10 modules were not found"; exit 1; }
cat > "$out/syncram.sv" <<'SV'
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? {width_a{1'bx}} : mem[address_a]; end
endmodule
SV
one() { # NAME DUT
	run "iverilog -g2012 -DVERILATOR -DMISTER_DE25 -s fm7_ram_tb -o $out/$1.vvp tb/de25/fm7_ram_tb.sv $out/syncram.sv de25/rtl/ram_a5.sv $2 rtl/ram.v $out/de10.sv && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1
	grep -q '^PASS' "$out/$1.log"
}
fail=0
DUT=de25/rtl/fm7_ram_a5.sv
one r $DUT || fail=1
grep '^PASS\|^FAIL\|error\|^  ' "$out/r.log" | head -12 || :
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" $DUT > "$out/f$f.sv"
	if cmp -s $DUT "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one f "$out/f$f.sv"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$out/f.log"; then echo "ok   fault $name: $(grep '^FAIL' "$out/f.log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/f.log"; fail=1; fi
done <<'F'
no_hold|s/!re_d ? h : we_d ? wd : raw/we_d ? wd : raw/
no_own_byte|s/!re_d ? h : we_d ? wd : raw/!re_d ? h : raw/
one_clock_less|s/q    <= r;/q    <= wren ? data : r;/
ports_crossed|s/\.q_b(q_b)$/.q_b()/
F
[ $fail = 0 ] && echo "PASSED: fm7_ram, $f planted faults caught" || { echo "FAILED: fm7_ram"; exit 1; }

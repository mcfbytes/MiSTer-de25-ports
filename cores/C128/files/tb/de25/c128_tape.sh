#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The tape section of c128.sv with registered terms in the player's asynchronous clear, against the DE10's combinational
# one (c128_tape_tb.sv); then each planted fault must fail.
# usage: tb/de25/c128_tape.sh   needs iverilog and GHDL; env DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/c128_tape.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
ghdl -a --std=08 -fsynopsys -fexplicit -frelaxed --workdir="$out" de25/rtl/c1530_a5.vhd
ghdl --synth --std=08 -fsynopsys -fexplicit -frelaxed --workdir="$out" --out=verilog c1530 > "$out/c1530.v" 2> "$out/err" || { cat "$out/err"; exit 1; }
sed -i 's/^\(  reg [^=;]*\);$/\1 = 0;/' "$out/c1530.v"      # a register without a stated power-up value starts at 0 in the FPGA
python3 -I - "$out" <<'P'
import re, sys
t = open('c128.sv').read()
s = t[t.index('//------------- TAP ----'):]
s = s[:s.index('`ifndef MISTER_DE25\nreg use_tape;')]
old = re.search(r'`else\n(wire +tap_reset += .*;)\n`endif', s).group(1)
new = re.search(r'\n(wire +tap_reset += .*tap_end;)\n', s).group(1)
assert '.restart_tape(tap_reset),' in s and 'cass_finish' in old and 'cass_run' in old
def module(name, body):
    return '''module %s(input clk_sys, reset_n, ioctl_download, input [24:0] ioctl_addr, input [1:0] tap_version, input [31:0] st, input io_cycle,
	cass_motor, input [7:0] sdram_data, output reg [24:0] tap_play_addr = 0, output [3:0] q);
wire load_tap = 1; wire [63:0] status = {32'd0, st}; wire tape_play = 0, cass_write = 1;
reg [24:0] tap_last_addr = 0; wire cass_run, cass_finish, cass_read, cass_sense, cass_snd, tap_loaded, tap_wrfull, tap_io_cycle;
%s
assign q = {cass_read, cass_sense, cass_run, tap_loaded};
endmodule
''' % (name, body)
open(sys.argv[1] + '/new.sv', 'w').write(module('tap_new', s))
open(sys.argv[1] + '/ref.sv', 'w').write(module('tap_ref', s.replace(new, old).replace('tap_reset | tap_err', 'tap_reset')))
P
one() { # NEW_TEXT SEED
	iverilog -g2012 -DMISTER_DE25 -s c128_tape_tb -P c128_tape_tb.SEED="$2" -o "$out/v" tb/de25/c128_tape_tb.sv "$1" "$out/ref.sv" "$out/c1530.v" \
		de25/rtl/snes_fifo_a5.sv de25/rtl/ram_a5.sv sys/lw_cdc.sv tb/de25/c64_elab_stubs.sv > "$out/log" 2>&1 && vvp -n "$out/v" >> "$out/log" 2>&1
	grep -q '^PASS' "$out/log"
}
fail=0; n=0
for x in 1 2 3; do n=$((n + 1)); one "$out/new.sv" $x || fail=1; grep -v 'finish\|warning\|sorry' "$out/log" | tail -8; done
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" "$out/new.sv" > "$out/f.sv"
	if cmp -s "$out/new.sv" "$out/f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one "$out/f.sv" 1; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^BENCH' "$out/log"; then echo "ok   fault $name: $(grep -m1 '^BENCH' "$out/log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/log"; fail=1; fi
done <<'F'
no_unload|s/tap_end <= cass_run/tap_end <= 1'b0/
no_error|s/tap_err <= cass_finish/tap_err <= 1'b0/
clear_a_clock_longer|s/tap_reset . tap_err)/tap_reset | tap_err | tap_start)/
F
[ $fail = 0 ] && echo "PASSED: c128_tape, $n runs, $f planted faults caught" || { echo "FAILED: c128_tape"; exit 1; }

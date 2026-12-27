#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The parts whose structure differs from the DE10 text, each beside upstream's own text (taken out of the sources here):
#   RAMs (Icarus): wd1793_dpram_a5.sv, svi_ram_a5.sv's spram, and sv806.sv's display RAM, against svi_units_tb.sv
#   VHDL (GHDL): vdp18_hor_vert_a5.vhd and cv_console_a5.vhd's M1 wait process, against svi_vhdl_tb.vhd
# usage: tb/de25/svi_units.sh   needs iverilog and ghdl on PATH; env DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in iverilog vvp ghdl; do command -v $t >/dev/null || { echo "svi_units.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/svi_units; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd); fail=0
# ---- the RAMs. Upstream's modules come out of the sources under another name
python3 -I - "$O" <<'EOP'
import re, sys
O = sys.argv[1]
def one(pat, s, f=re.S):
    m = re.findall(pat, s, f)
    if len(m) != 1: sys.exit('FAIL: %d matches of %r' % (len(m), pat))
    return m[0]
w = open('rtl/sv801/wd1793.sv').read()
up = one(r'module wd1793_dpram #.*?endmodule\n', w).replace('module wd1793_dpram', 'module wd1793_dpram_up')
# one array written from two always_ff is what the copy is for: plain always here
up = up.replace('always_ff@', 'always @')
s = open('rtl/sv806/sv806.sv').read()
new, old = one(r'`ifdef MISTER_DE25\n(// Two copies.*?)`else\n(.*?)`endif\n', s)
head = '(input clk, mpx, cpu_wr_n, vram, input [15:0] cpu_addr, input [13:0] crtc_ma, input [7:0] cpu_din, output [7:0] o_crt, o_cpu);\n'
tail = 'assign o_crt = vram_q; assign o_cpu = vram_cpu_q;\nendmodule\n'
open(O + '/up.sv', 'w').write(up + 'module sv806_ram_up ' + head + old + tail + 'module sv806_ram_a5 ' + head + new + tail)
EOP
iverilog -g2012 -s svi_units_tb -o "$O/ram.vvp" tb/de25/svi_units_tb.sv "$O/up.sv" de25/rtl/ram_a5.sv de25/rtl/svi_ram_a5.sv de25/rtl/wd1793_dpram_a5.sv
vvp -n "$O/ram.vvp" > "$O/ram.log"; cat "$O/ram.log"
grep -q '^PASS' "$O/ram.log" || fail=1
# the control: without the bypass the spram must differ
sed 's/assign q = wr_q ? data_q : q0;/assign q = q0;/' de25/rtl/svi_ram_a5.sv > "$O/nobypass.sv"
cmp -s de25/rtl/svi_ram_a5.sv "$O/nobypass.sv" && { echo "FAIL control: the edit matched nothing"; fail=1; }
iverilog -g2012 -s svi_units_tb -o "$O/ctl.vvp" tb/de25/svi_units_tb.sv "$O/up.sv" de25/rtl/ram_a5.sv "$O/nobypass.sv" de25/rtl/wd1793_dpram_a5.sv
if vvp -n "$O/ctl.vvp" | grep -q '^PASS'; then echo "FAIL control: a spram without the bypass passed"; fail=1; else echo "ok   control: a spram without the bypass differs"; fi
# ---- the VHDL
# a directory for each library: both hold a file and a unit of the same name
mkdir "$O/up" "$O/a5" "$O/wk"
G="--std=93c -fsynopsys -frelaxed"; W="$G --workdir=$O/wk -P$O/up -P$O/a5"
{
	printf 'library ieee;\nuse ieee.std_logic_1164.all;\nentity m1_wait_a5 is port (clk_i, clk_en_3m58_p_s, m1_n_s : in std_logic; q_o : out std_logic); end;\n'
	printf 'architecture rtl of m1_wait_a5 is\n'
	grep -E "^  signal (wait_n_s|m1_wait_q) " de25/rtl/cv_console_a5.vhd
	printf 'begin\n  q_o <= wait_n_s;\n'
	sed -n '/^  m1_wait: process/,/^  end process m1_wait;/p' de25/rtl/cv_console_a5.vhd
	printf 'end rtl;\n'
} > "$O/m1_wait_a5.vhd"
V=rtl/vdp18
# shellcheck disable=SC2086
{
	ghdl -a $G --workdir="$O/up" --work=up $V/vdp18_pack-p.vhd $V/vdp18_hor_vert.vhd rtl/74ls74.vhd
	ghdl -a $G --workdir="$O/a5" --work=a5 $V/vdp18_pack-p.vhd de25/rtl/vdp18_hor_vert_a5.vhd "$O/m1_wait_a5.vhd"
	ghdl -a $W tb/de25/svi_vhdl_tb.vhd
	for t in svi_hv_tb svi_m1_tb; do
		ghdl --elab-run $W $t --ieee-asserts=disable > "$O/$t.log" 2>&1 || fail=1
		cat "$O/$t.log"
		grep -q "PASSED: $t" "$O/$t.log" && ! grep -q 'assertion error\|FAILED' "$O/$t.log" || fail=1
	done
}
[ $fail = 0 ] && echo "PASSED: svi_units" || { echo "FAILED: svi_units"; exit 1; }

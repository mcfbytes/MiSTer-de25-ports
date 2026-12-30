#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# aw_ram.sh [scratch dir]: de25/rtl's bit marks and the image's copy engine against models; each with planted faults
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd); W=${1:-$here/tb/out/aw_ram}; mkdir -p "$W"
Q=$here/de25/rtl/aw_a5_ram.sv
run() { "${IVERILOG:-iverilog}" -g2012 -s "$2" -o "$W/$1.vvp" "$3" ${5:+"$5"} "$here/tb/de25/$2.sv" && "${VVP:-vvp}" -n "$W/$1.vvp" "+seed=$4" > "$W/$1.log" 2>&1 || :; }
good() { for s in 1 2 3; do run "$1.$s" "$1" "$here/de25/rtl/$2" $s "${3:-}"; grep '^PASS' "$W/$1.$s.log" || { tail -8 "$W/$1.$s.log"; exit 1; }; done; }
fault() { # NAME BENCH FILE SED
	sed "$4" "$here/de25/rtl/$3" > "$W/$1.sv"; cmp -s "$here/de25/rtl/$3" "$W/$1.sv" && { echo "FAIL $1 changed nothing"; exit 1; }
	run "$1" "$2" "$W/$1.sv" 1 "${5:-}"
	grep -q '^PASS' "$W/$1.log" && { echo "FAIL planted fault $1 not seen"; exit 1; }; echo "PASS planted fault $1 seen"; }
good aw_ram_tb aw_a5_marks.sv "$Q"
fault write_forward aw_ram_tb aw_a5_marks.sv 's/wire \[15:0\]   cur  = wf ? last : wq/wire [15:0]   cur  = wq/' "$Q"
fault read_forward  aw_ram_tb aw_a5_marks.sv 's/wire \[15:0\] rw = rf ? last : rq/wire [15:0] rw = rq/' "$Q"
good aw_quad_tb aw_a5_ram.sv
fault quad_forward0 aw_quad_tb aw_a5_ram.sv 's/assign q0 = f0 ? last : r0/assign q0 = r0/'
fault quad_forward1 aw_quad_tb aw_a5_ram.sv 's/assign q1 = f1 ? last : r1/assign q1 = r1/'
fault quad_hold     aw_quad_tb aw_a5_ram.sv 's/if (re) begin f0 <= p_we/if (1) begin f0 <= p_we/'
fault quad_early    aw_quad_tb aw_a5_ram.sv 's/\.we(p_we), \.wa(p_a), \.wd(p_d), \.re(re)/.we(we), .wa(wa), .wd(wd), .re(re)/'
fault tdp_odd       aw_quad_tb aw_a5_ram.sv "s/ab = we ? {wa\[AW-1:1\], 1'b1}/ab = we ? {wa[AW-1:1], 1'b0}/"
good aw_copy_tb aw_rom_copy.sv
fault burst_guard   aw_copy_tb aw_rom_copy.sv "s/ \&\& a_left == 8'd0) own/) own/"
fault buffer_full   aw_copy_tb aw_rom_copy.sv "s/asked != 2'd2/1'b1/"
# the SH-4's: its file reads under MISTER_DE25, with the named RAM's plain form beside it
S=$here/rtl/sh4/sh4_cache_mem.sv
sh4() { "${IVERILOG:-iverilog}" -g2012 -DMISTER_DE25 -s aw_sh4ram_tb -o "$W/$1.vvp" "$2" "$3" "$here/tb/de25/aw_sh4ram_tb.sv" && "${VVP:-vvp}" -n "$W/$1.vvp" "+seed=$4" > "$W/$1.log" 2>&1 || :; }
A=$here/de25/rtl/aw_a5_ram.sv
for s in 1 2 3; do sh4 sh4.$s "$S" "$A" $s; grep '^PASS' "$W/sh4.$s.log" || { tail -8 "$W/sh4.$s.log"; exit 1; }; done
sfault() { sed "$3" "$2" > "$W/$1.sv"; cmp -s "$2" "$W/$1.sv" && { echo "FAIL $1 changed nothing"; exit 1; }
	if [ "$2" = "$S" ]; then sh4 "$1" "$W/$1.sv" "$A" 1; else sh4 "$1" "$S" "$W/$1.sv" 1; fi
	[ -s "$W/$1.log" ] && ! grep -q '^PASS' "$W/$1.log" || { echo "FAIL planted fault $1 not seen"; exit 1; }; echo "PASS planted fault $1 seen"; }
sfault small_address "$S" '/g_small/,/^else/s/ram\[i_WADDR\] <=/ram[i_WADDR ^ 1] <=/'
sfault lane_enable   "$S" '/^    aw_a5_sdp.*BYTES(BL)/,/;/s/\.be(i_BWE)/.be({BL{i_BWE[0]}})/'
sfault old_word      "$A" 's/if (re || !RE) lq <= mem\[ra\]/if (re || !RE) lq <= (we \&\& wa == ra) ? wd : mem[ra]/'
echo "PASS aw_ram.sh"

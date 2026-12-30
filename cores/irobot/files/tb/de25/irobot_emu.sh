#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation (irobot_emu_tb.sv, irobot_prog.py's made-up ROMs): the DE25 build's text with its macros beside the DE10
# build's text with upstream's own video files from git. CPU, mathbox, vector generator, sound, NVRAM and sticks must be the same on every
# clock of the CPU board, the picture up to the scaler's input on every clock of the video board. The DE25 text also runs with X as 1.
# The DE10 side has these edits: altsyncram is irobot_altsyncram.v; the 6809, which E and Q clock there, sees its inputs 6 ns after the
# clock's edge, so that it takes the value before the edge, as its hold constraint makes it on the chip.
# usage: tb/de25/irobot_emu.sh [faults]   (Verilator 5, git)   env: DE25_TB_OUT, BASE (default master)   faults: planted faults that must be seen
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/irobot_emu; mkdir -p "$O/up"; O=$(cd "$O" && pwd)
GAP=$(sed -n 's/.*"MISTER_OCRAM_FIO_GAP=\([0-9]\)".*/\1/p' irobot_DE25.qsf)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' irobot_DE25.qsf)
A5=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
B=${BASE:-master}; UP=""
for f in $(git ls-tree -r --name-only "$B" rtl Arcade-I-Robot.sv | grep '\.s\?v$' | grep -v 'pll') sys/video_mixer.sv sys/video_freak.sv sys/scandoubler.v sys/hq2x.sv sys/gamma_corr.sv sys/video_freezer.sv sys/math.sv; do
	g=$O/up/$(echo "$f" | tr / _); git show "$B:$f" > "$g"; UP="$UP $g"
done
LINK="sys/hps_io.sv sys/hps_ocram_rx.sv sys/lw_lane.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_blk_req.sv
	sys/ocram_osd_wr.sv sys/ocram_mnt_wr.sv sys/lw_cdc.sv"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
# the DE10 text of video_mixer.sv declares R_in, G_in and B_in inside a generate block: Quartus 17 finds them, Verilator does not and
# shows black. The DE10 side's copy has the three nets declared outside.
sed -i -E 's/^([[:space:]]*)wire \[(7|DWIDTH):0\] ([RGB]_in) +=/\1assign \3 =/; /^module video_mixer/,/^endmodule/{/^reg frz;/i\
wire [DWIDTH_SD:0] R_in, G_in, B_in;
}' "$O/up/sys_video_mixer.sv"
[ "$(grep -cE '^[[:space:]]*assign [RGB]_in =' "$O/up/sys_video_mixer.sv")" = 6 ] || { echo "FAIL irobot_emu: video_mixer.sv's nets were not found"; exit 1; }
sed -i -e 's/\.D(din)/.D(din_t)/; s/\.nIRQ(irq_n)/.nIRQ(irq_t)/; s/\.nFIRQ(firq_n)/.nFIRQ(firq_t)/; s/\.nRESET(~reset)/.nRESET(~reset_t)/' \
	-e 's/^	mc6809e cpu($/	wire [7:0] din_t; wire irq_t, firq_t, reset_t; assign #6 din_t = din; assign #6 irq_t = irq_n; assign #6 firq_t = firq_n; assign #6 reset_t = reset;\n&/' "$O/up/rtl_cpu_irobot_cpu.sv"
[ "$(grep -o '[a-z]*_t\b' "$O/up/rtl_cpu_irobot_cpu.sv" | grep -c .)" = 12 ] || { echo "FAIL irobot_emu: irobot_cpu.sv's pins were not found"; exit 1; }
# Upstream's text gives the scandoubler no HBlank in the vertical blank, and its picture has no VSync then. The DE10 side has the DE25 text's
# correction, so that the doubled pictures can be compared; de10o is without it.
TOP=$O/up/Arcade-I-Robot.sv; cp "$TOP" "$O/top_o.sv"
sed -i 's/\.hb_in     (core_hb | core_vb),/.hb_in     (core_hb | (core_vb \& ~scandoubler_en)),/' "$TOP"
cmp -s "$TOP" "$O/top_o.sv" && { echo "FAIL irobot_emu: crt_adjust's blank was not found"; exit 1; }
build() {   # NAME X MACROS FILES
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign "$2" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE \
		-Wno-TIMESCALEMOD -Wno-BLKANDNBLK -CFLAGS "-O2" --timescale 1ns/1ps --top-module irobot_emu_tb -I"$O" -I. -Isys -Isys/de25 --Mdir "$O/$1" -o sim \
		-DGAP="$GAP" $3 $4 $LINK tb/de25/irobot_emu_tb.sv > "$O/$1.build" 2>&1 < /dev/null ||
		{ grep -A3 '%Error' "$O/$1.build" | head -40; echo "FAIL irobot_emu: $1 does not build"; exit 1; }
}
SYNC="sys/de25/sync_fix.sv sys/math.sv"
python3 -I tb/de25/irobot_prog.py "$O/a.bin" 1; python3 -I tb/de25/irobot_prog.py "$O/b.bin" 2
DE10="-DIROBOT_QUARTUS=1 -DMISTER_LW=1 -DMISTER_OCRAM=1 -DMISTER_OCRAM_FIO=1"
build de10 0 "$DE10" "$UP tb/de25/irobot_altsyncram.v"
run() { "$O/$1/sim" $3 > "$O/$2.log" 2>&1 < /dev/null || true; }
sig() { grep '^SIG\|^PIC' "$1" > "$2" || true; }
fail=0
pair() {   # LABEL ARGS BUILD: the DE10's text and BUILD beside each other
	run de10 "de10_$1" "$2"; run "$3" "$3_$1" "$2"
	for b in de10 "$3"; do
		grep '^FAIL\|^PASS' "$O/${b}_$1.log" | sed "s/^/$1, $b: /"; grep -q '^PASS' "$O/${b}_$1.log" || { fail=1; grep -v "^SIG\|^PIC\|^- " "$O/${b}_$1.log" | tail -30; }
		sig "$O/${b}_$1.log" "$O/$b.sig"
	done
	if [ "$(grep -c . "$O/de10.sig")" -gt 100 ] && cmp -s "$O/de10.sig" "$O/$3.sig"; then echo "ok   $1: alike at all $(grep -c . "$O/de10.sig") signatures"
	else echo "FAIL $1: the texts differ from: $(diff "$O/de10.sig" "$O/$3.sig" | sed -n 2p)"; fail=1; fi
}
if [ "${1:-}" = faults ]; then
	n=0; run de10 de10_f "+rom=$O/a.bin +frames=1"; sig "$O/de10_f.log" "$O/b"
	while IFS='~' read -r name file expr; do
		n=$((n + 1)); sed "$expr" "$file" > "$O/fault.sv"
		if cmp -s "$file" "$O/fault.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
		build fault 0 "$D" "$(echo "$A5" | sed "s|^$file\$|$O/fault.sv|") $SYNC"
		run fault fault "+rom=$O/a.bin +frames=1"; sig "$O/fault.log" "$O/a"
		if cmp -s "$O/a" "$O/b"; then echo "FAIL fault $name: not seen"; fail=1; else echo "ok   fault $name: seen, $(diff "$O/b" "$O/a" | sed -n '2p' | cut -c1-40)"; fi
	done <<'EOF2'
e_late~de25/../rtl/cpu/irobot_cpu_phases.sv~s/assign ce_e = e \&\& !e_next;/assign ce_e = e_fall;/
q_early~de25/../rtl/cpu/irobot_cpu_phases.sv~s/assign ce_q = q \&\& !q_next;/assign ce_q = launch_q;/
tdp_port~de25/../rtl/cpu/irobot_async_byte_ram.sv~s/\.wren_b(device_we)/.wren_b(device_we \&\& !device_addr[ADDR_WIDTH-1])/
letters~de25/../rtl/cpu/irobot_async_byte_ram.sv~s/if (wr_en) mem_rd\[wr_addr\]/if (wr_en \&\& !(ADDR_WIDTH == 10 \&\& wr_addr == 0)) mem_rd[wr_addr]/
letters_back~de25/../rtl/cpu/irobot_async_byte_ram.sv~s/if (wr_en) mem_wr\[wr_addr\]/if (wr_en \&\& wr_addr != 0) mem_wr[wr_addr]/
plane~de25/../rtl/mathbox/irobot_mathbox.sv~s/micro_q\[7\] <= micro_plane7/micro_q[7] <= micro_plane6/
clear~de25/../rtl/mathbox/irobot_mathbox.sv~s/micro_clr <= reset;/micro_clr <= busy;/
EOF2
	[ $fail = 0 ] && echo "PASSED: irobot_emu faults, $n seen" || { echo "FAILED: irobot_emu faults"; exit 1; }
	exit 0
fi
build de25 0 "$D" "$A5 $SYNC"
build de25x 1 "$D" "$A5 $SYNC"
pair plain "+rom=$O/a.bin" de25
pair plain_x "+rom=$O/a.bin" de25x
pair hq2x "+rom=$O/b.bin +frames=2 +st=28" de25                       # HQ2x, the slow stick
pair lines "+rom=$O/b.bin +frames=2 +st=240" de25                     # CRT 25 %, Narrower HV-Integer
pair adjust "+rom=$O/a.bin +frames=2 +st=2C000A0C000000000000000000" de25    # CRT Adjust on: H-Size, H-Position, V-Shift
build de10o 0 "$DE10" "$(echo "$UP" | sed "s|$TOP|$O/top_o.sv|") tb/de25/irobot_altsyncram.v"
run de10o c2 "+rom=$O/a.bin +frames=1 +st=20"; grep -q '^FAIL no VSync' "$O/c2.log" && echo "ok   upstream's own text has no VSync with HQ2x" || { echo "FAIL upstream's text with HQ2x"; fail=1; }
run de25 c1 "+rom=$O/a.bin +frames=1 +nopad"; grep -q '^FAIL each button' "$O/c1.log" && echo "ok   control: no button sent is seen" || { echo "FAIL control: buttons"; fail=1; }
[ $fail = 0 ] && echo "PASSED: irobot_emu" || { echo "FAILED: irobot_emu"; exit 1; }

#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine (rtl/coco3fpga.sv and all below it) with and without MISTER_DE25, side by side on random programs of
# our own (coco3_lock_rom.py): every output and the CPU's bus must agree in every clock (coco3_lock_tb.sv). The DE10
# text is this tree's with the macro off, which coco3_same.py proves to be upstream's.
# usage: tb/de25/coco3_lock.sh [SEEDS] [BLOCKS]   BLOCKS of 65536 clocks each (default 8 seeds, 400: 28 fields)
#        tb/de25/coco3_lock.sh F                  planted faults, each of which must be seen
# env:   DE25_TB_OUT, JOBS; needs verilator 5, ghdl and a C++ compiler on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator; do command -v $t >/dev/null || { echo "coco3_lock: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/coco3_lock; mkdir -p "$O"; O=$(cd "$O" && pwd); J=${JOBS:-$(nproc)}
CORE="rtl/PS2_Key/ps2_keyboard.v rtl/Mister_Video.v rtl/cocokey.v rtl/UART_6551/uart_6551.v rtl/UART_6551/6551tx.v rtl/UART_6551/6551rx.v
rtl/mc6809glb/mc6809glb.v rtl/coco3fpga.sv rtl/Cassette_Write.sv rtl/rtc.sv rtl/AMW.v rtl/square_gen.v rtl/fdc.sv rtl/sdc.sv rtl/sdc_top.sv
rtl/Auto_Run.sv rtl/ps2_mouse.v rtl/wd1793.sv rtl/coco_mem_fetch.sv"
rm -rf "$O/n10" "$O/n25"; mkdir -p "$O/n10" "$O/n25"
sh tb/de25/coco3_nl.sh "$O/n10" de10; sh tb/de25/coco3_nl.sh "$O/n25" de25
python3 -I - "$O/vdac.hex" <<'EOP'
import re, sys
v = {int(a, 16): d for a, d in re.findall(r'(?m)^\s*([0-9A-Fa-f]+)\s*:\s*([0-9A-Fa-f]+)\s*;', open('rtl/VDAC.mif').read())}
if sorted(v) != list(range(256)): sys.exit('FAILED: coco3_lock, rtl/VDAC.mif: not 256 words')
open(sys.argv[1], 'w').write('\n'.join(v[i] for i in range(256)) + '\n')
EOP
cat > "$O/ram.sv" <<'EOS'
module altera_syncram #(parameter operation_mode = "", parameter integer width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1,
	widthad_b = 1, numwords_b = 2, parameter address_reg_b = "", outdata_reg_a = "", outdata_reg_b = "", outdata_aclr_a = "",
	outdata_aclr_b = "", clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "",
	ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output wire [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
initial if (init_file == "rtl/VDAC.mif") $readmemh(`VDAC_HEX, mem);
always @(posedge clock0) if (wren_a) mem[address_a] <= data_a;
always @(posedge clock1) q_b <= mem[address_b];
assign q_a = 0;
endmodule
module VDAC(input [15:0] data, input [7:0] rdaddress, input rdclock, input [7:0] wraddress, input wrclock, wren, output reg [15:0] q);
reg [15:0] mem [0:255]; reg [7:0] a;
initial $readmemh(`VDAC_HEX, mem);
always @(posedge wrclock) if (wren) mem[wraddress] <= data;
always @(posedge rdclock) begin a <= rdaddress; q <= mem[a]; end
endmodule
EOS
# FILE of the DE10 list as this bench reads it: `=` after `<=` on four colour bits, without effect in the language, which
# Verilator refuses to mix (de25/NOTES.md, "The colour bits"). Both texts wait 143 ms and more after a reset: here 72 us
prep() { # DIR DE10?
	mkdir -p "$1"
	sed -e "s/25'h0800000:/25'h0000800:/" -e "s/25'h1000000:/25'h0001000:/" "$3" > "$1/coco3fpga.sv"
	[ "$(cmp -l "$3" "$1/coco3fpga.sv" | wc -l)" = 4 ] || { echo "FAILED: coco3_lock, the reset's times have changed"; exit 1; }
	# the keyboard wakes after 60 fields or so: here after one
	sed "s/^assign RESET_TIME = 8'h3f;/assign RESET_TIME = 8'h01;/" rtl/cocokey.v > "$1/cocokey.v"
	cmp -s rtl/cocokey.v "$1/cocokey.v" && { echo "FAILED: coco3_lock, cocokey.v has changed"; exit 1; }
	if [ "$2" = 1 ]; then
		sed -i -E '/^[ \t]*(RED|GREEN|BLUE)_ORG\[[45]\] = (RED|GREEN|BLUE)_ORG\[[67]\];/d' "$1/coco3fpga.sv"
		[ "$(diff "$3" "$1/coco3fpga.sv" | grep -c '_ORG')" = 4 ] || { echo "FAILED: coco3_lock, the colour lines have changed"; exit 1; }
		# two registers are declared in generate blocks and used outside, which Verilator refuses as Quartus Prime Pro does
		# with an asynchronous preset and no initial value: 1 at power-up in the device, 0 in this simulator
		sed 's/^reg     NMILatched;/reg     NMILatched = 1;/' rtl/mc6809glb/mc6809glb.v > "$1/mc6809glb.v"
		cmp -s rtl/mc6809glb/mc6809glb.v "$1/mc6809glb.v" && { echo "FAILED: coco3_lock, mc6809glb.v has changed"; exit 1; }
		sed -e 's/^\t\treg buff_wr;/\/\//' -e 's/^\t\treg  \[7:0\] spt_addr;/\/\//' -e 's/^\/\/ Possible track configs:/reg buff_wr; reg [7:0] spt_addr;/' rtl/wd1793.sv > "$1/wd1793.sv"
		[ "$(diff rtl/wd1793.sv "$1/wd1793.sv" | grep -c '^>')" = 3 ] || { echo "FAILED: coco3_lock, wd1793.sv has changed"; exit 1; }
	fi
}
build() { # NAME DEFINE NETLISTS FILES
	d=$O/$1; mkdir -p "$d"
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-assign fast --x-initial fast +1364-2005ext+v05 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
		-Wno-MULTIDRIVEN -Wno-PROCASSWIRE -Wno-BLKANDNBLK -Wno-INITIALDLY -Wno-COMBDLY $2 "-DVDAC_HEX=\"$O/vdac.hex\"" -I"$d" -I. -Irtl --top-module coco3_lock_tb --Mdir "$d/obj" \
		-CFLAGS "-O2" tb/de25/coco3_lock_tb.sv "$O/ram.sv" $4 "$O/$3"/*.v05 > "$d/build.log" 2>&1 ||
		{ echo "FAILED: coco3_lock, $1 does not build"; grep -E '%Error|error' "$d/build.log" | head -20; exit 1; }
}
files() { for x in $CORE; do if [ -f "$1/$(basename "$x")" ]; then echo "$1/$(basename "$x")"; else echo "$x"; fi; done; }   # DIR's copies first
A5="de25/rtl/ram_a5.sv de25/rtl/coco3_ram_a5.sv de25/rtl/wd1793_dpram_a5.sv"
prep "$O/de10" 1 rtl/coco3fpga.sv; prep "$O/de25" 0 rtl/coco3fpga.sv
build de10 "" n10 "$(files "$O/de10")" & p=$!
build de25 -DMISTER_DE25 n25 "$(files "$O/de25") $A5"; wait $p
sim() { "$O/$1/obj/Vcoco3_lock_tb" +rom="$O/rom$2.hex" +seed="$2" +blocks="$3" ${4:-} > "$O/$1/s$2.log" 2>&1 || :; }
cmp2() { # NAME SEED: prints the first block in which the sums differ, or nothing
	grep '^T' "$O/de10/s$2.log" > "$O/$1/a$2"; grep '^T' "$O/$1/s$2.log" > "$O/$1/b$2"
	paste -d ' ' "$O/$1/a$2" "$O/$1/b$2" | awk '{ split("video sound memory drives cpu buffer", g, " "); s = ""; for (i = 3; i < 9; i++) if ($i != $(i + 8)) s = s " " g[i - 2]; if (s != "") { print "block " $2 ":" s; exit } }'
	[ "$(wc -l < "$O/$1/a$2")" = "$(wc -l < "$O/$1/b$2")" ] || echo "runs of different length"
}
if [ "${1:-}" = F ]; then
	S="1 2 3 4 5 6"; B=${2:-150}; bad=0; n=0
	for s in $S; do python3 -B -I tb/de25/coco3_lock_rom.py $s > "$O/rom$s.hex"; done
	for s in $S; do echo "de10 $s"; echo "de25 $s"; done > "$O/jobs"
	while IFS='|' read -r name f expr; do
		n=$((n + 1)); d=$O/f$n; rm -rf "$d"; prep "$d" 0 rtl/coco3fpga.sv; src=$f; [ "$f" = rtl/coco3fpga.sv ] && src=$d/coco3fpga.sv
		sed -E "$expr" "$src" > "$d/new"; cmp -s "$src" "$d/new" && { echo "FAIL fault $name: the edit matched nothing"; bad=1; }
		mv "$d/new" "$d/$(basename "$f")"; echo "$name" > "$d/name"
		l=$(files "$d"); a=$A5
		case $f in
		de25/*) a=$(echo "$A5" | sed "s#$f#$d/$(basename "$f")#");;
		esac
		build f$n -DMISTER_DE25 n25 "$l $a"
		for s in $S; do echo "f$n $s"; done >> "$O/jobs"
	done <<'EOF'
nmi_not_cleared|rtl/mc6809glb/mc6809glb.v|s/else if \(wNMIClear\)$/else if (1'b0)/
halt_bit_kept|rtl/fdc.sv|s/assign HALT_EN = halt_en_q & ~selected_INTRQ;/assign HALT_EN = halt_en_q;/
vdac_early|de25/rtl/coco3_ram_a5.sv|s/\.address_b\(addr_r\)/.address_b(rdaddress)/
line_buffer_word|de25/rtl/coco3_ram_a5.sv|s/\.address_b\(ADDR_O\)/.address_b({ADDR_O[8:1], 1'b0})/
overlay_no_enable|rtl/coco3fpga.sv|s/\.i_ce\(PIX_CE\)/.i_ce(1'b1)/
colour_bit|rtl/coco3fpga.sv|s/RED_H\[4\] <= PALETTE\[COLOR_BUF\[4:0\]\]\[2\]/RED_H[4] <= PALETTE[COLOR_BUF[4:0]][5]/
font_strobe|rtl/coco3fpga.sv|s/Font_ROM_Mach_R <= Font_ROM_Mach_Shft\[2:0\]/Font_ROM_Mach_R <= {Font_ROM_Mach_Shft[1:0], 1'b0}/
floppy_block|rtl/wd1793.sv|s/buff_a\[19:9\] \+ sd_block;/buff_a[19:9];/
EOF
	while read -r a s; do printf '%s %s\n' "$a" "$s"; done < "$O/jobs" | xargs -P "$J" -L 1 sh -c '"$0/$1/obj/Vcoco3_lock_tb" +rom="$0/rom$2.hex" +seed="$2" +blocks='"$B"' > "$0/$1/s$2.log" 2>&1 || :' "$O"
	for s in $S; do r=$(cmp2 de25 $s); [ -z "$r" ] || { echo "FAIL no fault, seed $s: $r"; bad=1; }; done
	i=0; while [ $i -lt $n ]; do i=$((i + 1)); got=
		for s in $S; do r=$(cmp2 f$i $s); case $r in block*) got="$got; seed $s, $r";; esac; done
		if [ -n "$got" ]; then echo "ok   fault $(cat "$O/f$i/name")${got}" | cut -c1-160; else echo "FAIL fault $(cat "$O/f$i/name"): not seen"; bad=1; fi
	done
	[ $bad = 0 ] && echo "PASSED: coco3_lock, $n planted faults seen" || { echo "FAILED: coco3_lock faults"; exit 1; }
	exit 0
fi
S=${1:-8}; B=${2:-400}; bad=0
i=0
while [ $i -lt "$S" ]; do i=$((i + 1)); python3 -B -I tb/de25/coco3_lock_rom.py $i > "$O/rom$i.hex"; echo "de10 $i"; echo "de25 $i"; done > "$O/jobs"
xargs -P "$J" -L 1 sh -c '"$0/$1/obj/Vcoco3_lock_tb" +rom="$0/rom$2.hex" +seed="$2" +blocks='"$B"' > "$0/$1/s$2.log" 2>&1 || :' "$O" < "$O/jobs"
i=0; while [ $i -lt "$S" ]; do
	i=$((i + 1)); r=$(cmp2 de25 $i)
	if [ -z "$r" ] && [ "$(wc -l < "$O/de25/b$i")" = "$B" ]; then echo "ok   seed $i: $(sed -n 's/^C //p' "$O/de25/s$i.log")"
	else
		echo "FAIL seed $i: ${r:-stopped early}"; bad=1; grep '^C\|^P' "$O/de25/s$i.log" | tail -2
		b=$(echo "$r" | sed -n 's/^block \([0-9]*\):.*/\1/p')
		if [ -n "$b" ] && [ $i -le 2 ]; then
			sim de10 $i $((b + 1)) +trace="$b"; sim de25 $i $((b + 1)) +trace="$b"
			grep '^V' "$O/de10/s$i.log" > "$O/ta"; grep '^V' "$O/de25/s$i.log" > "$O/tb"; diff -U 14 "$O/ta" "$O/tb" | head -30
		fi
	fi
done
# what the runs did between them: a machine that hangs agrees with itself
sed -n 's/^C //p' "$O"/de25/s*.log | awk '{ for (i = 1; i < NF; i += 2) if ($(i + 1) + 0 > m[$i] + 0) m[$i] = $(i + 1) }
	END { split("reads 40000 writes 10000 fetches 100000 fields 5 lit 100000 colours 20 sound 100 keys 10 nmi 5 irq 50 firq 50 halted 1000 blocksread 5 blockswritten 2", w, " ")
	for (i = 1; i < 28; i += 2) if (m[w[i]] + 0 < w[i + 1]) { print "FAIL too little done: " w[i] " " m[w[i]] + 0 ", wanted " w[i + 1]; e = 1 } exit e }' || bad=1
[ $bad = 0 ] && echo "PASSED: coco3_lock, $S seeds of $B blocks" || { echo "FAILED: coco3_lock"; exit 1; }

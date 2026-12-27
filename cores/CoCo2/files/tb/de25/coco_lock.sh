#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine (`emu`) of upstream and of the port in lockstep: Verilator builds both, coco_lock.cpp runs them on one
# clock with one host and compares the CPU's bus, resets, interrupts, HALT, $FF40, picture, sound, sector slots and tape
# after every clock edge. The programs, tapes and disks are made by coco_lock_rom.py; no vendor ROM is needed.
# Upstream's text is this tree's without MISTER_DE25 (coco_same.py proves it is upstream's), the port's with it; the VHDL
# is GHDL's netlist of each (coco_nl.py). Both run with the cassette's three time constants shortened, or a tape byte
# would take a million clocks. With `adc` both have the tape input (COCO2_DE25_ADC here) on a stand-in for the ADC.
# usage: tb/de25/coco_lock.sh run MACHINE SEED MCLOCKS [adc|garbage]     0 CoCo 2, 1 Dragon 32, 2 Dragon 64
#        tb/de25/coco_lock.sh fault NAME      one planted fault in the port's text (list below); it must be seen
#        tb/de25/coco_lock.sh faults          all of them, JOBS (4) at a time
# `garbage`: every block RAM of the port that is marked no_rw_check gives a random byte where its two ports meet a write;
# no difference may follow at the CPU's reads, in the picture or in the sound (coco_hexram_a5 is not marked: old data).
# env DE25_TB_OUT; verilator 5, ghdl, a C++ compiler on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl; do command -v $t >/dev/null || { echo "coco_lock.sh: needs $t" >&2; exit 2; }; done
mode=${1:-run}; var=; name=$mode
case $mode in
faults) # shellcheck disable=SC2016
	l=$(sed -n 's/^	\([a-z0-9_]*\)) *ed a5 .*/\1/p' tb/de25/coco_lock.sh); n=$(echo "$l" | wc -l); [ "$n" -ge 17 ]
	echo "$l" | xargs -P "${JOBS:-4}" -I{} sh -c 'sh tb/de25/coco_lock.sh fault {} 2>&1 | grep -v "^coco_nl" | grep -m1 -E "^(DIFF|PASS$|FAIL)" | sed "s/^/   {}: /"; :' | cut -c1-150 | sort
	p=$(for f in $l; do grep -l '^DIFF ' "${DE25_TB_OUT:-tb/out/de25}/coco_lock_fault_$f/log" 2>/dev/null || :; done | wc -l)
	echo "$p of $n planted faults seen"; [ "$p" = "$n" ] && echo "PASSED: coco_lock faults" || { echo "FAILED: coco_lock faults"; exit 1; }; exit 0;;
run) M=${2:-0}; S=${3:-1}; N=${4:-60}; var=${5:-}; name=run_$M.$S.$var;;
fault) F=$2; M=0; S=1; N=60; name=fault_$F
	case $F in lba_hold) S=2;; adc_ring) var=adc;; rom_bank) M=2;; esac;;
*) echo "usage: see the head of coco_lock.sh" >&2; exit 2;;
esac
O=${DE25_TB_OUT:-tb/out/de25}/coco_lock_$name; rm -rf "$O"; mkdir -p "$O/up" "$O/a5" "$O/rom"; O=$(cd "$O" && pwd)
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
ed() { # DIR FILE SED: one edit of one line (or the lines the program names) in a copy; the copy must differ
	d=$O/$1/${2##*/}; [ -f "$d" ] || cp "$2" "$d"
	sed "$3" "$d" > "$d.new"; cmp -s "$d" "$d.new" && { echo "FAILED: coco_lock, an edit of $2 changes nothing: $3"; exit 1; }
	mv "$d.new" "$d"
}
SRC="CoCo2.sv rtl/dragoncoco.sv rtl/fdc.sv rtl/wd1793.sv rtl/Cassette_Write.sv rtl/acia.sv rtl/cassette.v rtl/pia6520.v rtl/mc6809i.v
 rtl/keyboard.sv rtl/dac.sv rtl/square_gen.v rtl/cassetteoverlay/overlay.v rtl/cassetteoverlay/charmap.v"
SYS="sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv"
rst=$(grep -l '^module de25_rst_sync' sys/de25/*.sv)
for side in up a5; do
	for f in $SRC; do cp "$f" "$O/$side/"; done
	ed $side rtl/cassette.v "s/19'd445000/19'd445/"
	ed $side rtl/square_gen.v "s/STP = 24'd90687;/STP = 24'd1450992;/"
	ed $side rtl/Cassette_Write.sv "s/Divide_Rate	=	6'd45;/Divide_Rate	=	6'd9;/"
	ed $side rtl/cassetteoverlay/overlay.v '/\$display("pos: %d tape_data/d'
done
cp rtl/sdram.sv rtl/cassetteoverlay/bram.sv "$O/up/"
ed up rtl/cassetteoverlay/bram.sv '/\$display/d'
ed up rtl/cassetteoverlay/overlay.v 's#"font.hex"#"rtl/cassetteoverlay/font.hex"#; s#"background.hex"#"rtl/cassetteoverlay/background.hex"#'
# upstream connects this pin twice, the second time to the net
ed up CoCo2.sv 's/^	\.gamma_bus(),$//'
# the framework's video mixer reads nets of an unnamed generate block without the macro: its other arm, for both
cp sys/video_mixer.sv "$O/up/"; ed up sys/video_mixer.sv 's/^`ifdef MISTER_DE25/`ifndef MISTER_DE25/'
# the SDRAM chip sits inside the controller's copy: Verilator has no tristate registers
ed up rtl/sdram.sv "s/inout  reg \[15:0\] SDRAM_DQ,/inout      [15:0] SDRAM_DQ,/"
ed up rtl/sdram.sv "s/^	SDRAM_DQ <= 16'bZ;/	dq_oe <= 0;/; s/^\(	*\)SDRAM_DQ <= new_wtbt/\1dq_oe <= 1; dq_o <= new_wtbt/; s/{1'b1, SDRAM_DQ}/{1'b1, dq_i}/"
ed up rtl/sdram.sv 's/^assign SDRAM_CKE  = 1;/reg [15:0] dq_o; reg dq_oe; wire [15:0] dq_i;\ncoco_sdram_chip chip(.clk(SDRAM_CLK), .cmd({SDRAM_nRAS,SDRAM_nCAS,SDRAM_nWE}), .ba(SDRAM_BA), .a(SDRAM_A), .dqm({SDRAM_DQMH,SDRAM_DQML}), .d(dq_o), .doe(dq_oe), .q(dq_i));\n&/'
# upstream uses a register of an unnamed generate block outside of it, as Quartus Standard allows
ed up rtl/wd1793.sv 's/^		reg buff_wr;$//; s/^reg   \[1:0\] sd_block = 0;$/&\nreg buff_wr;/'
ed up rtl/wd1793.sv 's/^		reg  \[7:0\] spt_addr;$//; s/^reg buff_wr;$/&\nreg  [7:0] spt_addr;/'
swap=
cp de25/rtl/ram_a5.sv de25/rtl/coco_ram_a5.sv de25/rtl/coco_ram_a5.vhd de25/rtl/wd1793_dpram_a5.sv de25/rtl/mc6883_a5.vhd de25/rtl/OVO_a5.vhd "$O/a5/"
if [ "$var" = garbage ]; then
	# a read of the byte the other port writes gives a pseudo-random one
	ed a5 de25/rtl/ram_a5.sv '/^module a5_tdp/,/^endmodule/{
s/^integer i;/&\nreg [31:0] lf = 32'"'"'h1234567; always @(posedge clock) lf <= {lf[30:0], lf[31] ^ lf[21] ^ lf[1] ^ lf[0]};/
s/end else q_a\(.*\)<= mem\[address_a\]\(.*\);/end else q_a\1<= wren_b \&\& address_a == address_b ? lf[BSIZE-1:0] : mem[address_a]\2;/
s/end else q_b\(.*\)<= mem\[address_b\]\(.*\);/end else q_b\1<= wren_a \&\& address_a == address_b ? lf[BSIZE-1:0] : mem[address_b]\2;/
}'
	ed a5 de25/rtl/coco_ram_a5.vhd '1,/^end a5;/{s/^        q <= mem(to_integer(unsigned(rdaddress)));/        if wren = '"'1'"' and wraddress = rdaddress then q <= not data; else q <= mem(to_integer(unsigned(rdaddress))); end if;/
}'
	swap="de25/rtl/coco_ram_a5.vhd=$O/a5/coco_ram_a5.vhd"
fi
if [ $mode = fault ]; then case $F in
	cart_hold)   ed a5 rtl/dragoncoco.sv 's/^assign romC_cart_dout = .*/assign romC_cart_dout = cart_q;/';;
	ram_select)  ed a5 rtl/dragoncoco.sv 's/^  \.wren_a(we & ram_cs),/  .wren_a(we),/';;
	rom_bank)    ed a5 rtl/dragoncoco.sv 's/\.rdaddress({DDRB\[2\] & ~pia1_portb_out\[2\], cpu_addr\[13:0\]})/.rdaddress({1'"'"'b0, cpu_addr[13:0]})/';;
	tape_store)  ed a5 CoCo2.sv 's/^	\.wren(ioctl_wr & load_tape),/	.wren(ioctl_wr),/';;
	tape_fetch)  ed a5 CoCo2.sv "s/^	if (tape_rd_d == 2'b01) tape_hold/	if (tape_rd_d == 2'b10) tape_hold/";;
	ff40_enable) ed a5 rtl/fdc.sv 's/if (FF40_CLK && FF40_ENA)$/if (FF40_ENA)/';;
	halt_clear)  ed a5 rtl/fdc.sv 's/^	else if (selected_INTRQ)$/	else if (1'"'"'b0)/; s/halt_en_q & ~selected_INTRQ;/halt_en_q;/';;
	halt_mask)   ed a5 rtl/fdc.sv 's/halt_en_q & ~selected_INTRQ;/halt_en_q;/';;
	lba_hold)    ed a5 rtl/wd1793.sv 's/ || state == STATE_WAIT_READ_1 || state == STATE_WAIT_WRITE_1 || mnt/ /';;
	sector_port) ed a5 de25/rtl/wd1793_dpram_a5.sv 's/\.wren_b(wren_b)/.wren_b(1'"'"'b0)/';;
	cass_buffer) ed a5 de25/rtl/coco_ram_a5.sv 's/\.address_b(address_b)/.address_b(address_b ^ 9'"'"'h100)/';;
	overlay_ram) ed a5 rtl/cassetteoverlay/overlay.v 's/^	\.wren(wr_ena),/	.wren(1'"'"'b0),/';;
	overlay_font) ed a5 rtl/cassetteoverlay/overlay.v 's#\.FILE("de25/rtl/coco_font.hex")#.FILE("de25/rtl/coco_cassette.hex")#';;
	ovo_index)   ed a5 de25/rtl/OVO_a5.vhd 's/MOD 32/MOD 4/'; swap="de25/rtl/OVO_a5.vhd=$O/a5/OVO_a5.vhd";;
	sam_decode)  ed a5 de25/rtl/mc6883_a5.vhd 's/^\(	*\)"000";\(	-- \$0000-\$FEFF.*\)/\1"001";\2/'; swap="de25/rtl/mc6883_a5.vhd=$O/a5/mc6883_a5.vhd";;
	char_rom)    ed a5 de25/rtl/coco_ram_a5.vhd 's/x"1C", x"22", x"02"/x"1C", x"22", x"03"/'; swap="de25/rtl/coco_ram_a5.vhd=$O/a5/coco_ram_a5.vhd";;
	adc_ring)    ed a5 CoCo2.sv 's/adc_total - adc_old + adc_value/adc_total - adc_value + adc_value/';;
	*) echo "coco_lock.sh: no fault $F" >&2; exit 2;;
esac; fi
python3 -B -I tb/de25/coco_nl.py up "$O/up/nl.v" "$O/g_up" 2> "$O/nl_up.err" || { tail -5 "$O/nl_up.err"; echo "FAILED: coco_lock"; exit 1; }
# shellcheck disable=SC2086
python3 -B -I tb/de25/coco_nl.py a5 "$O/a5/nl.v" "$O/g_a5" $swap 2> "$O/nl_a5.err" || { tail -5 "$O/nl_a5.err"; echo "FAILED: coco_lock"; exit 1; }
rm -f "$O"/a5/*.vhd
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\([^"]*\)".*/-D\1/p' CoCo2_DE25.qsf | tr '\n' ' ')
[ "$var" != adc ] || D="$D -DCOCO2_DE25_ADC=1"
V="verilator --cc -O3 --no-assert --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE -Wno-BLKANDNBLK --top-module coco_side -I$O -I. -Irtl -Isys/de25 -Isys"
# shellcheck disable=SC2086
{ $V -DUP --prefix Vup --Mdir "$O/vup" tb/de25/coco_lock_side.sv $rst "$O"/up/*.sv "$O"/up/*.v $SYS &&
  $V $D --prefix Va5 --Mdir "$O/va5" tb/de25/coco_lock_side.sv $rst "$O"/a5/*.sv "$O"/a5/*.v sys/video_mixer.sv $SYS; } > "$O/verilate.log" 2>&1 ||
	{ grep -A6 '^%Error' "$O/verilate.log" | head -60; echo "FAILED: coco_lock, verilator"; exit 1; }
VR=$(verilator --getenv VERILATOR_ROOT)
{ make -s -j4 -C "$O/vup" -f Vup.mk OPT_FAST=-O2 Vup__ALL.a libverilated.a && make -s -j4 -C "$O/va5" -f Va5.mk OPT_FAST=-O2 Va5__ALL.a &&
  ${CXX:-g++} -std=gnu++17 -O2 -I"$O/vup" -I"$O/va5" -I"$VR/include" -I"$VR/include/vltstd" tb/de25/coco_lock.cpp "$O/vup/Vup__ALL.a" "$O/va5/Va5__ALL.a" \
	"$O/vup/libverilated.a" -lpthread -o "$O/lock"; } > "$O/make.log" 2>&1 || { grep -m20 -i 'error' "$O/make.log"; tail -3 "$O/make.log"; echo "FAILED: coco_lock, the build"; exit 1; }
python3 -B -I tb/de25/coco_lock_rom.py "$S" "$O/rom"
r=0; "$O/lock" "$O/rom" "$S" "$M" "$N" $var > "$O/log" 2>&1 || r=$?
tail -40 "$O/log" | cut -c1-900
if [ $mode = run ]; then
	grep -q '^PASS$' "$O/log" && [ $r = 0 ] && echo "PASSED: coco_lock $name" || { echo "FAILED: coco_lock $name"; exit 1; }
else   # a coverage failure alone does not count: a difference must have been printed
	grep -q '^DIFF ' "$O/log" && echo "PASSED: coco_lock, fault $F seen" || { echo "FAILED: coco_lock, fault $F not seen"; exit 1; }
fi

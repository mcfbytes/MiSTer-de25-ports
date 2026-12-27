#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core (`emu`) of upstream and of the port in lockstep: Verilator builds both, adam_lock.cpp runs them on one
# clock with one host and compares the CPU's bus, the memories, picture, sound, sector slots, printer and serial line after
# every clock edge. The three ROMs are programs of our own (adam_lock_rom.py), so no vendor ROM is needed.
# Upstream's text is this tree's without MISTER_DE25 (adam_same.py proves it is upstream's), the port's with it; the two
# VHDL sound chips are GHDL's netlists of each. Both run with the 1.5 s hold after a load, the on-screen keypad's times and
# FujiNet's 20 s shortened. Upstream's text gets the port's two repairs (sn76489_audio's ready_x, a reset inside a disk
# write); `raw` runs without them and must show both faults, the port none.
# usage: tb/de25/adam_lock.sh run SEED MCLOCKS [uart|garbage|raw]   |   fault NAME   |   faults (JOBS, 4, at a time)
# uart: with MISTER_DE25_UART, first the printer's mode, then FujiNet's against random answers.
# garbage: a two-port RAM of the port gives noise where one port reads the byte the other writes; nothing used may change.
# env DE25_TB_OUT; verilator 5, ghdl, make and a C++ compiler on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl make python3; do command -v $t >/dev/null || { echo "adam_lock.sh: needs $t" >&2; exit 2; }; done
mode=${1:-run}; var=; F=; name=$mode
case $mode in
faults)
	l=$(sed -n 's/^	\([a-z0-9_]*\)) *ed a5 .*/\1/p' tb/de25/adam_lock.sh); n=$(echo "$l" | wc -l); [ "$n" -ge 14 ]
	echo "$l" | xargs -P "${JOBS:-4}" -I{} sh -c 'sh tb/de25/adam_lock.sh fault {} 2>&1 | grep -m1 -E "^(DIFF|PASSED|FAILED|FAIL)" | sed "s/^/   {}: /"; :' | cut -c1-150 | sort
	p=$(for f in $l; do grep -l '^DIFF ' "${DE25_TB_OUT:-tb/out/de25}/adam_lock_fault_$f/log" 2>/dev/null || :; done | wc -l)
	echo "$p of $n planted faults seen"; [ "$p" = "$n" ] && echo "PASSED: adam_lock faults" || { echo "FAILED: adam_lock faults"; exit 1; }; exit 0;;
run) S=${2:-1}; N=${3:-24}; var=${4:-}; name=run_$S.$var;;
fault) F=$2; S=1; N=${3:-48}; name=fault_$F; case $F in uart_*) var=uart;; esac;;
*) echo "usage: see the head of adam_lock.sh" >&2; exit 2;;
esac
O=${DE25_TB_OUT:-tb/out/de25}/adam_lock_$name; rm -rf "$O"; mkdir -p "$O/up" "$O/a5"; O=$(cd "$O" && pwd)
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
ed() { # DIR FILE SED: an edit of a copy, which must differ after it
	d=$O/$1/${2##*/}; [ -f "$d" ] || cp "$2" "$d"
	sed "$3" "$d" > "$d.new"; cmp -s "$d" "$d.new" && { echo "FAILED: adam_lock, an edit of $2 changes nothing: $3"; exit 1; }
	mv "$d.new" "$d"
}
SYS="sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/video_freak.sv sys/math.sv"
# the core's own SystemVerilog in the qip's order (cv_fuji_pkg.sv before its users)
SRC=$(sed -n 's/^set_global_assignment -name SYSTEMVERILOG_FILE \[file join $::quartus(qip_path) \.\.\/\(.*\) \]$/\1/p' de25/files_de25.qip | grep -v '^sys/')
for side in up a5; do
	for f in $SRC; do cp "$f" "$O/$side/"; done
	ed $side ColecoAdam.sv "s/boot_hold = 26'd64_000_000/boot_hold = 26'd64_000/"
	ed $side ColecoAdam.sv 's/(21477000)/(214770)/; s/(3221000)/(32210)/; s/(859000)/(8590)/'
	ed $side rtl/cv_adamnet_master.sv 's/CLK_PER_MS \* 20000;/CLK_PER_MS * 40;/'
	# Verilator defines this name itself, and Quartus must not see what stands behind it
	ed $side rtl/cv_console.sv 's/`ifdef VERILATOR/`ifdef NOT_FOR_QUARTUS/'
	# upstream's text gets the port's repairs, so that the two can be compared after a reset; `raw` shows what they repair
	[ $side$var = upraw ] || [ $side = a5 ] || for f in cv_adamnet cv_console track_loader_adam; do ed up rtl/$f.sv 's/^`ifdef MISTER_DE25 \/\/ repair/`ifndef MISTER_DE25 \/\/ repair/'; done
	# a line per command of the simulated drives
	for f in cv_adamnet track_loader_adam cv_addr_dec; do ed $side rtl/$f.sv 's/\$display(/if (0) $display(/'; done
done
for f in rom.v spram.sv dpramv.sv bram.sv; do cp rtl/$f "$O/up/"; done
# the framework's video mixer reads nets of an unnamed generate block without the macro: its other arm, for both
cp sys/video_mixer.sv "$O/up/"; ed up sys/video_mixer.sv 's/^`ifdef MISTER_DE25/`ifndef MISTER_DE25/'
cp de25/rtl/ram_a5.sv de25/rtl/adam_ram_a5.sv "$O/a5/"
nl() { # DIR ENTITY FILE GHDL_OPTIONS: the netlist as module ENTITY_nl
	d=$O/$1; e=$2; f=$3; shift 3; [ ! -f "$d/${f##*/}" ] || { mv "$d/${f##*/}" "$d/$e.edited"; f=$d/$e.edited; }
	mkdir -p "$d/nl"; tr -cd '\11\12\40-\176' < "$f" > "$d/nl/$e.vhd"; rm -f "$d/$e.edited"
	ghdl --synth --std=08 -frelaxed --latches --out=verilog "$@" "$d/nl/$e.vhd" -e "$e" > "$d/nl/$e.v" 2> "$d/nl/$e.err" || { cat "$d/nl/$e.err"; echo "FAILED: adam_lock, $e"; exit 1; }
	{ echo '`begin_keywords "1364-2005"'; sed "s/^module $e\$/module ${e}_nl/;s/^module $e /module ${e}_nl /" "$d/nl/$e.v"; echo '`end_keywords'; } > "$d/$e.v"
	grep -q "^module ${e}_nl" "$d/$e.v" || { echo "FAILED: adam_lock, no netlist module of $e"; exit 1; }
}
# two signals that nobody reads have two drivers in upstream's AY chip, which GHDL refuses
ed up rtl/ym2149_audio.vhd 's/port_[ab]_s *<= x"00";//'
[ "$var" = raw ] || ed up rtl/sn76489_audio.vhd "s/^\( *when IO_IDLE =>\)/\1 ready_x <= '1';/"
# adam_lint.sh's wrappers around the two netlists, and its RAM block
sed -n '/^module sn76489_audio /,/^endmodule/p;/^module ym2149_audio /,/^endmodule/p' tb/de25/adam_lint.sh | sed 's/#(parameter MIN_PERIOD_CNT_G = 6)/#(parameter MIN_PERIOD_CNT_G = 6, FAST_IO_G = 0)/' > "$O/sound.sv"
sed -n '/^module altera_syncram /,/^endmodule/p' tb/de25/adam_lint.sh > "$O/ram.sv"
[ "$(cat "$O/sound.sv" "$O/ram.sv" | grep -c '^module')" = 3 ] || { echo "FAILED: adam_lock, no wrappers"; exit 1; }
if [ -n "$F" ]; then case $F in
	map_reset)    ed a5 rtl/cv_addr_dec.sv 's/(mode | game_mode_i) ? 2/(mode) ? 2/';;
	map_late)     ed a5 rtl/cv_addr_dec.sv 's/(~reset_n_i & reset_q) ? .* : /1'"'"'b0 ? 2'"'"'b0 : /';;
	eos_enable)   ed a5 rtl/cv_addr_dec.sv 's/eos_en <= d_i\[1\];/eos_en <= d_i[0];/';;
	ram_port_b)   ed a5 de25/rtl/adam_ram_a5.sv '/^module dpramv/,/^endmodule/s/\.wren_b(wren_b)/.wren_b(1'"'"'b0)/';;
	sector_port)  ed a5 de25/rtl/adam_ram_a5.sv '/^module bram/,/^endmodule/s/\.wren_b(wren_b)/.wren_b(1'"'"'b0)/';;
	sector_lba)   ed a5 rtl/track_loader_adam.sv "s/lba_fdd      <= disk_sector;/lba_fdd      <= disk_sector ^ 32'd1;/";;
	bank_port)    ed a5 rtl/cv_expander.sv "s/: bank_i\[4:0\];/: {bank_i[4:1], 1'b0};/";;
	sdram_byte)   ed a5 rtl/sdram.sv 's/{we & ~a\[0\], we & a\[0\]}/{we \& a[0], we \& a[0]}/';;
	sdram_data)   ed a5 rtl/sdram.sv "/^   dq_out  <= {wdata, wdata}/s/wdata, wdata/8'd0, wdata/";;
	refresh)      ed a5 rtl/sdram.sv "s/REFRESH_PERIOD = 11'd333/REFRESH_PERIOD = 11'd332/";;
	colour)       ed a5 rtl/vdp18v/vdp18_col_mux.sv 's/{ 33, 200,  66}/{ 33, 201,  66}/';;
	first_line)   ed a5 rtl/vdp18v/vdp18_hor_vert.sv '/^`ifdef MISTER_DE25/,/^`else/s/hv_first_line_ntsc_c/(hv_first_line_ntsc_c + 1)/';;
	keypad_late)  ed a5 ColecoAdam.sv 's/p61 = ~keypad\[i\]\[19\]/p61 = ~keypad[i][18]/';;
	hold)         ed a5 ColecoAdam.sv 's/^assign mode=~status\[12\];/assign mode=~status[11];/';;
	printer)      ed a5 rtl/cv_adamnet.sv 's/prn_data   <= ramb_din;/prn_data   <= ramb_dout;/';;
	uart_bits)    ed a5 rtl/cv_printer_uart.sv "s/shift     <= {1'b1, fifo_q};/shift     <= {1'b0, fifo_q};/";;
	uart_receive) ed a5 rtl/cv_fuji_uart.sv "s/if (rx_bit == 3'd7) rx_state/if (rx_bit == 3'd6) rx_state/";;
	sn_dac)       ed a5 de25/rtl/sn76489_audio_a5.vhd 's/x"289"/x"288"/';;
	ay_dac)       ed a5 de25/rtl/ym2149_audio_a5.vhd 's/x"FFF"/x"FFE"/';;
	*) echo "adam_lock.sh: no fault $F" >&2; exit 2;;
esac; fi
nl up sn76489_audio rtl/sn76489_audio.vhd -gMIN_PERIOD_CNT_G=17; nl up ym2149_audio rtl/ym2149_audio.vhd
nl a5 sn76489_audio de25/rtl/sn76489_audio_a5.vhd -gMIN_PERIOD_CNT_G=17; nl a5 ym2149_audio de25/rtl/ym2149_audio_a5.vhd
if [ "$var" = garbage ]; then ed a5 de25/rtl/ram_a5.sv '/^module a5_tdp/,/^endmodule/{
s/^integer i;/&\nreg [31:0] lf = 32'"'"'h1234567; always @(posedge clock) lf <= {lf[30:0], lf[31] ^ lf[21] ^ lf[1] ^ lf[0]};/
s/end else q_a\(.*\)<= mem\[address_a\]\(.*\);/end else q_a\1<= wren_b \&\& address_a == address_b ? lf[BSIZE-1:0] : mem[address_a]\2;/
s/end else q_b\(.*\)<= mem\[address_b\]\(.*\);/end else q_b\1<= wren_a \&\& address_a == address_b ? lf[BSIZE-1:0] : mem[address_b]\2;/
}'; [ "$(grep -c 'lf\[BSIZE' "$O/a5/ram_a5.sv")" = 2 ] || { echo "FAILED: adam_lock, no noise in the RAM"; exit 1; }; fi
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\([^"]*\)".*/-D\1/p' ColecoAdam_DE25.qsf | tr '\n' ' ')
[ "$var" != uart ] || D="$D -DMISTER_DE25_UART=1"
V="verilator --cc -O3 --no-assert --no-timing --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE --top-module adam_side -I$O -I. -Irtl/vdp18v -Isys/de25 -Isys"
order() { for f in vdp18_pkg cv_fuji_pkg; do echo "$O/$1/$f.sv"; done; ls "$O/$1"/*.sv "$O/$1"/*.v | grep -v 'vdp18_pkg\|cv_fuji_pkg'; }
# shellcheck disable=SC2046,SC2086
{ $V -DUP --prefix Vup --Mdir "$O/vup" tb/de25/adam_lock_side.sv "$O/sound.sv" $(order up) $SYS &&
  $V $D --prefix Va5 --Mdir "$O/va5" tb/de25/adam_lock_side.sv "$O/sound.sv" "$O/ram.sv" sys/de25/de25_sdram_clk.sv $(order a5) sys/video_mixer.sv $SYS; } > "$O/verilate.log" 2>&1 ||
	{ grep -A4 '^%Error' "$O/verilate.log" | head -60; echo "FAILED: adam_lock, verilator"; exit 1; }
VR=$(verilator --getenv VERILATOR_ROOT)
{ make -s -j4 -C "$O/vup" -f Vup.mk OPT_FAST=-O2 Vup__ALL.a libverilated.a && make -s -j4 -C "$O/va5" -f Va5.mk OPT_FAST=-O2 Va5__ALL.a &&
  ${CXX:-g++} -std=gnu++17 -O2 -I"$O/vup" -I"$O/va5" -I"$VR/include" -I"$VR/include/vltstd" tb/de25/adam_lock.cpp "$O/vup/Vup__ALL.a" "$O/va5/Va5__ALL.a" \
	"$O/vup/libverilated.a" -lpthread -o "$O/lock"; } > "$O/make.log" 2>&1 || { grep -m20 -i 'error' "$O/make.log"; tail -3 "$O/make.log"; echo "FAILED: adam_lock, the build"; exit 1; }
python3 -B -I tb/de25/adam_lock_rom.py "$S" "$O/rom"
r=0; (cd "$O/rom" && "$O/lock" . "$S" "$N" $var) > "$O/log" 2>&1 || r=$?
grep '^programs\|^phase\|^resets\|^DIFF\|^map\|^seed\|^coverage\|^PASS\|^FAIL' "$O/log" | tail -40 | cut -c1-900
if [ $mode = run ]; then
	grep -q '^PASS$' "$O/log" && [ $r = 0 ] && echo "PASSED: adam_lock $name" || { echo "FAILED: adam_lock $name"; exit 1; }
else   # a coverage failure alone does not count: a difference must have been printed
	grep -q '^DIFF ' "$O/log" && echo "PASSED: adam_lock, fault $F seen" || { echo "FAILED: adam_lock, fault $F not seen"; exit 1; }
fi

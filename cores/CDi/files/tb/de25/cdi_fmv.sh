#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The MPEG video decoder on a real stream, no ROM and no disc image needed: the DE10 text on upstream's DDR model beside
# the DE25 text on sys/de25/ddr_ll.sv and an AXI memory (cdi_fmv_tb.sv). Every picture must be the same; the clocks each
# took are printed. usage: tb/de25/cdi_fmv.sh STREAM.m1v [PICTURES] [ARMS]   (default 20; "de10 de25 slow ahead early")
#   slow: the DE25 text on a memory 1.5 times slower, same pictures wanted; ahead (a row read ahead under the next
#   word's address), early (an answer one word too soon): planted faults in the row cache (cdi_rows.sh has more)
# A stream: ffmpeg -f lavfi -i testsrc2=s=352x288:r=25 -frames:v 40 -c:v mpeg1video -b:v 1150k -g 15 -bf 2 -f mpeg1video x.m1v
# needs Verilator 5; env: DE25_TB_OUT, RL and WL (the AXI memory's read and write answer, ns)
set -eu
S=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); N=${2:-20}; ARMS=${3:-de10 de25 slow ahead early}
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/cdi_fmv; mkdir -p "$O"; O=$(cd "$O" && pwd)
RL=${RL:-250}; WL=${WL:-150}
FMV=$(ls rtl/vmpeg/fmv/*.sv | grep -v 'ddr_to_byte_fifo')
RAMS='dualport_shared_ram\|decoder_firmware_memory\|worker_firmware_memory\|ddr_luma_line_buffer\|ddr_chroma_line_buffer\|mpeg_input_stream_fifo_64k'
C=de25/rtl/cdi_row_cache.sv
echo '`undef VERILATOR' > "$O/undef.v"
arm() {   # NAME CACHE RL WL
	if [ "$1" = de10 ]; then
		set -- "$1" "$2" "$3" "$4" "-DFMV_DE10 tb/de25/cdi_fmv_tb.sv $(echo $FMV) rtl/vmpeg/ddr_mux4.sv"
	else
		set -- "$1" "$2" "$3" "$4" "-DMISTER_DE25 -DMISTER_LW de25/rtl/cdi_types.sv tb/de25/cdi_fmv_tb.sv $O/undef.v $(echo "$FMV" | grep -v "$RAMS" | tr '\n' ' ') de25/rtl/cdi_ram_a5.sv de25/rtl/cdi_ddr_mux.sv $2 sys/de25/ddr_ll.sv sys/de25/ddr_axi4.sv sys/lw_cdc.sv"
	fi
	# shellcheck disable=SC2086
	verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Irtl/include --Mdir "$O/$1" --top-module cdi_fmv_tb \
		-GPICTURES="$N" -GRL="$3" -GWL="$4" $5 rtl/vmpeg/VexiiRiscv.v rtl/flag_cross_domain.sv rtl/signal_cross_domain.sv > "$O/$1.build" 2>&1 ||
		{ grep -A4 '%Error' "$O/$1.build" | head -40; echo "FAIL cdi_fmv: $1 does not build"; exit 1; }
	# the DE10 text's firmware paths start one directory down
	d=.; [ "$1" = de10 ] && d=tb
	( cd $d && timeout 9000 "$O/$1/Vcdi_fmv_tb" "+stream=$S" > "$O/$1.log" 2>&1 ) || true
	grep '^PIC [0-9]' "$O/$1.log" | sed 's/ clocks .*//' > "$O/$1.pics" || true
	echo "$1: $(grep '^TIME' "$O/$1.log" || echo 'no end')"; grep '^LINES' "$O/$1.log" || true
}
fail=0
for a in $ARMS; do
	case $a in
	de10) arm de10 - 0 0; grep -q '^DONE' "$O/de10.log" || { tail -5 "$O/de10.log"; echo "FAIL cdi_fmv: the DE10 text"; exit 1; }
		grep '^PIC [0-9]' "$O/de10.log" | cut -d' ' -f 4,6,8,10 | tr '\n' ';'; echo ;;
	de25|slow)
		if [ $a = slow ]; then arm slow $C $((RL * 3 / 2)) $((WL * 3 / 2)); else arm de25 $C "$RL" "$WL"; fi
		grep '^PIC [0-9]' "$O/$a.log" | sed 's/.* clocks/clocks/' | tr '\n' ' '; echo
		if grep -q '^DONE' "$O/$a.log" && cmp -s "$O/de10.pics" "$O/$a.pics"; then echo "ok   $a: the same $N pictures, $(wc -l < "$O/$a.pics") sums"
		else echo "FAIL $a: $(diff "$O/de10.pics" "$O/$a.pics" | head -4) $(grep -m1 FAIL "$O/$a.log")"; fail=1; fi;;
	ahead|early)
		if [ $a = ahead ]; then e='s/: pf_a\[20:0\];/: pf_a[20:0] + 21'"'"'d1;/'; else e='s/got > w_w/got >= w_w/'; fi
		sed "$e" $C > "$O/$a.sv"; cmp -s $C "$O/$a.sv" && { echo "FAIL fault $a: changes nothing"; fail=1; continue; }
		arm $a "$O/$a.sv" "$RL" "$WL"
		if [ ! -s "$O/$a.pics" ]; then echo "FAIL fault $a: no picture, no verdict"; fail=1
		elif cmp -s "$O/de10.pics" "$O/$a.pics"; then echo "FAIL fault $a was not seen"; fail=1
		else echo "ok   fault $a: $(diff "$O/de10.pics" "$O/$a.pics" | grep -c '^>') pictures of $N differ"; fi;;
	esac
done
[ $fail = 0 ] && echo "cdi_fmv: PASS" || { echo "cdi_fmv: FAIL"; exit 1; }

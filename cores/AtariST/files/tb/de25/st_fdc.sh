#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The floppy controller with two drives and a slow Main (st_fdc_tb.sv), the DE25-Nano's text and the DE10-Nano's: both pass
# with one thing at a time; with the program changing side and drive under a standing request, only the DE25-Nano's may,
# and upstream's faults (de25/NOTES.md, "Floppy") are what the crossed run must see. Then planted faults. Needs Verilator 5.
# usage: sh tb/de25/st_fdc.sh [N]   (N operations a run, default 300)   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
N=${1:-300}; O=${DE25_TB_OUT:-tb/out/de25}/st_fdc; mkdir -p "$O"
F="rtl/fdc1772/floppy.v rtl/fdc1772/mfm_dec.sv rtl/fdc1772/mfmt_track.sv rtl/fdc1772/scp_track.sv"
# registers without an initial value start at 0, as in the FPGA
arm() { # name, fdc1772.sv, scp_track.sv, MODE, SCP, options
	n=$1; f=$2; c=$3; m=$4; s=$5; shift 5; g=$(echo "$F" | sed "s#rtl/fdc1772/scp_track.sv#$c#")
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-initial unique -Wno-fatal -Wno-lint "$@" -GMODE="$m" -GSCP="$s" -GN="$N" --top-module tb --Mdir "$O/$n.d" \
		-o sim tb/de25/st_fdc_tb.sv $g "$f" > "$O/$n.build" 2>&1 || { grep -m5 -A3 '%Error' "$O/$n.build"; echo "BUILD of $n failed" > "$O/$n.log"; return; }
	"$O/$n.d/sim" +verilator+rand+reset+0 > "$O/$n.log" 2>&1 || true
}
A5="-DMISTER_DE25 de25/rtl/fdc1772_dpram_a5.sv de25/rtl/ram_a5.sv"; X=rtl/fdc1772/fdc1772.sv; C=rtl/fdc1772/scp_track.sv; bad=0
# upstream's own fdc1772_dpram is at the end of fdc1772.sv's DE10-Nano text
for s in 0 1; do
	# shellcheck disable=SC2086
	{ arm de25_one_$s $X $C 0 $s $A5 & arm de25_cross_$s $X $C 1 $s $A5 & arm de10_one_$s $X $C 0 $s & arm de10_cross_$s $X $C 1 $s & wait; }
	for n in de25_one_$s de25_cross_$s de10_one_$s; do
		grep -E 'BAD|BUILD|^fdc' "$O/$n.log" | head -6 | sed "s/^/$n: /"
		grep -q '^PASS$' "$O/$n.log" || { echo "st_fdc: FAIL $n"; bad=1; }
	done
	grep -E '^fdc|BAD' "$O/de10_cross_$s.log" | tail -1 | sed "s/^/de10_cross_$s: /"
	if grep -qE '^BAD.*(LBA|read lba)' "$O/de10_cross_$s.log"; then echo "ok   upstream's text, crossed: $(grep -m1 -E '^BAD.*(LBA|read lba)' "$O/de10_cross_$s.log")"
	else echo "st_fdc: FAIL, the crossed run does not see upstream's faults"; bad=1; fi
done
[ $bad = 0 ] || { echo "st_fdc: FAIL"; exit 1; }
fault() { # name, sed, SCP, file
	f=$X; c=$C; mkdir -p "$O/$1.src"; sed "$2" "$4" > "$O/$1.src/$(basename "$4")"
	! cmp -s "$4" "$O/$1.src/$(basename "$4")" || { echo "fault $1: the edit found nothing"; bad=1; return; }
	[ "$4" = $X ] && f=$O/$1.src/fdc1772.sv || c=$O/$1.src/scp_track.sv
	# shellcheck disable=SC2086
	arm "$1" "$f" "$c" 1 "$3" $A5
	if grep -q '^BAD' "$O/$1.log"; then echo "ok   fault $1: $(grep -m1 '^BAD' "$O/$1.log")"; else echo "FAIL fault $1: not seen: $(grep "^fdc" "$O/$1.log")"; bad=1; fi
}
fault lba_live   's/: sd_lba_req; .*/: sd_lba_sec;/' 0 $X
fault no_wait    's/if (sd_pend & ~mf_sd_busy & /if (sd_pend \& /' 0 $X
fault drive_live 's/sd_wr\[sd_req_fdn\] <= 1;/sd_wr[fdn] <= 1;/' 0 $X
fault no_wait_sc 's/if (sd_pend & ~mf_sd_busy & /if (sd_pend \& /' 1 $X
fault hi_byte    's/\.data_b(data_in)/.data_b({data_in[7:1], data_in[0] \& ~fifo_cpuptr_adj[0]})/' 0 $X
[ $bad = 0 ] && echo "st_fdc: PASS" || { echo "st_fdc: FAIL"; exit 1; }

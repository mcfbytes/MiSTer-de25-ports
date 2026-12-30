#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.vhd against a strict chip model, and beside rtl/mem/sdram.vhd (toaplan1_sdram_tb.sv); a sweep of the SDRAM
# clock's phase at two sets of pad delays (the build's own phase is the two full runs); then planted faults that must each fail.
# usage: tb/de25/toaplan1_sdram.sh [REQUESTS]   (default 100000)   needs ghdl and iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
N=${1:-100000}
O=${DE25_TB_OUT:-tb/out/de25}/toaplan1_sdram
mkdir -p "$O"
# NAME FILE SUFFIX: the controller through ghdl, its modules renamed
conv() {
	ghdl synth --std=08 -fsynopsys --latches --out=verilog rtl/mem/math.vhd "$2" tb/de25/toaplan1_sdram_wrap.vhd -e wrap > "$O/$1.raw" 2> "$O/$1.err" ||
		{ head -10 "$O/$1.err"; echo "FAIL toaplan1_sdram: ghdl on $1"; exit 1; }
	sed -E "s/\bwrap\b/wrap$3/g; s/\b(sdram_B[A-Za-z0-9_]*)/\1$3/g" "$O/$1.raw" > "$O/$1.v"
}
sed -E 's/(T_REFI : real := +)7700\.0/\17800.0/; s/(T_RFC +: real := +)80\.0/\160.0/; s/(INIT_REFRESHES : natural := )8/\12/' de25/rtl/sdram_a5.vhd > "$O/eq.vhd"
conv a5 de25/rtl/sdram_a5.vhd ""
conv eq "$O/eq.vhd" _eq
conv de10 rtl/mem/sdram.vhd _de10
run() {   # NAME DUTFILE PARAMS...
	n=$1 d=$2; shift 2; P=
	for p in "$@"; do P="$P -Ptoaplan1_sdram_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 $P -s toaplan1_sdram_tb -o "$O/$n.vvp" tb/de25/toaplan1_sdram_model.sv "$d" "$O/eq.v" "$O/de10.v" \
		tb/de25/toaplan1_sdram_tb.sv > "$O/$n.err" 2>&1 || { head -20 "$O/$n.err"; echo "FAIL toaplan1_sdram: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
PH=$(sed -n 's/^[^#]*@\([0-9]*\)ps.*/\1/p' de25/core_mhz)
# pad delays R:CO:DC, ps: clock out + data in, the pins behind the clock pin, the clock pin behind the pins. Fits of eleven ports
# on this board give 1.6 to 4.3 ns, 0.9 ns and an estimated 1.4 ns (de25/NOTES.md, "SDRAM"); the 0.2 ns arm is only swept
for r in 200:0:0 1600:0:0 4300:1100:0 1600:0:1400 4300:0:1400; do
	IFS=: read -r rr co dc <<EOT
$r
EOT
	if [ "$rr" != 200 ]; then
		run full "$O/a5.v" N="$N" SEED="$((rr + dc))" PH="$PH" R="$rr" CO="$co" DC="$dc"
		cat "$O/full.log"; grep -q '^PASS' "$O/full.log" || fail=1
	fi
	w=
	for ph in $(seq 0 14); do
		run sw "$O/a5.v" N=1500 EQ=0 PH=$((ph * 1000)) R="$rr" CO="$co" DC="$dc"
		if grep -q '^PASS' "$O/sw.log"; then w="$w $ph"; fi
	done
	echo "sweep, delays $r, phases that pass (ns):$w"
	case "$w " in *" 5 "*) echo "FAIL toaplan1_sdram: the sweep does not tell phases apart"; fail=1 ;; esac
done
fault() {   # NAME WHAT SED (on the VHDL)
	sed -E "$3" de25/rtl/sdram_a5.vhd > "$O/$1.vhd"
	cmp -s de25/rtl/sdram_a5.vhd "$O/$1.vhd" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	conv "$1" "$O/$1.vhd" ""
	run "$1" "$O/$1.v" N=3000 EQ=0 PH="$PH"
	if ! grep -q '^FAIL' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1
	else echo "ok   fault $1 ($2): $(grep -m1 -E '^(CHIP|FAIL)' "$O/$1.log" | cut -c1-90)"; fi
}
fault trfc "the DE10's REFRESH of 5 clocks"  's/(T_RFC +: real := +)80\.0/\160.0/'
fault init "the DE10's two start refreshes"  's/(INIT_REFRESHES : natural := )8/\12/'
fault trcd "tRCD of one clock"               's/(T_RCD +: real := +)18\.0/\110.0/'
fault refi "a refresh every 8.2 us"          's/(T_REFI : real := +)7700\.0/\18400.0/'
fault cl   "CL3 in the mode register"        's/to_unsigned\(CAS_LATENCY, 3\)/to_unsigned(3, 3)/'
fault ap   "no auto precharge"               's/"0010" \& nx_addr/"0000" \& nx_addr/'
fault late "the pads' data a clock late"     's/dq_in <= sdram_dq;/dq_late <= sdram_dq; dq_in <= dq_late;/; s/(signal dq_in +: [^;]*;)/\1 signal dq_late : std_logic_vector(15 downto 0);/'
fault chip1 "a deselect that the second chip takes as a command" 's/(constant CMD_DESELECT +: command_t := )"1111"/\1"1000"/'
sed -E 's/nx_wait <= BURST_LENGTH then/nx_wait < BURST_LENGTH then/' de25/rtl/sdram_a5.vhd > "$O/keep.vhd"; cmp -s de25/rtl/sdram_a5.vhd "$O/keep.vhd" && { echo "FAIL fault keep: changes nothing"; fail=1; }
conv keep "$O/keep.vhd" ""
# with the clock pin at the end of its hold margin only the shorter enable lets go too early
for k in keep a5; do run "k_$k" "$O/$k.v" N=3000 EQ=0 PH=12386 R=1600 DC=1400; done
if grep -q '^CHIP released' "$O/k_keep.log" && ! grep -q '^CHIP released' "$O/k_a5.log"; then echo "ok   fault keep (the bus let go with the WRITE): seen"
else echo "FAIL fault keep was not seen"; fail=1; fi
[ $fail = 0 ] && echo "toaplan1_sdram: PASS" || { echo "toaplan1_sdram: FAIL"; exit 1; }

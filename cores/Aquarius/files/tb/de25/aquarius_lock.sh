#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole of `emu`, once as upstream's DE10 text and once as the DE25 build reads it, on the same random Z80 program, keys, pads,
# tapes, cartridge and resets (aquarius_lock_tb.sv, aquarius_lock.py): every output and the CPU's bus must agree on every clock at all
# four CPU speeds. Upstream's side has the VHDL inputs' defaults, Pla1.vhd on the gated clock, a model of altsyncram and the ROM entities.
# The T80 and PS2_to_matrix are the DE25 copies on both sides (GHDL does not read upstream's; aquarius_src.sh compares the text), and
# sys/ is read with MISTER_DE25 on both. Arm `rdw`: a wrong word whenever one port reads what the other writes. Without a tape it must
# not show at x1, x2 and x4, and must at x8, as on the DE10 (de25/NOTES.md, "Memory").
# Then planted faults in the DE25 text, each of which must be seen. No machine ROM is used.
# usage: tb/de25/aquarius_lock.sh [SEED [nofaults]]   (needs GHDL and Verilator 5)
# env: DE25_TB_OUT (default tb/out/de25); CLOCKS, a run's length; DUMP=N, print the differences of the first N clocks at speed DUMP_SET
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/aquarius_lock
rm -rf "$O" && mkdir -p "$O"; O=$(cd "$O" && pwd)
CLOCKS=${CLOCKS:-16000000}
python3 -I tb/de25/aquarius_lock.py "$O" "${1:-1}"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
printf '`define MISTER_DE25 1\n' > "$O/on.v"; printf '`undef MISTER_DE25\n' > "$O/off.v"
sed -n '/^module a5_tdp /,/^endmodule/p' de25/rtl/ram_a5.sv > "$O/a5_tdp.sv"
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)"$/-D\1/p' Aquarius_DE25.qsf)
SYS="sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/math.sv"
build() { # NAME, VHDL directory, macros, files
	n=$1; v=$2; d=$3; shift 3; mkdir -p "$O/n_$n"
	AQ_VHD_DIR=$v sh tb/de25/aquarius_vhdl.sh "$O/n_$n" > "$O/$n.log" 2>&1 || { tail -5 "$O/$n.log"; echo "aquarius_lock: FAIL, $n has no netlist"; exit 1; }
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-TIMESCALEMOD \
		$d -I"$O" -I. -Isys --top-module tb --Mdir "$O/$n" "$@" "$O/n_$n/core.v" > "$O/$n.log" 2>&1 ||
		{ grep -m20 '%Error' "$O/$n.log"; echo "aquarius_lock: FAIL, $n does not build"; exit 1; }
}
same() { cmp -s "$O/$1" "$O/$2" && grep -q '^END' "$O/$2"; }
ended() { grep -q '^END' "$O/$1" || { echo "aquarius_lock: FAIL, $1 did not end"; exit 1; }; }
run() { # NAME, setting, [more]: the bench's own lines, in OUT/NAME.SETTING[MORE]
	"$O/$1/Vtb" "+set=$2" "+clocks=$CLOCKS" ${3:+"$3"} 2>&1 | grep -E '^(H|C|END)' > "$O/$1.$2${3:-}" || true
	grep -q '^END' "$O/$1.$2${3:-}" || { echo "aquarius_lock: FAIL, $1 $2 did not end"; exit 1; }
}
dut() { # NAME, VHDL directory, [file to replace, its replacement]
	set -- "$1" "$2" "${3:-none}" "${4:-none}"
	f=""
	for x in Aquarius.sv rtl/tape.v rtl/video.v rtl/pad.v rtl/ym2149.sv de25/rtl/gen_dpram_a5.sv a5_tdp.sv; do
		[ "$x" != "$3" ] || { f="$f $4"; continue; }
		case $x in a5_tdp.sv) f="$f $O/$x" ;; *) f="$f $x" ;; esac
	done
	# shellcheck disable=SC2086
	build "$1" "$2" "$D" tb/de25/aquarius_lock_tb.sv $SYS $f
}
fault() { # NAME, file, sed, [ROM, default de25]: OUT/s_NAME/ has the planted text
	mkdir -p "$O/s_$1"; cp "$O/${4:-de25}"/*.vhd "$O/s_$1"; src=$2; [ -f "$src" ] || src=$O/$2
	sed "$3" "$src" > "$O/s_$1/${2##*/}"
	! cmp -s "$O/s_$1/${2##*/}" "$src" || { echo "aquarius_lock: FAIL, $1 plants nothing"; exit 1; }
	case $2 in *.vhd) dut "$1" "$O/s_$1" ;; *) dut "$1" "$O/s_$1" "$2" "$O/s_$1/${2##*/}" ;; esac
}
# upstream's text: the framework's sys/ files between MISTER_DE25 on and off
AQ_VHD_DEFAULTS=1; export AQ_VHD_DEFAULTS
# shellcheck disable=SC2086
build up "$O/up" -DAQ_UP "$O/on.v" $SYS "$O/off.v" tb/de25/aquarius_lock_tb.sv Aquarius.sv rtl/tape.v rtl/video.v rtl/pad.v rtl/ym2149.sv
unset AQ_VHD_DEFAULTS
dut de25 "$O/de25"
fail=0; seen4=""
if [ -n "${DUMP:-}" ]; then      # look at the first difference: DUMP=clocks
	for n in up de25; do "$O/$n/Vtb" +set="${DUMP_SET:-0}" "+clocks=$DUMP" "+dump=$DUMP" | grep '^D' > "$O/$n.dump"; done
	diff "$O/up.dump" "$O/de25.dump" | grep '^[<>]' | sort -s -t' ' -k3,3V | head -40; wc -l "$O/up.dump"; exit 3
fi
for s in 0 1 2 3; do { run up $s & run de25 $s & wait; }; done
for s in 0 1 2 3; do
	ended "up.$s"; ended "de25.$s"
	if same "up.$s" "de25.$s"; then echo "speed $s: agree on $CLOCKS clocks; $(grep '^C' "$O/de25.$s")"
	else echo "FAIL speed $s differs:"; diff "$O/up.$s" "$O/de25.$s" | head -4; fail=1; fi
	sed 's/ meet=.*//' "$O/de25.$s" > "$O/de25.$s.moved"
	if grep -q ' [a-z_0-9]*=0\b' "$O/de25.$s.moved"; then echo "FAIL speed $s: something never moved"; fail=1; fi
done
# a program that only writes the screen; the wrong word is the right one with every bit turned
dut screen "$O/screen"
fault rdw a5_tdp.sv 's/^\(.*\)end else q_\([ab]\)\[.*<= mem\[address_\([ab]\)\]\(.*\);$/\1end else q_\2 <= mem[address_\3] ^ {8{wren_@\2 \&\& address_a == address_b}};/; s/wren_@a/wren_b/; s/wren_@b/wren_a/' screen
for s in 0 1 2 3; do { run screen $s +tapes=0 & run rdw $s +tapes=0 & wait; }; done
for s in 0 1 2 3; do
	ended "screen.$s+tapes=0"; ended "rdw.$s+tapes=0"
	m=$(grep -o 'meet=[0-9]*' "$O/rdw.$s+tapes=0" | cut -d= -f2); u=$(grep -o 'used=[0-9]*' "$O/rdw.$s+tapes=0" | cut -d= -f2)
	if same "screen.$s+tapes=0" "rdw.$s+tapes=0"; then echo "rdw speed $s: the same, $m writes met the beam, $u on a word the picture uses"
	else echo "rdw speed $s: differs, $m writes met the beam, $u on a word the picture uses"; seen4="$seen4 $s"; fi
	[ "$m" -ge 20 ] || { echo "FAIL rdw speed $s: too few meetings"; fail=1; }
done
case $seen4 in " 3") ;; "") echo "FAIL rdw does not show at x8: the arm tests nothing"; fail=1 ;; *) echo "FAIL rdw shows at a speed below x8"; fail=1 ;; esac
F="pla ram tape pads kbd rom"
if [ "${2:-}" = nofaults ]; then F=""; else
fault pla de25/rtl/Pla1_a5.vhd "s/if CE = '1' then/if CE = '1' or RST = '0' then/"
fault ram de25/rtl/gen_dpram_a5.sv 's/^assign q_b = .*/assign q_b = ram_b;/'
fault tape rtl/tape.v "s/case(state)/case(3'd0)/"
fault pads Aquarius.sv 's/\.IOB_in(pad1)/.IOB_in(pad0)/'
fault kbd de25/rtl/PS2_to_matrix_a5.vhd 's/5 downto 0 => addr(9)/5 downto 0 => addr(8)/'
fault rom de25/main_rom_a5.vhd '100,$s/X"3E"/X"3F"/'
fi
for n in $F; do
	seen=""
	for s in 0 1 2 3; do run $n $s & done; wait
	for s in 0 1 2 3; do ended "$n.$s"; same "up.$s" "$n.$s" || seen="$seen $s"; done
	if [ -n "$seen" ]; then echo "fault $n: seen at speed$seen"; else echo "FAIL fault $n: not seen"; fail=1; fi
done
[ $fail = 0 ] && echo "aquarius_lock: PASS (seed ${1:-1}, faults: ${F:-not run})" || { echo "aquarius_lock: FAIL"; exit 1; }

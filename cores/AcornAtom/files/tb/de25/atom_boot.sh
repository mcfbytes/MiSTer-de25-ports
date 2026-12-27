#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine with its real ROMs, twice, in upstream's Verilator harness: `up` is upstream's text, `a5` the DE25's (the
# VHDL copies, MISTER_DE25, a5_* RAMs, sd_card.sv). Both must give upstream's golden picture and one trace of every CPU cycle.
# usage: tb/de25/atom_boot.sh build up|a5 | run up|a5 SCENARIO | both SCENARIO | compare SCENARIO... | fault | tree up|a5|fault    needs GHDL, Verilator 5, SDL2
# env:   DE25_TB_OUT (default tb/out/de25), ATOM_SD_CARD (sd_card.sv with framework fix C21; default the tree's)
#        ATOM_UP (a directory with upstream's rtl/; default the tree's, held to upstream's by atom_de10_same.py)
set -euo pipefail
cd "$(dirname "$0")/../.."
R=$PWD; mkdir -p "${DE25_TB_OUT:-tb/out/de25}"; O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/atom_boot; mkdir -p "$O"
# frame, then upstream's options (verilator/run_tests.sh) and ours
scenario() {
	F=; G=; A=()
	case $1 in
	boot)        F=60;  G=boot ;;
	print)       F=140; G=print;       A=(--send-keys '60:PRINT 1+1\n') ;;
	godil_banks) F=400; G=godil_banks; A=(--turbo 4 --send-keys '50:\n' --send-keys '62:?#BDE0=#10\n' --send-keys '175:P."BANK1"\n' --send-keys '275:?#BDE0=#30\n') ;;
	pointer)     F=230; G=godil_pointer; A=(--turbo 4 --send-keys '60:CLEAR4;?#BDEA=0\n') ;;
	border_gfx)  F=430; G=border_gfx;  A=(--border on --turbo 8 --send-keys '50:CLEAR1;F.I=#8000TO#83FFSTEP4;!I=#FF00FF;N.\n') ;;
	border_text) F=60;  G=border_text; A=(--border on) ;;
	vga80)       F=330; G=vga80_util;  A=(--turbo 4 --send-keys '60:?#BFFF=6\n' --send-keys '135:VGA80\n' --send-keys '190:P."HELLO 80"\n') ;;
	sid)         F=400; A=(--turbo 4 --sid on --speaker off --send-keys '50:?#BDD8=15;?#BDC6=240;?#BDC1=40;?#BDC4=17\n') ;;
	bbc)         F=150; A=(--bbc --charset xtra --dark) ;;
	# our own FAT image: the AVR's firmware writes a file, reads it back and lists it
	disk)        F=310; A=(--trace-sd --turbo 4 --vhd "$O/$2.img" --send-keys '60:10 P.5\n' --send-keys '110:SAVE"T1"\n' --send-keys '195:LOAD"T1"\n' --send-keys '280:*CAT\n') ;;
	# tapes of our own (atom_tapes.py): a UEF of three files, gzipped, or as a CSW, loaded at 8x
	tape*)       F=375; A=(--trace-tape --layout us --tape "$O/$1" --send-keys '50:\C' --send-keys '130:LOAD"ONE"\n' --send-keys '215: ' --send-keys '340:RUN\n') ;;
	*) echo "atom_boot.sh: no scenario $1" >&2; exit 2 ;;
	esac
}
tree() {	# $1's sources in a directory of their own
	local w=$O/$1; rm -rf "$w"; mkdir -p "$w"
	cp -r verilator "$w/verilator"; ln -s "$R/roms" "$w/roms"; ln -s "$R/tools" "$w/tools"; ln -s "$R/de25" "$w/de25"; ln -s "$R/tb" "$w/tb"
	ln -s "${ATOM_UP:-$R}/rtl" "$w/rtl"; cp files.qip "$w/files.qip"
	mkdir "$w/sys"; cp "${ATOM_SD_CARD:-sys/sd_card.sv}" "$w/sys/sd_card.sv"
	# GHDL's netlist returns the old byte where a VHDL shared variable (VideoRam.vhd, PointerRam*.vhd), and the DE10, return the new
	local k=3; [ "$1" = up ] || k=2
	sed -i 's#^mv "$OUT.tmp" "$OUT"#perl -pi -e "\\$k += s/<= ram\\\\[addra\\\\];/<= wea ? dina : ram[addra];/; END { die unless \\$k == '$k' }" "$OUT.tmp"\n&#' "$w/verilator/tools/ghdl_synth.sh"
	grep -q 'wea ? dina' "$w/verilator/tools/ghdl_synth.sh"
	# GHDL 7 writes the AVR's two open `inout` ports as constants, which Verilator refuses
	sed -i 's#^mv "$OUT.tmp" "$OUT"#perl -pi -e "s/\\.(port[cf])\\(8.bX\\)/.\\$1()/" "$OUT.tmp"\n&#' "$w/verilator/tools/ghdl_synth.sh"
	grep -q 'port\[cf\]' "$w/verilator/tools/ghdl_synth.sh"
	if [ "$1" != up ]; then
		rm "$w/rtl"; ln -s "$R/rtl" "$w/rtl"
		for f in rtl/AVR8/uC/AVR8 rtl/MC6847/mc6847 rtl/AtomFpga_Core rtl/MC6847/VideoRam; do
			sed -i "s#$f\.vhd#de25/rtl/${f##*/}_a5.vhd#" "$w/files.qip"; grep -q "de25/rtl/${f##*/}_a5.vhd" "$w/files.qip"
		done
		sed -i 's#^V_SRC = .*#V_SRC = ../tb/de25/atom_models.sv ../de25/rtl/ram_a5.sv \\#; s#^V_DEFINE = #V_DEFINE = +define+MISTER_DE25 +define+ATOM_RAM_TB #' "$w/verilator/Makefile"
		if [ "$1" = fault ]; then	# the AVR's program counter loses a bit: no firmware, no disk
			sed 's/^pm_adr   <= core_pc;/pm_adr   <= core_pc(15 downto 1) \& '"'0'"';/' de25/rtl/AVR8_a5.vhd > "$w/AVR8_f.vhd"
			! cmp -s de25/rtl/AVR8_a5.vhd "$w/AVR8_f.vhd"
			sed -i "s#de25/rtl/AVR8_a5.vhd#AVR8_f.vhd#" "$w/files.qip"; grep -q AVR8_f "$w/files.qip"
		fi
		grep -q 'define+MISTER_DE25' "$w/verilator/Makefile"; grep -q atom_models "$w/verilator/Makefile"
	fi
}
build() {
	local w=$O/$1; tree "$1"
	make -j2 -C "$w/verilator" > "$w/build.log" 2>&1 || { tail -30 "$w/build.log"; echo "FAILED: atom_boot build $1"; exit 1; }
	[ "$1" = up ] || grep -q a5_spram_sz "$w/verilator/gen/atomcore.v"
	echo "PASSED: atom_boot build $1"
}
run() {
	scenario "$2" "$1"
	case $2 in disk) rm -f "$O/$1.img"; mkfs.fat -C -F 16 -s 1 -n ATOM -i 12345678 --invariant "$O/$1.img" 4096 > /dev/null ;;
	tape*) [ -f "$O/$2" ] && [ "$O/$2" -nt tb/de25/atom_tapes.py ] || python3 -B -I tb/de25/atom_tapes.py "$O" ;; esac
	local l=$O/$2.$1; rm -f "$l".*
	(cd "$O/$1/verilator"; timeout "${ATOM_LIMIT:-570}" ./obj_dir/Vtop --headless --trace-cpu --trace-audio --trace-key --key-hold 55 "${A[@]}" --screenshot "$F" --screenshot-name "$l.png" \
		--stop-at-frame $((F + 1)) | tee >(grep '^\[cpu\]' | md5sum > "$l.cpu") >(grep -c '^\[cpu\]' > "$l.n") | grep -v '^\[cpu\]' > "$l.log")
	while [ ! -s "$l.cpu" ] || [ ! -s "$l.n" ]; do sleep 0.2; done
	[ -f "$l.png" ] || { tail -5 "$l.log"; echo "FAILED: atom_boot $2 $1, no picture"; exit 1; }
	[ -z "$G" ] || python3 -B verilator/tools/pngdiff.py "verilator/tests/golden/$G.png" "$l.png" || { echo "FAILED: atom_boot $2 $1, not the golden picture"; exit 1; }
	echo "ran atom_boot $2 $1: $(cat "$l.n") CPU cycles, $(grep -c '^\[audio\]' "$l.log" || :) frames with sound, $(grep -c '^\[sd\]' "$l.log" || :) SD selects${G:+, the golden picture}"
}
both() {	# the two arms side by side: 1.2 s a frame
	local a b=0
	(run up "$1") & a=$!
	(run a5 "$1") || b=1
	wait $a || b=1
	[ $b = 0 ] && compare "$1" || exit 1
}
fault() {	# the comparison must see a broken AVR; after `both boot`
	build fault
	if (run fault boot) || cmp -s "$O/boot.up.cpu" "$O/boot.fault.cpu"; then echo "FAILED: atom_boot, the fault was not seen"; exit 1; fi
	echo "PASSED: atom_boot, the planted fault was seen"
}
plain() { sed 's#/[^ ]*/##g; s/\.\(up\|a5\)\.png/.png/; s/\b\(up\|a5\)\.img/.img/' "$1"; }
compare() {
	local bad=0 s u v
	for s in "$@"; do
		u=$O/$s.up; v=$O/$s.a5
		if [ "$(cat "$u.n")" -gt 500000 ] && cmp -s "$u.cpu" "$v.cpu" && cmp -s "$u.png" "$v.png" && [ "$(plain "$u.log")" = "$(plain "$v.log")" ]; then
			echo "ok   $s: $(cat "$u.n") CPU cycles, sound and picture the same"
		else echo "FAIL $s: the DE25's text differs"; bad=1; fi
	done
	[ $bad = 0 ] && echo "PASSED: atom_boot, $# scenarios" || { echo "FAILED: atom_boot"; exit 1; }
}
"$@"

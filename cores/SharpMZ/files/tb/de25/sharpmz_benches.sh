#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The benches of the port's own RTL: ram (sharpmz_ram_a5.sv beside upstream's model, the contents from the .mif files),
# fdc (rtl/wd1793.sv; its control is upstream's text and must fail), tape (tape_ddr_a5.sv at 35 and 100 clocks; its
# control is upstream's file, which must wait too often), rst (mctrl_a5.vhd beside rtl/mctrl.vhd), qd (upstream's own bench
# verilator/tests/qd_tape of rtl/mz_qdisk.sv, on the DE25 text with this port's RAMs and a random program as the tape).
# usage: tb/de25/sharpmz_benches.sh [ram|fdc|tape|rst|qd ...]   env: DE25_TB_OUT; iverilog, ghdl, verilator and python3 on PATH
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/sharpmz.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
sed "s#HEXDIR#$out#" tb/de25/sharpmz_benches.sv > "$out/tb.sv"
RAMS="de25/rtl/ram_a5.sv de25/rtl/sharpmz_ram_a5.sv"
# the other benches' modules are in tb.sv too, so every run gets all the files; -s picks the bench
iv() { # NAME TOP FLAGS FILES
	n=$1; top=$2; flags=$3; shift 3
	# shellcheck disable=SC2086
	{ iverilog -g2012 $flags -s "$top" -o "$out/$n.vvp" "$out/tb.sv" verilator/rtl_v/dpram.v $RAMS "$@" && vvp -n "$out/$n.vvp"; } > "$out/$n.log" 2>&1 || :
	grep -v finish "$out/$n.log" | tail -10 | sed "s/^/$n: /"
	grep -q '^PASS' "$out/$n.log"
}
D25="rtl/wd1793.sv de25/rtl/wd1793_dpram_a5.sv de25/rtl/tape_ddr_a5.sv"
fail=0
for b in ${*:-ram fdc tape rst qd}; do case $b in
ram)
	for m in combined_mainmemory combined_mrom combined_cgrom combined_keymap ascii_conv; do
		python3 -I verilator/mif2hex.py "rtl/software/mif/$m.mif" "$out/$m.hex"
	done
	iv ram sharpmz_ram_tb -DMISTER_DE25 $D25 || fail=1
	for x in 'hold_a|s/= was_a \? raw_a : hold_a/= raw_a/' 'write_enable|s/if \(we_a & en_a\)/if (we_a)/' 'contents|s/(combined_)mrom\.hex/\1mainmemory.hex/'; do
		sed -E "${x#*|}" de25/rtl/sharpmz_ram_a5.sv > "$out/f.sv"; cmp -s "$out/f.sv" de25/rtl/sharpmz_ram_a5.sv && { echo "NO FAULT ${x%%|*}"; fail=1; }
		R0=$RAMS; RAMS="de25/rtl/ram_a5.sv $out/f.sv"
		if iv ram-fault sharpmz_ram_tb -DMISTER_DE25 $D25 > /dev/null; then echo "FAIL fault ${x%%|*}: not seen"; fail=1
		elif grep -q '^FAIL sharpmz_ram' "$out/ram-fault.log"; then echo "ok   fault ${x%%|*}: $(grep '^FAIL sharpmz_ram' "$out/ram-fault.log")"
		else echo "FAIL fault ${x%%|*}: another reason"; fail=1; fi
		RAMS=$R0
	done ;;
fdc)
	iv fdc sharpmz_fdc_tb -DMISTER_DE25 $D25 || fail=1
	if iv fdc-control sharpmz_fdc_tb "" rtl/wd1793.sv de25/rtl/tape_ddr_a5.sv; then echo "FAIL control: upstream's requests passed"; fail=1
	else grep -q '^FAIL sharpmz_fdc: [0-9]* bad' "$out/fdc-control.log" || { echo "FAIL control: it failed for another reason"; fail=1; }; fi ;;
tape)
	for l in 35 100; do iv tape$l sharpmz_tape_tb "-DMISTER_DE25 -Psharpmz_tape_tb.LAT=$l" $D25 || fail=1; done
	if iv tape-control sharpmz_tape_tb -DMISTER_DE25 rtl/wd1793.sv de25/rtl/wd1793_dpram_a5.sv rtl/tape_ddr.sv; then echo "FAIL control: upstream's buffer passed"; fail=1
	else grep -q '^FAIL sharpmz_tape' "$out/tape-control.log" || { echo "FAIL control: it failed for another reason"; fail=1; }; fi
	# a line kept although a write came while it was read: the bench must see a wrong byte
	sed -E 's/<= ~\(wa_pend \| wb_pend \| a_take \| b_take\);/<= 1;/' de25/rtl/tape_ddr_a5.sv > "$out/tf.sv"
	cmp -s "$out/tf.sv" de25/rtl/tape_ddr_a5.sv && { echo "NO FAULT stale line"; fail=1; }
	iv tape-fault sharpmz_tape_tb -DMISTER_DE25 rtl/wd1793.sv de25/rtl/wd1793_dpram_a5.sv "$out/tf.sv" > /dev/null || :
	w=$(sed -n 's/^FAIL sharpmz_tape: latency [0-9]*, \([0-9]*\) wrong.*/\1/p' "$out/tape-fault.log")
	if [ "${w:-0}" -gt 0 ]; then echo "ok   fault stale line: $w wrong"; else echo "FAIL fault stale line: not seen"; fail=1; fi ;;
rst)
	G="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$out -P$out"
	# shellcheck disable=SC2086
	{ ghdl -a $G --work=pkgs rtl/config_pkg.vhd rtl/clkgen_pkg.vhd rtl/mctrl_pkg.vhd && ghdl -a $G --work=up rtl/mctrl.vhd &&
		ghdl -a $G --work=a5 de25/rtl/mctrl_a5.vhd && ghdl -a $G tb/de25/sharpmz_rst_tb.vhd &&
		(cd "$out" && ghdl -e $G sharpmz_rst_tb && ghdl -r $G sharpmz_rst_tb); } > "$out/rst.log" 2>&1 || :
	tail -5 "$out/rst.log"
	grep -q 'PASS sharpmz_rst' "$out/rst.log" || fail=1 ;;
qd)
	mkdir -p "$out/verilator/tests"; cp -r verilator/tests/qd_tape "$out/verilator/tests/"; cp -r rtl tools de25 "$out"
	python3 -I tb/de25/sharpmz_prog.py 7 "$out/qd.mif" "$out/qd.mzf" "$out/qd.dsk"
	R=$out/verilator/tests/qd_tape/run.sh
	sed -i 's#\.\./\.\./\.\./rtl/wd1793_mem\.v#+define+MISTER_DE25=1 ../../../de25/rtl/ram_a5.sv ../../../de25/rtl/sharpmz_ram_a5.sv#' "$R"
	grep -q 'MISTER_DE25=1' "$R" || { echo "FAIL qd: run.sh is not as expected"; fail=1; }
	bash "$R" "$out/qd.mzf" > "$out/qd.log" 2>&1 || :
	tail -4 "$out/qd.log" | cut -c1-200
	grep -q '^PASS qd.mzf' "$out/qd.log" || fail=1 ;;
*) echo "sharpmz_benches.sh: no bench $b"; exit 2 ;;
esac; done
[ $fail = 0 ] && echo "PASSED: sharpmz_benches" || { echo "FAILED: sharpmz_benches"; exit 1; }

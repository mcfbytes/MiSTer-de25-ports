#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core (Amstrad.sv as the DE25 build reads it, the VHDL as GHDL's netlists) runs a small Z80 program of our own
# from the emulated SDRAM (tb/de25/cpc_machine_tb.sv): it is loaded as the main ROM is, then tests RAM, LDIR, the 6128's
# banks, the upper ROM, the CRTC and interrupts. The Z80's real strobes must all rise in the controller's slot 0. Run with
# the original and the fast CPU timing. Planted faults of the phase must each fail.
# usage: tb/de25/cpc_machine.sh   env: DE25_TB_OUT; needs verilator >= 5 and GHDL
set -eu
cd "$(dirname "$0")/../.."
sh tb/de25/cpc_elab.sh prep > /dev/null || { echo "FAILED: cpc_machine, no netlists"; exit 1; }
E=${DE25_TB_OUT:-tb/out/de25}/cpc_elab; E=$(cd "$E" && pwd)
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/cpc_machine.XXXXXX"); O=$(cd "$O" && pwd); trap 'rm -rf "$O"' EXIT
python3 -B -I tb/de25/cpc_machine.py "$O"
FILES=$(grep -v 'de25/de25_top\.sv\|sys/hps_io\.sv' "$E/files" | grep -v '^sys/' | grep -v '^Amstrad\.sv$\|^rtl/sdram\.v$\|/ga40010\.sv$'
	ls sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/ltc2308.sv)
one() { # DIRECTORY: Amstrad.sv, sdram.v and ga40010.sv come from there
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing -j 2 -O3 +1364-2005ext+v05 -Wno-fatal -Wno-lint -Wno-style --top-module cpc_machine_tb -Mdir "$1/obj" $(cat "$E/defs") \
		-I"$E" -I. -Isys tb/de25/cpc_machine_tb.sv "$O/hps_io.sv" $FILES "$1/Amstrad.sv" "$1/sdram.v" "$1/ga40010.sv" \
		"$E/wrap.sv" "$E/T80pa.v05" "$E/tzxplayer.v05" "$E/CPC_Dandanator.v05" "$E/z80ctc_top.v05" > "$1/log" 2>&1 || return 1
	r=0; for f in 0 1; do "$1/obj/Vcpc_machine_tb" +rom="$O/rom.hex" +fast=$f > "$1/run$f" 2>&1 || :; grep -q '^PASS' "$1/run$f" || r=1; done
	return $r
}
fail=0; n=0
fresh() { mkdir -p "$1"; cp Amstrad.sv rtl/sdram.v "$E/ga40010.sv" "$1"; }
fresh "$O/ok"; one "$O/ok" || { fail=1; grep '^%Error' "$O/ok/log" | head; }
grep -h '^PASS\|^FAIL\|^BENCH' "$O"/ok/run* | head -20
while IFS='|' read -r name file expr; do
	n=$((n + 1)); d=$O/f$n; fresh "$d"; sed -i "$expr" "$d/$file"
	case $file in Amstrad.sv) o=Amstrad.sv;; sdram.v) o=rtl/sdram.v;; *) o=$E/ga40010.sv;; esac
	if cmp -s "$o" "$d/$file"; then echo "FAIL fault $name: the edit matched nothing"; fail=1
	elif one "$d"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -qs '^FAIL' "$d/run0"; then echo "ok   fault $name: $(grep -h -m1 '^BENCH\|^FAIL' "$d/run0")"
	else echo "FAIL fault $name: did not run"; tail -3 "$d/log"; fail=1; fi
	rm -rf "$d"
done <<'F'
divider_out_of_phase|Amstrad.sv|s/^reg \[2:0\] div = 0;/reg [2:0] div = 4;/
sequencer_out_of_phase|ga40010.sv|s/reg \[7:0\] S = 8'd0;/reg [7:0] S = 8'd1;/
request_registered|Amstrad.sv|s/^\t\.oe  (reset/\t.oe  (reset | ~oe_q/;s/^sdram sdram$/reg oe_q = 0; always @(posedge clk_sys) oe_q <= mem_rd;\n&/
F
[ $fail = 0 ] && echo "PASSED: cpc_machine, $n planted faults caught" || { echo "FAILED: cpc_machine"; exit 1; }

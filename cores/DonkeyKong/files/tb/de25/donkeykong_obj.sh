#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The sprite generator with clock enables beside upstream's with made clocks (donkeykong_obj_tb.sv), then planted faults.
# The sample player (donkeykong_wav_tb.sv) is run beside upstream's too.
# usage: tb/de25/donkeykong_obj.sh   (Verilator 5, git)   env: DE25_TB_OUT, BASE (default master)
set -eu
cd "$(dirname "$0")/../.."
BASE=${BASE:-master}
O=${DE25_TB_OUT:-tb/out}/donkeykong_obj; mkdir -p "$O"; O=$(cd "$O" && pwd)
# the reference: upstream's module under another name, its RAM data (QD), W_HD and the fed-back W_5F2_Q[0] after the edge
git show "$BASE:rtl/dkong_obj.v" | tr -d '\r' | sed -e 's/^module dkong_obj(/module dkong_obj_ref(/' \
	-e 's/W_HD <= W_RAM_7M_DOBn\[8:1\];/W_HD <= #`QD W_RAM_7M_DOBn[8:1];/' \
	-e 's/W_FLIP_3 | W_5F2_Q\[0\];/W_FLIP_3 | W_5F2_Q0_LATE;\nwire #`QD W_5F2_Q0_LATE = W_5F2_Q[0];/' > "$O/ref.v"
[ "$(grep -c '`QD' "$O/ref.v")" = 2 ] || { echo "FAIL donkeykong_obj: the reference's delays did not apply"; exit 1; }
build() { # name, the DE25 module's file
	verilator --binary --timing -Wno-fatal --top-module donkeykong_obj_tb -DMISTER_DE25=1 -DQD=3 --Mdir "$O/$1" -o sim \
		tb/de25/donkeykong_obj_tb.sv "$O/ref.v" "$2" rtl/dkong_hv_count.v rtl/dkong_logic.v rtl/dkong_bram.v \
		tb/de25/donkeykong_dpram_model.sv > "$O/$1.build" 2>&1 || { grep -m5 '%Error' "$O/$1.build"; echo "FAIL donkeykong_obj: $1 does not build"; exit 1; }
}
# the walk and jump sample player, whose = and <= are now all <=
git show "$BASE:rtl/dkong_wav_sound.sv" | tr -d '\r' | sed 's/^module dkong_wav_sound #/module dkong_wav_sound_ref #/' > "$O/wav_ref.sv"
verilator --binary --timing -Wno-fatal --top-module donkeykong_wav_tb -DMISTER_DE25=1 --Mdir "$O/wav" -o sim tb/de25/donkeykong_wav_tb.sv \
	"$O/wav_ref.sv" rtl/dkong_wav_sound.sv > "$O/wav.build" 2>&1 || { grep -m5 '%Error' "$O/wav.build"; echo "FAIL donkeykong_obj: the sample player does not build"; exit 1; }
"$O/wav/sim" > "$O/wav.log"; grep -v '^-' "$O/wav.log"; grep -q '^PASS donkeykong_wav' "$O/wav.log" || exit 1
build main rtl/dkong_obj.v
"$O/main/sim" > "$O/main.log"; cat "$O/main.log" | grep -v '^-'
grep -q '^PASS donkeykong_obj' "$O/main.log" || exit 1
fail=0; n=0
while IFS='~' read -r name sedx; do
	sed "$sedx" rtl/dkong_obj.v > "$O/fault.v"
	if cmp -s "$O/fault.v" rtl/dkong_obj.v; then echo "FAIL fault $name: not applied"; fail=1; continue; fi
	build fault "$O/fault.v"; "$O/fault/sim" +frames=2 > "$O/fault.log"
	if grep -q '^FAIL donkeykong_obj' "$O/fault.log"; then echo "ok   fault $name: seen"; n=$((n + 1)); else echo "FAIL fault $name: not seen"; fail=1; fi
done <<'EOF2'
w4l_late~s/else if (!CLK_4L \&\& CLK_4L_D) W_4L_Q/else if (CLK_4L \&\& !CLK_4L_D) W_4L_Q/
w5l_every~s/else if (CLK_12M \&\& W_4L_Q \&\& W_6L)/else if (W_4L_Q \&\& W_6L)/
w8h_tap~s/!W_5F2_Q\[0\] \&\& W_5F2_QB\[0\]) W_8H_Q/!W_5F2_Q[1] \&\& W_5F2_QB[1]) W_8H_Q/
w3e_fall~s/if (!CLK_3E \&\& CLK_3E_D) begin/if (CLK_3E \&\& !CLK_3E_D) begin/
EOF2
[ $fail = 0 ] && echo "PASSED: donkeykong_obj, $n planted faults seen" || { echo "FAILED: donkeykong_obj"; exit 1; }

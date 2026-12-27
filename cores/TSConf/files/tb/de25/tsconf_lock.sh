#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core clock for clock, this board's text against upstream's (tb/de25/tsconf_lock_tb.sv): programs of our own take the
# places of the BIOS and of General Sound's ROM (tsconf_lock.py) and use RAM at every CPU speed, the cache, every video mode, tiles,
# sprites, DMA, all sound chips, the clock and CMOS, ZiFi, the TR-DOS page and an SD card. The bus, picture, sound, General
# Sound and the card must be the same in every period of fclk, and the programs' own tests must pass.
# Shared by both builds, so not compared: the T80 (its VHDL is upstream's) and sys/. Not upstream's: the clock gate, altsyncram and
# scfifo, which are models here, and the edits listed in tsconf_lock.py.
# usage: tb/de25/tsconf_lock.sh [MS [SEED]]
#        tb/de25/tsconf_lock.sh F [MS [SEED]]   planted faults in this board's text, each must be seen. FAULTS=NAME runs one
#        tb/de25/tsconf_lock.sh nopulse [MS [SEED]]   the start without Main's status[0] pulse, its 1.6 s hold cut to 0.8 ms
# env: TRACE=N prints the main Z80's first N OUTs of this board's build; DE25_TB_OUT, DE25_TB_BASEDIR (a directory with upstream's TSConf.sv and rtl/; else git archive a625a30). Needs verilator 5, GHDL
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/tsconf_lock.XXXXXX"); O=$(cd "$O" && pwd); trap 'rm -rf "$O"' EXIT
MODE=; case ${1:-} in F|nopulse) MODE=$1; shift;; esac
MS=${1:-100}; SEED=${2:-1}
UP=${DE25_TB_BASEDIR:-$O/base}
[ -n "${DE25_TB_BASEDIR:-}" ] || { mkdir -p "$UP"; git archive a625a30 TSConf.sv rtl | tar -x -C "$UP"; }
sh tb/de25/tsconf_vhdl.sh "$O"
python3 -B -I tb/de25/tsconf_lock.py "$O" "$UP"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
ln -s "$PWD/de25" "$O/de25"
build() { # NAME CMOS-ARRAY FILE-LIST [-DMISTER_DE25=1]
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing --no-assert -j 2 -O3 -CFLAGS -O2 -Wno-fatal -Wno-lint -Wno-style --top-module tsconf_lock_tb -Mdir "$O/b_$1" \
		-DCMOSMEM="$2" ${4:-} -I"$O" -I. -Irtl -Isys -Irtl/sound/jt12 -Irtl/sound/opl3 tb/de25/tsconf_lock_tb.sv "$O/hps_io.sv" $(cat "$3") "$O/core.v" > "$O/$1.log" 2>&1 \
		|| { grep -A4 '^%Error' "$O/$1.log" | head -60; echo "FAILED: tsconf_lock, $1 did not build"; return 1; }
}
run() { # NAME [PLUSARGS]
	rn=$1; shift; (cd "$O" && "./b_$rn/Vtsconf_lock_tb" +ms="$MS" +seed="$SEED" +gerr="$(cat gerr)" "$@") > "$O/$rn.run" 2>&1 || :; grep '^LOCK\|^CMOS' "$O/$rn.run" > "$O/$rn.lock" || :
}
fault() { # NAME FILE SED: this board's list with one file changed
	mkdir -p "$O/p_$1"; fs=$2; [ "$2" != TSConf.sv ] || fs=$O/ed/TSConf.sv
	fd=$O/p_$1/$(basename "$2"); sed "$3" "$fs" > "$fd"
	if cmp -s "$fs" "$fd"; then echo "FAIL fault $1: the edit matched nothing"; return 1; fi
	awk -v a="$fs" -v b="$fd" '$0 == a {print b; n++; next} {print} END {exit n != 1}' "$O/de25.f" > "$O/$1.f" || { echo "FAIL fault $1: $fs is not in the list"; return 1; }
	build "$1" g_two.mem "$O/$1.f" -DMISTER_DE25=1
}
show() { grep -h '^COUNT\|^FAIL\|^CMOS\|^PASS' "$O/$1.run" | sed "s/^/$1: /"; }
UPM=altsyncram_component.mem; D=-DMISTER_DE25=1
if [ "$MODE" = nopulse ]; then
	fail=0; H='s/nvram_hold_cnt\[27\]/nvram_hold_cnt[16]/g'
	build up $UPM "$O/up.f"; build de25 g_two.mem "$O/de25.f" $D
	fault hold TSConf.sv "$H"; fault no_load TSConf.sv "$H; s/ || nvram_hold_end;/;/"
	run de25; run hold +nopulse=1; run no_load +nopulse=1; run up +nopulse=1
	for x in de25 hold no_load up; do show $x; done
	grep -q '^PASS' "$O/hold.run" || { echo "FAIL the machine does not run without the pulse"; fail=1; }
	[ "$(grep ^CMOS "$O/de25.run")" = "$(grep ^CMOS "$O/hold.run")" ] || { echo "FAIL other NVRAM settings without the pulse"; fail=1; }
	[ "$(grep ^CMOS "$O/de25.run")" != "$(grep ^CMOS "$O/no_load.run")" ] || { echo "FAIL fault no_load: not seen"; fail=1; }
	grep -q '^FAIL the machine does not start' "$O/up.run" || { echo "FAIL upstream's text was to wait for ever"; fail=1; }
	[ $fail = 0 ] && echo "PASSED: tsconf_lock nopulse, $MS ms, 1 planted fault seen" || { echo "FAILED: tsconf_lock nopulse"; exit 1; }
	exit 0
fi
build up $UPM "$O/up.f" & a=$!
build de25 g_two.mem "$O/de25.f" $D & b=$!
wait $a; wait $b
run up & a=$!; run de25 +trace="${TRACE:-0}" & b=$!; wait $a; wait $b
[ -z "${TRACE:-}" ] || grep '^OUT' "$O/de25.run" | awk '{printf "%s=%s ", $2, $3} END {print ""}'
fail=0; k=$(wc -l < "$O/de25.lock")
for x in up de25; do show $x; grep -q '^PASS' "$O/$x.run" || { fail=1; tail -3 "$O/$x.run"; }; done
if [ "$k" -gt "$MS" ] && cmp -s "$O/up.lock" "$O/de25.lock"; then echo "ok   $MS ms, seed $SEED: $k lines of sums the same"
else fail=1; echo "FAIL $k sums; the first that differ:"; diff "$O/up.lock" "$O/de25.lock" | head -6; fi
n=0
if [ -n "$MODE" ]; then
	while IFS='|' read -r name file expr; do
		case $name in ${FAULTS:-*}) ;; *) continue;; esac
		n=$((n + 1))
		(	fault "$name" "$file" "$expr" < /dev/null || exit 0
			run "$name" < /dev/null
			if [ "$(wc -l < "$O/$name.lock")" -lt 2 ]; then echo "FAIL fault $name: did not run"
			elif cmp -s "$O/up.lock" "$O/$name.lock"; then echo "FAIL fault $name: not seen"
			else echo "ok   fault $name: $(diff "$O/up.lock" "$O/$name.lock" | grep '^[<>]' | sort -k3,3n -k1,1 -s | head -2 | awk 'NR==1{split($0,a)} NR==2{s="line " $3 " differs in"; split("bus picture sound GS-card output",w); if ($2 == "CMOS") s = "CMOS contents"; else for(i=4;i<=8;i++) if($i!=a[i]) s=s " " w[i-3]; print s}') $(grep -h -m1 '^FAIL' "$O/$name.run" || :)"
			fi ) > "$O/$name.res" 2>&1 &
		[ $((n % 3)) != 0 ] || wait
	done <<'EOF'
enable_a_clock_early|TSConf.sv|s/ce_28m   <= ce_28m_p/ce_28m   <= t28 ^ t28_d/
port_2_write_data|rtl/dram/sdram.v|s/(state == 31) ? port2_di/(state == 30) ? port2_di/
port_1_word_late|rtl/dram/sdram.v|s/^    data <= SDRAM_DQ;/    data2 <= SDRAM_DQ; data <= data2;/;s/^reg  \[1:0\] dqm1, dqm2;/reg [1:0] dqm1, dqm2; reg [15:0] data2;/
palette_contents|rtl/video/video_out.v|s#de25/rtl/video_cram.hex#de25/rtl/CMOS.hex#
cmos_contents|rtl/periph/mc146818a.v|s#de25/rtl/CMOS.hex#de25/rtl/video_cram.hex#
trdos_page|rtl/z80/zmem.v|s/assign trdos_3dxx_hit = dos/assign trdos_3dxx_hit = 1'b0 \&\& dos/
keyboard_word|rtl/periph/keyboard.v|s/if (fifo_rdreq \&\& !fifo_empty) fifo_q_r/if (step == 2) fifo_q_r/
zifi_clear|rtl/periph/zifi.v|s/\.sclr(rst | fifo_rx_sclr),/.sclr(rst),/
card_buffer|sys/sd_card.sv|s/sd_buf <= sd_buf + 1'd1;/sd_buf <= sd_buf + 2'd2;/
renderer_mask|rtl/video/video_ts_render.v|s/wire \[4:0\] cyc = reset ? 5'b10000 : cyc_r;/wire [4:0] cyc = cyc_r;/
gs_cache_tag|rtl/sound/gs_top.v|s/assign cache_hit = (cache_ah == cache_rd_ah)/assign cache_hit = (cache_ah[4:0] == cache_rd_ah[4:0])/
gs_flag|rtl/sound/gs.v|s/'hB: flag_cmd <= port_09\[5\];//;s/'h5: flag_cmd <= 0;//
cache_output_late|de25/rtl/tsconf_dpram_a5.sv|0,/qb <= mem\[address_b\];/s//qb0 <= mem[address_b]; qb <= qb0;/;s/^\treg \[DATAWIDTH-1:0\] qb;/\treg [DATAWIDTH-1:0] qb, qb0;/
nvram_value|TSConf.sv|s/{5'd0, cfg\[25:23\] + 3'd1}/{5'd0, cfg[25:23]}/
EOF
	wait
	for x in "$O"/*.res; do cat "$x"; ! grep -q FAIL.fault "$x" || fail=1; grep -q '^ok ' "$x" || fail=1; done
fi
[ $fail = 0 ] && echo "PASSED: tsconf_lock, $MS ms, seed $SEED${MODE:+, $n planted faults seen}" || { echo "FAILED: tsconf_lock"; exit 1; }

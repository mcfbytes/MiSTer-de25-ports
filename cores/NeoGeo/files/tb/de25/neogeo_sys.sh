#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole Neo Geo core under Verilator, the DE25 text against upstream's (neogeo_sys_tb.sv): the same made-up
# program, and the same trace of both CPUs' bus cycles, the picture and the sound, clock for clock.
# usage: tb/de25/neogeo_sys.sh build | run SEED PHASE LAT [FRAMES [MVS]] | fault NAME | faults | all
#                                 needs verilator and ghdl on PATH
# env:   DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/neogeo_sys; mkdir -p "$O"; O=$(cd "$O" && pwd)
CORE=$(sed -n 's/^set_global_assignment -name \(SYSTEM\)\{0,1\}VERILOG_FILE //p' de25/files_de25.qip | grep -v '^de25/rtl/pll.sv$\|^sys/')
SHARED="sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/math.sv sys/video_cleaner.sv"
DEFS="-DMISTER_DE25 -DMISTER_LW -DMISTER_LW_PAD -DMISTER_OCRAM -DMISTER_OCRAM_OSD -DMISTER_OCRAM_FIO -DMISTER_OCRAM_FIO_GAP=5 -DMISTER_DE25_VIDEO -DMISTER_DE25_SI5332 -DMISTER_DE25_UP"
V="verilator --binary --timing --no-assert -j 1 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-INITIALDLY -Wno-UNOPTFLAT -Wno-MULTITOP -Wno-PROCASSWIRE --top-module tb -CFLAGS -O2"
T="rtl/cpu/T80/T80_Pack.vhd rtl/cpu/T80/T80_MCode.vhd rtl/cpu/T80/T80_ALU.vhd rtl/cpu/T80/T80_Reg.vhd rtl/cpu/T80/T80.vhd de25/rtl/t80pa_a5.vhd"
BENCH="tb/de25/neogeo_mem_models.sv tb/de25/neogeo_hps_io_stub.sv tb/de25/neogeo_sys_tb.sv"
build() {
	echo '`define BUILD_DATE "000000"' > "$O/build_id.v"
	cp rtl/cpu/FX68K/microrom.mem rtl/cpu/FX68K/nanorom.mem "$O/"
	# Verilator wants the fx68k's nanocode struct packed (blocking and nonblocking assignments to it); nothing else
	sed 's/typedef struct {/typedef struct packed {/' rtl/cpu/FX68K/fx68k.sv > "$O/fx68k_v.sv"
	CORE=$(echo "$CORE" | sed "s#^rtl/cpu/FX68K/fx68k.sv\$#$O/fx68k_v.sv#")
	# shellcheck disable=SC2086
	(cd "$O" && ghdl synth --std=08 -fsynopsys --out=verilog $(for f in $T; do echo "$OLDPWD/$f"; done) -e T80pa) > "$O/t80pa.v" 2> "$O/ghdl.log"
	(cd "$O" && ghdl synth --std=08 -fsynopsys --out=verilog "$OLDPWD/rtl/cd/CEGen.vhd" -e CEGen) > "$O/cegen.v" 2>> "$O/ghdl.log"
	# shellcheck disable=SC2086
	[ "${1:-}" = up ] || $V $DEFS -I"$O" -I. -Isys --Mdir "$O/de25" $BENCH $CORE $SHARED sys/de25/de25_sdram_clk.sv "$O/t80pa.v" "$O/cegen.v" > "$O/build_de25.log" 2>&1
	[ "${1:-}" != de25 ] || return 0
	# upstream's text: its own controllers and buses; its SDRAM_DQ `inout reg` as a register and an enable for Verilator
	sed 's/inout  reg \[15:0\] SDRAM_DQ,/inout [15:0] SDRAM_DQ,/; s/^localparam BURST_LENGTH /reg [15:0] dq_o; reg dq_oe = 0; assign SDRAM_DQ = dq_oe ? dq_o : 16'"'"'hzzzz;\n&/
		s/SDRAM_DQ <= '"'"'Z;/dq_oe <= 0;/; s/SDRAM_DQ  *<= \([a-z_]*\);/begin dq_o <= \1; dq_oe <= 1; end/' rtl/mem/sdram.sv > "$O/sdram_up.sv"
	# the framework's video_mixer.sv: Quartus 17 reads nets out of a generate block, Verilator does not; same logic
	{ echo '`define MISTER_DE25'; cat sys/video_mixer.sv; echo '`undef MISTER_DE25'; } > "$O/video_mixer_up.sv"
	SHUP=$(echo "$SHARED" | sed "s#sys/video_mixer.sv#$O/video_mixer_up.sv#")
	UP=$(for f in $CORE; do case $f in de25/rtl/dpram_a5.sv) echo $f;; de25/*) ;; *) echo $f;; esac; done)
	# shellcheck disable=SC2086
	$V -DNG_UPSTREAM -DMISTER_LW -I"$O" -I. -Isys --Mdir "$O/up" $BENCH $UP "$O/sdram_up.sv" rtl/mem/ddram.sv $SHUP "$O/t80pa.v" "$O/cegen.v" > "$O/build_up.log" 2>&1
}
args() { # SEED MVS; seeds of 220 to 229 play from the CD's PCM RAM, 500 and up load and write a save file; seeds of 200 to 399 are CD systems (neogeo_sys_prog.py)
	X="+mvs=$2"; [ "$1" -lt 200 ] || [ "$1" -ge 400 ] || X="$X +cd=1"
	case $1 in                      # the cartridge's chips: neogeo.sv's cfg word, as Main sends it
		22?) X="$X +pcm=1";;      502) X="$X +save=1 +cfg=40000";;  5??) X="$X +save=1";;     # 502: extra RAM
		401) X="$X +cfg=300000";;   402) X="$X +cfg=400000";;   403) X="$X +cfg=500000";;    # SMA: kof99, garou, garouh
		404) X="$X +cfg=600000";;   405) X="$X +cfg=700000";;                              # mslug3, kof2000
		406) X="$X +cfg=8200000";;  407) X="$X +cfg=4000000 +joy=0a55";;                   # PVC with CMC 2; CMC 1
		408) X="$X +cfg=40000 +joy=0f0f";;  409) X="$X +cfg=1000000";;  410) X="$X +cfg=2000000";;   # extra RAM; PRO-CT0; link MCU
		411) X="$X +cfg=30000000";; 412) X="$X +cfg=40000000";; 413) X="$X +cfg=a0000";;   # ROM wait and P wait 1; P wait 2; MS5P, ADPCM in one
	esac
}
run() { # SEED PHASE LAT FRAMES [MVS]
	args "$1" "${5:-0}"; d="$O/s$1"; mkdir -p "$d"; cp "$O/microrom.mem" "$O/nanorom.mem" "$d/"
	[ -f "$d/v.hex" ] || python3 -I tb/de25/neogeo_sys_prog.py "$d" "$1"
	(cd "$d" && "$O/up/Vtb" +dir=. +tag=up_p$2 +lat=1 +hiccup=0 +phase=$2 +frames=${4:-6} $X
	 "$O/de25/Vtb" +dir=. +tag=de25_p$2 +lat=$3 +phase=$2 +frames=${4:-6} $X) | grep -v '^- '
	if [ "$1" -ge 300 ] && [ "$1" -lt 400 ]; then       # the 68000 waits for DDR in both: the same cycles, not the same clocks
		for t in up de25; do sed -n 's/^M [0-9]*/M/p' "$d/${t}_p$2.trace" > "$d/$t.m"; done
		n=$(($(wc -l < "$d/up.m") * 9 / 10)); head -n $n "$d/up.m" > "$d/up_p$2.trace"; head -n $n "$d/de25.m" > "$d/de25_p$2.trace"
	fi
	if cmp -s "$d/up_p$2.trace" "$d/de25_p$2.trace"; then echo "ok   seed $1 phase $2 DDR $3 clocks: $(wc -l < "$d/up_p$2.trace") trace lines the same"
	else echo "FAIL seed $1 phase $2 DDR $3 clocks: first difference"; diff "$d/up_p$2.trace" "$d/de25_p$2.trace" | head -6; return 1; fi
}
fault() { # NAME FILE SED SEED PHASE: the DE25 text with one fault, which the comparison must notice; after `run` of the same case
	[ -z "${ONLY:-}" ] || [ "$ONLY" = "$1" ] || return 0
	F="$O/fault_$1"; rm -rf "$F"; mkdir -p "$F"; sed "$3" "$2" > "$F/$(basename "$2")"
	cmp -s "$2" "$F/$(basename "$2")" && { echo "FAIL fault $1: the edit matched nothing"; return 1; }
	C=$(echo "$CORE" | sed "s#^rtl/cpu/FX68K/fx68k.sv\$#$O/fx68k_v.sv#; s#^$2\$#$F/$(basename "$2")#")
	# shellcheck disable=SC2086
	$V $DEFS -I"$O" -I. -Isys --Mdir "$F/obj" $BENCH $C $SHARED sys/de25/de25_sdram_clk.sv "$O/t80pa.v" "$O/cegen.v" > "$F/build.log" 2>&1 || { echo "FAIL fault $1: build"; return 1; }
	d="$O/s$4"; args "$4" "$([ "$4" = 501 ] && echo 1 || echo 0)"
	# shellcheck disable=SC2086
	(cd "$d" && "$F/obj/Vtb" +dir=. +tag="$1" +lat=44 +phase="$5" +frames=6 $X) > "$F/run.log"
	n=$(grep -c '^M' "$d/$1.trace" || true)
	if [ "$n" -lt 100 ]; then echo "FAIL fault $1: the run did not work"; return 1
	elif cmp -s "$d/up_p$5.trace" "$d/$1.trace"; then echo "FAIL fault $1: not caught"; return 1
	else echo "ok   fault $1: caught, first at $(cmp "$d/up_p$5.trace" "$d/$1.trace" | sed 's/.*, //') of $(wc -l < "$d/$1.trace")"; fi
}
faults() { g=0
	fault sma_id    rtl/io/neo_sma.sv    "/M68K_DOUT\[7:0\] /s/8'h37/8'h36/" 401 0 || g=1
	fault sma_bank  rtl/io/neo_sma.sv    "s/7: bank <= kof2000_map/7: bank <= garou_map/" 405 4 || g=1
	fault pvc_color rtl/io/neo_pvc.v     "s/6: PORT_DO = pcol;/6: PORT_DO = pcol ^ 1;/" 406 5 || g=1
	fault xram_sync neogeo.sv            "s/^\(\t({8{DRV_SYNC}} .*\)1'b1/\11'b0/" 408 1 || g=1
	fault save_lba  neogeo.sv            "s/{bk_lba\[3:0\], sd_buff_addr}/{bk_lba[3:1], 1'b0, sd_buff_addr}/" 501 0 || g=1
	fault cd_fixd   neogeo.sv            "s/CD_USE_FIX ? 8'd0 : S2H1/S2H1/" 212 5 || g=1
	fault m1_late   de25/rtl/m1_rom.sv   "s/& ~new_2 & nMREQ & t1 & ~nSDROM/\& ~new_2 \& 1'b0/" 101 0 || g=1
	return $g
}
case ${1:-all} in
	faults) build; for x in "401 0" "405 4" "406 5" "408 1" "101 0" "212 5"; do run ${x% *} ${x#* } 44; done; run 501 0 44 6 1; faults ;;
	fault) ONLY=$2; CORE=$(echo "$CORE" | sed "s#^rtl/cpu/FX68K/fx68k.sv\$#$O/fx68k_v.sv#"); faults ;;     # one, after `build` and its `run`
	build) build "${2:-}" ;;
	run) run "$2" "$3" "$4" "${5:-6}" "${6:-0}" ;;
	all) build; f=0
		# DDR at 17, 44 (what the board measured) and 110 clocks of 96 MHz; past about 120 a key-on's first byte is late and
		# stops the YM2610, on any board. Seeds without ADPCM go to 326.
		# each reset can leave the Z80's clock at one of six phases to the 68000's and the LSPC's
		for x in "1 0 44" "2 1 44" "3 2 110" "4 3 44" "5 4 110" "6 5 17" "101 0 44" "102 1 44" "103 4 326" "104 3 44" "7 2 44 6 1" "201 0 44" "202 3 44" "212 5 60" "213 0 44" "220 0 44" "221 3 60" "301 0 44" \
			"401 0 44" "402 1 44" "403 2 44" "404 3 44" "405 4 44" "406 5 44" "407 0 44" "408 1 44" "409 2 44" "410 3 44" "411 4 44" "412 5 44" "413 0 44" "501 0 44 6 1" "502 0 44"; do
			# shellcheck disable=SC2086
			set -- $x; run "$1" "$2" "$3" "${4:-6}" "${5:-0}" || f=1
		done
		faults || f=1
		[ $f = 0 ] && echo "PASSED: neogeo_sys" || { echo "FAILED: neogeo_sys"; exit 1; } ;;
esac

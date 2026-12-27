#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The keyboard controller on clk_32 with two enables against the DE10-Nano's text on clk_2, clk_2 by clk_2: the CPU's
# bus, its ports, the serial line, mouse and joysticks (st_ikbd_tb.sv). Then planted faults. Needs iverilog 12.
#   rom      Atari's own program (rtl/ikbd/rom/ikbd.hex): self-test, commands, keys, mouse, joysticks
#   random   SEEDS runs at once, each N programs of random bytes: every opcode, illegal ones and resets included
# usage: sh tb/de25/st_ikbd.sh [rom|random [N [SEEDS]]]   (default rom; N 400, SEEDS 8)   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
M=${1:-rom}; N=${2:-400}; S=${3:-8}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"; O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/st_ikbd_$M; rm -rf "$O"; mkdir -p "$O"
# HD63701.v's DE10-Nano text has a bare carriage return in a comment, which Icarus takes for the end of the line
mkdir "$O/code"; for f in rtl/ikbd/hd63701/*; do tr '\r' ' ' < "$f" > "$O/code/$(basename "$f")"; done
D=$O/code
F="rtl/ikbd/ikbd.sv rtl/ikbd/ps2.sv rtl/ikbd/rom/MCU_BIROM.v $D/HD63701.v $D/HD63701_ALU.v $D/HD63701_CORE.v
$D/HD63701_EXEC.v $D/HD63701_MCROM.v $D/HD63701_SEQ.v"
build() { # name, options
	n=$1; shift
	# shellcheck disable=SC2086
	iverilog -g2012 "$@" -I $D -s tb -o "$O/$n.vvp" tb/de25/st_ikbd_tb.sv $F
}
# the ROM's name is relative to the working directory: each seed has a directory with its own
run() { # seed
	W=$O/seed$1; mkdir -p "$W/rtl/ikbd/rom"
	if [ "$M" = random ]; then A="+RANDOM=$N +SEED=$1"
		python3 -I -c "import random; r=random.Random($1); print('\n'.join('%02x'%r.randrange(256) for _ in range(4096)))" > "$W/rtl/ikbd/rom/ikbd.hex"
	else A=+SEED=$1; cp rtl/ikbd/rom/ikbd.hex "$W/rtl/ikbd/rom/"; fi
	for v in "$O"/*.vvp; do n=$(basename "$v" .vvp)
		case $n in f_*) B="$A +STOP=600000";; *) B=$A;; esac
		# shellcheck disable=SC2086
		(cd "$W" && vvp -n "$v" +OUT="$n.txt" $B > "$n.log")
	done
}
build de10
build de25 -DMISTER_DE25
plant() { # name, file, sed expression
	sed "$3" "$D/$2" > "$O/$1.v"
	! cmp -s "$O/$1.v" "$D/$2" || { echo "st_ikbd: FAIL, fault $1 was not planted"; exit 1; }
	F0=$F; F=$(echo "$F" | sed "s#$D/$2#$O/$1.v#"); build "f_$1" -DMISTER_DE25; F=$F0
}
plant ce HD63701_CORE.v 's/^always @( posedge CLKx2 ) if (en_r) CE/always @( posedge CLKx2 ) if (en_f) CE/'
if [ "$M" = random ]; then K="ce timer exec"
	plant timer HD63701.v   '/^module HD63701_Timer/,/^endmodule/s/^	else if (mcu_en) begin/	else if (mcu_en | mcu_en_f) begin/'
	plant exec  HD63701_CORE.v 's/^\(HD63701_EXEC EXEC(.CLK(CLKx2),.en_p(\)en_f & CE/\1en_f \& ~CE/'
else K="ce sci"
	plant sci HD63701.v     '/^module HD63701_SCI/,/^endmodule/s/== 12.haff) txcnt/== 12'"'"'hafe) txcnt/'
fi
if [ "$M" = random ]; then
	P=""; i=1; while [ $i -le "$S" ]; do run $i & P="$P $!"; i=$((i + 1)); done
	for p in $P; do wait "$p" || { echo "st_ikbd: FAIL, a run stopped"; exit 1; }; done
	L=2000; WANT=240
else run 1; L=100000; WANT=60; fi
bad=0
for W in "$O"/seed*; do
	echo "$(basename "$W") de10: $(cat "$W/de10.log")"; echo "$(basename "$W") de25: $(cat "$W/de25.log")"
	! grep -q FAIL "$W/de10.log" "$W/de25.log" || bad=1
	[ "$(wc -l < "$W/de10.txt")" -gt $L ] || { echo "FAIL, the DE10 text did almost nothing: $(wc -l < "$W/de10.txt") lines"; bad=1; }
	cmp "$W/de10.txt" "$W/de25.txt" || bad=1
	c=$(sed -n 's/.*opcodes run \([0-9]*\).*/\1/p' "$W/de25.log"); [ "$c" -ge $WANT ] || { echo "FAIL, only $c opcodes"; bad=1; }
	grep -q 'with X 0$' "$W/de25.log" || { echo "FAIL, X on the watched nets"; bad=1; }
done
[ $bad = 0 ] || { echo "st_ikbd $M: FAIL"; exit 1; }
for k in $K; do
	hit=0; for W in "$O"/seed*; do
		head -n "$(wc -l < "$W/f_$k.txt")" "$W/de10.txt" | cmp -s - "$W/f_$k.txt" || hit=$((hit + 1)); done
	[ $hit -gt 0 ] && echo "ok   fault $k: seen in $hit" || { echo "FAIL fault $k: not seen"; bad=1; }
done
[ $bad = 0 ] && echo "st_ikbd $M: PASS" || { echo "st_ikbd $M: FAIL"; exit 1; }

#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Is the console late, or slower when it runs free, because of this board's SDRAM schedule? One program with rtl/sdram.sv
# as built here and with upstream's shorter waits. usage: gba_speed.sh OUTDIR [nonetlist]   needs verilator, ghdl, an ARM assembler (ARM_PREFIX)
set -eu
cd "$(dirname "$0")/../.."
O=$1; X=${ARM_PREFIX:-arm-linux-gnueabihf-}; D=tb/de25/gba_speed; mkdir -p "$O"
[ "${2:-}" = nonetlist ] || { tb/de25/gba_netlist.sh "$O"; tb/de25/gba_netlist.sh "$O/reg" 1; }
for p in "stub 0" "cart 0x08000000"; do set -- $p
	${X}as -o "$O/$1.o" $D/$1.s; ${X}ld -e 0 -Ttext=$2 -o "$O/$1.elf" "$O/$1.o"; ${X}objcopy -O binary -j .text "$O/$1.elf" "$O/$1.bin"
done
sed -E 's/^(\t+state +)<= STATE_IDLE_3;/\1<= STATE_IDLE_2;/; s/STATE_IDLE_8;/STATE_IDLE_5;/; s/state    <= STATE_RFSH0;/begin state <= STATE_RFSH; command <= CMD_AUTO_REFRESH; chip <= 0; end/' rtl/sdram.sv > "$O/sdram_up.sv"
# a control: every read 3 clocks longer and every write 5, to see the counter move or the margin there is
sed -E 's/^(\t+state +)<= STATE_IDLE_3;/\1<= STATE_IDLE_8;/; s/^(\t+state +)<= STATE_IDLE_5;/\1<= STATE_IDLE_8;/' rtl/sdram.sv > "$O/sdram_slow.sv"
echo 'module de25_sdram_clk(input wire clk, output wire SDRAM_CLK); assign SDRAM_CLK = clk; endmodule' > "$O/clk.sv"
for v in up de25 slow reg; do
	s=rtl/sdram.sv; case $v in up|slow) s=$O/sdram_$v.sv;; esac
	n=$O/gba_top.v; [ $v = reg ] && n=$O/reg/gba_top.v
	verilator --cc --exe --build -O3 -CFLAGS "-O2" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-UNOPTFLAT +define+MISTER_DE25 --top-module sys \
		--Mdir "$O/v_$v" $D/sys.sv "$s" "$O/clk.sv" "$n" de25/rtl/gba_ram_a5.sv "$PWD/$D/main.cpp" > "$O/v_$v.log" 2>&1 ||
		{ tail -20 "$O/v_$v.log"; exit 1; }
	# normal speed, fast-forward, CPU turbo
	for m in "1 0 lock" "0 0 ff" "1 1 turbo"; do set -- $m
		"$O/v_$v/Vsys" "$O/stub.bin" "$O/cart.bin" $1 $2 > "$O/speed.$v.$3"
	done
done
for m in lock ff turbo; do
	echo "== $m: upstream's schedule | this board's | slow control | this board's, bus_reg = 1"
	paste "$O/speed.up.$m" "$O/speed.de25.$m" "$O/speed.slow.$m" "$O/speed.reg.$m" | sed 's/\t/   |   /g'
done
val() { sed -n "s/^END late \([0-9]*\) clocks \([0-9]*\)/\\$3/p" "$O/speed.$1.$2"; }
rc=0
ok() { if [ "$2" "$3" "$4" ]; then echo "ok: $1"; else echo "FAIL: $1 ($2 $3 $4)"; rc=1; fi; }
u=$(val up lock 1)
ok "normal speed: not later than upstream's" "$(val de25 lock 1)" -le "$u"
ok "normal speed: nor with bus_reg" "$(val reg lock 1)" -le "$u"
ok "normal speed: the slow control is caught" "$(val slow lock 1)" -gt "$u"
for m in ff turbo; do
	a=$(val up $m 2)
	for v in de25 reg; do b=$(val $v $m 2)
		echo "$m, $v: $(( (b - a) * 10000 / a )) in 10,000 slower over the whole run"
		# bus_reg's cost is only reported: it is off in the build, and register reads are what it slows
		[ $v = reg ] || ok "$m, $v: under 1 % slower" $(( (b - a) * 100 )) -lt "$a"
	done
done
[ $rc = 0 ] && echo "gba_speed: pass" || echo "gba_speed: FAIL"
exit $rc

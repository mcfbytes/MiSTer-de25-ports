#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/pm_cpu_tb.sv: the DE25 text of minx, s1c88, alu, prc, lcd_controller and eeprom in lockstep with upstream's, from the
# free BIOS without a cartridge (seed 0) and from random code (seeds 1 to 3); then three planted faults. Needs Verilator 5.
# usage: tb/de25/pm_cpu.sh [MILLISECONDS]   (default 200)      env: DE25_TB_OUT (default tb/out/de25), PM_BASE (4c0baf3)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pm_cpu; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
BASE=${PM_BASE:-4c0baf3}
# upstream's modules under other names; what is not renamed (irq, sound, bcd_addsub, the timers ...) serves both
for m in minx s1c88 alu prc lcd_controller eeprom; do
	git show "$BASE:rtl/$m.sv" | sed -e "s/^module $m\$/module up_$m/" -e 's/\bs1c88\./up_s1c88./g' \
		-e 's/^    s1c88 cpu$/    up_s1c88 cpu/' -e 's/^    prc prc$/    up_prc prc/' -e 's/^    eeprom eeprom$/    up_eeprom eeprom/' \
		-e 's/^    lcd_controller lcd$/    up_lcd_controller lcd/' -e 's/^    alu alu$/    up_alu alu/' > "$O/up_$m.sv"
	grep -q "^module up_$m\$" "$O/up_$m.sv"
done
[ "$(grep -hcE '^    up_(s1c88 cpu|prc prc|eeprom eeprom|lcd_controller lcd)$' "$O/up_minx.sv")" = 4 ] && grep -q '^    up_alu alu$' "$O/up_s1c88.sv" ||
	{ echo "FAILED: pm_cpu, an instance of upstream's was not renamed"; exit 1; }
python3 -I - "$O/bios.mem" <<'EOF'
import sys
m = [255] * 4096
for l in open('verilator/data/freebios.hex'):
    b = bytes.fromhex(l.strip()[1:])
    if b[3] == 0:
        for i, v in enumerate(b[4:4 + b[0]]):
            m[b[1] * 256 + b[2] + i] = v
open(sys.argv[1], 'w').write('\n'.join('%02x' % v for v in m) + '\n')
EOF
ln -s "$PWD/rom" "$O/rom"
build() { # DIR S1C88 ALU PRC
	verilator --binary --timing -j 1 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -DMISTER_DE25 -I. --top-module tb --Mdir "$O/$1" -o pm_cpu \
		"$O/up_alu.sv" "$O/up_s1c88.sv" "$O/up_minx.sv" "$O/up_prc.sv" "$O/up_lcd_controller.sv" "$O/up_eeprom.sv" \
		"$2" "$3" rtl/minx.sv "$4" rtl/lcd_controller.sv rtl/eeprom.sv rtl/bcd_addsub.sv rtl/irq.sv rtl/key_input.sv \
		rtl/sound.sv rtl/system_control.sv rtl/timer.sv rtl/timer256.sv rtl/rtc.sv tb/de25/pm_cpu_tb.sv > "$O/$1.log" 2>&1 ||
		{ tail -20 "$O/$1.log"; echo "FAILED: pm_cpu does not build ($1)"; exit 1; }
}
build obj rtl/s1c88.sv rtl/alu.sv rtl/prc.sv
f=0
for s in 0 1 2 3; do (cd "$O" && ./obj/pm_cpu +SEED=$s +MS="${1:-200}") > "$O/run$s.log" || :; grep -v 'finish\|^- ' "$O/run$s.log" || :; grep -q '^PASSED' "$O/run$s.log" || f=1; done
plant() { # NAME SEED FILE SED: the edited file must differ, build, and make that seed's run end in FAILED
	b=$O/bad_$3.sv; sed "$4" "rtl/$3.sv" > "$b"
	cmp -s "$b" "rtl/$3.sv" && { echo "FAIL fault '$1' did not apply"; f=1; return; }
	set -- "$1" "$2" "$3" rtl/s1c88.sv rtl/alu.sv rtl/prc.sv
	case $3 in s1c88) set -- "$1" "$2" "$3" "$b" "$5" "$6" ;; alu) set -- "$1" "$2" "$3" "$4" "$b" "$6" ;; prc) set -- "$1" "$2" "$3" "$4" "$5" "$b" ;; esac
	build "bad_$3" "$4" "$5" "$6"
	(cd "$O" && "./bad_$3/pm_cpu" +SEED="$2" +MS=200) > "$O/bad_$3.run" || :
	if grep -q '^ .*, upstream ' "$O/bad_$3.run" && grep -q '^FAILED' "$O/bad_$3.run"; then echo "ok   fault caught: $1"; else echo "FAIL fault '$1' not caught"; f=1; fi
}
plant "a register move reads IY for IX" 1 s1c88 's/register = `CPU_SELF IX;/register = `CPU_SELF IY;/'
plant "XOR gives OR" 1 alu 's/R = A ^ B;/R = A | B;/'
plant "the map's columns inverted" 0 prc 's/column = reg_mode\[0\]?/column = !reg_mode[0]?/'
[ $f = 0 ] && echo "PASSED: pm_cpu" || { echo "FAILED: pm_cpu"; exit 1; }

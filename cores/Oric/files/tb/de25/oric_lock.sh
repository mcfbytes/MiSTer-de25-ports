#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in lockstep with upstream's text: both `emu`, VHDL as GHDL's netlists, with one host and a test program of our own
# (oric_lock.py; no Oric ROM). Compared in every clock: the memory bus, the picture, the sound, the disk requests and data, the DDR.
#   atmos    Fast tape, the Microdisc, a savestate and its way back, NMI       oric1    tape Off (the signal), a joystick adapter
#   pravetz  its FDC with a disk, bank ROM and shadow RAM; the other adapter   ultra    Ultra tape with autorun    bios   the loadable ROM
# Upstream's text gets 1 for its open inputs, as the copies have (de25/NOTES.md, "The VHDL copies"), and its reset three clocks later.
# usage: tb/de25/oric_lock.sh [ARM... | F [NAME]]   F: planted faults, each must differ (GHDL and Verilator 5 on PATH)
# env:   N clocks (default 40000000); T "+t0=FROM +t1=TO", print where these clocks differ; FAULT "FILE|SED"; DE25_TB_OUT; DE25_TB_BASEDIR (upstream's tree, without git history)
set -eu
cd "$(dirname "$0")/../.."
N=${N:-40000000}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/oric_lock.XXXXXX"); O=$(cd "$O" && pwd); trap 'rm -rf "${O:?}"' EXIT
if [ "${1:-}" = F ]; then
	cat > "$O/list" <<'EOF'
ram_not_masked;atmos;picture;Oric.sv|s/assign ram_q = spram_we_q ? 8'h40 : spram_q;/assign ram_q = spram_q;/
fdc_4mhz;atmos;bus;de25/rtl/microdisc_a5.vhd|s/count := count + 1;/IF count = 5 THEN count := "000"; ELSE count := count + 1; END IF;/
no_disk_irq;atmos;bus;de25/rtl/microdisc_a5.vhd|s/(NOT fdc_IRQ) \& "1111111"/"11111111"/
colours_late;atmos;picture;de25/rtl/ula_a5.vhd|s/lCTR_H >= 48/lCTR_H >= 49/
via_irq_lost;atmos;bus;de25/rtl/oricatmos_a5.vhd|s/cpu_irq_n <= cpu_irq AND cont_irq;/cpu_irq_n <= cont_irq;/
tape_bit_short;oric1;sound;rtl/cas_sig_gen.v|s/8707/8706/
joystick_bit;pravetz;bus;rtl/joystick.sv|s/joystick_1\[4\]/joystick_1[3]/
EOF
	[ -z "${2:-}" ] || { grep "^$2;" "$O/list" > "$O/one"; mv "$O/one" "$O/list"; }
	i=0
	while IFS=';' read -r n a want f; do
		( mkdir "$O/$n"
		if N=20000000 FAULT=$f DE25_TB_OUT=$O/$n sh tb/de25/oric_lock.sh "$a" > "$O/$n.log" 2>&1; then echo "BAD  $n: not caught"
		elif grep -q "^DIFFERS .* $want" "$O/$n.log"; then echo "ok   $n: $(grep -m1 '^DIFFERS' "$O/$n.log")"
		else echo "BAD  $n: no difference of $want: $(tail -3 "$O/$n.log")"; fi > "$O/$n.res" ) &
		i=$((i+1)); [ $((i%4)) != 0 ] || wait
	done < "$O/list"
	wait; cat "$O"/*.res
	[ "$(cat "$O"/*.res | grep -c '^ok')" = "$(wc -l < "$O/list")" ] && echo "PASSED: oric_lock faults" || { echo "FAILED: oric_lock faults"; exit 1; }
	exit 0
fi
U=${DE25_TB_BASEDIR:-}
if [ -z "$U" ]; then U=$O/upstream; mkdir "$U"; git archive c4cf449 rtl Oric.sv | tar x -C "$U"; fi
python3 -I tb/de25/oric_vhdl.py > /dev/null || { echo "FAILED: oric_lock, tb/de25/oric_vhdl.py"; exit 1; }
mkdir "$O/p"; cp -r rtl de25 Oric.sv sys "$O/p/"        # the port's files, with the fault if there is one
if [ -n "${FAULT:-}" ]; then
	f=${FAULT%%|*}; sed -i "${FAULT#*|}" "$O/p/$f"
	if cmp -s "$f" "$O/p/$f"; then echo "FAILED: the fault changes nothing"; exit 1; fi
fi
nl() { # NAME, the directory: the netlist of oricatmos from the build's list, or from upstream's files for it
	mkdir -p "$O/g$1/s"
	for f in $(sed -n 's/^set_global_assignment -name VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip); do
		[ "$1" = a5 ] || f=$(echo "$f" | sed 's#^de25/rtl/\(.*\)_a5.vhd#rtl/\1.vhd#; s#^de25/\.\./##')
		s=$O/g$1/s/$(basename "$f")
		LC_ALL=C tr -cd '\11\12\15\40-\176' < "$2/$f" > "$s"
		[ "$1" = a5 ] || sed -i "s/'Z'/'1'/; s/\"ZZZZZZZZ\"/\"11111111\"/; s/\"-------\"/\"1111111\"/; s/\"--------\"/\"11111111\"/; s/: work\.Microdisc/: ENTITY work.Microdisc/" "$s"
		ghdl -a --std=08 -fsynopsys -fexplicit -frelaxed --workdir="$O/g$1" "$s" 2> "$O/ghdl.log" || { cat "$O/ghdl.log"; echo "FAILED: oric_lock, $f"; exit 1; }
	done
	ghdl --synth --std=08 -fsynopsys -fexplicit -frelaxed --workdir="$O/g$1" --out=verilog oricatmos > "$O/$1.v" 2> "$O/ghdl.log"
}
nl up "$U"; nl a5 "$O/p"
python3 -I tb/de25/oric_lock.py "$O" text "$U"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
V="verilator --binary --timing -O3 -j 2 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-IMPLICIT --top-module oric_lock_tb"
C="cassette.v snap_loader.v snap_ss.v savestate_hotkeys.v ddram.sv cload_patch_rom.v tap_segment_loader.v tap_byte_streamer.v tap_autorun_keys.v keyboard.sv psg.v cas_sig_gen.v"
up=$(for f in $C spram.v apple2_disk/floppy_track.sv; do echo "$U/rtl/$f"; done); a5=$(for f in $C spram.v apple2_disk/floppy_track.sv joystick.sv wd1793.sv; do echo "$O/p/rtl/$f"; done)
# shellcheck disable=SC2086
( $V -DWD_TOP -I. -I"$O" --Mdir "$O/up" tb/de25/oric_lock_tb.sv "$O/up_Oric.sv" "$O/up_wd1793.sv" "$O/up_joystick.sv" $up "$O/up_nl.v" > "$O/up.log" 2>&1 || touch "$O/up.bad" ) &
# shellcheck disable=SC2086
$V -DMISTER_DE25 -I. -I"$O" --Mdir "$O/a5" tb/de25/oric_lock_tb.sv "$O/p/Oric.sv" $a5 sys/de25/de25_rst_sync.sv de25/rtl/ram_a5.sv de25/rtl/dpram_a5.sv \
	de25/rtl/wd1793_dpram_a5.sv "$O/a5_nl.v" > "$O/a5.log" 2>&1 || touch "$O/a5.bad"
wait
for s in up a5; do if [ -e "$O/$s.bad" ]; then grep -A3 '%Error' "$O/$s.log" | head -30; echo "FAILED: oric_lock, no model of $s"; exit 1; fi; done
[ $# -gt 0 ] || set -- atmos oric1 pravetz ultra bios
arm() {
	d=$O/run_$1; mkdir "$d"; python3 -I tb/de25/oric_lock.py "$d" "$1"
	# status bits: 4:3 the ROM (0 Pravetz, 1 Atmos, 2 Oric-1, 3 loaded), 5 the BASIC ROM first, 55:54 the adapter, 57 no autorun, 59:58 the tape
	case $1 in
		atmos)   s=0200000000000028 x="sound 1000 modes 15 hz60 1 diskreads 20 diskwrites 2 ddrwrites 10000 ddrreads 10000 snapshots 1 bytes 50 pixels 10000";;
		oric1)   s=0A48000000000030 x="sound 1000 modes 15 tapeedges 1000 ddrwrites 10000 snapshots 1";;
		pravetz) s=0280000000000020 x="sound 1000 modes 10 diskreads 26 diskwrites 13";;
		ultra)   s=0400000000000028 x="sound 1000 segments 4 snapshots 1";;
		bios)    s=0A00000000000038 x="sound 1000 modes 15 diskreads 20";;
		*) echo "FAIL $1: no such arm"; return 1;;
	esac
	b=0; [ "$1" != bios ] || b=1
	# shellcheck disable=SC2046
	( cd "$d"; "$O/up/Voric_lock_tb" +n="$N" +status=$s +bios=$b $(cat sizes) ${T:-} > up.txt 2>&1 & cd "$d"; "$O/a5/Voric_lock_tb" +n="$N" +status=$s +bios=$b $(cat sizes) ${T:-} > a5.txt 2>&1; wait )
	for t in up a5; do grep -E '^(SUMS|COUNT|[0-9]+ bus)' "$d/$t.txt" > "$d/$t.cmp"; grep -q '^SUMS' "$d/$t.cmp" || { echo "FAIL $1: $t did not end: $(tail -2 "$d/$t.txt")"; return 1; }; done
	[ -z "${T:-}" ] || { grep "^T " "$d/up.txt" > "$d/up.t"; grep "^T " "$d/a5.txt" > "$d/a5.t"; paste -d "\n" "$d/up.t" "$d/a5.t" | awk "NR%2{a=\$0;next} a!=\$0{print a; print \$0; if (++n==12) exit}" || :; }
	python3 -I - "$1" "$d" "$x" "$N" <<'EOP'
import sys
arm, d, want, n = sys.argv[1:]
u, a = [open(d + '/' + f).read().split('\n') for f in ('up.cmp', 'a5.cmp')]
c = u[[i for i, x in enumerate(u) if x.startswith('COUNT')][0]].split()[1:]
c = dict(zip(c[::2], map(int, c[1::2])))
bad = 0
first = {}
for x, y in zip(u, a):
    if x[:1].isdigit():
        p, q = x.split(), y.split()
        for k in range(1, 11, 2):
            if p[k+1] != q[k+1]: first.setdefault(p[k], int(p[0]))
if u != a:
    bad = 1
    print('DIFFERS %s: first in the 262144 clocks before: %s' % (arm, ', '.join('%s %d' % x for x in sorted(first.items(), key=lambda x: x[1]))))
    print('  upstream', c); print('  here    ', a[-2])
if int(n) >= 40000000:
    w = want.split()
    for k, v in zip(w[::2], w[1::2]):
        if c[k] < int(v): bad = 1; print('FAIL %s: only %d %s, wanted %s' % (arm, c[k], k, v))
print('%s %s: %s clocks; %s' % ('FAIL' if bad else 'ok  ', arm, n, ' '.join('%s %d' % x for x in c.items())))
sys.exit(bad)
EOP
}
for a in "$@"; do ( arm "$a" > "$O/$a.res" 2>&1 || echo "FAIL $a" >> "$O/$a.res" ) & done
wait
r=0; for a in "$@"; do cat "$O/$a.res"; if grep -q '^FAIL' "$O/$a.res"; then r=1; fi; done
if [ $r = 0 ]; then echo "PASSED: oric_lock $*"; else echo "FAILED: oric_lock $*"; exit 1; fi

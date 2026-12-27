#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine in lockstep, this board's text against upstream's: upstream's machine_boot_tb (msx_system, the CPU, VDP, sound,
# mappers, floppy, blockDevMux) runs a random program of our own (msx_lock_pack.py) on both, and every 3 ms hashes of the bus, picture,
# sound and memory port must agree (msx_lock_mon.sv). No BIOS needed. Then a planted fault, which must be seen.
# The SDRAM is behind its channels and the RAMs are upstream's stubs: sdram.sv is msx_sdram.sh's, msx_ram_a5.sv is msx_ram.sh's.
# usage: tb/de25/msx_lock.sh [KIND [SEEDS [MS]]]   KIND turbor | z80 | tms | all; SEEDS "1 2"; MS of MSX time, default 1000, at least 60 (the fault is at 47 ms)
# env: DE25_TB_OUT, DE25_TB_BASEDIR (upstream's tree; else git show 0aac8a5). Needs verilator 5, bash, python3
set -eu
cd "$(dirname "$0")/../.."
R=$(pwd); K=${1:-all}; S=${2:-1}; MS=${3:-1000}; [ "$K" = all ] && K="turbor z80 tms"
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"; O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/msx_lock; rm -rf "$O"; mkdir -p "$O/up" "$O/tmp" "$O/bin"
if [ -n "${DE25_TB_BASEDIR:-}" ]; then cp -r "$DE25_TB_BASEDIR/rtl" "$DE25_TB_BASEDIR/sys" "$O/up/"; else git archive 0aac8a5 rtl sys | tar -x -C "$O/up"; fi
V=$(command -v verilator)
# upstream's script builds and runs in one go: this wrapper keeps the program it built, and the run is ours
cat > "$O/bin/verilator" <<EOW
#!/bin/bash
a=(); p=()   # rtl/package.sv first: with MISTER_DE25 msx_config.sv holds a package too, and upstream's script sorts packages by the qip
# verilator 5 sets "int a = ..." in a clocked block only once: every byte of the pack was its first. A copy of the bench says automatic
for x; do case \$x in machine_boot_tb.sv) sed -E 's/^( {8,})(int unsigned|int|string|bit|logic +\[7:0\]) +([a-z]+ +=)/\1automatic \2 \3/' "\$x" > "$O/tmp/\$x"
	grep -q 'automatic int unsigned a = {ddr_rd_addr' "$O/tmp/\$x" || { echo "%Error: msx_lock.sh did not find the bench's DDR3 model"; exit 1; }; a+=("$O/tmp/\$x");;
	*/rtl/package.sv) p=("\$x");; *) a+=("\$x");; esac; done
"$V" "\${p[@]}" "\${a[@]}" || exit 1
while [ \$# -gt 0 ]; do [ "\$1" = -Mdir ] && cp "\$2/Vmachine_boot_tb" "\$MSX_LOCK_KEEP"; shift; done
exit 1
EOW
chmod +x "$O/bin/verilator"
build() { # TREE NAME DEFINES
	TMPDIR=$O/tmp MSX_LOCK_KEEP=$O/$2 VDEFS="$3 $R/tb/de25/msx_lock_mon.sv" PATH="$O/bin:$PATH" bash "$1/rtl/tb/run_machine_boot.sh" /dev/null none > "$O/$2.log" 2>&1 || :
	[ -x "$O/$2" ] || { cat "$O/$2.log" "$O"/tmp/*/build.log 2>/dev/null | grep -A3 '%Error' | head -20; echo "FAILED: msx_lock, $2 did not build"; exit 1; }
	rm -rf "$O"/tmp/*
}
build "$O/up" de10 ""; build "$R" de25 "+define+MISTER_DE25"
fail=0
run() { # PROGRAM LOG KIND_SEED ...
	p=$1; l=$2; d=$3; shift 3; "$O/$p" +pack="$O/$d/m.msx" +dsk="$O/$d/d.dsk" +run_ms="$MS" "$@" > "$O/$l" 2>&1 || :; grep '^LOCK' "$O/$l" > "$O/$l.lock" || :
}
for k in $K; do for s in $S; do
	d=${k}_$s; python3 -I tb/de25/msx_lock_pack.py "$k" "$s" "$O/$d"
	( cd tools/CreateMSXpack && python3 -B createComp.py --xml-dir "$O/$d/xml" --rom-dir "$O/$d/xml" --output-dir "$O/$d" > "$O/$d/pack.log" 2>&1 )
	run de10 "$d.de10" "$d" & a=$!; run de25 "$d.de25" "$d" & b=$!; wait $a; wait $b
	n=$(wc -l < "$O/$d.de25.lock"); c=$(grep '^COUNT' "$O/$d.de25" | tail -1)
	if [ "$n" -gt $((MS / 4)) ] && cmp -s "$O/$d.de10.lock" "$O/$d.de25.lock"; then echo "ok   $k seed $s: $n hashes the same; ${c#COUNT }"
	else echo "FAIL $k seed $s: $n hashes, $(diff "$O/$d.de10.lock" "$O/$d.de25.lock" | head -4 | tr '\n' ' ')"; grep -v '^LOCK' "$O/$d.de25" | tail -5; fail=1; fi
	# the program must have reached the machine: many fetches, interrupts, ports, a picture and sound
	echo "$c" | awk '{exit !($3 > 20000 && $7 > 3 && $10 > 8 && $12 > 10000 && $15 > 1000 && $18 > 0)}' || { echo "FAIL $k seed $s: the program did too little: $c"; fail=1; }
done; done
run de25 fault "$d" +fault=1000000
if cmp -s "$O/$d.de10.lock" "$O/fault.lock"; then echo "FAIL the planted fault was not seen"; fail=1
else echo "ok   planted fault seen, first at: $(diff "$O/$d.de10.lock" "$O/fault.lock" | grep -m1 '^>' | cut -c1-20)"; fi
if [ $fail = 0 ]; then echo "PASSED: msx_lock"; else echo "FAILED: msx_lock"; exit 1; fi

#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole console from upstream's VHDL and from the DE25 copies: one program, and the two traces must be equal.
# Then once more with the timing lever (bus_reg = 1), without the clock numbers (parts 0 and 1).
# usage: gba_core.sh [0 | 1 | 1hd | 2 ...]   needs ghdl and an ARM assembler (ARM_PREFIX); GBA_CORE_OUT keeps the traces
set -eu
cd "$(dirname "$0")/../.."
O=${GBA_CORE_OUT:-tb/out/de25/gba_core}; X=${ARM_PREFIX:-arm-linux-gnueabihf-}
F="--std=08 -frelaxed -fsynopsys -Wno-hide -Wno-shared -Wno-elaboration -O2"
mkdir -p "$O"

list() { sed -n 's/.*qip_path) \([^ ]*\.vhd\) .*-library work.*/\1/p' de25/files_de25.qip; }   # in the build's order

build() { # name: "up", "de25", or "reg", which is de25 with the lever on
	local d="$O/$1" fs="" f
	rm -rf "$d"; mkdir -p "$d/mem" "$d/work"
	if [ "$1" = up ]; then
		mkdir -p "$d/src"; python3 de25/rtl/vhdl/gen.py --upstream "$d/src"
		ghdl -a $F --work=altera_mf --workdir="$d/mem" -P"$d/mem" tb/de25/gba_core/altsyncram.vhd
		ghdl -a $F --work=mem --workdir="$d/mem" -P"$d/mem" rtl/SyncFifo.vhd rtl/SyncRamDual.vhd rtl/SyncRamDualNotPow2.vhd rtl/SyncRamDualByteEnable.vhd
		for f in $(list); do fs="$fs $d/src/$(basename "$f")"; done
	else
		ghdl -a $F --work=mem --workdir="$d/mem" rtl/SyncFifo.vhd tb/de25/gba_core/gba_a5_vram.vhd de25/rtl/gba_ram_a5.vhd
		for f in $(list); do fs="$fs de25/$f"; done
		if [ "$1" = reg ]; then
			sed 's/^\( *bus_reg *: integer := \)0;/\11;/' de25/rtl/vhdl/gba_top.vhd > "$d/gba_top.vhd"
			cmp -s de25/rtl/vhdl/gba_top.vhd "$d/gba_top.vhd" && { echo "the lever is not in gba_top.vhd"; exit 1; }
			fs=${fs/de25\/rtl\/vhdl\/gba_top.vhd/$d/gba_top.vhd}
		fi
	fi
	ghdl -a $F --work=work --workdir="$d/work" -P"$d/mem" $fs tb/de25/gba_core/tb.vhd
	ghdl -e $F --work=work --workdir="$d/work" -P"$d/mem" -o "$d/tb" tb
}

[ -n "${GBA_CORE_NOBUILD:-}" ] || { build up; build de25; build reg; }
rc=0
for p in ${*:-0 1 1hd 2}; do
	n=${p%hd}; hd=0; [ "$p" = "$n" ] || hd=1
	${X}as --defsym PART="$n" -o "$O/t.o" tb/de25/gba_core/test.s
	${X}ld -Ttext=0 -e 0 -o "$O/t.elf" "$O/t.o"; ${X}objcopy -O binary -j .text "$O/t.elf" "$O/t.bin"
	od -An -v -tx4 -w4 "$O/t.bin" | tr -d ' ' > "$O/t.hex"
	for v in up de25 reg; do
		[ "$n$v" != 2reg ] || continue
		"$O/$v/tb" -gHEXFILE="$O/t.hex" -gTRACE="$O/$v.$p.txt" -gPART="$n" -gHD=$hd --ieee-asserts=disable-at-0 \
			> "$O/$v.$p.log" 2>&1 || true
	done
	end=$(grep -o 'END.*' "$O/de25.$p.log" | tail -1)
	c=$(cut -c1 "$O/up.$p.txt" | sort | uniq -c | tr '\n' ' ')
	case "$end" in "END at"*|"END part"*) ;; *) echo "part $p: did not reach its end: ${end:-$(tail -2 "$O/de25.$p.log")}"; rc=1;; esac
	if [ -s "$O/up.$p.txt" ] && cmp -s "$O/up.$p.txt" "$O/de25.$p.txt"; then echo "part $p: equal; $end; lines $c"
	else echo "part $p: DIFFERENT; first:"; diff "$O/up.$p.txt" "$O/de25.$p.txt" | head -6; rc=1; fi
	# not part 2: it asks for the state at a fixed clock, where the lever's program is a few instructions behind
	[ "$n" != 2 ] || continue
	# with the lever: every kind of line by itself, its last column (the clock) cut
	for k in R B S P L A; do
		for v in up reg; do grep "^$k" "$O/$v.$p.txt" | sed -E '/^L/!s/ +[0-9]+$//' > "$O/$v.k" || true; done
		# the run ends a little later, so a few more lines at the end are right
		x=$(( $(wc -l < "$O/reg.k") - $(wc -l < "$O/up.k") ))
		if [ $x -ge 0 ] && [ $x -le 8 ] && head -n "$(wc -l < "$O/up.k")" "$O/reg.k" | cmp -s "$O/up.k" -; then echo "part $p, lever, $k: equal ($(wc -l < "$O/up.k"), $x more at the end)"
		else echo "part $p, lever, $k: DIFFERENT, $(diff "$O/up.k" "$O/reg.k" | grep -c '^[<>]') of $(wc -l < "$O/up.k")"; rc=1; fi
	done
done
[ $rc = 0 ] && echo "gba_core: pass" || echo "gba_core: FAIL"
exit $rc

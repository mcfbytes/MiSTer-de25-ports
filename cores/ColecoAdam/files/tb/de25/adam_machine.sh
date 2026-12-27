#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine: upstream's own simulator (verilator/), built from upstream's text and from this tree's with MISTER_DE25,
# must give the same pictures and the same bytes on the FujiNet and printer links. It covers the edits in cv_adamnet*,
# cv_addr_dec, cv_console, cv_fuji_uart, cv_printer_uart, track_loader_adam and vdp18v; it uses its own block RAMs,
# expander memory and sound chips, so those have their own benches (adam_ram.sh, adam_sdram.sh, adam_lint.sh).
# The only bench with the machine's real ROMs. usage: tb/de25/adam_machine.sh [PART...]   parts: build, a scene's name, benches; default all.
# needs verilator, a C++ compiler, SDL2 and OpenGL headers (`benches` only the first two)
# env: DE25_TB_OUT, ADAM_BASE (a674b35), ADAM_BASEDIR (upstream's text in a directory), ADAM_MACHINE_DIR (keeps the two
# builds and each finished half of a scene there for the next call; all is made anew when a source changes).
# A scene runs at about 4 frames a second, so it takes up to 9 minutes. The spinner is adam_lock.sh's.
set -eu
cd "$(dirname "$0")/../.."
want=" ${*:-all} "; part() { case $want in *" all "*|*" $1 "*) ;; *) return 1;; esac; }
scenes="smartwriter bank2m upper256 vram fuji"; sim=0; for s in build $scenes; do ! part $s || sim=1; done
for t in verilator $([ $sim = 0 ] || echo sdl2-config) make; do command -v $t >/dev/null || { echo "adam_machine.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
if [ -n "${ADAM_MACHINE_DIR:-}" ]; then out=$ADAM_MACHINE_DIR; mkdir -p "$out"
else out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/adam_machine.XXXXXX"); trap 'rm -rf "$out"' EXIT; fi
out=$(cd "$out" && pwd)
OPT="-O3 --x-assign fast --x-initial fast --noassert"
sum=$(git ls-files rtl verilator tb/de25/adam_machine.sh | xargs cat | sha256sum)
if [ "$(cat "$out/sum" 2>/dev/null)" != "$sum" ]; then
	rm -rf "${out:?}/up" "${out:?}/de25"; mkdir "$out/up" "$out/de25"
	if [ -n "${ADAM_BASEDIR:-}" ]; then tar c -C "$ADAM_BASEDIR" rtl verilator; else git archive "${ADAM_BASE:-a674b35}" rtl verilator; fi | tar x -C "$out/up"
	tar c rtl verilator | tar x -C "$out/de25"; echo "$sum" > "$out/sum"
	# sim_main.cpp looks at three nets that newer Verilators inline: keep them, in both copies
	for d in up de25; do for n in cpuio:abort_wrvram_s cpuio:write_reg_s core:spr_5th_num_s; do
		f=$out/$d/rtl/vdp18v/vdp18_${n%:*}.sv; sed -i "s#^\( *logic .*[] ]${n#*:}\);#\1 /* verilator public_flat_rd */;#" "$f"
		[ "$(grep -c "${n#*:} /\* verilator" "$f")" = 1 ] || { echo "FAILED: adam_machine, no net $n"; exit 1; }
	done; done
fi
if [ $sim = 1 ]; then
	make -C "$out/up/verilator" OPT_FAST=-O2 "V_OPT=$OPT" > "$out/up.log" 2>&1 || { tail -20 "$out/up.log"; echo "FAILED: adam_machine, upstream's text did not build"; exit 1; }
	make -C "$out/de25/verilator" OPT_FAST=-O2 "V_OPT=$OPT +define+MISTER_DE25" > "$out/de25.log" 2>&1 || { tail -20 "$out/de25.log"; echo "FAILED: adam_machine, the DE25's text did not build"; exit 1; }
fi
C=$PWD/hardware_tests
dd if=/dev/zero of="$out/blank.dsk" bs=1024 count=160 2> /dev/null
fail=0
scene() { # NAME PICTURES OPTIONS...: at least PICTURES different ones; 0: they may be black
	name=$1; few=$2; shift 2; part "$name" || return 0
	for b in up de25; do
		[ ! -f "$out/$b/$name.done" ] || continue
		rm -rf "$out/$b/$name"; mkdir -p "$out/$b/$name"; [ $name != fuji ] || rm -f "$out/$b/verilator/bytes.log"
		(cd "$out/$b/verilator" && ./obj_dir/Vemu --headless --no-media --outdir "$out/$b/$name" "$@") > "$out/$b/$name.log" 2>&1 && : > "$out/$b/$name.done" || { tail -3 "$out/$b/$name.log"; fail=1; }
	done
	n=$(find "$out/up/$name" -type f -size +0c | wc -l)
	d=$(find "$out/up/$name" -name '*.ppm' -exec md5sum {} + | cut -d' ' -f1 | sort -u | wc -l)
	[ "$few" = 0 ] || { last=$(find "$out/up/$name" -name '*.ppm' | sort | tail -1); [ -n "$last" ] && [ "$(tail -c +16 "$last" | tr -d '\0' | wc -c)" -gt 1000 ] || { echo "FAIL $name: a black picture"; fail=1; }; }
	if diff -r "$out/up/$name" "$out/de25/$name" > /dev/null && [ "$n" -gt 0 ] && [ "$d" -ge "$few" ]; then echo "ok   $name: $n files the same, $d different pictures among them"
	else echo "FAIL $name: $(diff -rq "$out/up/$name" "$out/de25/$name" | head -3) ($d pictures)"; fail=1; fi
}
scene smartwriter 3 --adam --frames 900 --every 60 --type 'ADAM 123@500'
# the test cartridges show their answer as one still colour, black for none
scene bank2m 1 --adam --exp-ram 2M --cart "$C/banktest/banktest.col" --frames 180 --every 60
scene upper256 1 --adam --exp-ram 256 --cart "$C/banktest/uppertest.col" --frames 180 --every 60
# the cartridge writes once and stops: one picture; the dumps of the picture memory are compared too
scene vram 1 --console --cart "$C/vramtest/vramtest.col" --frames 180 --every 60
# the boot disk is all zeros, so the picture stays black: the check is the link (below)
scene fuji 0 --adam --fuji-disk "$out/blank.dsk" --fujinet-log bytes.log --frames 900 --every 60
if part fuji; then cmp -s "$out/up/verilator/bytes.log" "$out/de25/verilator/bytes.log" && [ -s "$out/up/verilator/bytes.log" ] || { echo "FAIL fuji: the bytes on the link differ, or there are none"; fail=1; }; fi
# upstream's own benches on this tree's text
! part benches || for d in sdram_tb printer_tb; do
	sed -i 's/-Wno-fatal/-Wno-fatal +define+MISTER_DE25/' "$out/de25/verilator/$d/Makefile"
	if make --no-print-directory -C "$out/de25/verilator/$d" > "$out/$d.log" 2>&1; then echo "ok   $d: $(tail -1 "$out/$d.log")"; else tail -5 "$out/$d.log"; echo "FAIL $d"; fail=1; fi
done
if [ $fail = 0 ]; then echo "PASSED: adam_machine,$want"; else echo "FAILED: adam_machine"; exit 1; fi

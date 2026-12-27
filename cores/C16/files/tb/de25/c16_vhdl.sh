#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25-Nano compiles it (de25/files_de25.qip's list, in its order), with GHDL:
#   1  every file analysed; c1530, T65 and iecdrv_via6522 synthesised to OUT/*.v for tb/de25/c16_top.sh; a latch
#      is an error (GHDL's default; its --latches would write one without a word)
#   2  in lockstep with upstream's text: gen_dpram and c1530 (tb/de25/vic20_vhdl_tb.py, the VIC20 port's) and gen_rom
#      (tb/de25/c16_rom_tb.vhd). Every output, on every clock
#   3  planted faults in the copies
# usage: tb/de25/c16_vhdl.sh [OUT [netlist | faults]]   nothing: steps 1 and 2; "netlist": step 1; "faults": steps 1 and 3   Status: de25/NOTES.md, "Checks"
# env: DE25_TB_OUT (default tb/out/de25), GHDL_IMAGE (default irq-ghdl:local, when the host has no ghdl), C16_BASE, C16_UP
set -eu
cd "$(dirname "$0")/../.."
BASE=${C16_BASE:-0f48b99}
# upstream's text: from git, or from the directory C16_UP (`git archive` of the base) where there is no history
up() { if [ -n "${C16_UP:-}" ]; then cat "$C16_UP/$1"; else git show "$BASE:$1"; fi; }
O=${1:-${DE25_TB_OUT:-tb/out/de25}/c16_vhdl}; mkdir -p "$O"; O=$(cd "$O" && pwd)
W=$(mktemp -d "${O:?}/ghdl.XXXXXX"); trap 'rm -rf "${W:?}"' EXIT
mkdir "$W/up" "$W/ws" "$W/mf" "$W/src"
g() {
	if command -v ghdl >/dev/null 2>&1; then (cd "$W" && ghdl "$@")
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$O:$O" -w "$W" "${GHDL_IMAGE:-irq-ghdl:local}" ghdl "$@"; fi
}
# VHDL-2008 for the expressions in upstream's port maps; -frelaxed for its shared variables
F="--std=08 -frelaxed -fsynopsys --mb-comments -Wno-hide"
files=$(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ "$(echo "$files" | wc -w)" = 8 ] || { echo "FAIL: 8 VHDL files expected in de25/files_de25.qip"; exit 1; }
abs=; for f in $files; do abs="$abs $PWD/$f"; done

# shellcheck disable=SC2086
g -a $F --work=work --workdir="$W/ws" $abs
for e in c1530 t65 iecdrv_via6522; do
	# shellcheck disable=SC2086
	g --synth $F --work=work --workdir="$W/ws" --out=verilog $e > "$O/$e.v" 2> "$O/$e.err" ||
		{ grep error "$O/$e.err" | head; echo "FAILED: c16_vhdl, synthesis of $e"; exit 1; }
	grep -q '^module ' "$O/$e.v" || { echo "FAILED: c16_vhdl, no netlist of $e"; exit 1; }
	grep -i 'warning' "$O/$e.err" | sort -u | head -20 || :
done
[ "${2:-}" != netlist ] || { echo "PASSED: c16_vhdl, 8 files analysed, 3 entities synthesised"; exit 0; }

z() { python3 -I tb/de25/vic20_vhdl_tb.py zero "$1" "$2"; }
up=; for f in gen_dpram gen_rom c1530; do
	up "rtl/$f.vhd" > "$W/src/in.vhd"; z "$W/src/in.vhd" "$W/src/up_$f.vhd"; up="$up $W/src/up_$f.vhd"
done
a5=; for f in $files; do n=$(basename "$f"); z "$f" "$W/src/a5_$n"; a5="$a5 $W/src/a5_$n"; done
M=$PWD/tb/de25/vic20_vhdl_models.vhd
# shellcheck disable=SC2086
{ g -a $F --work=altera_mf --workdir="$W/mf" "$M"; g -a $F --work=up --workdir="$W/up" -P"$W/mf" $up; }
lock() { # LOG ENTITY, on the copies in src/a5_*
	rm -rf "${W:?}/a5" "${W:?}/tb"; mkdir "$W/a5" "$W/tb"
	if [ "$2" = gen_rom ]; then cp tb/de25/c16_rom_tb.vhd "$W/src/gen_rom_tb.vhd"
	else python3 -I tb/de25/vic20_vhdl_tb.py "$2" "rtl/$2.vhd" "$W/src/$2_tb.vhd" > /dev/null; fi
	# shellcheck disable=SC2086
	{ g -a $F --work=a5 --workdir="$W/a5" "$M" $a5; g -a $F --workdir="$W/tb" -P"$W/mf" -P"$W/up" -P"$W/a5" "$W/src/$2_tb.vhd"; }
	# shellcheck disable=SC2086
	g --elab-run $F --syn-binding --workdir="$W/tb" -P"$W/mf" -P"$W/up" -P"$W/a5" "$2_tb" --ieee-asserts=disable > "$O/$1.log" 2>&1 || :
	grep -q "PASS $2" "$O/$1.log"
}
fail=0
for x in gen_dpram c1530 gen_rom; do
	lock "$x" "$x" || { fail=1; tail -3 "$O/$x.log"; }
	grep -m8 'differs\|PASS\|FAIL\|failure' "$O/$x.log" || :
done
if [ "${2:-}" = faults ]; then
	while IFS='|' read -r n x file edit; do
		cp "$W/src/a5_$file" "$W/src/keep"; sed "$edit" "$W/src/keep" > "$W/src/a5_$file"
		if cmp -s "$W/src/keep" "$W/src/a5_$file"; then echo "FAIL fault $n: the edit matched nothing"; fail=1
		elif lock f "$x"; then echo "FAIL fault $n: not caught"; fail=1
		elif grep -q 'FAIL.* [1-9][0-9]* differences' "$O/f.log"; then echo "ok   fault $n: $(grep -o '[0-9]* differences' "$O/f.log")"
		else echo "FAIL fault $n: did not run"; tail -3 "$O/f.log"; fail=1; fi
		cp "$W/src/keep" "$W/src/a5_$file"
	done <<'EOF'
ram_word_not_held_b|gen_dpram|c16_ram_a5.vhd|s/q1  <= raw_b when new_b = '1' else hold_b;/q1 <= raw_b;/
ram_word_not_held_a|gen_dpram|c16_ram_a5.vhd|s/q0  <= raw_a when new_a = '1' else hold_a;/q0 <= raw_a;/
ram_write_without_enable|gen_dpram|c16_ram_a5.vhd|s/wr_a <= wren_a and enable_a;/wr_a <= wren_a;/
tape_byte_early|c1530|c1530_a5.vhd|s/q     <= q_reg;/q <= fifo_q;/
rom_always_selected|gen_rom|c16_ram_a5.vhd|s/cs_b      => cs$/cs_b => '1'/
rom_always_written|gen_rom|c16_ram_a5.vhd|s/wren_a    => wren,/wren_a => '1',/
EOF
fi
[ $fail = 0 ] && echo "PASSED: c16_vhdl ${2:-}" || { echo "FAILED: c16_vhdl ${2:-}"; exit 1; }

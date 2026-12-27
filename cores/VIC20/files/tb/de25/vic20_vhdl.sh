#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25-Nano compiles it (de25/files_de25.qip's list, in its order), with GHDL:
#   1  every file analysed; VIC20, c1530, T65 and iecdrv_via6522 synthesised to OUT/*.v for tb/de25/vic20_top.sh; a latch
#      is an error (GHDL's default; its --latches would write one without a word)
#   2  in lockstep with upstream's text (tb/de25/vic20_vhdl_tb.py): gen_dpram, c1530 and the whole VIC20 with random ROMs,
#      keys and settings. Every output, on every clock
#   3  planted faults in the copies, on a short setting that passes without one
# usage: tb/de25/vic20_vhdl.sh [OUT [netlist | faults | PART]]   nothing: all, one after the other; "netlist": step 1 only;
#        "faults": step 3; PART: one of gen_dpram, c1530, vic20 or vic20:FIRST:LAST (passes 0 to 7; 8 to 15 are the same with other random numbers)   Status: de25/NOTES.md, "Checks"
# env: DE25_TB_OUT (default tb/out/de25), GHDL_IMAGE (default irq-ghdl:local, when the host has no ghdl), VIC20_BASE, VIC20_UP
set -eu
cd "$(dirname "$0")/../.."
BASE=${VIC20_BASE:-4386b36}
# upstream's text: from git, or from the directory VIC20_UP (`git archive` of the base) where there is no history
up() { if [ -n "${VIC20_UP:-}" ]; then cat "$VIC20_UP/$1"; else git show "$BASE:$1"; fi; }
O=${1:-${DE25_TB_OUT:-tb/out/de25}/vic20_vhdl}; mkdir -p "$O"; O=$(cd "$O" && pwd)
W=$(mktemp -d "${O:?}/ghdl.XXXXXX"); trap 'rm -rf "${W:?}"' EXIT
mkdir "$W/up" "$W/ws" "$W/mf" "$W/src"
g() {
	if command -v ghdl >/dev/null 2>&1; then (cd "$W" && ghdl "$@")
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$O:$O" -w "$W" "${GHDL_IMAGE:-irq-ghdl:local}" ghdl "$@"; fi
}
# VHDL-2008 for the expressions in upstream's port maps; -frelaxed for its shared variables
F="--std=08 -frelaxed -fsynopsys --mb-comments -Wno-hide"
files=$(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ "$(echo "$files" | wc -w)" = 17 ] || { echo "FAIL: 17 VHDL files expected in de25/files_de25.qip"; exit 1; }
abs=; for f in $files; do abs="$abs $PWD/$f"; done

# shellcheck disable=SC2086
g -a $F --work=work --workdir="$W/ws" $abs
for e in vic20 c1530 t65 iecdrv_via6522; do
	# shellcheck disable=SC2086
	g --synth $F --work=work --workdir="$W/ws" --out=verilog $e > "$O/$e.v" 2> "$O/$e.err" ||
		{ grep error "$O/$e.err" | head; echo "FAILED: vic20_vhdl, synthesis of $e"; exit 1; }
	grep -q '^module ' "$O/$e.v" || { echo "FAILED: vic20_vhdl, no netlist of $e"; exit 1; }
	grep -i 'warning' "$O/$e.err" | sort -u | head -20 || :
done
[ "${2:-}" != netlist ] || { echo "PASSED: vic20_vhdl, 17 files analysed, 4 entities synthesised"; exit 0; }

z() { python3 -I tb/de25/vic20_vhdl_tb.py zero "$1" "$2"; }
up=; for f in t65/T65_Pack t65/T65_ALU t65/T65_MCode t65/T65 gen_dpram gen_rom ram_conf_8192x8 ram_conf_2048x8 ram_conf_1024x8 \
	ram_conf_1024x4 vic20_clocks fpga64_keyboard m6561 via6522 c1530 vic20; do
	n=$(basename "$f"); up "rtl/$f.vhd" > "$W/src/in.vhd"; z "$W/src/in.vhd" "$W/src/up_$n.vhd"; up="$up $W/src/up_$n.vhd"
done
a5=; for f in $files; do n=$(basename "$f"); z "$f" "$W/src/a5_$n"; a5="$a5 $W/src/a5_$n"; done
M=$PWD/tb/de25/vic20_vhdl_models.vhd
# shellcheck disable=SC2086
{ g -a $F --work=altera_mf --workdir="$W/mf" "$M"; g -a $F --work=up --workdir="$W/up" -P"$W/mf" $up; }
lock() { # LOG ENTITY:FIRST:LAST:RESETS, on the copies in src/a5_*
	e=${2%%:*}; IFS=: read -r _ p0 p1 rs _ <<-EOF
		$2:::
	EOF
	rm -rf "${W:?}/a5" "${W:?}/tb"; mkdir "$W/a5" "$W/tb"
	python3 -I tb/de25/vic20_vhdl_tb.py "$e" "rtl/$e.vhd" "$W/src/${e}_tb.vhd" > /dev/null
	# shellcheck disable=SC2086
	{ g -a $F --work=a5 --workdir="$W/a5" "$M" $a5; g -a $F --workdir="$W/tb" -P"$W/mf" -P"$W/up" -P"$W/a5" "$W/src/${e}_tb.vhd"; }
	# shellcheck disable=SC2086
	g --elab-run $F --syn-binding --workdir="$W/tb" -P"$W/mf" -P"$W/up" -P"$W/a5" "${e}_tb" \
		-gPASS_A=${p0:-0} -gPASS_B=${p1:-7} -gRESETS=${rs:-12} --ieee-asserts=disable > "$O/$1.log" 2>&1 || :
	grep -q "PASS $e" "$O/$1.log"
}
fail=0
if [ "${2:-}" = faults ]; then
	for x in gen_dpram c1530 vic20:1:1:2 vic20:0:0:2; do
		lock short $x && echo "ok   no fault, short: $(grep -o 'PASS.*' "$O/short.log")" || { echo "FAIL $x fails without a fault"; tail -3 "$O/short.log"; fail=1; }
	done
	while IFS='|' read -r n x file edit; do
		cp "$W/src/a5_$file" "$W/src/keep"; sed "$edit" "$W/src/keep" > "$W/src/a5_$file"
		if cmp -s "$W/src/keep" "$W/src/a5_$file"; then echo "FAIL fault $n: the edit matched nothing"; fail=1
		elif lock f $x; then echo "FAIL fault $n: not caught"; fail=1
		elif grep -q 'FAIL.* [1-9][0-9]* differences' "$O/f.log"; then echo "ok   fault $n: $(grep -m1 -o '[a-z_0-9]* differs' "$O/f.log"), $(grep -o '[0-9]* differences' "$O/f.log")"
		else echo "FAIL fault $n: did not run"; tail -3 "$O/f.log"; fail=1; fi
		cp "$W/src/keep" "$W/src/a5_$file"
	done <<'EOF'
ram_word_not_held|gen_dpram|vic20_ram_a5.vhd|s/q1  <= raw_b when new_b = '1' else hold_b;/q1 <= raw_b;/
ram_write_without_enable|gen_dpram|vic20_ram_a5.vhd|s/wr_a <= wren_a and enable_a;/wr_a <= wren_a;/
tape_byte_early|c1530|c1530_a5.vhd|s/q     <= q_reg;/q <= fifo_q;/
ram_word_not_held_a|gen_dpram|vic20_ram_a5.vhd|s/q0  <= raw_a when new_a = '1' else hold_a;/q0 <= raw_a;/
keyboard_columns|vic20:1:1:2|vic20_a5.vhd|s/keybd_col_in <= kb_pbo(3) & kb_pbo(6 downto 4) & kb_pbo(7)/keybd_col_in <= kb_pbo(7) \& kb_pbo(6 downto 4) \& kb_pbo(3)/
keyboard_rows|vic20:1:1:2|vic20_a5.vhd|s/kb_pbi <= keybd_col_out_s(3) & keybd_col_out_s(6 downto 4) & keybd_col_out_s(7)/kb_pbi <= keybd_col_out_s(7) \& keybd_col_out_s(6 downto 4) \& keybd_col_out_s(3)/
via_read_enable|vic20:1:1:2|vic20_a5.vhd|s/via1_ren <= c_addr(4)/via1_ren <= c_addr(5)/
rom_select|vic20:1:1:2|vic20_a5.vhd|s/rom_load  <= not rom_std;/rom_load <= rom_std;/
colour_ram_enable|vic20:1:1:2|ram_conf_1024x4_a5.vhd|s/ram_en_s  <= CLK_EN and NOT(ENn);/ram_en_s <= CLK_EN;/
expansion_ram_write|vic20:0:0:2|vic20_a5.vhd|s/ramex3_wr_l <= c_rw_l or i_ram_ext_ro(3)/ramex3_wr_l <= c_rw_l or i_ram_ext(3)/
EOF
	[ $fail = 0 ] && echo "PASSED: vic20_vhdl faults" || { echo "FAILED: vic20_vhdl faults"; exit 1; }
	exit 0
fi
for x in ${2:-gen_dpram c1530 vic20}; do
	lock "${x%%:*}" "$x" || { fail=1; tail -3 "$O/${x%%:*}.log"; }
	grep -m8 'differs\|PASS\|FAIL\|failure' "$O/${x%%:*}.log" || :
done
[ $fail = 0 ] && echo "PASSED: vic20_vhdl ${2:-}" || { echo "FAILED: vic20_vhdl ${2:-}"; exit 1; }

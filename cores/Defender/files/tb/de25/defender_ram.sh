#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The two RAM forms of de25/rtl/defender_ram_a5.vhd against the DE10's ports (GHDL simulation), and planted faults.
# usage: tb/de25/defender_ram.sh   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/defender_ram; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
R=$PWD
run() {   # run DIR RAMFILE: GHDL leaves its binaries in the current directory, so it runs in DIR
	mkdir -p "$1"; G="--std=08 -frelaxed --workdir=$1"
	case $2 in /*) F=$2;; *) F=$R/$2;; esac
	# shellcheck disable=SC2086
	( cd "$1" && ghdl -a $G "$R/tb/de25/defender_dpram_ref.vhd" "$F" "$R/tb/de25/defender_ram_tb.vhd" ) > "$1/a.log" 2>&1 || { cat "$1/a.log"; return 1; }
	# shellcheck disable=SC2086
	( cd "$1" && ghdl --elab-run $G defender_ram_tb --ieee-asserts=disable ) > "$1/run.log" 2>&1 || :
	grep -h 'PASS\|FAIL' "$1/run.log" | sed 's/.*(report note): //'
	grep -q 'PASS: defender_ram_tb' "$1/run.log"
}
run "$O/dut" de25/rtl/defender_ram_a5.vhd || { echo "FAILED: defender_ram"; exit 1; }
n=0; bad=0
while IFS= read -r f; do
	n=$((n + 1)); sed "$f" de25/rtl/defender_ram_a5.vhd > "$O/fault.vhd"
	if cmp -s de25/rtl/defender_ram_a5.vhd "$O/fault.vhd"; then echo "FAIL fault $n: the edit matched nothing"; bad=1
	elif run "$O/f$n" "$O/fault.vhd" >/dev/null; then echo "MISSED $f"; bad=1
	elif grep -q 'FAIL: defender_ram_tb' "$O/f$n/run.log"; then echo "found  $f"
	else echo "BROKEN $f"; bad=1; fi
done <<'LIST'
s/if pend = '1' and we_b = '0' then/if pend = '1' then/
s/waddr <= addr_b when we_b = '1' else queue_a/waddr <= queue_a/
s/q_a <= a_new when a_wrote = '1' else a_old;/q_a <= a_old;/
s/signal head, tail : unsigned(1 downto 0) := "00";/signal head, tail : unsigned(0 downto 0) := "0";/
s/q <= ram(to_integer(unsigned(raddr)));/q <= ram(to_integer(unsigned(raddr(aWidth-2 downto 0))));/
LIST
[ $bad = 0 ] && echo "PASSED: defender_ram, $n planted faults found" || { echo "FAILED: defender_ram"; exit 1; }

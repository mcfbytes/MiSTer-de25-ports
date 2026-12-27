#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Three parts of the core alone (trs80_units_tb.sv), each with the DE25 text, which must pass, and with a text that must fail:
#   ram    dpram_a5.sv in lockstep with rtl/dpram.v, 10 address bits, both ports on one word often. Must fail: one forwarding path cut
#   load   cmd_loader.sv behind the OCRAM lane's link rules, a BASIC and a CMD file, M1 at every distance. Must fail: upstream's text
#   disk   fdc1771.sv and floppy.v: the sector register changes, or the command is replaced, while a block is asked for. Must fail: upstream's,
#          and a text that asks for a block with no drive selected
# usage: tb/de25/trs80_units.sh   (needs Verilator 5)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "trs80_units: DID NOT RUN, needs verilator"; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/trs80_units
rm -rf "$O" && mkdir -p "$O"; O=$(cd "$O" && pwd)
sed 's/^module dpram /module dpram_de10 /' rtl/dpram.v > "$O/dpram_de10.v"
sed '/pb_we && pb_addr == a_addr/d' de25/rtl/dpram_a5.sv > "$O/cut.sv"
! cmp -s "$O/cut.sv" de25/rtl/dpram_a5.sv || { echo "trs80_units: FAIL, cut plants nothing"; exit 1; }
sed 's/sd_card_read && floppy_present/sd_card_read/' rtl/fdc1771/fdc1771.sv > "$O/nodrive.sv"
! cmp -s "$O/nodrive.sv" rtl/fdc1771/fdc1771.sv || { echo "trs80_units: FAIL, nodrive plants nothing"; exit 1; }
# Verilator reads upstream's comment `/* verilator public */` as a command, and refuses it where it stands
sed 's#/\* verilator public \*/##' rtl/fdc1771/fdc1771.sv > "$O/fdc_de10.sv"
fail=0
run() { # NAME, pass or fail, top, then defines and files
	n=$1; want=$2; top=$3; shift 3
	verilator --binary --timing -j 1 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-BLKANDNBLK -Wno-PROCASSWIRE \
		--top-module "$top" --Mdir "$O/$n" "$@" tb/de25/trs80_units_tb.sv > "$O/$n.log" 2>&1 ||
		{ grep -m20 '%Error' "$O/$n.log" || tail -5 "$O/$n.log"; echo "trs80_units: FAIL, $n does not build"; fail=1; return; }
	"$O/$n/V$top" > "$O/$n.log" 2>&1 || true
	grep -q '^END' "$O/$n.log" || { echo "trs80_units: FAIL, $n did not end"; tail -3 "$O/$n.log"; fail=1; return; }
	if grep -q '^END .* 0 errors$' "$O/$n.log"; then r=pass; else r=fail; fi
	echo "$n: $r, as wanted: $want; $(grep -m1 '^FAIL' "$O/$n.log" || :) $(grep '^END' "$O/$n.log")"
	[ $r = "$want" ] || { grep -m5 '^FAIL' "$O/$n.log" || :; fail=1; }
}
A5="-DMISTER_DE25 de25/rtl/ram_a5.sv tb/de25/trs80_stubs.sv"
# shellcheck disable=SC2086
{
run ram        pass tb_ram  -DTB_RAM $A5 "$O/dpram_de10.v" de25/rtl/dpram_a5.sv
run ram_cut    fail tb_ram  -DTB_RAM $A5 "$O/dpram_de10.v" "$O/cut.sv"
run load       pass tb_load -DTB_LOAD -DMISTER_DE25 rtl/cmd_loader.sv
run load_de10  fail tb_load -DTB_LOAD rtl/cmd_loader.sv
run disk       pass tb_disk -DTB_DISK $A5 de25/rtl/dpram_a5.sv rtl/fdc1771/fdc1771.sv rtl/fdc1771/floppy.v
run disk_nodrive fail tb_disk -DTB_DISK $A5 de25/rtl/dpram_a5.sv "$O/nodrive.sv" rtl/fdc1771/floppy.v
run disk_de10  fail tb_disk -DTB_DISK rtl/dpram.v "$O/fdc_de10.sv" rtl/fdc1771/floppy.v
}
[ $fail = 0 ] && echo "trs80_units: PASS" || { echo "trs80_units: FAIL"; exit 1; }

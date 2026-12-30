#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# emu with the real hps_io under MadPlanets_DE25.qsf's macros, started over HPS_BUS (mp_boot_tb.sv). de25_top above it is not in this
# simulation: mp_top.sh elaborates it, and the framework's tb/de25/top.sh simulates it with the Template's emu.
# usage: tb/de25/mp_boot.sh [+nopad]   (+nopad sends no pad: its check must fail)   env: DE25_TB_OUT, SEED
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/mp_boot; mkdir -p "$O/a"; O=$(cd "$O" && pwd)
sh tb/de25/mp_vhdl.sh "$O/a"; python3 -I tb/de25/mp_prog.py "$O" qbert "${SEED:-1}"
cp rtl/8088/microcode.mem "$O/"; printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
F=$(sed -n 's/.*VERILOG_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)".*/-D\1/p' MadPlanets_DE25.qsf)
# shellcheck disable=SC2086
verilator --binary --timing -j 2 -O3 --x-assign 0 --x-initial 0 +1364-2005ext+none --default-language 1800-2017 --timescale 1ns/1ps \
	-Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-IMPLICIT -Wno-UNOPTFLAT $D -I"$O" -I. -Isys --top-module mp_boot_tb \
	--Mdir "$O/obj" tb/de25/mp_boot_tb.sv $F sys/hps_io.sv sys/lw_cdc.sv $(ls sys/ocram_*.sv sys/hps_ocram_*.sv sys/lw_*.sv | grep -v lw_cdc) sys/de25/*disk*.sv \
	sys/de25/sync_fix.sv "$O/a/VotraxSound.v" > "$O/build.log" 2>&1 < /dev/null ||
	{ grep -m 30 '%Error' "$O/build.log"; echo "FAIL mp_boot: does not build"; exit 1; }
cd "$O"; ./obj/Vmp_boot_tb "$@" 2>&1 < /dev/null | grep -v '^- ' | tee run.log
grep -q '^PASS' run.log

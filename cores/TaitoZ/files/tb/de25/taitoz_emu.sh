#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The game module beside its DE10 text under a 68000 program (taito_emu_tb.sv): equal hashes of the CPU bus, the picture,
# the sound, the SDRAM requests, and the DDR words written up to each vertical blank, in any order (the DE25 text reads sooner). The top (clocks, hps_io, the loader, the menu) is not in it.
# usage: tb/de25/taitoz_emu.sh [CLOCKS]   (default 4000000)   needs Verilator; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
R=$(pwd)
N=${1:-4000000}
O=${DE25_TB_OUT:-tb/out/de25}/taito_emu
mkdir -p "$O"; O=$(cd "$O" && pwd)
python3 -I tb/de25/taito_prog.py "$O/prog.hex"
cp rtl/fx68k/hdl/microrom.mem rtl/fx68k/hdl/nanorom.mem "$O/"
FILES=$(sed -n 's/^set_global_assignment -name \(SYSTEM\)\{0,1\}VERILOG_FILE \[file join \$::quartus(qip_path) \.\.\/\([^ ]*\) *\]$/\2/p' de25/files_de25.qip |
	grep -E '^rtl/' | grep -vE '^rtl/(system_consts|sdram|rom_loader|video_path|savestate_ui|mame_keys|coin_pulse|pause|screen_mirror|gear_indicator_none)\.')
build() {   # NAME DEFINES...
	n=$1; shift
	# shellcheck disable=SC2086,SC2046
	verilator --binary --timing -j 2 -Wno-fatal -Wno-BLKANDNBLK --no-assert --x-assign 0 --x-initial 0 -DUSE_AUTO_SS=1 "$@" --Mdir "$O/$n" --top-module taito_emu_tb \
		-Irtl -Irtl/fx68k/hdl rtl/system_consts.sv sys/iir_filter.v $FILES tb/de25/taito_emu_tb.sv > "$O/$n.err" 2>&1 ||
		{ grep -m20 '%Error' "$O/$n.err"; echo "FAIL taito_emu: $n does not build"; exit 1; }
}
build de25 -DMISTER_DE25 "$R/de25/rtl/ram_a5.sv"
build de10 -DVERILATOR_DE10
for n in de25 de10; do ( cd "$O" && "./$n/Vtaito_emu_tb" +CLOCKS="$N" > "$n.log" 2>&1 ) || { tail -5 "$O/$n.log"; exit 1; }; grep '^HASH' "$O/$n.log" > "$O/$n.hash"; done
cat "$O/de25.hash"
fail=0
cmp -s "$O/de25.hash" "$O/de10.hash" || { echo "FAIL taito_emu: the two differ"; diff "$O/de25.hash" "$O/de10.hash" | head; fail=1; }
# the program must have reached every part
set -- $(sed -n 's/^HASH end writes \([0-9]*\) frames \([0-9]*\) lit \([0-9]*\) ddr-writes \([0-9]*\) sprite-reads \([0-9]*\)/\1 \2 \3 \4 \5/p' "$O/de25.hash")
[ "${1:-0}" -gt 1000 ] && [ "${2:-0}" -ge 3 ] && [ "${3:-0}" -gt 1000 ] && [ "${4:-0}" -gt 0 ] && [ "${5:-0}" -gt 0 ] ||
	{ echo "FAIL taito_emu: the program did not reach the picture and the sprites"; fail=1; }
# control: one bit of the program's first value changed must change the hashes
sed '514s/.*/1235/' "$O/prog.hex" > "$O/prog.tmp"; cmp -s "$O/prog.tmp" "$O/prog.hex" && { echo "FAIL control changes nothing"; fail=1; }
mv "$O/prog.tmp" "$O/prog.hex"
( cd "$O" && ./de25/Vtaito_emu_tb +CLOCKS="$N" > ctl.log 2>&1 )
if grep '^HASH' "$O/ctl.log" | cmp -s - "$O/de25.hash"; then echo "FAIL control not seen"; fail=1; else echo "ok   control: another program gives other hashes"; fi
[ $fail = 0 ] && echo "taito_emu: PASS" || { echo "taito_emu: FAIL"; exit 1; }

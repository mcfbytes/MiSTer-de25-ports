#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25 build's gba_top as a Verilog netlist, by GHDL's synthesis. usage: gba_netlist.sh OUTDIR [BUS_REG]   (OUTDIR/gba_top.v)
# GHDL wants equal integer ranges on a port and its actual: its copies round 160, 240 and 480 up to powers of two.
set -eu
cd "$(dirname "$0")/../.."
O=$1; F="--std=08 -frelaxed -fsynopsys -Wno-hide -Wno-shared -Wno-elaboration"
rm -rf "$O/src" "$O/lib"; mkdir -p "$O/src" "$O/lib/mem" "$O/lib/work"
fs=""
for f in $(sed -n 's/.*qip_path) \([^ ]*\.vhd\) .*-library work.*/\1/p' de25/files_de25.qip); do
	sed -E 's/range 0 to (159|239|240)\b/range 0 to 255/; s/range 0 to (479|480)\b/range 0 to 511/; s/range 0 to \(PIXELCOUNT - 1\)/range 0 to (PIXELCOUNT * 16 \/ 15 - 1)/' "de25/$f" > "$O/src/$(basename "$f")"
	fs="$fs $O/src/$(basename "$f")"
done
ghdl -a $F --work=mem --workdir="$O/lib/mem" rtl/SyncFifo.vhd de25/rtl/gba_ram_a5.vhd
ghdl -a $F --work=work --workdir="$O/lib/work" -P"$O/lib/mem" $fs
ghdl --synth $F --work=work --workdir="$O/lib/work" -P"$O/lib/mem" \
	-gSoftmap_GBA_FLASH_ADDR=0 -gSoftmap_GBA_EEPROM_ADDR=0 -gSoftmap_GBA_WRam_ADDR=131072 \
	-gSoftmap_GBA_Gamerom_ADDR=196608 -gSoftmap_SaveState_ADDR=58720256 -gSoftmap_Rewind_ADDR=41943040 -gbus_reg=${2:-0} \
	-gturbosound="'1'" --out=verilog gba_top > "$O/gba_top.v"
echo "gba_netlist: $(wc -l < "$O/gba_top.v") lines"

#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE10 build is upstream's: the core's Verilog as tokens (the framework's de10_same.sh, against the commit that
# imported the framework), every other DE10 file byte for byte.
set -eu
cd "$(dirname "$0")/../.."
UP=${GBA_UPSTREAM:-93790a0}; BASE=${GBA_DE10_BASE:-fdd02d6}
git diff --quiet "$UP" "$BASE" -- GBA.sv rtl files.qip GBA.qsf GBA.qpf GBA.sdc || { echo "FAIL: $BASE changed a core file"; exit 1; }
git diff --quiet "$UP" -- 'rtl/*.vhd' 'rtl/*.v' 'rtl/*.qip' rtl/pll files.qip GBA.qsf GBA.qpf GBA.sdc GBA_Q13.qsf GBA_Q13.qpf sim ||
	{ echo "FAIL: a DE10 file differs from upstream"; git diff --stat "$UP" -- 'rtl/*.vhd' 'rtl/*.v' 'rtl/*.qip' rtl/pll files.qip GBA.qsf GBA.qpf GBA.sdc GBA_Q13.qsf GBA_Q13.qpf sim; exit 1; }
echo "ok: VHDL, PLL, project and list files are upstream's"
# the framework's allowlist is for changes to sys/ against an older base: here none is allowed, so it reads an empty one.
# GBA_BUS_REG is this port's own lever, tested inside MISTER_DE25 only
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
sed -e 's#^cd "$(dirname "$0").*#:#' -e "s#^ALLOW = .*#ALLOW = '/dev/null'#" -e "s/^FEATURES = .*/FEATURES = {'GBA_BUS_REG'}/" \
	-e "s#sh tb/de25/de10_same.sh#sh $O/gba_de10_same_run.sh#" tb/de25/de10_same.sh > "$O/gba_de10_same_run.sh"
exec sh "$O/gba_de10_same_run.sh" "$BASE"

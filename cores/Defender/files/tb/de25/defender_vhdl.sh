#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL (the whole `defender` entity) as a Verilog netlist by GHDL. usage: defender_vhdl.sh OUTDIR
# env: UPSTREAM=1 takes the DE10's list (files.qip) instead of de25/files_de25.qip's
set -eu
cd "$(dirname "$0")/../.."
O=$1; rm -rf "$O/w"; mkdir -p "$O/w"
if [ -n "${UPSTREAM:-}" ]; then F=$(sed -n 's/.*VHDL_FILE \(rtl\/[^ \r]*\).*/\1/p' files.qip | sed 's@^rtl/dpram.vhd$@tb/de25/defender_dpram_ref.vhd@')
else F=$(sed -n 's/.*VHDL_FILE.*qip_path) \([^ ]*\) .*/de25\/\1/p' de25/files_de25.qip); fi
# as Quartus 17 reads it: the Synopsys packages, the explicit operator winning
V=93c; [ -z "${UPSTREAM:-}" ] || V=08        # upstream has expressions in port maps, which VHDL-93 does not allow
G="--std=$V -fsynopsys -fexplicit -frelaxed -Wno-hide --workdir=$O/w"
# GHDL only, both sides, in scratch copies. Its synthesis crashes on `hcnt = -13`, which is never true with std_logic_unsigned
# (and drives only csync, which nothing reads); upstream's `label : work.x` needs the word `entity`.
mkdir -p "$O/src"; L=
for f in $F; do
	sed -e 's/hcnt = hcnt_base+64-3-128 then/false then/' -e 's/^\([ \t]*[A-Za-z0-9_]* *: *\)work\./\1entity work./' "$f" > "$O/src/${f##*/}"; L="$L $O/src/${f##*/}"
done
grep -q 'false then' "$O"/src/defender*.vhd || { echo "FAIL defender_vhdl: the edit for GHDL matches nothing"; exit 1; }
F=$L
# shellcheck disable=SC2086
ghdl -a $G $F 2> "$O/analyse.log" || { cat "$O/analyse.log"; echo "FAIL defender_vhdl: analysis"; exit 1; }
# shellcheck disable=SC2086
ghdl --synth $G --out=verilog defender > "$O/defender.v" 2> "$O/synth.log" || { cat "$O/synth.log"; echo "FAIL defender_vhdl: synthesis"; exit 1; }
# upstream leaves dn_din(7:4) open; the copy drives it
if [ -n "${UPSTREAM:-}" ]; then ok='port "dn_din"'; else ok='nothing is allowed'; fi
if sed 's/^[^ :]*\///' "$O/synth.log" | grep -v 'found R[AO]M' | grep -v "$ok" | grep -iE 'no driver|not assigned|no assignment|undriven|latch|multiple'; then
	echo "FAIL defender_vhdl: see above"; exit 1
fi

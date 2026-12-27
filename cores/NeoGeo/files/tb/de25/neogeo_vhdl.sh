#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/t80pa_a5.vhd is rtl/cpu/T80/T80pa.vhd plus three lines (VHDL has no preprocessor): the header, the port TS,
# its assignment. Nothing else may differ, line endings apart. usage: tb/de25/neogeo_vhdl.sh
set -eu
cd "$(dirname "$0")/../.."
d=$(mktemp -d); trap 'rm -r "$d"' EXIT
tr -d '\r' < rtl/cpu/T80/T80pa.vhd > "$d/a"
sed -e '1d' -e '/^        TS          : out std_logic_vector(2 downto 0); -- DE25/d' -e '/^    TS <= TState;$/d' de25/rtl/t80pa_a5.vhd > "$d/b"
[ $(($(wc -l < de25/rtl/t80pa_a5.vhd) - $(wc -l < "$d/a"))) = 3 ] && cmp "$d/a" "$d/b" && echo "PASSED: neogeo_vhdl" || { echo "FAILED: neogeo_vhdl"; exit 1; }

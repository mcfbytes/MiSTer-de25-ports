#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/T80.vhd and T80pa.vhd are rtl/GEN/T80's text with the edits below and no other (de25/NOTES.md, "T80").
# usage: tb/de25/megacd_t80.sh [--write]   --write makes the copies; without it, a difference is a failure
set -eu
cd "$(dirname "$0")/../.."
note='-- DE25 copy of rtl/GEN/T80/%s: entity instantiation as VHDL has it, equal widths in xor (tb/de25/megacd_t80.sh)\n'
r=0
for f in T80.vhd T80pa.vhd; do
	# shellcheck disable=SC2059
	new=$(printf -- "$note" "$f"; sed -e 's/ : work\.T80/ : entity work.T80/' \
		-e "s/ioq := (ioq and x\"7\") xor ('0'&BusA);/ioq := (\"000000\" \& ioq(2 downto 0)) xor ('0'\&BusA);/" "rtl/GEN/T80/$f"; echo .)
	new=${new%.}
	if [ "${1:-}" = --write ]; then printf %s "$new" > "de25/rtl/$f"; continue; fi
	if printf %s "$new" | cmp -s - "de25/rtl/$f"; then echo "ok   de25/rtl/$f"; else echo "FAIL de25/rtl/$f"; r=1; fi
done
! grep -nE ':\s*work\.|x"7"\) xor' de25/rtl/T80.vhd de25/rtl/T80pa.vhd || r=1
[ $r = 0 ] && echo "PASS megacd_t80" || { echo "FAILED megacd_t80"; exit 1; }

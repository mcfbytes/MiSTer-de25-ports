#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's three VHDL copies (de25/rtl/*_a5.vhd) differ from upstream's files (rtl/s2650/) by the recorded
# changes and nothing else: each `diff -u` must be the file tb/de25/arcadia_copies/<name>.diff, whose reasons are in
# de25/NOTES.md, "VHDL copies". An upstream merge that touches an original fails here until its copy follows.
# usage: tb/de25/arcadia_copies.sh [--record]   (--record rewrites the .diff files; read them before you commit them)
set -eu
cd "$(dirname "$0")/../.."
D=tb/de25/arcadia_copies
fail=0
for n in sgs2650 sgs2637 arcadia_core; do
	d=$(diff -u --label "rtl/s2650/$n.vhd" --label "de25/rtl/${n}_a5.vhd" "rtl/s2650/$n.vhd" "de25/rtl/${n}_a5.vhd") || [ $? = 1 ]
	if [ "${1:-}" = --record ]; then mkdir -p "$D"; printf '%s\n' "$d" > "$D/$n.diff"; fi
	if [ "$d" = "$(cat "$D/$n.diff")" ]; then
		echo "ok   $n: $(printf '%s\n' "$d" | grep -c '^@@') hunks, as recorded"
	else
		echo "FAIL $n: the changes are not those of $D/$n.diff"; fail=1
	fi
	grep -q "/${n}_a5.vhd \]" de25/files_de25.qip && ! grep -q "/$n.vhd \]" de25/files_de25.qip ||
		{ echo "FAIL $n: de25/files_de25.qip does not list the copy in the original's place"; fail=1; }
done
[ $fail = 0 ] && echo "PASSED: arcadia_copies" || { echo "FAILED: arcadia_copies"; exit 1; }

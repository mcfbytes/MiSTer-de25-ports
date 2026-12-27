#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/simple_fifo_a5.v against rtl/common/simple_fifo.v, clock by clock, and planted faults that must fail. Another core
# may copy this script, its bench and the module unchanged: the two files are looked up from the repository's root.
# Needs iverilog 12, or DE25_TB_IMAGE (a container image that has it). usage: tb/de25/simple_fifo.sh [CLOCKS]
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
if ! command -v iverilog >/dev/null; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "simple_fifo.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
	exec docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/simple_fifo.sh "$@"
fi
N=${1:-1000000}
sed 's/^module simple_fifo$/module simple_fifo_ref/' rtl/common/simple_fifo.v > "$O/simple_fifo_ref.v"
grep -q '^module simple_fifo_ref' "$O/simple_fifo_ref.v" || { echo "FAILED: simple_fifo, the reference was not renamed"; exit 1; }
mk() { rm -f "$1"; iverilog -g2012 -s simple_fifo_tb -o "$1" tb/de25/simple_fifo_tb.sv "$O/simple_fifo_ref.v" "$2"; }
f=0
mk "$O/simple_fifo.vvp" de25/rtl/simple_fifo_a5.v
r=$(vvp -n "$O/simple_fifo.vvp" +n="$N"); echo "$r"; echo "$r" | grep -q '^OK' || f=1
plant() { # NAME SED: the edited module must differ, compile and be caught
	sed "$2" de25/rtl/simple_fifo_a5.v > "$O/simple_fifo_bad.v"
	if cmp -s "$O/simple_fifo_bad.v" de25/rtl/simple_fifo_a5.v; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	mk "$O/simple_fifo_bad.vvp" "$O/simple_fifo_bad.v" || { echo "FAIL fault '$1' does not compile"; f=1; return; }
	case $(vvp -n "$O/simple_fifo_bad.vvp" +n=100000 | grep -E '^(OK|BAD)$' || :) in
	BAD) echo "ok   fault caught: $1" ;;
	OK) echo "FAIL fault '$1' not caught"; f=1 ;;
	*) echo "FAIL fault '$1': no verdict"; f=1 ;;
	esac
}
plant "no bypass" "s/byp <= we \& (wr_index == rd_next)/byp <= 1'b0/"
plant "a read index that forgets sclr" 's/(!rst_n | sclr) ?/(!rst_n) ?/'
plant "no write while full, with a read" 's/wrreq \& (~full | rdreq)/wrreq \& ~full/'
[ $f = 0 ] && echo "PASSED: simple_fifo" || { echo "FAILED: simple_fifo"; exit 1; }

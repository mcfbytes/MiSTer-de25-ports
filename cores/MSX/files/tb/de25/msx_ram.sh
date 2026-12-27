#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/msx_ram_a5.sv and the DE25 form of wave_ram (scc_wave.sv) against the DE10's behaviour (msx_ram_tb.sv). The MLABs
# read the inverted byte on the clock after a write to it, as no_rw_check allows. Two controls: without a bypass it must fail.
# usage: tb/de25/msx_ram.sh [BASE]   (default 0aac8a5, upstream)   needs verilator 5 (--timing)   env: DE25_TB_OUT, DE25_TB_BASEDIR (upstream's tree)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "msx_ram.sh: needs verilator" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/msx_ram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
SCC=rtl/peripheral/SOUND/scc_wave.sv
base() { if [ -n "${DE25_TB_BASEDIR:-}" ]; then cat "$DE25_TB_BASEDIR/$SCC"; else git show "${1:-0aac8a5}:$SCC"; fi; }
base "$@" > "$out/base.sv"; [ -s "$out/base.sv" ] || { echo "FAILED: msx_ram, no upstream text"; exit 1; }
sed -n '/^module wave_ram/,/^endmodule/p' "$out/base.sv" | sed 's/^module wave_ram/module wave_ram_de10/' > "$out/de10.sv"
sed -n '/^module wave_ram/,/^endmodule/p' $SCC | sed \
	-e 's/ram_a = mem_a\[adr_a\]/ram_a = last_we \&\& last_adr == adr_a ? ~last_dat : mem_a[adr_a]/' \
	-e 's/ram_b = mem_b\[iadr_b\]/ram_b = last_we \&\& last_adr == iadr_b ? ~last_dat : mem_b[iadr_b]/' > "$out/de25.sv"
[ "$(grep -c '~last_dat' "$out/de25.sv")" = 2 ] || { echo "FAILED: msx_ram, wave_ram's reads were not found"; exit 1; }
one() { # NAME SCC RAM
	verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style +define+MISTER_DE25 --top-module msx_ram_tb -Mdir "$out/$1" \
		tb/de25/msx_ram_tb.sv "$out/de10.sv" "$2" "$3" de25/rtl/ram_a5.sv > "$out/$1.log" 2>&1 || { cat "$out/$1.log"; echo "FAILED: msx_ram, $1 did not build"; exit 1; }
	"$out/$1/Vmsx_ram_tb" | grep '^PASS\|^FAIL'
}
fail=0
r=$(one real "$out/de25.sv" de25/rtl/msx_ram_a5.sv); echo "$r"; case $r in PASS*) ;; *) fail=1;; esac
sed 's/^assign q = wr_q ? data_q : ram_q;/assign q = ram_q;/' de25/rtl/msx_ram_a5.sv > "$out/s.sv"
sed 's/^assign q_b = .*last_dat : ram_b;/assign q_b = ram_b;/' "$out/de25.sv" > "$out/w.sv"
for c in "spram $out/de25.sv $out/s.sv" "wave $out/w.sv de25/rtl/msx_ram_a5.sv"; do
	# shellcheck disable=SC2086
	r=$(one $c); echo "control, no bypass, $r"; case $r in FAIL*) ;; *) fail=1;; esac
done
if [ $fail = 0 ]; then echo "PASSED: msx_ram"; else echo "FAILED: msx_ram"; exit 1; fi

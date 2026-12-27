#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/md_ram_a5.sv against the DE10's altsyncram behaviour (tb/de25/md_ram_tb.sv), as built and with the M20K's own
# read-during-write answer X (MD_A5_RDW_X); each planted fault must fail.
# usage: tb/de25/md_ram.sh   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/md_ram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
python3 -I - "$out" <<'PY'
import re, sys
d = []
for a, v in re.findall(r'^([0-9A-F]+):([0-9A-F\s]+);', open('rtl/mboot.mif').read(), re.M):
    assert int(a, 16) == len(d); d += v.split()
assert len(d) == 16384
open(sys.argv[1] + '/mif.hex', 'w').write('\n'.join(d))
h = open('de25/rtl/mboot.hex').read().split(); h[9000] = '%02X' % (int(h[9000], 16) ^ 1)
open(sys.argv[1] + '/bad.hex', 'w').write('\n'.join(h))
PY
sed "s#mif\.hex#$out/mif.hex#" tb/de25/md_ram_tb.sv > "$out/tb.sv"
one() { run "iverilog -g2012 -s md_ram_tb -o $out/a.vvp $2 $out/tb.sv tb/de25/md_syncram_model.sv $1 && vvp -n $out/a.vvp" > "$out/log" 2>&1 || :; grep -q '^PASS' "$out/log"; }
D=de25/rtl/md_ram_a5.sv; fail=0; n=0
for d in "" "-DMD_A5_RDW_X"; do one $D "$d" || fail=1; echo "${d:-plain}: $(grep '^PASS\|^FAIL\|rror' "$out/log" | head -3)"; done
while IFS='|' read -r name expr; do
	n=$((n + 1)); sed "$(echo "$expr" | sed "s#OUT#$out#")" $D > "$out/f.sv"
	if cmp -s $D "$out/f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one "$out/f.sv" "-DMD_A5_RDW_X"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$out/log"; then echo "ok   fault $name: $(grep -m1 '^FAIL' "$out/log")"; else echo "FAIL fault $name: did not run"; cat "$out/log" | head -3; fail=1; fi
done <<'F'
no_forward|s/assign q_a = sa ? fa : qa_raw/assign q_a = qa_raw/
no_forward_sp|s/assign q = we_q ? d_q : q_raw/assign q = q_raw/
lanes_swapped|s/addr_a\[0\] ? 2'b10 : 2'b01/addr_a[0] ? 2'b01 : 2'b10/
lane_now|s/always @(posedge clk) sel <= addr_a\[0\]/always @* sel = addr_a[0]/
byte_enables|s/WIDE_A ? be_a :/WIDE_A ? 2'b11 :/
vram_enables|s/.byteena_a (be)/.byteena_a (32'hFFFFFFFF)/
mlab_late|s/^assign q = mem\[ra\];/reg [DW-1:0] qq; always @(posedge clk) qq <= mem[ra]; assign q = qq;/
boot_byte|s@de25/rtl/mboot.hex@OUT/bad.hex@
F
[ $fail = 0 ] && echo "PASSED: md_ram, $n planted faults caught" || { echo "FAILED: md_ram"; exit 1; }

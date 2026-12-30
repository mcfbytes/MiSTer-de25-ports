#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The small DE25 parts beside the DE10's own (snk_ram_tb.sv); the generated FM chip is the generator's; then planted faults that must fail.
# usage: tb/de25/snk_ram.sh   needs iverilog and ghdl, and upstream's sys/scanlines.v from the history; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/snk_ram; mkdir -p "$O/w"; O=$(cd "$O" && pwd)
fail=0
[ ! -f de25/rtl/jtopl_ce.v ] || { python3 -B -I tb/de25/ikari_jtopl.py --check && echo "ok   jtopl_ce.v is what its generator writes"; } || { echo "FAIL jtopl_ce.v is not what its generator writes"; fail=1; }
for f in math segment download_buffer; do tr -d '\r' < rtl/mem/$f.vhd > "$O/w/$f.vhd"; done
net() {   # NAME GENERICS UNIT
	# shellcheck disable=SC2086
	ghdl --synth --std=08 -frelaxed --workdir="$O/w" $2 --out=verilog "$O/w/math.vhd" "$O/w/$3.vhd" -e "$3" 2> "$O/w/err" | sed "s/^module $3\$/module $1/"
}
ST=; grep -qi REGISTER_REQUEST rtl/mem/segment.vhd && ST=-DSTAGE
{ net segment16 "-gROM_ADDR_WIDTH=17 -gROM_DATA_WIDTH=16 -gROM_OFFSET=262144" segment
  net segment8 "-gROM_ADDR_WIDTH=17 -gROM_DATA_WIDTH=8 -gROM_OFFSET=655360" segment
  net segment32 "-gROM_ADDR_WIDTH=20 -gROM_DATA_WIDTH=32 -gROM_OFFSET=1048576 ${ST:+-gREGISTER_REQUEST=1}" segment
  net download_buffer4 "-gSIZE=4" download_buffer; } > "$O/ref.v"
[ "$(grep -cE '^module (segment(16|8|32)|download_buffer4)' "$O/ref.v")" = 4 ] || { cat "$O/w/err"; echo "FAIL snk_ram: the netlists"; exit 1; }
UP=$(git log --format=%H --reverse -- sys/scanlines.v | head -1)
git show "$UP:sys/scanlines.v" | sed 's/^module scanlines /module scanlines_up /' > "$O/up.v"
grep -q '// black' "$O/up.v" || { echo "FAIL snk_ram: upstream's scanlines.v was not found"; exit 1; }
cat de25/rtl/snk_ram_a5.sv de25/rtl/snk_rom_a5.sv de25/rtl/snk_black_lines.sv > "$O/dut.sv"
run() { iverilog -g2012 $ST -s snk_ram_tb -o "$O/t.vvp" tb/de25/snk_ram_tb.sv tb/de25/snk_dpram.v "$O/ref.v" "$O/up.v" "$1" > "$O/t.err" 2>&1 || { head -20 "$O/t.err"; echo "FAIL snk_ram: does not compile"; exit 1; }
	timeout 900 vvp -n "$O/t.vvp" > "$O/t.log" 2>&1 || true; }
run "$O/dut.sv"; grep -v finish "$O/t.log" || true; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/dut.sv" > "$O/f.sv"; cmp -s "$O/dut.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL snk_ram' "$O/t.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
a write gives the old word|s/assign q_a = wrote \? word : old;/assign q_a = old;/
the video's copy not written|s/(video \(\.clk\(clk\), \.we\()we/\11'b0/
a CPU's write without its enable|s/we = ce_a \& wren_a/we = wren_a/
the ROM read on every clock|s/if \(re\) q <=/q <=/
the second writer's word lost|s/we = wea \| wren_b;/we = wea;/
a segment that never keeps a word|s/full    <= 1'b1;/full    <= 1'b0;/
a request while one is under way|s/!\(pending \|\| ctrl_hit\)/!ctrl_hit/
the buffer's bytes the other way round|s/dout\[\{~counter\}/dout[counter/
the black lines not aligned by the frame|s/if \(old_vs \&\& !vs\) dark <= 0;//
F
[ $fail = 0 ] && echo "snk_ram: PASS" || { echo "snk_ram: FAIL"; exit 1; }

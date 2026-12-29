#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top, sys_top_de25 and GBA.sv under GBA_DE25.qsf's macros (release) and with its levers, gba_top a stub.
# usage: gba_elab.sh [release] [levers]   needs ghdl, and Icarus 12 or 13, or an image with it (DE25_TB_IMAGE, used first)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}
ARMS=${*:-release levers}
mkdir -p "$O"
if [ -z "${DE25_TB_INNER:-}" ]; then
	if command -v ghdl >/dev/null && { [ ! -f "$O/ascal_nl.v" ] || [ sys/ascal.vhd -nt "$O/ascal_nl.v" ]; }; then
		ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
			-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
			-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v.tmp" 2> "$O/ascal_nl.err" && mv "$O/ascal_nl.v.tmp" "$O/ascal_nl.v"
	fi
	# Icarus 14's development builds refuse the framework's hps_io.sv
	if [ -n "${DE25_TB_IMAGE:-}" ] || ! iverilog -V 2>/dev/null | grep -q 'version 1[23]\.'; then
		[ -n "${DE25_TB_IMAGE:-}" ] || { echo "tb/de25/gba_elab.sh: needs Icarus Verilog 12 or 13, or DE25_TB_IMAGE" >&2; exit 2; }
		case "$O" in /*) M="-v $O:$O";; *) M="";; esac   # an output directory outside the tree
		# shellcheck disable=SC2086
		exec docker run --rm --cpus 1 --memory 6g $M -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w \
			"$DE25_TB_IMAGE" sh tb/de25/gba_elab.sh $ARMS
	fi
fi
[ -f "$O/ascal_nl.v" ] || { echo "tb/de25/gba_elab.sh: DID NOT RUN: no $O/ascal_nl.v (GHDL on the host makes it)" >&2; exit 2; }
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"

# bench copies, as tb/de25/top.sh makes them: ddr_svc with ram_bcnt a reg, osd.v with zeroed registers, ascal's netlist
# hq2x.sv's table is an array assignment, which Icarus lacks: its header alone, the output tied off
{ sed -n '/^module Hq2x/,/);/p' sys/hq2x.sv; echo 'localparam DWIDTH = HALF_DEPTH ? 11 : 23; assign outpixel = 0; endmodule'; } > "$O/hq2x_tb.sv"
# video_freak leaves a divider's last positional port out, which Icarus refuses
sed 's/div_num,div_den,div_res);/div_num,div_den,div_res,);/' sys/video_freak.sv > "$O/video_freak_tb.sv"
sed 's/^\(\toutput\)  \[7:0\] ram_bcnt,/\1 reg [7:0] ram_bcnt,/' sys/ddr_svc.sv > "$O/ddr_svc_tb.sv"
# Icarus cannot elaborate .sd_lba('{sd_lba}) and .sd_buff_din('{...}); the copy drops both
python3 -I - GBA.sv "$O/GBA.sv" <<'PYEOF'
import re, sys
t, n = re.subn(r"\.(sd_lba|sd_buff_din)\('\{.*\}\),", '', open(sys.argv[1]).read())
assert n == 2, n
open(sys.argv[2], 'w').write(t)
PYEOF
python3 -I - sys/osd.v "$O/osd_tb.v" "$O/ascal_nl.v" "$O/ascal_wrap.sv" <<'PYEOF'
import re, sys
src, dst, nl, wrap = sys.argv[1:5]
def z(m):
    names = [n.strip() for n in m.group(3).split(',')]
    if any('=' in n or '[' in n for n in names): return m.group(0)
    return m.group(1) + m.group(2) + ', '.join(n + ' = 0' for n in names) + ';'
open(dst, 'w').write(re.sub(r'^(\s*(?:\(\*[^*]*\*\)\s*)?reg\s+)((?:\[[^\]]+\]\s*)?)([\w\s,]+);', z, open(src).read(), flags=re.M))
s = open(nl).read()
if re.search(r'^module ascal\b', s, re.M):
    s = re.sub(r'^module ascal\b', 'module ascal_nl', s, count=1, flags=re.M)
    s = re.sub(r"(\d+)'b[Xx]\b", r"\1'b0", s)
    open(nl, 'w').write(s)
hdr = re.search(r'^module ascal_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
ports = [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
w = ['`timescale 1ns/1ps', 'module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "",',
     '  DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (']
w.append(',\n'.join('  %s wire %s %s' % p for p in ports))
w.append(');')
w.append('ascal_nl nl(%s);' % ', '.join('.%s(%s)' % (p[2], p[2]) for p in ports))
w.append('endmodule')
open(wrap, 'w').write('\n'.join(w) + '\n')
PYEOF

# gba_top's Verilog stub: directions and widths from the VHDL entity (an integer range as its bits)
python3 -I - de25/rtl/vhdl/gba_top.vhd "$O/gba_top_stub.sv" <<'PYEOF'
import re, sys
src, dst = sys.argv[1:3]
t = re.sub(r'--[^\n]*', '', open(src, errors='replace').read())
body = re.search(r'\bentity\s+gba_top\s+is\b(.*?)\bend\s+(?:entity\s*)?(?:gba_top)?\s*;', t, re.I | re.S).group(1)
i = re.search(r'\bport\s*\(', body, re.I).end(); d = 1; j = i
while d:
    d += {'(': 1, ')': -1}.get(body[j], 0); j += 1
items, depth, cur = [], 0, ''
for ch in body[i:j - 1]:
    depth += {'(': 1, ')': -1}.get(ch, 0)
    if ch == ';' and depth == 0: items.append(cur); cur = ''
    else: cur += ch
items.append(cur)
ports = []
for it in items:
    m = re.match(r'\s*([\w\s,]+?)\s*:\s*(inout|in|out|buffer)\s+(.*?)(?::=.*)?$', it.strip(), re.I | re.S)
    if not m: continue
    rng = re.search(r'\(\s*(\d+)\s+(downto|to)\s+(\d+)\s*\)', m.group(3), re.I)
    w = '[%s:%s] ' % ((rng.group(1), rng.group(3)) if rng.group(2).lower() == 'downto' else (rng.group(3), rng.group(1))) if rng else ''
    ir = re.search(r'integer\s+range\s+0\s+to\s+(\d+)', m.group(3), re.I)
    if ir: w = '[%d:0] ' % (int(ir.group(1)).bit_length() - 1)
    elif re.search(r'integer', m.group(3), re.I): w = '[31:0] '
    elif not rng: assert '(' not in m.group(3), it
    for n in m.group(1).split(','):
        ports.append(({'in': 'input', 'out': 'output', 'inout': 'inout', 'buffer': 'output'}[m.group(2).lower()], w, n.strip()))
g = re.search(r'\bgeneric\s*\((.*?)\)\s*;\s*port\b', body, re.I | re.S)
gens = re.findall(r'(\w+)\s*:(?!=)', g.group(1)) if g else []
o = ['// generated by tb/de25/gba_elab.sh', 'module gba_top #(%s) (' % ', '.join('parameter %s = 1\'b0' % n for n in gens)]
o.append(',\n'.join('  %s wire %s%s' % p for p in ports)); o.append(');')
for d, w, n in ports:
    if d == 'output': o.append('assign %s = 0;' % n)
o.append('endmodule')
open(dst, 'w').write('\n'.join(o) + '\n')
PYEOF

# the framework's one-output de25_pll_core stub becomes the core's three outputs
python3 -I - tb/de25/de25_stubs.sv "$O/de25_stubs_gba.sv" <<'PYEOF'
import re, sys
t = open(sys.argv[1]).read()
t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', t, flags=re.M | re.S)
assert n == 1
t = t.replace('`default_nettype wire', '')
t += """module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1,
	output wire outclk_2, output wire locked);
assign outclk_0 = refclk; assign outclk_1 = refclk; assign outclk_2 = refclk; assign locked = 1'b1;
endmodule
`default_nettype wire
"""
open(sys.argv[2], 'w').write(t)
PYEOF

SRC="$O/de25_stubs_gba.sv tb/de25/lp4b_emif_stub.sv tb/de25/hps_subsys_bfm.sv tb/de25/audio_out_stub.sv de25/de25_top.sv
 sys/de25/sys_top_de25.sv sys/de25/de25_rst_sync.sv sys/de25/de25_fb_regs.sv sys/de25/hps_lw_bridge_a5.sv
 sys/de25/axi4_answer_all.sv sys/de25/lw_gp.sv sys/lw_cdc.sv sys/lw_sys_window.sv sys/lw_pad.sv sys/lw_evt.sv
 sys/lw_sector.sv sys/lw_lane.sv sys/lw_osd.sv sys/lw_blk_mux.sv sys/hps_io.sv
 sys/de25/de25_f2h_ocram.sv sys/hps_ocram_master.sv sys/ocram_axi.sv sys/ocram_arb.sv sys/ocram_evt_wr.sv
 sys/hps_ocram_rx.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_mnt_wr.sv sys/ocram_osd_wr.sv
 sys/ocram_blk_req.sv sys/de25/de25_fb_scan.sv sys/de25/de25_hdmi_out.sv sys/de25/ddr_axi4.sv sys/de25/de25_lp4b.sv
 sys/de25/de25_ddram_split.sv sys/de25/de25_vbuf_route.sv sys/de25/de25_sdram_clk.sv sys/de25/de25_h2f_ram.sv
 sys/de25/de25_pclk.sv sys/de25/de25_pll_seq.sv sys/de25/de25_vadj.sv sys/de25/de25_i2c_host.sv
 sys/de25/ddr_ll.sv sys/de25/de25_axi_join.sv sys/lw_words.sv sys/de25/de25_i2c_guard.sv sys/de25/de25_i2c_tguard.sv sys/de25/de25_fcount.sv
 sys/scanlines.v sys/shadowmask.sv sys/math.sv $O/osd_tb.v $O/ddr_svc_tb.sv $O/ascal_wrap.sv $O/ascal_nl.v
 $O/video_freak_tb.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v $O/hq2x_tb.sv
 $O/GBA.sv rtl/sdram.sv rtl/ddram.sv rtl/savestate_ui.sv de25/rtl/gba_fbw.sv de25/rtl/ram_a5.sv de25/rtl/pll.sv $O/gba_top_stub.sv"
TXPS=$(sed -n 's/^PIX_TX_PS=\([0-9][0-9]*\)$/\1/p' de25/ip/make-ip.sh)
# the qsf's macros, and its commented levers
BASE="-DDE25_PIX_TX_PS=$TXPS $(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\(.*\)"$/-D\1/p' GBA_DE25.qsf | tr '\n' ' ')"
LEVERS=$(sed -n 's/^#set_global_assignment -name VERILOG_MACRO "\(.*\)"$/-D\1/p' GBA_DE25.qsf | tr '\n' ' ')
rc=0
for arm in $ARMS; do
	case "$arm" in
		release) D="$BASE";;
		levers) D="$BASE $LEVERS";;
		*) echo "gba_elab: unknown arm $arm" >&2; exit 2;;
	esac
	# shellcheck disable=SC2086
	if ! iverilog -g2012 -Wimplicit $D -I . -I "$O" -I sys/de25 -I sys -s de25_top -o "$O/gba_elab_$arm.vvp" $SRC \
			> "$O/gba_elab_$arm.err" 2>&1; then
		echo "FAIL elab $arm: compile ($O/gba_elab_$arm.err)"; grep -E 'error|syntax' "$O/gba_elab_$arm.err" | head -15 | sed 's/^/  /'; rc=1; continue
	fi
	if grep -q 'implicit definition' "$O/gba_elab_$arm.err"; then
		echo "FAIL elab $arm: an implicit net:"; grep 'implicit definition' "$O/gba_elab_$arm.err" | sort -u | head | sed 's/^/  /'; rc=1; continue
	fi
	echo "PASS elab $arm"
done
[ "$rc" = 0 ] && echo "PASSED: gba_elab ($ARMS)" || echo "FAILED: gba_elab"
exit $rc

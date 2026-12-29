#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The extra sprites' bus (sprites_extra.v, sprites_extra_store.v): the DE10 text with its tri-state nets beside the DE25
# form, one random input stream. The bus counts only where spr_found is 1, as in video.v. Then two planted faults.
# usage: tb/de25/sgb_spr.sh   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/sgb_spr; G=rtl/chip/SGB/GB
command -v iverilog >/dev/null 2>&1 || { echo "tb/de25/sgb_spr.sh: needs Icarus Verilog (iverilog, vvp)" >&2; exit 2; }
mkdir -p "$O"
for f in sprites_extra sprites_extra_store; do
	iverilog -E -o "$O/$f.old" "$G/$f.v"
	sed 's/\bsprites_extra_store\b/o_store/;s/^module sprites_extra /module o_extra /' "$O/$f.old" > "$O/$f.old.v"
done
cat > "$O/tb.v" <<'V'
module tb;
reg clk = 0; always #5 clk = ~clk;
integer rs = 1, c, n = 0, hit = 0, known = 0, bad = 0;
reg ce = 1, eend = 0, ec = 0, er = 1, s16 = 0, w = 0; reg [5:0] oi = 0; reg [3:0] sc = 0; reg [7:0] l = 0, h = 0, v = 0, x = 0, t = 0;
wire [24:0] bo, bn; wire [29:0] co, cn;
`define P(b, c) .clk(clk), .ce(ce), .extra_spr_en(1'b1), .oam_eval_end(eend), .oam_eval_clk(ec), .oam_eval_reset(er), .size16(s16), \
	.oam_index(oi), .sprite_cnt(sc), .oam_l_q(l), .oam_h_q(h), .v_cnt(v), .h_cnt(x), .extra_wait(w), .tile_data_in(t), \
	.oam_eval_extra(c[0]), .oam_extra_addr(c[7:1]), .spr_fetch_attr(c[15:8]), .tile_fetch(c[16]), .tile_addr(c[28:17]), .spr_found(c[29]), \
	.spr_tile0(b[7:0]), .spr_tile1(b[15:8]), .spr_cgb_pal(b[18:16]), .spr_index(b[22:19]), .spr_pal(b[23]), .spr_prio(b[24])
o_extra a(`P(bo, co));
sprites_extra b(`P(bn, cn));
initial begin
	repeat (4) @(posedge clk); er = 0;
	for (c = 0; c < 200000; c = c + 1) begin
		@(posedge clk); #1;
		ce = ($random(rs) & 7) != 0; ec = $random(rs); eend = ($random(rs) & 7) == 0; er = ($random(rs) & 127) == 0; s16 = $random(rs);
		oi = $random(rs); sc = ($random(rs) & 7) ? 10 : $random(rs); w = ($random(rs) & 3) == 0; t = $random(rs);
		l = $random(rs) & 15; h = $random(rs) & 15; v = $random(rs) & 7; x = $random(rs) & 15;
		#3; if (c < 8) continue; n = n + 1;
		if (co[0] !== cn[0] || (c > 500 && co !== cn)) bad = bad + 1;
		if (cn[29] === 1'b1) begin
			hit = hit + 1;
			if (^bo !== 1'bx) begin known = known + 1; if (bo !== bn) bad = bad + 1; end
		end else if (bn !== 25'd0) bad = bad + 1;
	end
	$display("%0d compares, %0d with a sprite found, %0d of them defined in the old text, %0d wrong", n, hit, known, bad);
	if (bad == 0 && known > 5000) $display("PASS"); else $display("FAIL");
	$finish;
end
endmodule
V
run() { # NAME STORE EXTRA
	iverilog -g2012 -DMISTER_DE25 -s tb -o "$O/$1.vvp" "$O/tb.v" "$O/sprites_extra.old.v" "$O/sprites_extra_store.old.v" "$2" "$3" > "$O/$1.cc" 2>&1 || { cat "$O/$1.cc"; return 1; }
	vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 </dev/null || :
	grep -q '^PASS' "$O/$1.log"
}
fails=0; S=$G/sprites_extra_store.v; X=$G/sprites_extra.v
if run good $S $X; then echo "ok   $(grep compares "$O/good.log")"; else echo "FAIL $(grep compares "$O/good.log")"; fails=1; fi
sed "s/x_match ? pal     : 1'b0/x_match ? pal     : 1'b1/" $S > "$O/f1.v"; sed 's/ | st_tile1\[5\]//' $X > "$O/f2.v"
for a in "idle_high $O/f1.v $X $S" "store_lost $S $O/f2.v $X"; do
	# shellcheck disable=SC2086
	set -- $a
	if cmp -s "$2" "$4" || cmp -s "$3" "$4"; then echo "FAIL fault $1: the edit matched nothing"; fails=$((fails + 1)); continue; fi
	if run "f_$1" "$2" "$3"; then echo "FAIL fault $1: not caught"; fails=$((fails + 1))
	elif grep -q '^FAIL' "$O/f_$1.log"; then echo "ok   fault $1: caught ($(grep compares "$O/f_$1.log"))"
	else echo "FAIL fault $1: did not run"; fails=$((fails + 1)); fi
done
[ $fails -eq 0 ] && echo "PASSED: sgb_spr, 2 planted faults caught" || { echo "FAILED: sgb_spr ($fails)"; exit 1; }

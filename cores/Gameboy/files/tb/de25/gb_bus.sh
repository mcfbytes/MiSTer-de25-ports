#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The buses that were tri-state nets on the DE10 (rtl/mappers/mapper_bus.vh, rtl/sprites_extra*.v): the text of BASE, with
# its tri0/tri1 nets, beside this tree's under MISTER_DE25, both on the same random inputs. mappers: every mapper enabled
# in turn and none; sprites_extra: random lines of sprites. Each output bit the old text defines must be equal. A bit it
# leaves unknown (two extra sprites with other data at one place) is counted, not compared: the port gives their OR.
# sprite_lines: rtl/sprites.v fetches whole lines of sprites as video.v drives it (random OAM and extra_wait): where a pixel
# is drawn (h_cnt 1 to 167) at most one extra sprite store may answer, so the OR never joins two.
# Then each planted fault must fail.
# usage: tb/de25/gb_bus.sh [BASE]   (default f6796f3; needs Icarus Verilog)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
BASE=${1:-f6796f3}
O=${DE25_TB_OUT:-tb/out/de25}/gb_bus
rm -rf "$O"; mkdir -p "$O/old" "$O/new/rtl/mappers"; O=$(cd "$O" && pwd)
M=$(cd rtl/mappers && ls ./*.v ./*.sv | grep -v megaswizzle)
for f in $M; do git show "$BASE:rtl/mappers/${f#./}" > "$O/old/${f#./}"; done
for f in sprites_extra.v sprites_extra_store.v; do git show "$BASE:rtl/$f" > "$O/old/$f"; cp "rtl/$f" "$O/new/rtl/"; done
cp rtl/mappers/* "$O/new/rtl/mappers/"
python3 -I - "$O" <<'PYEOF'
import glob, os, re, sys
O = sys.argv[1]
old = sorted(glob.glob(O + '/old/*'))
names = sorted({n for f in old for n in re.findall(r'^\s*module\s+(\w+)', open(f).read(), re.M)}, key=len, reverse=True)
for f in old:
    s = open(f).read()
    for n in names: s = re.sub(r'^(\s*(?:module\s+)?)%s(\s*(?:#\(|\(|$|[a-z_]+\w*\s*\())' % n, r'\1o_%s\2' % n, s, flags=re.M)
    # Icarus wants a declaration above its use: the plain ones move below their module's port list
    def hoist(m):
        d = re.findall(r'^(?:reg|wire|logic)\b[^=;\n(]*;', m.group(3), re.M)
        return m.group(1) + m.group(2) + '\n' + '\n'.join(d) + re.sub(r'^(?:reg|wire|logic)\b[^=;\n(]*;', '', m.group(3), flags=re.M)
    if 'sprites' not in f: s = re.sub(r'^(\s*module\b)(.*?\);)(.*?^endmodule)', hoist, s, flags=re.M | re.S)
    open(f, 'w').write(s)
def ports(f, m):
    s = re.sub(r'//[^\n]*', '', open(f).read()); s = s[re.search(r'module\s+%s\b' % m, s).end():]; s = s[:s.index(');')]
    return re.findall(r'\b(input|output)\s+(?:reg\s+|wire\s+)?(\[[^\]]+\])?\s*(\w+)', s)
def tb(m, f, stim, extra):
    p = ports(f, m); t = ['`timescale 1ns/1ps', 'module tb_%s;' % m, 'integer rs = 1, i, n = 0, bad = 0, nx = 0, nc = 0;']
    for d, w, n in p:
        t.append('reg %s %s = 0;' % (w, n) if d == 'input' else 'wire %s o_%s, n_%s;' % (w, n, n))
    con = lambda x: ', '.join('.%s(%s)' % (n, n if d == 'input' else x + n) for d, w, n in p)
    t += ['o_%s old_u(%s);' % (m, con('o_')), '%s new_u(%s);' % (m, con('n_')), extra,
          'task cmp; begin n = n + 1;']
    for d, w, n in p:
        if d == 'output':
            t.append('for (i = 0; i < $bits(o_%s); i = i + 1) begin if (((o_%s >> i) & 1\'b1) === 1\'bx) nx = nx + 1; else begin nc = nc + 1; if (((o_%s >> i) & 1\'b1) !== ((n_%s >> i) & 1\'b1)%s) begin bad = bad + 1; if (bad < 10) $display("%s %%0t bit %%0d old %%h new %%h", $time, i, o_%s, n_%s); end end end' % (n, n, n, n, GATE.get(n, ''), n, n, n))
    t += ['end endtask', stim, 'endmodule']
    open(O + '/tb_%s.v' % m, 'w').write('\n'.join(t) + '\n')
    return p
GATE = {}
mp = ports('rtl/mappers/mappers.v', 'mappers')
en = 'mbc1 mbc2 mbc3 mbc5 mbc6 mbc7 mmm01 huc1 huc3 gb_camera tama rocket sachen wisdom_tree mani161 megaduck'.split()
assert all(any(n == e for _, _, n in mp) for e in en)
skip = en + ['clk_sys', 'reset', 'savestate_load', 'cart_wr', 'cart_rd', 'ce_cpu', 'ce_cpu2x', 'bk_wr', 'bk_rtc_wr', 'cart_addr', 'ce_32k', 'nCS']
rnd = ' '.join('%s <= {$random(rs), $random(rs)};' % n for d, w, n in mp if d == 'input' and n not in skip)
stim = '''always #5 clk_sys = ~clk_sys;
integer k, c, hit = 0;
initial begin
	for (k = 0; k <= %d; k = k + 1) begin
		{%s} = k == %d ? 0 : 1 << k;
		%s
		reset = 1; savestate_load = 0; repeat (6) @(posedge clk_sys); reset = 0;
		for (c = 0; c < 6000; c = c + 1) begin
			@(posedge clk_sys); #1;
			if (c %% 200 == 0) begin %s end
			ce_cpu <= $random(rs); ce_cpu2x <= $random(rs); ce_32k <= ($random(rs) & 15) == 0; nCS <= $random(rs);
			cart_wr <= ($random(rs) & 3) == 0; cart_rd <= $random(rs); bk_wr <= ($random(rs) & 31) == 0; bk_rtc_wr <= ($random(rs) & 31) == 0;
			cart_addr <= ($random(rs) & 1) ? $random(rs) : ($random(rs) & 15'h6003); cart_a15 <= $random(rs) & $random(rs);
			cart_di <= ($random(rs) & 1) ? 8'h0A : $random(rs); rom_di <= $random(rs); cram_di <= $random(rs);
			savestate_load <= (c %% 1500) == 1499; reset <= (c %% 1500) == 1499;
			#3 cmp;
		end
	end
	$display("mappers: %%0d compares, %%0d bits equal, %%0d bits unknown in the old text, %%0d wrong", n, nc - bad, nx, bad);
	if (bad == 0 && nc > 10 * nx) $display("PASS"); else $display("FAIL");
	$finish;
end''' % (len(en), ', '.join(reversed(en)), len(en), rnd, rnd)
tb('mappers', 'rtl/mappers/mappers.v', stim, '')
# video.v takes these only where spr_found is 1 (its line for spr_extra_*): without it the old bus floats
GATE = {n: ' && o_spr_found === 1\'b1' for n in 'spr_tile0 spr_tile1 spr_cgb_pal spr_index spr_pal spr_prio'.split()}
stim = '''always #5 clk = ~clk;
integer c, hit = 0, known = 0;
initial begin
	extra_spr_en = 1; ce = 1; oam_eval_reset = 1; repeat (4) @(posedge clk); oam_eval_reset = 0;
	for (c = 0; c < 200000; c = c + 1) begin
		@(posedge clk); #1;
		ce <= ($random(rs) & 7) != 0; oam_eval_clk <= $random(rs); oam_eval_end <= ($random(rs) & 3) != 0; oam_eval_reset <= ($random(rs) & 255) == 0;
		size16 <= $random(rs); oam_index <= $random(rs); sprite_cnt <= ($random(rs) & 3) ? 10 : $random(rs); extra_wait <= $random(rs);
		oam_l_q <= $random(rs) & 7; oam_h_q <= $random(rs) & 7; v_cnt <= $random(rs) & 7; h_cnt <= $random(rs) & 7; tile_data_in <= $random(rs);
		#3 cmp; if (o_spr_found === 1) begin hit = hit + 1; if (^{o_spr_tile0, o_spr_tile1, o_spr_cgb_pal, o_spr_index, o_spr_pal, o_spr_prio} !== 1'bx) known = known + 1; end
	end
	$display("sprites_extra: %0d compares (%0d with a sprite found, %0d of them with all its data known), %0d bits equal, %0d unknown in the old text, %0d wrong", n, hit, known, nc - bad, nx, bad);
	if (bad == 0 && known > 2000) $display("PASS"); else $display("FAIL");
	$finish;
end'''
tb('sprites_extra', 'rtl/sprites_extra.v', stim, '')
PYEOF
cat > "$O/tb_sprite_lines.v" <<'VEOF'
`timescale 1ns/1ps
module tb_sprite_lines;
reg clk = 0; always #5 clk = ~clk;
reg rst = 0, m3 = 0, w = 0, size16 = 0, sw = 0; reg [7:0] v = 0, h = 168, sa = 0, sd = 0, td = 0;
wire found, eend;
sprites dut(.clk(clk), .ce(1'b1), .ce_cpu(1'b0), .size16(size16), .isGBC(1'b1), .sprite_en(1'b1), .lcd_on(1'b1), .v_cnt(v), .h_cnt(h),
	.sprite_fetch_c1(1'b0), .sprite_fetch_done(1'b0), .oam_fetch(m3), .oam_eval_reset(rst), .oam_eval_end(eend), .dma_active(1'b0),
	.oam_wr(1'b0), .oam_addr_in(8'd0), .oam_di(8'd0), .extra_spr_en(1'b1), .extra_wait(w), .tile_data_in(td), .spr_extra_found(found),
	.Savestate_OAMRAMAddr(sa), .Savestate_OAMRAMRWrEn(sw), .Savestate_OAMRAMWriteData(sd));
wire [5:0] mt = dut.sprites_extra.sprite_x_matches;
integer rs = 7, l, k, one = 0, two = 0, off = 0;
initial begin
	for (l = 0; l < 6000; l = l + 1) begin
		if (l % 20 == 0) for (k = 0; k < 160; k = k + 1) begin   // OAM: Y near the lines tested, X from a few places so that they repeat
			@(posedge clk); #1 sw = 1; sa = k;
			sd = (k & 3) == 0 ? 8'd16 + ($random(rs) & 7) : (k & 3) == 1 ? ((l / 20) & 1 ? $random(rs) & 31 : $random(rs)) : $random(rs);
		end
		@(posedge clk); #1 sw = 0; size16 = $random(rs); v = $random(rs) & 7; rst = 1; m3 = 0;
		@(posedge clk); #1 rst = 0; h = 0;
		while (!eend) begin @(posedge clk); #1 w = ((l / 40) & 1) && ($random(rs) & 7) == 0; td = $random(rs); end
		repeat (6) @(posedge clk);
		#1 w = 0; m3 = 1;
		for (k = 0; k < 168; k = k + 1) begin
			#2 if (found) case (mt[0] + mt[1] + mt[2] + mt[3] + mt[4] + mt[5])
				0: ; 1: one = one + 1; default: if (k == 0) off = off + 1; else begin two = two + 1; if (two < 4) $display("line %0d x %0d: %b", l, k, mt); end
			endcase
			@(posedge clk); #1 h = h + 1;
		end
	end
	$display("sprite_lines: %0d compares, %0d with one extra sprite, %0d with two; %0d with two at x 0, which is left of the screen", l * 168, one, two, off);
	if (two == 0 && one > 5000) $display("PASS"); else $display("FAIL");
	$finish;
end
endmodule
VEOF
cp rtl/sprites.v de25/rtl/gb_ram_a5.sv "$O/new/rtl/"
arm() { # NAME MODULE DIR
	# inside $3: the mapper files include rtl/mappers/mapper_bus.vh by that path
	(cd "$3" && iverilog -g2012 -DMISTER_DE25 -s "tb_$2" -o "$O/$1.vvp" "$O/tb_$2.v" "$O"/old/*.*v rtl/mappers/*.*v rtl/*.*v) > "$O/$1.cc" 2>&1 || { grep -v warning "$O/$1.cc" | head; return 1; }
	vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 </dev/null || :
	grep -q '^PASS' "$O/$1.log"
}
fails=0
for m in mappers sprites_extra sprite_lines; do
	if arm $m $m "$O/new"; then echo "ok   $(grep compares "$O/$m.log")"; else echo "FAIL $m"; tail -12 "$O/$m.log"; fails=$((fails + 1)); fi
done
nf=0
while IFS='|' read -r name m f expr; do
	nf=$((nf + 1)); rm -rf "$O/f"; cp -r "$O/new" "$O/f"
	sed "$expr" "$O/new/rtl/$f" > "$O/f/rtl/$f"
	if cmp -s "$O/new/rtl/$f" "$O/f/rtl/$f"; then echo "FAIL fault $name: the edit matched nothing"; fails=$((fails + 1)); continue; fi
	if arm "fault_$name" "$m" "$O/f"; then echo "FAIL fault $name: not caught"; fails=$((fails + 1))
	elif grep -q '^FAIL' "$O/fault_$name.log"; then echo "ok   fault $name: caught"
	else echo "FAIL fault $name: did not run"; fails=$((fails + 1)); fi
done <<'F'
idle1_is_0|mappers|mappers/mapper_bus.vh|s/^`define MAPPER_IDLE1(z) '1/`define MAPPER_IDLE1(z) '0/
idle0_is_1|mappers|mappers/mapper_bus.vh|s/^`define MAPPER_IDLE0(z) '0/`define MAPPER_IDLE0(z) '1/
spr_idle|sprites_extra|sprites_extra_store.v|s/ : 1'b0/ : 1'b1/;s/ : '0/ : '1/
x_twice|sprite_lines|sprites_extra.v|s/if (~spr_found) begin/if (1'b1) begin/
F
[ $fails -eq 0 ] && echo "PASSED: gb_bus, $nf planted faults caught" || { echo "FAILED: gb_bus ($fails)"; exit 1; }

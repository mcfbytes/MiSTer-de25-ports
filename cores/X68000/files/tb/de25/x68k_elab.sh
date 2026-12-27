#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as X68000_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as
# GHDL netlists (ascal with the build's generics; the Verilog modules X68K_top.vhd uses stay instances), stand-ins for
# the HPS, the PLLs and the clock gate.
#   verilator   the whole design: an error, an implicit net or a second driver is a failure anywhere; a truncated value, a net narrower
#               than its port, an undriven net, an open input, a latch or a loop is one in the core's own files (x68k_elab_check.py)
#   slang       emu as IEEE 1800: use before declaration and a procedural assignment to a net are errors, as in Quartus Prime Pro
#   yosys       emu with the VHDL's netlist: every bit that is used without a driver, or has two
# usage: tb/de25/x68k_elab.sh [F]   F: planted faults, each of which must fail with its own message
#        (two at a time; only the loop runs yosys's flat pass, which takes most of the 4 minutes)
#        needs GHDL 7, Verilator, yosys with slang   env: DE25_TB_OUT (default tb/out/de25); FAULT, "file|sed script" (the F arm sets it)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/x68k_elab_faults; mkdir -p "$L"; bad=0 i=0
	while IFS='|' read -r n w f s; do
		{ FAULT="$f|$s" FLAT=$([ $n = loop ] && echo 1 || echo 0) DE25_TB_OUT=$L/$n sh tb/de25/x68k_elab.sh > "$L/$n.log" 2>&1 && : > "$L/$n.passed" || rm -f "$L/$n.passed"; } < /dev/null &
		echo "$n|$w"; i=$((i + 1)); [ $((i % 2)) = 1 ] || wait
	done > "$L/list" <<'EOF'
undriven|FAIL yosys .*pll_locked_a|X68000.sv|s/\.locked(pll_locked_a),//
twice|FAIL yosys .*LED_USER|X68000.sv|s/^assign AUDIO_MIX = .*/&\nassign LED_USER = clk_sys;/
late|FAIL slang .*fdeject|X68000.sv|0,/^wire \[1:0\] fdeject;/{/^wire \[1:0\] fdeject;/d};s/^assign fdeject = .*/wire [1:0] fdeject = status[12:11];/
implicit|Warning-IMPLICIT.*clk_vreff|X68000.sv|s/\.outclk_3(clk_vref)/.outclk_3(clk_vreff)/
narrow|Warning-WIDTH.*'ioctl_dout'|X68000.sv|s/^wire  \[7:0\] ioctl_dout;/wire [6:0] ioctl_dout;/
open|Warning-PINMISSING.*X68000.sv.*'refclk'|X68000.sv|0,/\.refclk(CLK_50M),/{/\.refclk(CLK_50M),/d}
loop|FAIL yosys, .* loops|X68000.sv|s/^assign LED_USER = .*/wire lpa, lpb;\nassign lpa = lpb ^ fdd_active, lpb = lpa ^ disk_mode_r, LED_USER = lpa;/
deep|FAIL yosys .*DDRAM_CLK|de25/rtl/tvram_ddr_a5.sv|/^assign DDRAM_CLK = rclk;/d
EOF
	wait
	while IFS='|' read -r n w; do
		if [ -e "$L/$n.passed" ]; then echo "FAIL $n: not found"; bad=1
		elif grep -qE "$w" "$L/$n.log"; then echo "ok   $n: found"
		else echo "FAIL $n: failed, but without $w"; tail -3 "$L/$n.log"; bad=1; fi
	done < "$L/list"
	[ $bad = 0 ] && echo "x68k_elab faults: PASS" || { echo "x68k_elab faults: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/x68k_elab
rm -rf "$O/ghdl"; rm -f "$O/check.log" "$O/loops.log"; mkdir -p "$O/ghdl"; O=$(cd "$O" && pwd)
V=$(sed -n 's/^set_global_assignment -name VHDL_FILE .* \([^ ]*\.vhd\) \].*/\1/p' de25/files_de25.qip | sed 's#^#de25/#')
G="--std=08 -frelaxed -fsynopsys --workdir=$O/ghdl -Wno-hide"
# read as VHDL 2008, whose rules for "=" and for port maps the text needs in GHDL; 2008 reserves the names "vmode" and
# "context", so GHDL gets copies with others (the project sets no version: Quartus reads 1993, where they are free)
# GHDL 7 makes no register of mist_wr when the reset names bit 0 alone (upstream leaves out bit 1, the second drive):
# in its copy the reset names both. Nothing here depends on the reset's value
W=; for f in $V; do case $f in */diskemu_misterFDC.vhd)
	c=$O/diskemu_misterFDC.vhd; sed 's/mist_wr(bit_fd0 downto bit_fd0)<=/mist_wr(bit_fd1 downto bit_fd0)<=/' "$f" > "$c"
	[ "$(diff "$f" "$c" | grep -c '^>')" = 1 ] || { echo "FAIL x68k_elab: mist_wr's reset has changed"; exit 1; }; f=$c;; esac
	if grep -qiwE 'vmode|context' "$f"; then c=$O/$(basename "$f"); sed -E 's/\b(vmode|context)\b/\1_n/Ig' "$f" > "$c"; f=$c; fi; W="$W $f"; done; V=$W
# shellcheck disable=SC2086
ghdl -a $G $V
# shellcheck disable=SC2086
ghdl --synth $G --latches --out=verilog X68K_top > "$O/x68k.v" 2> "$O/x68k.err" || { grep -A3 error "$O/x68k.err"; echo "FAIL x68k_elab: GHDL"; exit 1; }
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i -E 's/\b(vmode|context)_n\b/\1/Ig' "$O/x68k.v"   # x68k_native_crtc's port has that name
# yosys takes no escaped name such as \bcgen[0]_x in a path; an escaped keyword (\table) stays
{ echo '`begin_keywords "1364-2005"'; perl -pe 's/\\(\w*[^\w\s]\S*)/(my $x = $1) =~ s{\W}{__}g; $x/ge' "$O/x68k.v"; echo '`end_keywords'; } > "$O/x68k_y.v"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL; the core's PLLs and its clock selector
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
cat > "$O/pll_core.sv" <<'EOF'
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire outclk_3, output wire locked);
assign {outclk_0, outclk_1, outclk_2, outclk_3} = {4{refclk}};
assign locked = ~rst;
endmodule
module de25_pll_vid(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire outclk_1,
	output wire locked);
assign {outclk_0, outclk_1} = {2{refclk}};
assign locked = permit_cal & ~rst;
endmodule
module de25_pll_vid_alt(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign {outclk_0, locked} = {refclk, ~rst};
endmodule
module de25_pll_vid_alt2(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign {outclk_0, locked} = {refclk, ~rst};
endmodule
module de25_clkmux4(input wire inclk0x, input wire inclk1x, input wire inclk2x, input wire inclk3x, input wire [1:0] clkselect,
	input wire ena, output wire outclk);
wire [3:0] c = {inclk3x, inclk2x, inclk1x, inclk0x};
assign outclk = c[clkselect] & ena;
endmodule
// the block RAM primitive under ram_a5.sv, its ports only
module altera_syncram #(parameter operation_mode = "", width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 8, widthad_b = 8, numwords_b = 256,
	address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "", clock_enable_input_a = "",
	clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "", read_during_write_mode_port_a = "",
	read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, clock1, wren_a, input wire [widthad_a-1:0] address_a, input wire [widthad_b-1:0] address_b,
	input wire [width_a-1:0] data_a, output wire [width_a-1:0] q_a, output wire [width_b-1:0] q_b);
assign q_a = data_a; assign q_b = 0;
endmodule
EOF
python3 -B -I - "$O" <<'EOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('X68000_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL x68k_elab: missing %s' % missing)
if os.environ.get('FAULT'):
    import subprocess
    name, script = os.environ['FAULT'].split('|', 1)
    new = subprocess.run(['sed', script, name], capture_output=True, text=True, check=True).stdout
    if name not in hdl or new == open(name).read(): sys.exit('FAIL x68k_elab: the fault changes nothing')
    copy = os.path.join(O, 'fault', name)     # the same path below O, so that the filters by file name still hold
    os.makedirs(os.path.dirname(copy), exist_ok=True)
    open(copy, 'w').write(new)
    hdl = [copy if f == name else f for f in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('x68k_elab: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
EOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
fail=0
# one unpacked structure of fx68k is assigned in both ways, which Verilator refuses; packed it has the same bits
X=$(grep 'rtl/FX68K/fx68k\.sv$' "$O/files"); mkdir -p "$O/m/rtl/FX68K"
python3 -I - "$X" "$O/m/rtl/FX68K/fx68k.sv" <<'EOF'
import sys
t = open(sys.argv[1], newline='').read(); a = t.rindex('typedef struct {', 0, t.index('} s_nanod;'))
open(sys.argv[2], 'w', newline='').write(t[:a] + 'typedef struct packed {' + t[a + 16:])
EOF
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv tb/de25/lp4b_emif_stub.sv "$O/fw_stubs.sv" "$O/pll_core.sv" \
	$(sed "s#.*rtl/FX68K/fx68k\.sv\$#$O/m/rtl/FX68K/fx68k.sv#" "$O/files") "$O/x68k_y.v" "$O/ascal.v" > "$O/lint.log" 2>&1 || true
grep -q '%Warning' "$O/lint.log" || { echo "FAIL x68k_elab: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|PINNOTFOUND|BLKANDNBLK|MODDUP)' "$O/lint.log" |
	grep -vE "MULTIDRIVEN: ([^: ]*/m/)?rtl/FX68K/fx68k\.sv:.*'(Nanod|Irdecod|[^']*\.excUnit\.regs68[LH])'" || true)   # different fields; the registers' zeros of an initial block. slang and yosys know both
[ -z "$bad" ] || { echo "FAIL x68k_elab verilator:"; echo "$bad" | head -30; fail=1; }
python3 -I tb/de25/x68k_elab_check.py "$O/lint.log" || fail=1
# emu alone, a second time: Verilator reports neither a name used above its declaration nor a net that two assigns drive
SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/fw_stubs.sv $O/pll_core.sv $O/x68k_y.v"
# yosys-slang takes no non-blocking assignment in an initial block (fx68k's zeros) and no register written in both ways (video_freak)
mkdir -p "$O/y"; sed "s/\(regs68[LH]\[i\]\) <= '0;/\1 = '0;/; s#(\"\(micro\|nano\)rom.mem\"#(\"rtl/FX68K/\1rom.mem\"#" "$X" > "$O/y/fx68k.sv"
[ "$(diff "$X" "$O/y/fx68k.sv" | grep -c '^>')" = 4 ] || { echo "FAIL x68k_elab: fx68k.sv's four lines have changed"; fail=1; }
SY=$(echo "$SL" | sed "s#[^ ]*rtl/FX68K/fx68k\.sv#$O/y/fx68k.sv#")
flat="; flatten; opt_clean; memory -nomap; techmap; opt_clean; tee -o $O/loops.log check"; last=loops
[ "${FLAT:-1}" = 1 ] || { flat=; last=check; }     # for the planted faults only
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || true
yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --blackboxed-module video_freak $SY; hierarchy; proc; tee -o $O/check.log check$flat" > "$O/yosys.log" 2>&1 || true
grep -qE '^Build (succeeded|failed)' "$O/slang.log" || { echo "FAIL x68k_elab: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
grep -qs '^Found and reported [0-9]* problems' "$O/$last.log" || { echo "FAIL x68k_elab: yosys did not reach its check"; tail -12 "$O/yosys.log" | cut -c1-240; fail=1; }
# framework text that the released cores build with
late=$(grep ': ERROR: ' "$O/slang.log" | grep -vE "^sys/hps_io\.sv:[0-9]+: ERROR: identifier '(VD|AW|DW|fp_dout|byte_cnt|gamma_en|vid_(int|hcnt|vcnt|htime|vtime|pix|vtime_hdmi|ccnt|pixrep|de_h|de_v|fclks))' used before its declaration" |
	grep -vE "^sys/(video_mixer\.sv|scandoubler\.v|hq2x\.sv):[0-9]+: ERROR: identifier 'DWIDTH' used before|^sys/scandoubler\.v:[0-9]+: ERROR: identifier 'hbo' used before|^sys/hq2x\.sv:[0-9]+: ERROR: identifier '(AWIDTH|nextpatt)' used before|^sys/mt32pi\.sv:[0-9]+: ERROR: identifier 'sda_out' used before" || true)
[ -z "$late" ] || { echo "$late" | sed 's/^/FAIL slang /' | cut -c1-240 | head -20; fail=1; }
# `i` of ram_a5.sv's a5_tdp is the loop variable of its two always blocks, set before each use and no hardware
drv=$({ grep 'ERROR: ' "$O/yosys.log"; cat "$O/check.log"; } 2>/dev/null | grep -E 'ERROR: |conflicting|used but has no driver' | grep -vE 'conflicting drivers for a5_tdp\$[^ ]*\.\\i \[[0-9]+\]:$' || true)
[ -z "$drv" ] || { echo "$drv" | sed 's/^/FAIL yosys /' | cut -c1-260 | head -40; fail=1; }
# loops: bit by bit, after flatten and techmap; by the word there are some that do not exist
loops=$(grep -A 9 'found logic loop' "$O/loops.log" 2>/dev/null || true)
[ -z "$loops" ] || { echo "FAIL yosys, $(echo "$loops" | grep -c 'logic loop') loops:"; echo "$loops" | cut -c1-230 | head -60; fail=1; }
# flattened, an input that a module leaves open inside another shows too: only hps_io's, which upstream leaves open as well
# (its extension bus too: this core has no module on it)
open=$(sed -n 's/^Warning: Wire \(.*\) is used but has no driver.*/\1/p' "$O/loops.log" 2>/dev/null | sed 's/ \[[0-9]*\]$//' | sort | uniq -c |
	grep -vE ' emu\.\\hps_io\.(EXT_BUS|save_idle|ioctl_(din|upload_req|upload_index)|joystick_[0-5]_rumble|ps2_kbd_led_(use|status)|sd_blk_cnt|status_(in|set)|video_calc\.(new_vmode|video_rotated))$' || true)
[ -z "$open" ] || { echo "$open" | sed 's/^ */FAIL yosys, flat, bits without a driver: /' | head -30; fail=1; }
[ $fail$last = 0check ] && echo "x68k_elab: no fault in the short run" && exit 0
[ $fail = 0 ] && echo "x68k_elab: PASS" || { echo "x68k_elab: FAIL"; exit 1; }

#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as AdventureVision_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the
# VHDL as GHDL netlists, tb/de25's stand-ins for the HPS, the PLLs and the clock gate. No simulation is run.
#   ghdl        every VHDL file of de25/files_de25.qip in the qip's order (one pass, so a wrong order is an error)
#   verilator   the whole design: an error, an implicit net, two drivers or a missing module is a failure
#   slang       the core's Verilog read as IEEE 1800: a name used before its declaration is a failure
#   yosys       every undriven and doubly driven bit of emu (Verilator 5 does not name two assigns of one net) and of the machine
# usage: tb/de25/av_top.sh [--faults]   (needs GHDL >= 4, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
# --faults plants one fault of each kind in a copy of AdventureVision.sv; each must be named by the check it is meant for
# Also: the machine's netlist from upstream's 74 files (files.qip) must be the one from the project's, so the eight copies
# in de25/rtl change no logic; every GHDL warning, undriven net, open input and width message of the core has its reason below.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/av_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
F=$(sed -n 's/^set_global_assignment -name VHDL_FILE .*) \([^ ]*\.vhd\) \].*/de25\/\1/p' de25/files_de25.qip | sed 's/^de25\/\.\.\///')
[ "$(echo "$F" | wc -l)" = 74 ] || { echo "FAIL av_top: not 74 VHDL files in de25/files_de25.qip"; exit 1; }
# one --synth command a unit: GHDL reads "pragma translate_off" as synthesis does only there, not in a separate -a
U=$(sed -n 's/^set_global_assignment -name VHDL_FILE \([^ ]*\.vhd\)$/\1/p' files.qip)
netlist() {   # unit, generics
	rm -rf "$O/ghdl_$1" && mkdir -p "$O/ghdl_$1"
	# shellcheck disable=SC2086
	ghdl --synth --std=93c -frelaxed -Wno-hide --workdir="$O/ghdl_$1" --latches --out=verilog ${2:-} $F -e "$1" \
		> "$O/$1.v" 2> "$O/$1.err" && [ -s "$O/$1.v" ] ||
		{ echo "FAIL av_top: ghdl $1"; grep -A3 'error' "$O/$1.err" | head -30; exit 1; }
	! grep -i 'latch' "$O/$1.err" || { echo "FAIL av_top: ghdl infers a latch in $1"; exit 1; }
	# allowed: t400_por's counter value 4 is cut to 2 bits, upstream's own (its reset is one clock long on both boards)
	! grep 'warning' "$O/$1.err" | grep -v '^rtl/t400/rtl/tech/spartan/t400_por\.vhd:79:.*TO_UNSIGNED: vector truncated$' ||
		{ echo "FAIL av_top: a ghdl warning without a reason"; exit 1; }
}
netlist av_machine
mkdir -p "$O/ghdl_up"
# shellcheck disable=SC2086
ghdl --synth --std=93c -frelaxed -Wno-hide --workdir="$O/ghdl_up" --latches --out=verilog $U -e av_machine > "$O/upstream.v" 2> "$O/upstream.err" ||
	{ echo "FAIL av_top: ghdl on upstream's files"; grep -A3 error "$O/upstream.err" | head; exit 1; }
# the comments name the source file and line; nothing else may differ
for n in av_machine upstream; do sed 's,/\*.*\*/,,' "$O/$n.v" > "$O/$n.cmp"; done
[ "$(grep -c assign "$O/upstream.cmp")" -gt 1000 ] && cmp "$O/av_machine.cmp" "$O/upstream.cmp" && echo "ghdl: the copies' netlist is upstream's" ||
	{ echo "FAIL av_top: the copies in de25/rtl do not give upstream's netlist"; exit 1; }
rm -f "$O/av_machine.cmp" "$O/upstream.cmp" "$O/upstream.v"
netlist av_video -gis_pal_g=0
netlist dpram -gaddr_width_g=12
# the generics are in the netlists; AdventureVision.sv still sets them
sed -i 's/^module av_video$/module av_video #(parameter is_pal_g = 0)/' "$O/av_video.v"
sed -i 's/^module dpram$/module dpram #(parameter addr_width_g = 8)/' "$O/dpram.v"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins, less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
cat > "$O/pll_core.sv" <<'EOF'
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign locked   = ~rst;
endmodule
EOF
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('AdventureVision_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL av_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('av_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
NL="$O/av_machine.v $O/av_video.v $O/dpram.v"
# The two ROMs as arrays: GHDL's one-hot cases of 512 and 1024 bits take most of a run and of the driver check. Contents: the VHDL's, and the netlist's agree.
python3 -B -I - "$O/av_machine.v" "$O/av_machine_rom.v" <<'PYEOF'
import re, sys
s = open(sys.argv[1]).read()
for mod, src, aw in (('adventurevision_bios_Brtl', 'adventurevision_bios', 10), ('rom_t41x_Brtl', 'rom_t41x', 9)):
    v = {int(a): d for a, d in re.findall(r'when (\d+) => D <= "([01]{8})"', open('rtl/assets/%s.vhd' % src).read())}
    m = re.search(r'^module %s\n.*?^endmodule\n' % mod, s, re.M | re.S)
    n = {len(k) - 1 - k.index('1'): d for k, d in re.findall(r"\d+'b([01]+): \w+ = 8'b([01]{8});", m[0])}
    if n != v or len(v) < 2 ** aw - 1: sys.exit('FAIL av_top: %s: the netlist and the VHDL differ' % mod)
    rom = 'module %s(input clk, input [%d:0] a, output reg [7:0] d);\n(* rom_style = "block" *) reg [7:0] m[0:%d];\ninitial begin\n' % (mod, aw - 1, 2 ** aw - 1)
    rom += ''.join("m[%d]=8'b%s;\n" % (a, v.get(a, '0' * 8)) for a in range(2 ** aw))
    s = s[:m.start()] + rom + 'end\nalways @(posedge clk) d <= m[a];\nendmodule\n' + s[m.end():]
open(sys.argv[2], 'w').write(s)
PYEOF
COREV='([^:]*/)?(AdventureVision\.sv|av_machine\.v|av_video\.v|dpram\.v)'
judge() {   # AdventureVision.sv or a changed copy of it, name of the logs; prints each finding, returns 1 if there is one
	c=$1 L=$O/$2 fail=0; FL=$(sed "s,^AdventureVision\.sv\$,$c," "$O/files")
	# shellcheck disable=SC2046,SC2086
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
		$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
		"$O/pll_core.sv" $FL $NL "$O/ascal.v" > "$L.lint.log" 2>&1 || true
	sed -i "s,[^ :']*fault/[a-z]*/AdventureVision\.sv,AdventureVision.sv,g" "$L.lint.log"
	echo "verilator: $(grep -c '^%Warning' "$L.lint.log" || true) warnings, $(grep -c '^%Error' "$L.lint.log" || true) errors; in the core's Verilog: $(
		grep -E '^%Warning.*: AdventureVision\.sv' "$L.lint.log" | sed -n 's/^%Warning-\([A-Z]*\).*/\1/p' | sort | uniq -c | tr -s ' \n' ' ')"
	grep -q '%Warning' "$L.lint.log" || { echo "FAIL av_top: verilator said nothing"; tail -5 "$L.lint.log"; fail=1; }
	bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$L.lint.log" || true)
	[ -z "$bad" ] || { echo "FAIL av_top verilator:"; echo "$bad" | cut -c1-220 | head -30; fail=1; }
	# undriven: none, anywhere. Narrowed: none in the core but the four tests of a vector for zero, "scale" and "ar", as on the DE10
	bad=$(grep -E '^%Warning-UNDRIVEN' "$L.lint.log" || true; grep -E "^%Warning-WIDTHTRUNC: $COREV:" "$L.lint.log" |
		grep -vE "AdventureVision\.sv.*Logical operator (COND|LOGOR|LOGNOT) expects 1 bit on the (Conditional Test|LHS), but (Conditional Test|LHS)'s VARREF '(scale|ar)'" || true)
	[ -z "$bad" ] || { echo "FAIL av_top: undriven or narrowed:"; echo "$bad" | cut -c1-220 | head -30; fail=1; }
	# widened: upstream's own, all zero-extended; the vector ports of hps_io are wider than what the core takes from them
	bad=$(grep -E "^%Warning-WIDTHEXPAND: $COREV:" "$L.lint.log" |
		grep -vE "Output port connection '(ioctl_addr|ioctl_index|joystick_0|joystick_1|status)'|Input port connection '(CROP_SIZE|SCALE)'|Operator NOT expects 16 bits on the LHS, but LHS's SEL generates 1 bits|Conditional True's CONST '8'h0'|Assign RHS's REPLICATE generates 13 bits|LHS's VARREF 'ar' generates 2 bits" || true)
	[ -z "$bad" ] || { echo "FAIL av_top: a width without a reason:"; echo "$bad" | cut -c1-220 | head; fail=1; }
	# any other message of the core: slang judges missing pins below; a pin left empty, "()", must be an output, or hps_io's EXT_BUS
	# (inout, for cores with a second host port), since slang is silent there; reset/RESET and buttons/BUTTONS are two names each;
	# gamma_bus is the framework's bus from hps_io to video_mixer, clock and data in one vector
	bad=$(grep -E "^%Warning-[A-Z0-9]*: $COREV:" "$L.lint.log" | grep -vE '^%Warning-(WIDTHTRUNC|WIDTHEXPAND|PINMISSING):' |
		grep -vE "^%Warning-PINCONNECTEMPTY: .*'([a-z0-9_]*_o|EXT_BUS|freeze_sync)'" |
		grep -vE "^%Warning-(SIMILARNAME: .*'(reset|buttons)'|SYNCASYNCNET: .*emu\.gamma_bus')$" || true)
	[ -z "$bad" ] || { echo "FAIL av_top: a message without a reason:"; echo "$bad" | cut -c1-220 | head; fail=1; }
	V="--std 1800-2017 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys $(echo "$FL" | tr '\n' ' ') $O/pll_core.sv $NL"
	yosys -m slang -p "read_slang --ast-compilation-only --error-limit 0 $V" > "$L.slang.log" 2>&1 || true
	sed -i "s,[^ :']*fault/[a-z]*/AdventureVision\.sv,AdventureVision.sv,g" "$L.slang.log"
	# the count of every file's messages shows that slang ran; the framework's own forward references are not judged here
	[ "$(grep -ci 'warning\|error' "$L.slang.log" || true)" -gt 0 ] || { echo "FAIL av_top: slang said nothing"; tail -3 "$L.slang.log"; fail=1; }
	# hps_io's unused inputs stay open as in every core (Quartus grounds them); an open input anywhere else in the core is a failure
	HL=$(grep -n '^hps_io #(' "$c" | cut -d: -f1)
	bad=$(grep -E "^AdventureVision\.sv.*(ERROR|error|input port)" "$L.slang.log" | grep -v "^AdventureVision\.sv:$HL: Warning: input port '[a-z0-9_]*' has no connection" || true)
	[ -z "$bad" ] || { echo "FAIL av_top slang:"; echo "$bad" | head; fail=1; }
	# the drivers of emu and the framework's modules in it. Left out: the machine (own run below) and video_freak (yosys refuses its mixed assignments)
	yosys -m slang -p "read_slang --allow-use-before-declare --unroll-limit 200000 --keep-hierarchy --blackboxed-module av_machine \
		--blackboxed-module av_video --blackboxed-module dpram --blackboxed-module video_freak $V; proc; check" > "$L.check.log" 2>&1 || true
	drivers "$L.check.log" emu
	return $fail
}
drivers() {   # log of yosys check, name
	bad=$(sed -n '/Executing CHECK pass/,$p' "$1" | grep -E '^Warning: ' || true)
	if [ -n "$bad" ]; then echo "FAIL av_top: drivers in $2:"; echo "$bad" | cut -c1-200 | head; fail=1
	elif grep -q '^Found and reported 0 problems' "$1"; then echo "yosys: $2: no undriven and no doubly driven bit"
	else echo "FAIL av_top: yosys check did not end for $2"; grep -A3 ERROR "$1" | head; fail=1; fi
}
if [ "${1:-}" != --faults ]; then
	judge AdventureVision.sv core || true; r=$fail
	for m in av_machine av_video dpram; do
		s=$O/$m.v; [ $m != av_machine ] || s=$O/av_machine_rom.v
		if [ $m = av_machine ]; then yosys -m slang -p "read_slang --std 1364-2005 --keep-hierarchy --top $m $s; proc; check" > "$O/$m.check.log" 2>&1 || true
		else yosys -p "read_verilog $s; hierarchy -top $m; proc; check" > "$O/$m.check.log" 2>&1 || true; fi
		fail=0; drivers "$O/$m.check.log" $m; [ $fail = 0 ] || r=1
	done
else
	r=0; mkdir -p "$O/fault"
	plant() {   # name, sed text, what the report must say
		# the copy keeps the file's name, so that every allowance above still fits it; slang prints its path from here, verilator as given
		p=$O/fault/$1/AdventureVision.sv; mkdir -p "${p%/*}"; sed "$2" AdventureVision.sv > "$p"; ! cmp -s AdventureVision.sv "$p" || { echo "FAIL av_top: fault $1 is not planted"; r=1; return; }
		judge "$p" "fault/$1" > "$O/fault/$1.out" || true
		if [ $fail = 1 ] && grep -qE "$3" "$O/fault/$1.out"; then echo "fault $1: named"; else echo "FAIL av_top: fault $1 not named"; tail -5 "$O/fault/$1.out"; r=1; fi
	}
	judge AdventureVision.sv fault/base > "$O/fault/base.out" || { echo "FAIL av_top: the unfaulted design fails"; r=1; }
	plant undriven 's/^assign CLK_VIDEO = clk_vid;//'                       'Wire emu\..*CLK_VIDEO.*no driver'
	plant doubled  's/^assign AUDIO_S = 0;/&  assign AUDIO_S = 1;/'         'multiple conflicting drivers for emu\..*AUDIO_S'
	plant narrowed 's/vdd8_s\[3:0\]/vdd8_s[4:0]/'                           "WIDTHTRUNC.*exp_p2_i"
	plant widened  's/^wire \[11:0\] av_bus_a;/wire [10:0] av_bus_a;/'      "WIDTHEXPAND.*cart_a_o"
	plant implicit 's/^wire av_cart_select;//'                              'IMPLICIT.*av_cart_select'
	plant early    's/^`ifndef MISTER_DE25/`ifdef MISTER_DE25/;s/^wire clk_sys, clk_vid;   .*//' "'clk_sys' used before its declaration"
	plant open     "s/\.HDMI_FREEZE            (1'b0)/.HDMI_FREEZE            ()/" "PINCONNECTEMPTY.*'HDMI_FREEZE'"
fi
[ $r = 0 ] && echo "av_top${1:+ $1}: PASS" || { echo "av_top${1:+ $1}: FAIL"; exit 1; }

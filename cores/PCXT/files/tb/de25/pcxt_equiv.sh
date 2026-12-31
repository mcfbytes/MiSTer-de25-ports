#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Proves that the core files changed under MISTER_DE25 are the DE10's logic: yosys reads each module twice, without and with
# the macro (for de25/rtl/*_a5.v: the vendor's file and the copy), and equiv_simple proves every register input and output
# equal. Nets without a driver count as 0, which is what Quartus 17 makes of them. One planted fault must be found.
# Not here: the memory controller and arbiter (pcxt_sdram.sh), the FIFO (simple_fifo.sh), PCXT.sv and Peripherals.sv (pcxt_elab.sh).
# Needs yosys with slang on PATH. usage: tb/de25/pcxt_equiv.sh [MODULE]   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcxt_equiv; mkdir -p "$O"
command -v yosys >/dev/null || { echo "pcxt_equiv.sh: needs yosys" >&2; exit 2; }
f=0; n=0; only=${1:-}
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\([A-Z0-9_]*=[0-9]*\)"/-D\1/p' PCXT_DE25.qsf | grep -v MISTER | tr '\n' ' ')
K=rtl/KFPC-XT/HDL; V=vendor/pc_common/rtl/ega; X=rtl/video
INC="-I$O/inc -I. -Irtl/8088 -Irtl/video -Irtl/common"
prove() { # NAME TOP GOLD-FILES GATE-FILES [YOSYS-COMMAND;]: true if yosys proves them equal
	for t in gold gate; do
		[ $t = gold ] && { l=$3; m=; } || { l=$4; m=-DMISTER_DE25=1; }
		# registers declared in a block without a name have no name yosys can match: such blocks get one, in copies
		s=; for g in $l; do h=$O/$t/$(basename "$g"); s="$s $h"
			python3 -I -c "
import re, sys, itertools
n = itertools.count()
s = open(sys.argv[1], newline='').read()
open(sys.argv[2], 'w', newline='').write(re.sub(r'\\bbegin(?=[ \\t]*\\r?\\n[ \\t]*reg\\b)', lambda m: 'begin : named_%d' % next(n), s))" "$g" "$h"; done
		echo "read_slang --std 1800-2017 --single-unit --allow-use-before-declare --error-limit 0 --unroll-limit 200000 $INC $D $m --top $2 $s"
		echo "hierarchy -top $2; proc -norom; flatten; ${5:-} setundef -zero -undriven; async2sync; memory -nomap; memory_map c:*sf_tbl* c:*sample_dma* c:*proc_rom*; opt_clean; rename $2 $t; design -stash $t"
	done > "$O/$1.ys"
	cat >> "$O/$1.ys" <<EOF
design -copy-from gold -as gold gold
design -copy-from gate -as gate gate
equiv_make gold gate equiv
hierarchy -top equiv
opt_clean
equiv_struct
equiv_simple -short
equiv_simple -seq 3
equiv_induct -seq 4
equiv_status -assert
EOF
	timeout 900 yosys -m slang -s "$O/$1.ys" > "$O/$1.log" 2>&1
}
check() { # NAME TOP GOLD-FILES [GATE-FILES [YOSYS-COMMAND;]]
	case "$only" in ''|"$1") ;; *) return 0;; esac
	n=$((n+1))
	if prove "$1" "$2" "$3" "${4:-$3}" "${5:-}"; then echo "ok   $1: $(grep -o 'Of those cells [0-9]* are proven.*\|Equivalence successfully proven.*' "$O/$1.log" | tr '\n' ' ')"
	else echo "FAIL $1"; grep -E 'ERROR|error:|are proven' "$O/$1.log" | head -4; grep -E '^ *Unproven' "$O/$1.log" | head -12; f=1; fi
}
# the packages with "function automatic": this front end stops at a static one
mkdir -p "$O/inc" "$O/gold" "$O/gate"
for t in gold gate; do cp rtl/8088/mcl86_ucode.mem $X/cga.hex $X/hgc.hex $X/splash_320x200.hex "$O/$t/"; done
for g in $K/KF8237/HDL/KF8237_Common_Package.svh $K/KF8259/HDL/KF8259_Common_Package.svh; do
	sed 's/^\( *\)function logic/\1function automatic logic/' "$g" > "$O/inc/$(basename "$g")"; done
L7=$(ls $K/KF8237/HDL/*.sv | tr '\n' ' '); L9=$(ls $K/KF8259/HDL/*.sv | tr '\n' ' ')
check KF8237 KF8237 "$L7" "$O/inc/KF8237_Common_Package.svh $L7"
check KF8259 KF8259 "$L9" "$O/inc/KF8259_Common_Package.svh $L9"
check UM6845R_cga UM6845R_cga "$X/UM6845R_cga.v"
check cga_pixel cga_pixel "$X/cga_pixel.sv $X/cga_attrib.v"
check splash_rom splash_rom "$X/splash_rom.v"
check hgc hgc "$X/hgc.v $X/hgc_attrib.v $X/hgc_pixel.v $X/hgc_sequencer.v $X/hgc_vgaport.v $X/UM6845R_cga.v"
check video_monochrome_converter_cga video_monochrome_converter_cga "$X/video_monochrome_converter_cga.sv"
check MSMouseWrapper MSMouseWrapper rtl/common/MSMouseWrapper.v
check floppy floppy "rtl/common/floppy.v rtl/common/simple_fifo.v"
# without the guard against an older request's task file, which only MISTER_DE25 has (pcxt_disk.sh race)
sed -e 's/^wire mgmt_write = mgmt_write_i & ~(newer && mgmt_address < 6);$/wire mgmt_poll = 0;/' -e '/^\tinput  *mgmt_poll,/d' -e 's/mgmt_write_i/mgmt_write/' \
	rtl/common/ide.v > "$O/ide.v"
[ "$(diff rtl/common/ide.v "$O/ide.v" | grep -c '^<')" = 3 ] || { echo "FAIL ide: the guard's text"; f=1; }
check ide ide "de25/rtl/ram_a5.sv de25/rtl/pcxt_ram_a5.sv rtl/common/ide.v" "de25/rtl/ram_a5.sv de25/rtl/pcxt_ram_a5.sv $O/ide.v"
sed -e '/^\toutput  *ext_poll,$/d' -e 's/^assign ext_poll/wire ext_poll/' rtl/hps_ext.v > "$O/hps_ext.v"
[ "$(diff rtl/hps_ext.v "$O/hps_ext.v" | grep -c '^<')" = 2 ] || { echo "FAIL hps_ext: the poll's text"; f=1; }
check hps_ext hps_ext rtl/hps_ext.v "$O/hps_ext.v"
check sb_dsp sb_dsp "rtl/sound/sb_dsp.sv"
check mcl86_eu_core mcl86_eu_core "rtl/8088/mcl86_eu_core.sv rtl/8088/mcl86_ucode.sv rtl/8088/mcl86_adder.sv"
# ega_top leaves nCLKEN open, which the copy says in its text: 0 for both here
check UM6845R UM6845R $V/UM6845R.v de25/rtl/UM6845R_a5.v "delete -input w:nCLKEN;"
check ega_fb_capture ega_fb_capture $V/ega_fb_capture.v de25/rtl/ega_fb_capture_a5.v
check ega_fb_readout ega_fb_readout $V/ega_fb_readout.v de25/rtl/ega_fb_readout_a5.v
check video_monochrome_converter video_monochrome_converter $V/video_monochrome_converter.sv de25/rtl/video_monochrome_converter_a5.sv
case "$only" in ''|video_scandoubler) n=$((n+1))     # one word of an attribute: compared as text
	if python3 -I -c "
import re, sys
s = open('de25/rtl/video_scandoubler_a5.v').read()
s, k = re.subn(r'\`ifdef MISTER_DE25\n(.*?)\`else\n.*?\`endif\n', r'\1', s, flags=re.S)
sys.exit(k != 1 or s.count('M20K') != 1 or s.replace('M20K', 'M10K') != open('$V/video_scandoubler.v').read())"
	then echo "ok   video_scandoubler: the same text but for the RAM style"; else echo "FAIL video_scandoubler: other changes than the RAM style"; f=1; fi;;
esac
# The five clock enables: upstream declares the sum with its value inside always, which IEEE 1800 (6.21) sets once; the port has
# it at module scope. The blocks must be the same text otherwise; rtc is then proven with the sums at module scope in both.
case "$only" in ''|rtc) n=$((n+1))
	if python3 -I - "$O" <<'PYEOF'
import re, sys
tot = 0
for f, want in (('rtl/KFPC-XT/HDL/Peripherals.sv', 3), ('rtl/KFPC-XT/HDL/rtc.v', 2)):
    s = open(f, newline='').read().replace('\r', '')
    k = 0
    def pair(m):
        global tot
        a, b = m.groups()
        n = re.match(r'\s*reg \[27:0\] (sum_\w+) = 28\'d0;[^\n]*\n', a)
        x = a[n.end():].replace(n.group(1), 'sum')
        y, c = re.subn(r'reg \[27:0\] sum = 0;', '', b)
        assert c == 1 and x.split() == y.split(), (f, n.group(1))
        tot += 1
        return a
    s, k = re.subn(r'`ifdef MISTER_DE25\n((?:(?!`).|`(?!else|endif)|\n)*?reg \[27:0\] sum_(?:(?!`else)(?:.|\n))*)`else\n((?:(?!`endif)(?:.|\n))*)`endif\n', pair, s)
    assert k == want, (f, k)
    if f.endswith('rtc.v'): open(sys.argv[1] + '/rtc_gold.v', 'w').write(s)
print('ok   %d clock enables: the same text but for the place of the declaration' % tot)
PYEOF
	then check rtc rtc "$O/rtc_gold.v rtl/common/simple_ram.v" "$K/rtc.v rtl/common/simple_ram.v"
	else echo "FAIL the clock enables' text"; f=1; fi;;
esac
if [ -z "$only" ]; then     # the control: one operator changed in the port's text
	sed 's/PS2R_STM<=PS2R_STM+1;/PS2R_STM<=PS2R_STM+2;/' rtl/common/MSMouseWrapper.v > "$O/MSMouseWrapper.v"
	if prove fault MSMouseWrapper rtl/common/MSMouseWrapper.v "$O/MSMouseWrapper.v"; then echo "FAIL the planted fault was not found"; f=1
	elif grep -q 'Unproven.*PS2R_STM' "$O/fault.log"; then echo "ok   fault found: $(grep -m1 'Unproven.*PS2R_STM' "$O/fault.log")"
	else echo "FAIL the planted fault failed without its message"; tail -3 "$O/fault.log"; f=1; fi
fi
[ $n -gt 0 ] || { echo "FAIL no such module"; f=1; }
[ $f = 0 ] && echo "PASSED: pcxt_equiv, $n modules" || { echo "FAILED: pcxt_equiv"; exit 1; }

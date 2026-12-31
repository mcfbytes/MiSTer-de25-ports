#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Proves that the core files changed under MISTER_DE25 are the DE10's logic: yosys reads each module twice, without and with
# the macro, and equiv_simple proves every register input and output
# equal. Nets without a driver count as 0, which is what Quartus 17 makes of them. Four planted faults must be found.
# Not here: the SDRAM controller (pcxtega_sdram.sh), the video memories and VGA rasters (pcxtega_vram.sh), the FIFO
# (simple_fifo.sh), the three notices (pcxtega_upstream.sh), PCXT-EGA.sv and Chipset.sv (pcxtega_elab.sh).
# Needs yosys with slang on PATH. usage: tb/de25/pcxtega_equiv.sh [MODULE]   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcxtega_equiv; mkdir -p "$O"
command -v yosys >/dev/null || { echo "pcxtega_equiv.sh: needs yosys" >&2; exit 2; }
f=0; n=0; only=${1:-}
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\([A-Z0-9_]*=[0-9]*\)"/-D\1/p' PCXT-EGA_DE25.qsf | grep -v MISTER | tr '\n' ' ')
K=rtl/KFPC-XT/HDL; X=rtl/video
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
for t in gold gate; do cp rtl/8088/mcl86_ucode.mem $X/splash_ega_320x200.hex rtl/common/font0.hex rtl/common/msg.bin "$O/$t/"; done
for g in $K/KF8237/HDL/KF8237_Common_Package.svh $K/KF8259/HDL/KF8259_Common_Package.svh; do
	sed 's/^\( *\)function logic/\1function automatic logic/' "$g" > "$O/inc/$(basename "$g")"; done
L7=$(ls $K/KF8237/HDL/*.sv | tr '\n' ' '); L9=$(ls $K/KF8259/HDL/*.sv | tr '\n' ' ')
check KF8237 KF8237 "$L7" "$O/inc/KF8237_Common_Package.svh $L7"
check KF8259 KF8259 "$L9" "$O/inc/KF8259_Common_Package.svh $L9"
check MSMouseWrapper MSMouseWrapper rtl/common/MSMouseWrapper.v
check floppy floppy "rtl/common/floppy.v rtl/common/simple_fifo.v"
# without the guard against an older request's task file, which only MISTER_DE25 has (pcxtega_disk.sh race)
sed -e 's/^wire mgmt_write = mgmt_write_i & ~(newer && mgmt_address < 6);$/wire mgmt_poll = 0;/' -e '/^\tinput  *mgmt_poll,/d' -e 's/mgmt_write_i/mgmt_write/' \
	rtl/common/ide.v > "$O/ide.v"
[ "$(diff rtl/common/ide.v "$O/ide.v" | grep -c '^<')" = 3 ] || { echo "FAIL ide: the guard's text"; f=1; }
check ide ide "de25/rtl/ram_a5.sv de25/rtl/pcxt_ram_a5.sv rtl/common/ide.v" "de25/rtl/ram_a5.sv de25/rtl/pcxt_ram_a5.sv $O/ide.v"
sed -e '/^\toutput  *ext_poll,$/d' -e 's/^assign ext_poll/wire ext_poll/' rtl/hps_ext.v > "$O/hps_ext.v"
[ "$(diff rtl/hps_ext.v "$O/hps_ext.v" | grep -c '^<')" = 2 ] || { echo "FAIL hps_ext: the poll's text"; f=1; }
check hps_ext hps_ext rtl/hps_ext.v "$O/hps_ext.v"
check sb_dsp sb_dsp "rtl/sound/sb_dsp.sv"
check UM6845R UM6845R $X/UM6845R.v
check ega_fb_capture ega_fb_capture $X/ega_fb_capture.v
check ega_fb_readout ega_fb_readout $X/ega_fb_readout.v
check ega_splash_renderer ega_splash_renderer $X/ega_splash_renderer.v
check video_monochrome_converter video_monochrome_converter $X/video_monochrome_converter.sv
check mcl86_eu_core mcl86_eu_core "rtl/8088/mcl86_eu_core.sv rtl/8088/mcl86_ucode.sv rtl/8088/mcl86_adder.sv"
# jtopl2.v first, as Quartus 17 reads it: its `define JTOPL2 reaches the files after it. Last in the port's list: no file sees it
J=$(sed -n 's/^set_global_assignment -name VERILOG_FILE .*\.\.\/\(rtl\/sound\/jtopl\/hdl\/[a-z0-9_]*\.v\) \]/\1/p' de25/files_de25.qip | grep -v /jtopl2.v | tr '\n' ' ')
check jtopl2 jtopl2 "rtl/sound/jtopl/hdl/jtopl2.v $J" "$J rtl/sound/jtopl/hdl/jtopl2.v" "memory -nomap; memory_map;"
check jtframe_credits jtframe_credits "rtl/common/jtframe_credits.v rtl/common/jtframe_ram.v rtl/common/jtframe_dual_ram.v"
case "$only" in ''|video_scandoubler) n=$((n+1))     # one word of an attribute: compared as text
	if python3 -I -c "
import re, sys
s = u = open('$X/video_scandoubler.v').read()
u = re.sub(r'\`ifdef MISTER_DE25\n.*?\`else\n(.*?)\`endif\n', r'\1', u, flags=re.S)
s, k = re.subn(r'\`ifdef MISTER_DE25\n(.*?)\`else\n.*?\`endif\n', r'\1', s, flags=re.S)
sys.exit(k != 1 or s.count('M20K') != 1 or s.replace('M20K', 'M10K') != u)"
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
# Peripherals.sv's own logic: every module in it is a black box, so what goes into each and what comes out of PERIPHERALS is
# compared (expose -evert makes them ports). Mode 13h's byte has a register of its own here (data_bus_out_vga), ORed outside: the OR is compared with the DE10's
# data_bus_out. The second SD card, left out here, is a stub with its idle outputs. A fault in the byte's path must be found.
periph() { # NAME [SED for the port's text]
	mkdir -p "$O/$1"
	python3 -I - "$O/$1" "$O/inc" "${2:-}" <<'PYEOF'
import re, sys
O, INC, bad = sys.argv[1:4]
src = open('rtl/KFPC-XT/HDL/Peripherals.sv', newline='').read().replace('\r', '')
fs = ['de25/' + m for m in re.findall(r'VERILOG_FILE\s+\[file join \S+ (\S+) \]', open('de25/files_de25.qip').read())]
fs = [f for f in fs if '/rtl/' in f and not f.endswith(('Peripherals.sv', 'Chipset.sv', '.svh', 'hps_ext.v'))]
mods = {m for f in fs for m in re.findall(r'^\s*module\s+(\w+)', open(f, errors='replace').read(), re.M)}
used = sorted(m for m in mods if re.search(r'^\s*%s\b\s*(#|\w+\s*\(|\w+\s*$|$)' % m, re.sub(r'//.*', '', src), re.M))
assert 'ega_top' in used and len(used) > 20, used
def sums(t):      # the clock enables' sums at module scope in both texts: compared as text above
    t, k = re.subn(r'`ifdef MISTER_DE25\n((?:(?!`).|`(?!else|endif)|\n)*?reg \[27:0\] sum_(?:(?!`else)(?:.|\n))*)`else\n(?:(?!`endif)(?:.|\n))*`endif\n', r'\1', t)
    assert k == 3; return t
gate = sums(src)
# the guard's poll wire is taken out here as from ide.v above, whose guard-free text is the box in both
gate, k = re.subn(r"`ifdef MISTER_DE25\n\s*input\s+logic\s+mgmt_poll,\n`endif\n|`ifdef MISTER_DE25\n\s*\.mgmt_poll\s[^\n]*\n[^\n]*\.mgmt_write_i\s[^\n]*\n`else\n([^\n]*\n)`endif\n", lambda m: m.group(1) or '', gate); assert k == 2, k
# upstream mixes = and <= on the EMS map, which this front end refuses: <= in the copy (nothing reads the map in that block)
gold, k = re.subn(r"\b(map_ems|ena_ems) = '\{", r"\1 <= '{", gate); assert k == 4
if bad:
    a, b = bad.split('=>'); assert gate.count(a) == 1, bad
    gate = gate.replace(a, b)
gate = re.sub(r'(?<![.\w])data_bus_out\b', 'data_bus_out_rest', gate)
for n, t in (('gold', gold), ('gate', gate)):
    hdr = re.split(r'\n\s*\);', t[t.index(') (', t.index('module PERIPHERALS')):])[0]
    hdr = re.sub(r'`ifdef MISTER_DE25.*?`endif', '', re.sub(r'//.*', '', hdr), flags=re.S)
    ports = re.findall(r'(input|output|inout)\s+(?:logic|wire|reg)?\s*(\[[^]]*\])?\s*(\w+)((?:\s*\[[^]]*\])*)', hdr)
    con = []; dec = []
    for d, r, p, u in ports:
        q = 'data_bus_out' if p == 'data_bus_out_rest' else p
        dec.append('%s wire %s %s%s' % (d, r, q, u))
        con.append('.%s(%s)' % (p, 'rest' if n == 'gate' and q == 'data_bus_out' else q))
    if n == 'gate': con += ['.clk_ram(1\'b0)', '.data_bus_out_vga(vga)']
    w = ['module top(' + ', '.join(dec) + ');', 'wire [7:0] rest, vga;', 'assign data_bus_out = rest | vga;' if n == 'gate' else '',
         'PERIPHERALS u(' + ', '.join(con) + ');', 'endmodule',
         'module KFMMC_DRIVE_IDE #(parameter init_spi_clock_cycle = 0, normal_spi_clock_cycle = 0) (' + ', '.join(
             ('output wire ' if k in ('spi_clk', 'spi_cs', 'spi_mosi') else 'output wire [15:0] ' if k == 'ide_data_bus_out' else 'input wire [31:0] ') + k
             for k in re.findall(r'\.(\w+)', src[src.index(') u_KFMMC') if ') u_KFMMC' in src else src.index('KFMMC_DRIVE_IDE'):].split(');')[0]) if 'cycle' not in k) + ');',
         "assign ide_data_bus_out = 0; assign spi_clk = 1'b0; assign spi_cs = 1'b1; assign spi_mosi = 1'b1;", 'endmodule']
    open('%s/%s.sv' % (O, n), 'w').write(t + '\n' + '\n'.join(w) + '\n')
fs = [O + '/../ide.v' if f.endswith('/common/ide.v') else f for f in fs]
for k, f in enumerate(fs):     # these two hold the VHDL UART: their ports only
    if f.endswith(('/uart.v', '/mpu401.sv')):
        t = open(f, errors='replace').read(); i = re.search(r'^\s*module\b', t, re.M).start()
        fs[k] = O + '/' + f.split('/')[-1]; open(fs[k], 'w').write(re.split(r'\n\s*\);', t[i:])[0] + '\n);\nendmodule\n')
print('\n'.join(fs), file=open(O + '/files', 'w'))
print(' '.join('--blackboxed-module ' + m for m in used), file=open(O + '/boxes', 'w'))
PYEOF
	for t in gold gate; do
		# the port's own pins at the boxes have no partner: pcxtega_vram.sh runs that wiring
		[ $t = gold ] && x= || x='delete -port w:*.clk_ram w:*ahead_en w:*.video_private;'
		[ $t = gold ] && m= || m="-DMISTER_DE25=1 $O/inc/KF8237_Common_Package.svh $O/inc/KF8259_Common_Package.svh"
		echo "read_slang --std 1800-2017 --single-unit --allow-use-before-declare --error-limit 0 --unroll-limit 200000 --keep-hierarchy $(cat "$O/$1/boxes") $INC $D $m --top top $(tr '\n' ' ' < "$O/$1/files") $O/$1/$t.sv"
		echo "hierarchy -top top; proc; flatten; setundef -zero -undriven; async2sync; memory -nomap; memory_map; opt_clean; expose -evert c:*; $x rename top $t; design -stash $t"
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
equiv_status
equiv_induct -seq 4
equiv_status -assert
EOF
	timeout 900 yosys -m slang -s "$O/$1.ys" > "$O/$1.log" 2>&1
}
case "$only" in ''|PERIPHERALS) n=$((n+1))
	if periph PERIPHERALS; then echo "ok   PERIPHERALS: $(grep -o 'Of those cells [0-9]* are proven.*' "$O/PERIPHERALS.log" | tail -1)"
	else echo "FAIL PERIPHERALS"; grep -E 'ERROR|error:|are proven' "$O/PERIPHERALS.log" | head -8; grep -E '^ *Unproven' "$O/PERIPHERALS.log" | head -20; f=1; fi
	if periph fault3 "data_bus_out_vga <= 8'h00;=>;"; then echo "FAIL the fault in mode 13h's byte was not found"; f=1
	elif grep -q 'Unproven.*data_bus_out' "$O/fault3.log"; then echo "ok   fault found, mode 13h's byte stays: $(grep -m1 'Unproven.*data_bus_out' "$O/fault3.log" | cut -c1-150)"
	else echo "FAIL the third planted fault failed without its message"; tail -3 "$O/fault3.log"; f=1; fi
	if periph fault4 "(video_address_enable_n_sync2),=>(1'b0),"; then echo "FAIL the fault at an input of ega_top was not found"; f=1
	elif grep -qi 'Unproven.*ega1.bus_aen' "$O/fault4.log"; then echo "ok   fault found, an input of ega_top: $(grep -m1 -i 'Unproven.*ega1.bus_aen' "$O/fault4.log" | cut -c1-150)"
	else echo "FAIL the fourth planted fault failed without its message"; tail -3 "$O/fault4.log"; grep -m9 Unproven "$O/fault4.log"; f=1; fi;;
esac
if [ -z "$only" ]; then     # the control: one operator changed in the port's text
	sed 's/PS2R_STM<=PS2R_STM+1;/PS2R_STM<=PS2R_STM+2;/' rtl/common/MSMouseWrapper.v > "$O/MSMouseWrapper.v"
	if prove fault MSMouseWrapper rtl/common/MSMouseWrapper.v "$O/MSMouseWrapper.v"; then echo "FAIL the planted fault was not found"; f=1
	elif grep -q 'Unproven.*PS2R_STM' "$O/fault.log"; then echo "ok   fault found: $(grep -m1 'Unproven.*PS2R_STM' "$O/fault.log")"
	else echo "FAIL the planted fault failed without its message"; tail -3 "$O/fault.log"; f=1; fi
	mkdir -p "$O/f2"; sed 's/ifdef MISTER_DE25/ifdef NOT_HERE/' rtl/sound/jtopl/hdl/jtopl_csr.v > "$O/f2/jtopl_csr.v"
	if prove fault2 jtopl2 "rtl/sound/jtopl/hdl/jtopl2.v $J" "$(echo "$J" | sed "s#[^ ]*/jtopl_csr.v#$O/f2/jtopl_csr.v#") rtl/sound/jtopl/hdl/jtopl2.v" "memory -nomap; memory_map;"; then echo "FAIL upstream's jtopl_csr.v, read alone, was not found"; f=1
	elif grep -q 'Unproven.*u_csr' "$O/fault2.log"; then echo "ok   fault found, upstream's jtopl_csr.v read alone: $(grep -m1 'Unproven.*u_csr' "$O/fault2.log" | cut -c1-150)"
	else echo "FAIL the second planted fault failed without its message"; tail -3 "$O/fault2.log"; f=1; fi
fi
[ $n -gt 0 ] || { echo "FAIL no such module"; f=1; }
[ $f = 0 ] && echo "PASSED: pcxtega_equiv, $n modules" || { echo "FAILED: pcxtega_equiv"; exit 1; }

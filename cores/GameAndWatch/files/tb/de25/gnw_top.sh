#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as GameAndWatch_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), ascal as
# GHDL's netlist with the build's generics, stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error, an implicit net or two drivers is a failure; in the core's own files also a
#               missing pin (less the open pins named below), an undriven net, a port width mismatch, a truncation and a latch
#   slang       GameAndWatch.sv and rtl/ read by yosys's slang front end as IEEE 1800: use before declaration, a
#               procedural assignment to a net, two drivers of a variable are errors, as in Quartus Prime Pro
#   drivers     the same reading through yosys's proc and check: a bit with two drivers or none, a combinational loop
#               (Verilator says nothing of two `assign`s). gnw_top_faults.sh plants one fault for each kind of check
# usage: tb/de25/gnw_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/gnw_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('GameAndWatch_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL gnw_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
core = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]
open(O + '/core', 'w').write('\n'.join(core) + '\n')
print('gnw_top: %d Verilog files, %d of them the core\'s; macros %s' % (len(hdl), len(core), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	tb/de25/gnw_stubs.sv tb/de25/gnw_ram_model.sv $(cat "$O/files") "$O/ascal.v" > "$O/lint.log" 2>&1 || true
fail=0
# open on the DE10 too: hps_io's features the core has not got (more pads, analog, rumble, PS/2 ports, mouse, disks, UART),
# and two outputs of the SDRAM controller. ram_a5.sv (the framework's) leaves open the pins a one-way RAM has no use for
OPEN='joystick_([2-5]|[lr]t?_analog_[0-5]|[0-5]_rumble|[0-5]_ffb)|(paddle|spinner)_[0-5]|ps2_(kbd|mouse)_\w+|ps2_mouse|sd_\w+'
OPEN="$OPEN|img_\w+|uart_(mode|speed)|direct_video|ioctl_(rd|file_ext)|sdram_sz|RTC|TIMESTAMP|save_idle"
own() { grep -E "^%Warning-($1): (GameAndWatch\.sv|rtl/|de25/rtl/)" "$O/lint.log" || true; }
pin=$(own PINMISSING | grep -vE "GameAndWatch\.sv:.*'($OPEN)'|rtl/gameandwatch\.sv:.*'(p0_ready|init_complete)'" |
	grep -vE "de25/rtl/ram_a5\.sv:.*'(clock1|address_b|q_b|q_a)'" || true)
und=$(own UNDRIVEN)
wid=$(own 'WIDTH[A-Z]*' | grep -i 'port connection' || true)
# a truncation or a latch, with its source line. Named: two addresses less their region's start, inside regions of 128 bytes
# and of 62,400 (16 bits); two temporaries of sm510's always_comb, each read only in the branch that has just set it
trl=$(grep -A2 -E '^%Warning-(WIDTHTRUNC|LATCH): (GameAndWatch\.sv|rtl/|de25/rtl/)' "$O/lint.log" | sed '/^--$/d' | paste - - - |
	grep -vE "rtl/gameandwatch\.sv:.*wire \[6:0\] hmc_wr_addr = |rtl/rom_loader\.sv:.*mask_byte_offset = |de25/rtl/sm510_flat\.sv:.*sm510\.unnamedblk[0-9]+\.(blink|temp)'" || true)
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/lint.log" || true)
core=$(grep -E '^%Warning' "$O/lint.log" | grep -E ': (GameAndWatch\.sv|rtl/|de25/rtl/)' || true)
echo "verilator: $(grep -c '^%Warning' "$O/lint.log" || true) warnings, $(grep -c '^%Error' "$O/lint.log" || true) errors; in the core's Verilog:"
echo "$core" | sed -n 's/^%Warning-\([A-Z]*\).*/\1/p' | sort | uniq -c
grep -q 'hps_subsys_bfm\|%Warning' "$O/lint.log" || { echo "FAIL gnw_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL gnw_top verilator:"; echo "$bad" | head -30; fail=1; }
for v in pin und wid trl; do
	eval "l=\$$v"
	[ -z "$l" ] || { echo "FAIL gnw_top, $v (pin: missing, und: undriven, wid: port width, trl: truncation, latch):"; echo "$l" | head -30; fail=1; }
done
# slang: any use before declaration in the core's files is a failure; sys/ has some, in the shared text of released cores
sl() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 $1 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/files") $O/fw_stubs.sv tb/de25/gnw_stubs.sv tb/de25/gnw_ram_model.sv" > "$O/$2" 2>&1 || true
}
sl "" slang_decl.log
bad=$(grep -E '^(GameAndWatch\.sv|rtl/|de25/rtl/).*: ERROR' "$O/slang_decl.log" || true)
n=$(grep -c "used before its declaration" "$O/slang_decl.log" || true)
[ "$n" -gt 0 ] || { echo "FAIL gnw_top: slang did not run"; tail -3 "$O/slang_decl.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL gnw_top slang, declarations:"; echo "$bad" | head; fail=1; }
sl --allow-use-before-declare slang.log
grep -q 'ERROR' "$O/slang.log" && { echo "FAIL gnw_top slang:"; grep -A2 ERROR "$O/slang.log" | head -20; fail=1; }
echo "slang: $(grep -c 'Warning' "$O/slang.log" || true) warnings, no name of the core's used before its declaration"
# drivers, less two harmless kinds: the arguments of a static function called from two always blocks (each call sets them all
# before it reads one), and temporaries a branch does not set and nothing reads there (sm510's blink/temp, ram's upper_addr)
yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --keep-hierarchy --top emu \
	--blackboxed-module altera_syncram $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys $(tr '\n' ' ' < "$O/files") \
	$O/fw_stubs.sv tb/de25/gnw_stubs.sv tb/de25/gnw_ram_model.sv; proc; check" > "$O/drivers.log" 2>&1 || true
python3 -B -I - "$O/drivers.log" <<'PYEOF' || fail=1
import re, sys
log = open(sys.argv[1]).read()
if 'Checking module emu...' not in log or not re.search(r'^Found and reported \d+ problems', log, re.M):
    print('FAIL gnw_top: the driver check did not run'); print(log[-600:]); sys.exit(1)
flat = open('de25/rtl/sm510_flat.sv').read().split('\n')
lo = next(i for i, l in enumerate(flat, 1) if re.match(r'\s*reg \[3:0\] blink;', l))
hi = next(i for i, l in enumerate(flat, 1) if 'segment_bs = {16{temp != 0}};' in l) + 1
bad, named = [], 0
for b in re.findall(r'^Warning: ((?:multiple|found logic|Wire|wire).*\n(?:[ ]+.*\n)*)', log[log.index('Executing CHECK pass'):], re.M):
    sm = [int(x) for x in re.findall(r'sm510_flat\.sv:(\d+)', b)]
    ok = re.match(r'multiple conflicting drivers for input_config\$emu\.gameandwatch\.input_config\.\\input_mux\.'
                  r'(config_value|player_two|has_start2|has_power_off|out)\b', b) or \
        (b.startswith('found logic loop in module ram$emu.gameandwatch.sm510.ram:') and
         set(re.findall(r'wire (\S+)', b)) == {'\\computed_addr.$2.upper_addr'}) or \
        (b.startswith('found logic loop in module sm510$emu.gameandwatch.sm510:') and sm and all(lo < x <= hi for x in sm))
    if ok: named += 1
    else: bad.append(b)
total = int(re.findall(r'^Found and reported (\d+) problems', log, re.M)[-1])
if total != named + len(bad):
    bad.append('%d problems reported, %d of them read here\n' % (total, named + len(bad)))
print('drivers: %d problems, %d of them named as harmless' % (total, named))
if bad:
    print('FAIL gnw_top drivers:\n' + ''.join(bad[:12])); sys.exit(1)
PYEOF
[ $fail = 0 ] && echo "gnw_top: PASS" || { echo "gnw_top: FAIL"; exit 1; }

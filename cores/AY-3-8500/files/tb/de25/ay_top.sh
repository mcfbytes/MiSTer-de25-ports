#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as AY-3-8500_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), ascal as a
# GHDL netlist with the build's generics, tb/de25/de25_stubs.sv for the PLLs and the clock gate, a bench HPS.
#   verilator   the whole design: any error, implicit net or missing module is a failure; in the core's files also a
#               cut value, an open input, an output into a narrower net, a net without a driver, a latch, a loop and the
#               like, except what tb/de25/ay_top.allow names with its reason
#   slang       the core's files read by yosys's slang front end as IEEE 1800: a use before the declaration, a
#               procedural assignment to a net and two drivers of a variable are errors
#   yosys       emu from slang's front end, `proc; check`: every bit with no driver or with two
# Then faults are planted in copies of the core's files; each must be reported by the tool named for it.
# usage: tb/de25/ay_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator yosys; do command -v $t >/dev/null || { echo "ay_top.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/ay_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('AY-3-8500_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL ay_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('ay_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
CORE='AY-3-8500.sv rtl/ay38500NTSC.v'
# lint NAME EMU CHIP: verilator over the design with these two files; what is wrong goes to $O/NAME.v.bad
lint() {
	grep -vxF -e AY-3-8500.sv -e rtl/ay38500NTSC.v "$O/files" > "$O/rest"
	# shellcheck disable=SC2046
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv tb/de25/de25_stubs.sv \
		$(cat "$O/rest") "$2" "$3" "$O/ascal.v" > "$O/$1.lint.log" 2>&1 && rc=0 || rc=$?
	python3 -B -I - "$O/$1.lint.log" "$rc" "$2" "$3" > "$O/$1.v.bad" <<'PYEOF'
import re, sys
log, rc, emu, chip = sys.argv[1:]
real = {emu: 'AY-3-8500.sv', chip: 'rtl/ay38500NTSC.v'}
ANY = {'IMPLICIT', 'MODMISSING', 'MODDUP', 'MULTIDRIVEN', 'PROCASSWIRE', 'BLKANDNBLK', 'PINNOTFOUND'}
CORE = {'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'PINMISSING', 'SELRANGE', 'WIDTHTRUNC', 'USEBEFOREDECL', 'ALWCOMBORDER'}
allow = [l.rstrip('\n').split('|') for l in open('tb/de25/ay_top.allow') if l.strip() and l[0] != '#']
allow = {tuple(a[:3]): 0 for a in allow if a[1] != 'yosys'}
lines = open(log, errors='replace').read().splitlines()
seen = 0
for i, l in enumerate(lines):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m: continue
    seen += 1
    kind, tag, f, ln, text = m.groups()
    if kind == 'Error' and 'Exiting due to' in text: continue
    f = real.get(f, f or '')
    core = f == 'AY-3-8500.sv' or f.startswith(('rtl/', 'de25/rtl/'))
    if tag == 'PINMISSING':            # an open output harms nothing; the port's own line follows the message
        more = []
        for x in lines[i + 1:i + 8]:
            if x[0] == '%': break
            more.append(x)
        if any(re.match(r'\s*\d+ \|\s*output\b', x) for x in more): continue
    if tag == 'WIDTHTRUNC' and text.startswith('Logical operator '): continue   # a vector tested against 0
    narrow = tag == 'WIDTHEXPAND' and text.startswith('Output port connection')
    if not (kind == 'Error' or tag in ANY or core and (tag in CORE or narrow)): continue
    k = next((a for a in allow if a[0] == f and a[1] == tag and a[2] in text), None)
    if k and kind != 'Error': allow[k] += 1
    else: print('%s %s:%s: %s' % (tag or kind, f, ln, text[:200]))
if not seen: print('verilator said nothing: was the design read?')
if rc != '0' and not any(l.startswith('%Error') for l in lines): print('verilator exit %s without an error' % rc)
for a in allow:
    if not allow[a]: print('ay_top.allow: nothing matches ' + '|'.join(a))
PYEOF
}
# drv NAME EMU CHIP: yosys's check of emu; what is wrong goes to $O/NAME.y.bad
drv() {
	grep -vxF -e AY-3-8500.sv -e rtl/ay38500NTSC.v "$O/files" > "$O/rest"
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --keep-hierarchy --error-limit 0 \
		--top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys $(tr '\n' ' ' < "$O/rest") $2 $3 tb/de25/de25_stubs.sv \
		$O/ascal.v; hierarchy; proc; check" > "$O/$1.yosys.log" 2>&1 || true
	python3 -B -I - "$O/$1.yosys.log" > "$O/$1.y.bad" <<'PYEOF'
import re, sys
s = open(sys.argv[1], errors='replace').read()
allow = [l.rstrip('\n').split('|') for l in open('tb/de25/ay_top.allow') if l.strip() and l[0] != '#']
allow = {a[2]: 0 for a in allow if a[1] == 'yosys'}
if not re.search(r'^Found and reported \d+ problems', s, re.M): print('yosys did not reach its check: ' + s[-300:])
for l in s.splitlines():
    if re.search(r'(?i)\berror: |conflicting drivers|has no driver|logic loop', l):
        k = next((a for a in allow if a in l), None)
        if k: allow[k] += 1
        else: print(l[:220])
for a in allow:
    if not allow[a]: print('ay_top.allow: nothing matches yosys ' + a)
PYEOF
}
fail=0
# shellcheck disable=SC2086
lint good $CORE
echo "verilator: $(grep -c '^%Warning' "$O/good.lint.log" || true) warnings, $(grep -c '^%Error' "$O/good.lint.log" || true) errors in all, $(wc -l < "$O/good.v.bad") failures"
[ ! -s "$O/good.v.bad" ] || { echo "FAIL ay_top, verilator:"; head -40 "$O/good.v.bad"; fail=1; }
# shellcheck disable=SC2086
drv good $CORE
grep '^Found and reported' "$O/good.yosys.log" | sed 's/^/yosys: /' || true
[ ! -s "$O/good.y.bad" ] || { echo "FAIL ay_top, yosys:"; head -40 "$O/good.y.bad"; fail=1; }
# slang, twice: use before declaration as an error (the core's files only; sys/ has its own), then everything else
sl() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 $1 --top emu $(tr '\n' ' ' < "$O/defs") \
		-I$O -I. -Isys/de25 -Isys $(tr '\n' ' ' < "$O/files") tb/de25/de25_stubs.sv $O/ascal.v" > "$O/$2" 2>&1 || true
}
sl "" slang_decl.log
[ "$(grep -c 'used before its declaration' "$O/slang_decl.log" || true)" -gt 0 ] ||
	{ echo "FAIL ay_top: slang named no early use, not even sys/'s: did it run?"; tail -3 "$O/slang_decl.log"; fail=1; }
bad=$(grep -iE '^(AY-3-8500\.sv|rtl/|de25/rtl/).*: error: ' "$O/slang_decl.log" || true)
[ -z "$bad" ] || { echo "FAIL ay_top, slang, declarations:"; echo "$bad" | head; fail=1; }
sl --allow-use-before-declare slang.log
bad=$(grep -iE '(^|: )error: ' "$O/slang.log" || true)
[ -z "$bad" ] || { echo "FAIL ay_top, slang:"; echo "$bad" | head -20; fail=1; }
# fault TOOL NAME FILE SED PATTERN: FILE edited by SED; TOOL's list must have a line with PATTERN
fault() {
	b=$O/f_$2.${3##*.}
	sed "$4" "$3" > "$b"
	! cmp -s "$3" "$b" || { echo "FAIL ay_top: the fault $2 no longer applies"; fail=1; return; }
	case $3 in AY-3-8500.sv) e=$b c=rtl/ay38500NTSC.v;; *) e=AY-3-8500.sv c=$b;; esac
	if [ "$1" = v ]; then lint "f_$2" "$e" "$c"; else drv "f_$2" "$e" "$c"; fi
	if grep -q "$5" "$O/f_$2.$1.bad"; then echo "ok   fault seen: $2"
	else echo "FAIL ay_top: the fault $2 was not seen"; head -3 "$O/f_$2.$1.bad"; fail=1; fi
}
fault v narrow_input AY-3-8500.sv 's/^wire  \[7:0\] paddle_0;/wire  [6:0] paddle_0;/' 'WIDTHEXPAND.*paddle_0'
fault v open_input   AY-3-8500.sv '/^\t\.pinSquash(/d' 'PINMISSING.*pinSquash'
fault v implicit_net AY-3-8500.sv 's/^wire syncH;//' "syncH"
fault y undriven     AY-3-8500.sv 's/^assign hs = !syncH;//' 'hs.*has no driver'
fault y chip_undriven rtl/ay38500NTSC.v '/`AY_NET or63 = /d' 'or63.*has no driver'
fault y driven_twice AY-3-8500.sv 's/^assign LED_USER  = 0;$/assign LED_USER  = 0; assign LED_USER = hs;/' 'conflicting drivers.*LED_USER'
[ $fail = 0 ] && echo "ay_top: PASSED" || { echo "ay_top: FAILED"; exit 1; }

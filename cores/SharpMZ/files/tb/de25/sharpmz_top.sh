#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core and the macros of SharpMZ_DE25.qsf: the files come from de25/de25.qip and
# de25/files_de25.qip, the machine's VHDL as GHDL's netlist (sharpmz_regress.sh netlist; sys/ascal.vhd as top.sh builds
# it), the IP as stubs. In the core a cut width, a pin or port that does not fit, an open input, a latch, an implicit, late,
# undriven or doubly driven net fails; sharpmz_top.allow holds the exceptions. Verilator reports neither a name used above
# its declaration (slang does) nor a net that two assigns drive (yosys does, over emu with the netlist).
# usage: tb/de25/sharpmz_top.sh [F]   F: planted faults, each of which must fail with its own message
# env:   DE25_TB_OUT, EXTRA_DEFS (more -D macros), FAULT ("file|sed script" for a scratch copy); verilator, ghdl, yosys with slang, make, perl
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/sharpmz_top_faults; mkdir -p "$L"; bad=0
	while IFS='~' read -r n w s; do
		( FAULT=$s DE25_TB_OUT=$L/$n sh tb/de25/sharpmz_top.sh > "$L/$n.log" 2>&1 && echo "PASSED WITH THE FAULT" >> "$L/$n.log" || : ) &
	done < tb/de25/sharpmz_top_faults.txt
	wait
	while IFS='~' read -r n w s; do
		if grep -q '^PASSED' "$L/$n.log"; then echo "FAIL $n: not found"; bad=1
		elif grep '^FAIL' "$L/$n.log" | grep -qE "$w"; then echo "ok   $n: found"
		else echo "FAIL $n: failed, but without: $w"; tail -3 "$L/$n.log"; bad=1; fi
	done < tb/de25/sharpmz_top_faults.txt
	[ $bad = 0 ] && echo "PASSED: sharpmz_top faults, $(wc -l < tb/de25/sharpmz_top_faults.txt)" || { echo "FAILED: sharpmz_top faults"; exit 1; }
	exit 0
fi
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "sharpmz_top.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/sharpmz_top; mkdir -p "$O"
sh tb/de25/sharpmz_regress.sh netlist "$O" > "$O/netlist.log" 2>&1 || { tail -20 "$O/netlist.log"; echo "FAILED: sharpmz_top, the netlist"; exit 1; }
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I - "$O" <<'EOP'
import os, re, subprocess, sys
O = sys.argv[1]
files = []
for q in ('de25/de25.qip', 'de25/files_de25.qip'):
    for m in re.finditer(r'^set_global_assignment\s+-name\s+(?:SYSTEM)?VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+)', open(q).read(), re.M):
        files.append(('de25/' + m.group(1)).replace('de25/../', ''))
assert 'SharpMZ.sv' in files and 'de25/rtl/sharpmz_ram_a5.sv' in files
if os.environ.get('FAULT'):
    f, script = os.environ['FAULT'].split('|', 1)
    new = subprocess.run(['sed', '-E', script, f], stdout=subprocess.PIPE, check=True).stdout
    if new == open(f, 'rb').read(): sys.exit('NO FAULT: the script changes nothing in ' + f)
    files[files.index(f)] = O + '/fault/' + f
    os.makedirs(os.path.dirname(O + '/fault/' + f), exist_ok=True)
    open(O + '/fault/' + f, 'wb').write(new)
open(O + '/files', 'w').write('\n'.join(files) + '\n')
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', open('SharpMZ_DE25.qsf').read(), re.M)
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/defs', 'w').write(' '.join('-D' + d for d in defs))
EOP
echo "macros: $(cat "$O/defs") ${EXTRA_DEFS:-}"
# top.sh's own wrapper of the scaler's netlist
sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
[ -s "$O/wrap.py" ] || { echo "FAILED: sharpmz_top, top.sh has no wrapper text"; exit 1; }
python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
# the netlists are read as Verilog 2005, in which SystemVerilog's words are free as names
mv "$O/sharpmz.v" "$O/sharpmz.vg"
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	-Wno-PINCONNECTEMPTY +1364-2005ext+vg $(cat "$O/defs") ${EXTRA_DEFS:-} -I"$O" -I. -Ide25 -Isys/de25 -Isys --top-module de25_top \
	tb/de25/hps_subsys_bfm.sv tb/de25/de25_stubs.sv $(cat "$O/files") "$O/ascal_wrap.sv" "$O/ascal_nl.v" "$O/sharpmz.vg" > "$O/lint.log" 2>&1 || true
# slang and yosys take the netlist as Verilog 2005 by its own directive
{ echo '`begin_keywords "1364-2005"'; cat "$O/sharpmz.vg"; echo '`end_keywords'; } > "$O/sharpmz_y.v"
SL="--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu $(cat "$O/defs") ${EXTRA_DEFS:-} -I$O -I. -Ide25 -Isys/de25 -Isys"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') tb/de25/de25_stubs.sv $O/sharpmz_y.v"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || true
# tape_osd is a box here: yosys-slang cannot read its tasks. It is upstream's text; the other two programs and sharpmz_text.py read it
yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --blackboxed-module tape_osd $SL; hierarchy; proc; check" > "$O/yosys.log" 2>&1 || true
if python3 -I - "$O" <<'EOP'
import re, sys
O = sys.argv[1]
bad = []
allow = [re.split(r'(?<!\\)\|', l.rstrip('\n')) for l in open('tb/de25/sharpmz_top.allow') if not l.startswith('#')]
used = set()
own = lambda f: not re.search(r'(^|/)(sys|tb)/', f.split('/fault/')[-1].split('/az/')[-1]) or '.vg' in f
# hps_io's outputs may stay open, and the inputs of what the core has not: they read 0
out = set(re.findall(r'^\s*output[^/\n]*?(\w+)(?:\s*=[^,/\n]*)?\s*,?\s*(?://.*)?$', open('sys/hps_io.sv').read(), re.M))
open_in = {'joystick_%d_%s' % (i, k) for i in range(6) for k in ('rumble', 'ffb')} | set(
    'ps2_kbd_clk_in ps2_kbd_data_in ps2_mouse_clk_in ps2_mouse_data_in ps2_kbd_led_status ps2_kbd_led_use video_rotated new_vmode status_in status_set status_menumask sd_blk_cnt ioctl_upload_req ioctl_upload_index save_idle'.split())
lint = open(O + '/lint.log', errors='replace').read()
for m in re.finditer(r'^%(Error|Warning)(?:-(\w+))?: (?:([^:\s]+):(\d+):\d+: )?(.*)', lint, re.M):
    kind, code, f, n, msg = m.groups()
    if kind == 'Error':
        bad.append('verilator %s:%s %s' % (f, n, msg)); continue
    if code in ('MULTIDRIVEN', 'MODMISSING', 'PINNOTFOUND', 'BLKANDNBLK', 'MODDUP', 'PROCASSWIRE') or (f and own(f) and 'ascal' not in f and (
            code in ('IMPLICIT', 'UNDRIVEN', 'LATCH', 'SELRANGE', 'PINMISSING', 'UNOPTFLAT', 'ASCRANGE')
            or code == 'WIDTHTRUNC' and 'Logical operator' not in msg or code and code.startswith('WIDTH') and 'port connection' in msg)):
        if code == 'PINMISSING':
            pin = re.search(r"missing pin: '(\w+)'", msg)[1]
            if f.endswith('SharpMZ.sv') and pin in out | open_in: continue
        line = open(f, errors='replace').read().split('\n')[int(n) - 1] if f else ''
        for i, (c, g, text, why) in enumerate(allow):
            if c == code and f and f.endswith(g) and text.replace('\\|', '|') in line:
                used.add(i); break
        else:
            bad.append('verilator %s %s:%s %s   [%s]' % (code, (f or '').split('/fault/')[-1], n, msg, line.strip()))
bad += ['the allowance %s matches nothing' % '|'.join(a[:3]) for i, a in enumerate(allow) if i not in used]
if not re.search(r'^%Warning', lint, re.M): bad.append('verilator said nothing')
sl = open(O + '/slang.log', errors='replace').read()
if not re.search(r'^Build (succeeded|failed)', sl, re.M): bad.append('slang did not run: ' + sl[-300:])
# the shared video files and hps_io use names early as every released core's build does; framework text
ok = re.compile(r"^sys/(hps_io|video_mixer|gamma_corr|hq2x)\.sv:\d+: ERROR: identifier '\w+' used before|^sys/scandoubler\.v:\d+: ERROR: identifier '\w+' used before|^ERROR: Design elaboration failed")
bad += ['slang ' + l for l in sl.split('\n') if 'ERROR' in l and not ok.match(l)]
ys = open(O + '/yosys.log', errors='replace').read()
if not re.search(r'^Found and reported \d+ problems', ys, re.M): bad.append('yosys did not reach its check: ' + ys[-400:])
drv = {}
for l in re.findall(r'^.*(?:ERROR: |conflicting drivers|onflicting with a constant|has no driver|logic loop).*$', ys, re.M):
    # `i` of ram_a5.sv's a5_tdp is the loop variable of its two always blocks
    if re.search(r'conflicting drivers for a5_tdp\$[^ ]*\.\\i \[\d+\]:$', l): continue
    drv.setdefault(re.sub(r' \[\d+\]', '', l), []).append(1)
bad += ['yosys %s   (%d bits)' % (l, len(v)) for l, v in drv.items()]
for b in bad[:40]: print('FAIL ' + b[:330])
print('verilator %d warnings, slang %d framework lines, yosys: %s' % (len(re.findall('^%Warning', lint, re.M)), sum(bool(ok.match(l)) for l in sl.split('\n')), (re.findall(r'^Found and.*', ys, re.M) or ['?'])[-1]))
sys.exit(1 if bad else 0)
EOP
then echo "PASSED: sharpmz_top"; else echo "FAILED: sharpmz_top"; exit 1; fi

#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Intv_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as GHDL
# netlists (tb/de25/intv_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs and the clock cells.
#   verilator   the whole design: an error, an implicit or doubly driven net anywhere; in the core also an undriven or
#               truncated net, an open input and a latch
#   slang       the core's Verilog read by yosys's slang front end as IEEE 1800: use before declaration, a procedural
#               assignment to a net and two drivers of a variable are errors, as in Quartus Prime Pro
#   yosys       its check pass on emu: two assigns that drive one net, which the other two accept
# What is allowed is named in judge.py below, file by file and name by name.
# usage: tb/de25/intv_top.sh [faults]   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
# Status: see de25/NOTES.md, "Checks".
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator yosys; do command -v $t >/dev/null || { echo "intv_top.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/intv_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/intv_vhdl.sh "$O" netlist
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Intv_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL intv_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
# GHDL writes a component's port names in lower case; sdram.sv's own spelling, as Quartus matches VHDL to it
sv = open('rtl/intv/sdram.sv').read()
names = sorted(set(re.findall(r'^\s*(?:input|output|inout)\b.*?\b(SDRAM_\w+)\s*,', sv, re.M)))
if len(names) != 11: sys.exit('FAIL intv_top: %d SDRAM ports in sdram.sv, 11 expected' % len(names))
t = open(O + '/intv_core.v').read()
m = re.search(r'^\s*sdram\s+\w+\s*\((.*?)\);', t, re.M | re.S)
if not m: sys.exit('FAIL intv_top: no sdram instance in the netlist')
b = m.group(0)
for n in names: b = re.sub(r'\.%s\b' % n.lower(), '.' + n, b)
open(O + '/intv_core.v', 'w').write(t[:m.start()] + b + t[m.end():])
print('intv_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
cat > "$O/judge.py" <<'PYEOF'
# judge.py DIR: every verilator or slang message about the core that no line below allows is a failure.
import os, re, sys
O = sys.argv[1]
# FILE NAME: one file and one identifier each. An open input is 0 in Quartus, as in the Template's own emu, which leaves
# the same ones open, and as on the DE10.
OPEN = {('hps_io', n) for n in """EXT_BUS ioctl_din ioctl_upload_req ioctl_upload_index info info_req new_vmode video_rotated
    sd_blk_cnt ps2_kbd_led_status ps2_kbd_led_use ps2_kbd_clk_in ps2_kbd_data_in ps2_mouse_clk_in ps2_mouse_data_in
    joystick_0_rumble joystick_1_rumble joystick_2_rumble joystick_3_rumble joystick_4_rumble joystick_5_rumble save_idle
    joystick_0_ffb joystick_1_ffb joystick_2_ffb joystick_3_ffb joystick_4_ffb joystick_5_ffb""".split()}
TRUNC = {
    ('intv.sv', "VARREF 'ar'"),                    # !ar: a vector tested for zero
    ('intv.sv', "VARREF 'scale'"),                 # scale as a condition: tested for zero
    ('intv.sv', "'ARX'"), ('intv.sv', "'ARY'"),    # 13 bits to 12: 760 and 561 at most
    ('rtl/intv/sdram.sv', "VARREF 'new_wtbt'"),    # tested for zero
    ('rtl/intv/sdram.sv', "VARREF 'refresh_count'"),
    ('rtl/intv/sdram.sv', 'var[2:0]'),             # data_ready_delay[CAS_LATENCY]: the constant 2 in three bits
}
# an output of the framework wider than the net on it: verilator calls that WIDTHEXPAND. The core has no use for the top bits
WIDE = {('intv.sv', "'status'"), ('intv.sv', "'ioctl_index'"), ('intv.sv', "'ioctl_addr'"), ('intv.sv', "'sd_buff_addr'")}
# `.pin ()`: outputs that nothing here takes
EMPTY = {('intv.sv', 'sdram_clk'), ('intv.sv', 'status')} | {('intv_core.v', n) for n in 'tci pct halt pa_o pa_en pb_o pb_en'.split()}
# the framework's own text, all of it names used before their declaration (sys/, not this core's to change)
FWD = {'sys/hps_io.sv': """VD AW DW fp_dout byte_cnt gamma_en vid_int vid_hcnt vid_vcnt vid_htime vid_vtime vid_pix
       vid_vtime_hdmi vid_ccnt vid_pixrep vid_de_h vid_de_v vid_fclks""", 'sys/video_mixer.sv': 'DWIDTH',
       'sys/gamma_corr.sv': 'gamma gamma_index', 'sys/scandoubler.v': 'DWIDTH hbo', 'sys/hq2x.sv': 'DWIDTH nextpatt AWIDTH'}
EVERYWHERE = 'IMPLICIT MULTIDRIVEN PROCASSWIRE MODMISSING BLKANDNBLK MODDUP PINNOTFOUND'.split()
CORE = EVERYWHERE + 'UNDRIVEN PINMISSING PINCONNECTEMPTY LATCH WIDTHTRUNC WIDTHEXPAND SELRANGE UNOPTFLAT COMBDLY CASEINCOMPLETE CASEOVERLAP'.split()
# the directions of the ports the core's Verilog may leave open
inputs = {}
for mod in ('hps_io', 'video_mixer'):
    s = re.sub(r'//[^\n]*', '', open('sys/%s.sv' % mod).read())
    s = s[:s.index(');', s.index('input'))]
    inputs[mod] = set(re.findall(r'\b(?:input|inout)\b[^,)]*?(\w+)\s*(?:\[[^\]]*\]\s*)*(?=,|$|\n)', s))
    if len(inputs[mod]) < 8: sys.exit('FAIL judge: %s.sv has %d inputs' % (mod, len(inputs[mod])))
bad, seen, warnings = [], set(), 0
def log(n): # paths as in the tree, a planted fault's intv.sv as the real one
    s = open(O + '/' + n).read()
    for d in (O, os.path.relpath(O)): s = s.replace(d + '/', '')
    return s.replace('_intv.sv', 'intv.sv')
lines = log('lint.log').split('\n')
for n, l in enumerate(lines):
    if l.startswith('%Error'): bad.append(l); continue
    m = re.match(r'%Warning-(\w+): ([^:]+):(\d+):\d+: (.*)', l)
    if not m: continue
    warnings += 1
    kind, f, line, msg = m.groups()
    core = re.match(r'(intv\.sv|rtl/|de25/rtl/|intv_core\.v)', f)
    if not (kind in EVERYWHERE or (core and kind in CORE)): continue
    if kind == 'PINMISSING':
        pin = re.search(r"pin: '(\w+)'", msg).group(1)
        mod = re.search(r'\|\s*(?:\)*\s*)?(\w+)\s*(?:#|\()?', lines[n + 1]).group(1)
        if mod in inputs and pin not in inputs[mod]: continue            # an output nothing takes
        if (mod, pin) in OPEN: seen.add((mod, pin)); continue
    if kind == 'PINCONNECTEMPTY':
        hit = [a for a in EMPTY if a[0] == f and re.search(r"'%s'" % a[1], msg)]
        if hit: seen.update(hit); continue
    if kind == 'WIDTHTRUNC':
        hit = [a for a in TRUNC if a[0] == f and a[1] in msg]
        if hit: seen.update(hit); continue
    if kind == 'WIDTHEXPAND':
        if not msg.startswith('Output port'): continue                   # zeros added on top of a value
        hit = [a for a in WIDE if a[0] == f and a[1] in msg]
        if hit: seen.update(hit); continue
    bad.append(l)
if not warnings: bad.append('verilator said nothing: ' + ' '.join(lines[-5:]))
fwd = 0
sl = log('slang.log')
for l in re.findall(r'^\S+:\d+: (?:ERROR|error):.*|^ERROR: (?!Design elaboration failed).*', sl, re.M):
    m = re.match(r"(\S+?):\d+: ERROR: identifier '(\w+)' used before its declaration", l)
    if m and m.group(2) in FWD.get(m.group(1), '').split(): fwd += 1; continue
    bad.append('slang: ' + l)
# slang read the core: its remark on emu's own instance is there
if not re.search(r'intv\.sv:\d+: Warning', sl): bad.append("slang did not reach intv.sv: " + sl[-300:])
ys = log('yosys.log')
if 'Executing CHECK pass' not in ys or 'End of script' not in ys: bad.append('yosys did not finish: ' + ys[-300:])
bad += ['yosys: ' + l for l in re.findall(r'^Warning: Wire \S+ is used but has no driver.*', ys, re.M)]
drv = set(re.findall(r'multiple conflicting drivers for (\S+) ', ys))
# a5_tdp's loop variable, which its two always blocks share: no hardware
bad += ['yosys: two drivers of ' + d for d in sorted(drv) if not re.match(r'a5_tdp\$.*\.\\i$', d)]
bad += ['yosys: ' + ' '.join(l.split()) for l in re.findall(r'^Warning: Drivers conflicting with a constant .*(?:\n    .*)*', ys, re.M)]
# two assigns that give one net two constants: no tool above reports that
lhs = re.findall(r'^\s*assign\s+(.*?)\s*=(?!=)', open(O + '/emu.pp').read(), re.M)
bad += ['two assigns of ' + n for n in sorted(set(lhs)) if lhs.count(n) > 1]
if len(lhs) < 20: bad.append('only %d assigns found in emu' % len(lhs))
unused = (OPEN | TRUNC | WIDE | EMPTY) - seen
if unused: bad.append('allowances that nothing used: %s' % sorted(unused))
print('verilator: %d warnings; %d of the core allowed by name; slang: %d forward references in sys/ allowed by name'
      % (warnings, len(seen), fwd))
for b in bad[:30]: print('FAIL ' + b)
sys.exit(1 if bad else 0)
PYEOF
check() { # the emu file: runs both tools and judges their logs
	fl=$(sed "s#^intv\.sv\$#$1#" "$O/files")
	# shellcheck disable=SC2046,SC2086
	verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
		-Wno-PROCASSINIT $(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top \
		tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" tb/de25/intv_stubs.sv $fl "$O/intv_core.v" "$O/ascal.v" > "$O/lint.log" 2>&1 < /dev/null || true
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(echo $fl) tb/de25/intv_stubs.sv $O/intv_core.v" > "$O/slang.log" 2>&1 < /dev/null || true
	yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --std 1800-2017 --error-limit 0 --unroll-limit 20000 \
		--top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys $(echo "$fl" | sed "s#^sys/video_freak\.sv#$O/video_freak_y.sv#" | tr '\n' ' ') \
		tb/de25/intv_stubs.sv $O/core_y.v; hierarchy; proc; check" > "$O/yosys.log" 2>&1 < /dev/null || true
	# shellcheck disable=SC2046
	verilator -E -P $(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys "$1" > "$O/emu.pp" 2>/dev/null < /dev/null || true
	python3 -B -I "$O/judge.py" "$O"
}
# for yosys alone: it refuses video_freak's mix of = and <= on hinteger, and $fatal in the VHDL's assertions
sed 's/hinteger  <= mul_res/hinteger   = mul_res/' sys/video_freak.sv > "$O/video_freak_y.sv"
sed 's/\$fatal(1, /$display(/' "$O/intv_core.v" > "$O/core_y.v"
fail=0; f=0
check intv.sv || fail=1
# planted faults (usage: intv_top.sh faults): each must be reported
if [ "${1:-}" = faults ] && [ $fail = 0 ]; then
	while IFS='|' read -r name expr want; do
		f=$((f + 1)); sed "$expr" intv.sv > "$O/_intv.sv"
		if cmp -s intv.sv "$O/_intv.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
		r=$(check "$O/_intv.sv" || :)
		if echo "$r" | grep -q "^FAIL.*$want"; then echo "ok   fault $name: $(echo "$r" | grep -m1 "^FAIL.*$want" | cut -c1-150)"
		else echo "FAIL fault $name: not caught"; echo "$r" | head -4; fail=1; fi
	done <<'F'
declared_after_use|/^wire       format;$/d;s/^assign     format  =/wire format =/|format
implicit_net|/^wire       clk_sdr;/d|clk_sdr
wire_in_always|s/^reg        poreset = 1'b1;/wire       poreset;/|poreset
second_driver|s/^assign status_in = /assign format = 1'b0; &/|format
open_input|/\.HDMI_FREEZE(1'b0)/d|HDMI_FREEZE
empty_input|s/\.HDMI_FREEZE(1'b0)/.HDMI_FREEZE()/|HDMI_FREEZE
undriven|/^wire vga_de;/s/$/ wire nodrv; assign ADC_BUS[0] = nodrv;/|nodrv
truncated|s/\.CROP_OFF(voff)/.CROP_OFF({3'd0,voff})/|CROP_OFF
second_assign|s/^assign status_in = /assign format = clk_sys; assign mapp = {4{clk_sys}}; &/|two drivers of .*mapp
two_constants|s/^assign status_in = /assign VGA_F1 = 1'b1;\n&/|two assigns of VGA_F1
narrow_output|s/^wire \[7:0\]  ioctl_dout;/wire [6:0] ioctl_dout;/|ioctl_dout
F
fi
[ $fail = 0 ] && echo "PASSED: intv_top, $f planted faults caught" || { echo "FAILED: intv_top"; exit 1; }

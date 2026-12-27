#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core and its macros; the VHDL as GHDL's netlists (de25/NOTES.md, "Checks").
# Needs verilator 5, yosys with slang, and GHDL. env: DE25_TB_OUT (default tb/out/de25), DE25_GHDL_IMAGE (a container with GHDL 4 for the core)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; mkdir -p "$O"
for t in verilator yosys ghdl; do command -v $t >/dev/null || { echo "chf_elab.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
if [ ! -f "$O/ascal_nl.v" ] || [ sys/ascal.vhd -nt "$O/ascal_nl.v" ]; then
	ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
		-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
		-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v.tmp" 2> "$O/ascal_nl.err"
	mv "$O/ascal_nl.v.tmp" "$O/ascal_nl.v"
fi
# VHDL-93, as the build reads it; --mb-comments: base_pack.vhd's comments are UTF-8
vhd=$(sed -n 's|^set_global_assignment -name VHDL_FILE .*qip_path) \.\./\([^ ]*\).*|\1|p' de25/files_de25.qip)
# GHDL 7.0-dev stops with its own bug on arr_uv8(INIT_SL31253) in a generic map; GHDL 4.1 reads it (de25/NOTES.md). Without
# the container the netlist comes from a copy whose two constants have that type from the start: the bytes are checked below
if [ -n "${DE25_GHDL_IMAGE:-}" ]; then
	core_ghdl() { docker run --rm --cpus 1 --memory 6g -v "$PWD:/w:ro" -w /w "$DE25_GHDL_IMAGE" ghdl "$@"; }
else
	core_ghdl() { ghdl "$@"; }
	mkdir -p "$O/vhd"
	sed -E 's/^( *CONSTANT INIT_SL3125[34] : )arr8 :=/\1work.base_pack.arr_uv8(0 TO 1023) :=/' rtl/chf/rom_pack.vhd > "$O/vhd/rom_pack.vhd"
	sed -E 's/arr_uv8\((INIT_SL3125[34])\)/\1/' rtl/chf/channel_f.vhd > "$O/vhd/channel_f.vhd"
	vhd=$(echo "$vhd" | sed -E "s#^rtl/chf/(rom_pack|channel_f)\.vhd#$O/vhd/\1.vhd#")
fi
# shellcheck disable=SC2086
core_ghdl --synth --std=93c -frelaxed --mb-comments --out=verilog $vhd -e chf_core > "$O/chf_core_nl.v" 2> "$O/chf_core_nl.err" ||
	{ echo "FAIL ghdl: chf_core"; head -20 "$O/chf_core_nl.err"; exit 1; }
# an undriven VHDL signal is an X in the netlist, which verilator does not report: GHDL's own warning does
if grep -E 'never assigned|latch' "$O/chf_core_nl.err"; then echo "FAIL ghdl: chf_core"; exit 1; fi
python3 -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]
# ascal's netlist has no parameters: a wrapper takes the instance's
s = open(O + '/ascal_nl.v').read()
s = re.sub(r'^module ascal\b', 'module ascal_nl', s, flags=re.M)
open(O + '/ascal_nl2.v', 'w').write(s)
hdr = re.search(r'^module ascal_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
ports = [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
w = ['module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "",',
     '  FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (', ',\n'.join('  %s wire %s %s' % p for p in ports), ');',
     'ascal_nl nl(%s);' % ', '.join('.%s(%s)' % (p[2], p[2]) for p in ports), 'endmodule']
open(O + '/ascal_wrap.sv', 'w').write('\n'.join(w) + '\n')
# the two system ROMs: each must be, whole, the initial content of one PSU's RAM
nl = open(O + '/chf_core_nl.v').read()
# GHDL 7 names a net \i_cpu.dv after the port it joins; yosys, flattening, gives the port's own net that name and stops
nl = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', nl)
# GHDL writes `ce <= '1'` as an always @* that reads nothing: a simulator never runs it and keeps the initial 0
nl, n = re.subn(r"always @\*\n(\s*)(\w+) = (\d+'b[01]+); // \(isignal\)\n\s*initial\n\s*\2 = [^;]+;", r"initial\n\1\2 = \3; // constant", nl)
if n != 1 or 'initial\n    ce = 1\'b1;' not in nl: sys.exit('FAIL the constant ce is not in the netlist as expected (%d found)' % n)
open(O + '/chf_core_nl.v', 'w').write(nl)
mems = []
for m in re.split(r'^module ', nl, flags=re.M):
    d = {int(i): int(x, 2) for i, x in re.findall(r"^\s*mem\[(\d+)\] = 8'b([01]{8});", m, re.M)}
    # GHDL may store a (0 TO n) array backwards and then reads it at 1023 - address
    rd = re.search(r'<= mem\[(\w+)\];', m)
    if rd and re.search(r"assign %s = 10'b1{10} - " % rd.group(1), m): d = {1023 - i: x for i, x in d.items()}
    mems.append(d)
pack = open('rtl/chf/rom_pack.vhd').read()
for rom in ('INIT_SL31253', 'INIT_SL31254'):
    b = [int(x, 16) for x in re.findall(r'x"(\w\w)"', pack.split('CONSTANT ' + rom)[1].split(';')[0])]
    assert len(b) == 1024, rom
    best = max(sum(m.get(i) == x for i, x in enumerate(b)) for m in mems)
    if sum(m == dict(enumerate(b)) for m in mems) != 1:
        sys.exit('FAIL %s: at most %d of 1024 bytes in one RAM of the netlist' % (rom, best))
    print('chf_elab: %s whole in one RAM' % rom)
qsf = open('ChannelF_DE25.qsf').read()
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "([^"]+)"', qsf, re.M)
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
def qip(path, base):
    out = []
    for m in re.finditer(r'^set_global_assignment -name \w*VERILOG_FILE\s+(.*)$', open(path).read(), re.M):
        f = re.search(r'qip_path\)\s+"?([^\]" ]+)', m.group(1))
        f = base + '/' + f.group(1) if f else m.group(1).strip().strip('"')
        while re.search(r'[^/.]+/\.\./', f): f = re.sub(r'[^/.]+/\.\./', '', f, count=1)
        out.append(f)
    return out
fw, core = qip('de25/de25.qip', 'de25'), qip('de25/files_de25.qip', 'de25')
bench = ['tb/de25/de25_stubs.sv', O + '/ascal_wrap.sv', O + '/ascal_nl2.v', 'tb/de25/hps_subsys_bfm.sv', O + '/chf_core_nl.v']
open(O + '/chf_elab.f', 'w').write('\n'.join(['-D' + d for d in defs] + bench + fw + core) + '\n')
print('chf_elab: %d macros, %d framework files, %d core files' % (len(defs), len(fw), len(core)))
PYEOF
# nets used above their declaration: Pro makes them undriven 1-bit nets, and only slang's strict pass says so
yosys -m slang -p "read_slang --ast-compilation-only --error-limit 0 --top emu -I. -I$O -Isys/de25 -Isys $(tr '\n' ' ' < "$O/chf_elab.f")" \
	> "$O/chf_order.log" 2>&1 || :
# two continuous drivers of one net: verilator is silent, yosys' check is not (emu and all below it)
yosys -m slang -p "read_slang --top emu -I. -I$O -Isys/de25 -Isys --allow-use-before-declare $(tr '\n' ' ' < "$O/chf_elab.f"); proc; check" \
	> "$O/chf_drivers.log" 2>&1 || { echo "FAIL yosys"; grep -m5 -i 'error' "$O/chf_drivers.log"; exit 1; }
ybad=0
if grep -E -A2 'multiple conflicting drivers|found logic loop|used but has no driver' "$O/chf_drivers.log" | head -12 | grep .; then
	echo "FAIL yosys: check of emu"; ybad=1; fi
python3 -I - "$O/chf_order.log" "$O/chf_drivers.log" <<'PYEOF' || ybad=1
import re, sys
# hps_io.sv is the framework's text; each name is one it uses above its declaration
order = set("""VD DW AW byte_cnt fp_dout gamma_en vid_ccnt vid_de_h vid_de_v vid_fclks vid_hcnt vid_htime vid_int vid_pix
vid_pixrep vid_vcnt vid_vtime vid_vtime_hdmi""".split())
# hps_io ports upstream leaves open too: the core has no rumble, PS/2, disk, upload, status or info request. save_idle (DE25 only) open means "not known"
opened = set("""EXT_BUS gamma_bus info info_req ioctl_din ioctl_upload_index ioctl_upload_req joystick_0_ffb joystick_0_rumble
joystick_1_ffb joystick_1_rumble joystick_2_ffb joystick_2_rumble joystick_3_ffb joystick_3_rumble joystick_4_ffb
joystick_4_rumble joystick_5_ffb joystick_5_rumble new_vmode ps2_kbd_clk_in ps2_kbd_data_in ps2_kbd_led_status
ps2_kbd_led_use ps2_mouse_clk_in ps2_mouse_data_in save_idle sd_blk_cnt sd_buff_din sd_lba sd_rd sd_wr status_in status_menumask
status_set video_rotated""".split())
fail = n = 0
log = open(sys.argv[1], errors='replace').read()
for l in log.splitlines():
    m = re.match(r"(?:(\S+?):\d+: )?ERROR: (?:identifier '(\w+)' used before its declaration)?", l)
    if not m or 'Design elaboration failed' in l: continue
    n += 1
    if m.group(1) != 'sys/hps_io.sv' or m.group(2) not in order: fail += 1; print('FAIL order ' + l[:200])
if not n: fail += 1; print('FAIL order: the strict pass did not run')
L = open(sys.argv[2], errors='replace').read().splitlines()
k = 0
for i, l in enumerate(L):
    m = re.match(r"(\S+?):\d+: Warning: (?:input|inout) port '(\w+)' has no connection", l)
    if not m: continue
    k += 1
    if not (m.group(1) == 'channel_f.sv' and L[i + 1].startswith('hps_io #(') and m.group(2) in opened):
        fail += 1; print('FAIL open input ' + l[:200] + ' | ' + L[i + 1][:60])
print('chf_elab: %d early uses in sys/hps_io.sv and %d open inputs of hps_io, allowed by name' % (n, k))
sys.exit(1 if fail else 0)
PYEOF
rc=0
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY -I. -I"$O" -Isys/de25 -Isys \
	--top-module de25_top -f "$O/chf_elab.f" > "$O/chf_elab.log" 2>&1 || rc=$?
python3 -I - "$O/chf_elab.log" "$rc" "$ybad" <<'PYEOF'
import re, sys
bad = ('MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'WIDTHTRUNC', 'SELRANGE', 'CASEINCOMPLETE')
# hps_io outputs whose top bits upstream leaves off too: the core has no option, index or address up there
narrow = ('status', 'ioctl_index', 'ioctl_addr')
allowed = warn = 0
fail = int(sys.argv[3])    # what yosys and slang found, printed above
for l in open(sys.argv[1], errors='replace'):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m or 'Exiting due to' in m.group(5): continue
    kind, tag, f, ln, text = m.groups()
    warn += kind == 'Warning'
    core = f in ('channel_f.sv', 'de25/rtl/pll.sv') or (f or '').endswith('/chf_core_nl.v')
    short = re.match(r"Output port connection '(\w+)' expects", text) if core and (tag or '').startswith('WIDTH') else None
    if short and f == 'channel_f.sv' and short.group(1) in narrow:
        allowed += 1; continue
    if kind == 'Error' or tag in ('IMPLICIT', 'PINNOTFOUND') or (core and tag in bad) or short:
        fail += 1; print('FAIL %s %s:%s: %s' % (tag or kind, f, ln, text[:200]))
if sys.argv[2] != '0' and not fail:
    fail = 1; print('FAIL verilator exit ' + sys.argv[2])
print('%s: chf_elab, %d warnings, %d allowed by name, %d failures' % ('FAILED' if fail else 'PASSED', warn, allowed, fail))
sys.exit(1 if fail else 0)
PYEOF

#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top with this core and the macros of BK0011M_DE25.qsf: the files come from de25/de25.qip and
# de25/files_de25.qip, sys/ascal.vhd (the only VHDL) as GHDL's netlist, as tb/de25/top.sh builds it, the IP as
# stubs. Every undriven, implicit, multiply driven, cut or late-declared net, latch or loop of the core fails, but for
# those named below; slang and yosys then read emu for what verilator does not report, and four planted faults must be seen.
# usage: tb/de25/bk_lint.sh   env: DE25_TB_OUT; verilator, ghdl and yosys with slang on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl yosys; do command -v $t >/dev/null || { echo "bk_lint.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/bk_lint; mkdir -p "$O"
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal_nl.v" 2> "$O/ascal_nl.err"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
python3 -I - "$O" <<'EOP'
import re, sys
O = sys.argv[1]
# the framework's stubs with a three-output de25_pll_core, and Altera's RAM as ram_a5.sv's one-port form uses it
s = open('tb/de25/de25_stubs.sv').read()
t = re.sub(r'module de25_pll_core\(.*?endmodule\n', '', s, flags=re.S); assert t != s
open(O + '/stubs.sv', 'w').write(t + '''
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign outclk_0 = refclk; assign outclk_1 = refclk; assign outclk_2 = refclk; assign locked = ~rst;
endmodule
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= mem[address_a]; end
endmodule
''')
files = []
for q in ('de25/de25.qip', 'de25/files_de25.qip'):
    for m in re.finditer(r'^set_global_assignment\s+-name\s+(?:SYSTEM)?VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+)', open(q).read(), re.M):
        files.append(('de25/' + m.group(1)).replace('de25/../', ''))
assert 'BK0011M.sv' in files and 'de25/rtl/vm1_plm_a5.v' in files
open(O + '/files', 'w').write('\n'.join(files) + '\n')
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', open('BK0011M_DE25.qsf').read(), re.M)
defs.append('DE25_PIX_TX_PS=' + re.search(r'^PIX_TX_PS=(\d+)$', open('de25/ip/make-ip.sh').read(), re.M).group(1))
open(O + '/defs', 'w').write(' '.join('-D' + d for d in defs))
EOP
echo "macros: $(cat "$O/defs")"
# top.sh's own wrapper of the scaler's netlist
sed -n '/^python3 -I - "$O\/ascal_nl.v"/,/^PYEOF/p' tb/de25/top.sh | sed '1d;$d' > "$O/wrap.py"
[ -s "$O/wrap.py" ] || { echo "FAILED: bk_lint, top.sh has no wrapper text"; exit 1; }
python3 -I "$O/wrap.py" "$O/ascal_nl.v" "$O/ascal_wrap.sv"
# shellcheck disable=SC2046
verilator --lint-only --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	$(cat "$O/defs") -I"$O" -I. -Ide25 -Isys/de25 -Isys --top-module de25_top \
	tb/de25/hps_subsys_bfm.sv "$O/stubs.sv" $(cat "$O/files") "$O/ascal_wrap.sv" "$O/ascal_nl.v" > "$O/lint.log" 2>&1 || true
[ -s "$O/lint.log" ] || { echo "FAILED: bk_lint, verilator wrote nothing"; exit 1; }
echo "verilator -Wall: $(grep -c '^%Warning' "$O/lint.log" || :) warnings, $(grep -c '^%Error' "$O/lint.log" || :) errors"
fail=0
# every finding in a file of the core counts, unless it is named here with its reason (file, kind, text)
python3 -I - "$O/lint.log" <<'EOP' || fail=1
import re, sys
BAD = ('IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'PINMISSING', 'PINCONNECTEMPTY', 'PROCASSWIRE',
       'SELRANGE', 'WIDTHTRUNC', 'CASEINCOMPLETE', 'CASEOVERLAP')
ALLOW = {
    # each bit is loaded in one block; the blocks differ in their reset and verilator looks at the whole vector
    ('rtl/VM1/vm1_qbus_se.sv', 'MULTIDRIVEN', "cpu.core.mj'"): 0, ('rtl/VM1/vm1_qbus_se.sv', 'MULTIDRIVEN', "cpu.core.plir'"): 0,
    # a task file write with register 1 (features) does nothing; everything set there is a register
    ('rtl/ide/smk_ide.sv', 'CASEINCOMPLETE', 'example pattern 0x1'): 0,
    # upstream's own cuts: hps_io's upper bits do not concern this core (16 buttons, 32 status bits, 256-word sectors, files below 32 MB)
    **{('BK0011M.sv', 'WIDTHEXPAND', "Output port connection '%s' expects %d bits on the pin connection, but pin connection's VARREF '%s' generates %d" % (n, a, n, b)): 0
       for n, a, b in (('joystick_0', 32, 16), ('joystick_1', 32, 16), ('status', 128, 32), ('sd_buff_addr', 13, 8), ('ioctl_addr', 27, 25), ('ioctl_index', 16, 8))},
    # outputs left open on purpose
    **{(f, 'PINCONNECTEMPTY', "'%s'" % n): 0 for f, n in (('rtl/VM1/vm1_se.v', 'pin_ctrl_ena'), ('rtl/VM1/vm1_se.v', 'pin_sync_ena'), ('rtl/VM1/vm1_se.v', 'pin_dmr_out'),
        ('rtl/VM1/vm1_se.v', 'pin_sack_out'), ('rtl/video.sv', 'freeze_sync'), ('rtl/memory.sv', 'ready'), ('BK0011M.sv', 'VGA_DE'))},
    # hps_io inputs of features this core does not have, open in upstream too: they read 0
    **{('BK0011M.sv', 'PINMISSING', "'%s'" % n): 0 for n in ['joystick_%d_%s' % (i, k) for i in range(6) for k in ('rumble', 'ffb')] + '''ps2_kbd_clk_in
        ps2_kbd_data_in ps2_mouse_clk_in ps2_mouse_data_in video_rotated new_vmode status_in status_set info_req info save_idle sd_blk_cnt ioctl_upload_req
        ioctl_upload_index ioctl_din ioctl_wait EXT_BUS'''.split()},
    # the sound chip's two port inputs reach its read data only, which nothing reads (DO is open)
    ('BK0011M.sv', 'PINMISSING', "'IOA_in'"): 0, ('BK0011M.sv', 'PINMISSING', "'IOB_in'"): 0,
    # the constant 2, a 3-bit parameter, as the index of three bits
    ('de25/rtl/sdram_a5.sv', 'WIDTHTRUNC', 'Bit extraction of var[2:0] requires 2 bit index'): 0,
}
lines = open(sys.argv[1], errors='replace').read().splitlines(); fail = seen = truth = outs = 0
def out_pin(i):     # an open pin: the message goes on with the port's own line
    for l in lines[i + 1:i + 8]:
        if l.startswith('%'): return False
        if re.match(r'\s*\d+ \|\s*output\b', l): return True
    return False
for i, l in enumerate(lines):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m or 'Exiting due to' in l: continue
    kind, tag, f, ln, text = m.groups(); seen += 1
    core = f and (f.startswith(('rtl/', 'de25/rtl/')) or f == 'BK0011M.sv')
    if kind == 'Warning' and tag != 'IMPLICIT' and not (core and (tag in BAD or (tag == 'WIDTHEXPAND' and 'Output port' in text))): continue
    if tag in ('PINMISSING', 'PINCONNECTEMPTY') and out_pin(i): outs += 1; continue
    if tag == 'WIDTHTRUNC' and text.startswith('Logical operator '): truth += 1; continue     # !vector, vector ? a : b: the whole vector is tested
    k = [a for a in ALLOW if a[0] == f and a[1] == tag and a[2] in text]
    if k: ALLOW[k[0]] += 1; continue
    fail += 1; print('FAIL %s %s:%s: %s' % (tag or kind, f, ln, text[:220]))
if not seen: fail += 1; print('FAIL: verilator said nothing at all')
for a, n in ALLOW.items():
    if not n: fail += 1; print('FAIL: allowed but not seen: %s %s %s' % a)
print('verilator: %d messages, %d open outputs, %d vectors tested as a whole, %d allowed, %d failures' % (seen, outs, truth, sum(ALLOW.values()), fail))
sys.exit(1 if fail else 0)
EOP
# slang and yosys read emu: verilator reports neither a net used above its declaration nor one that two assigns drive.
# video_freak is a black box (its mix of = and <= stops yosys)
D=$(cat "$O/defs"); SL="--std 1800-2017 --error-limit 0 --unroll-limit 20000 --top emu $D -I. -I$O -Isys/de25 -Isys"
F=$(grep -v 'de25_top.sv\|sys_top_de25.sv' "$O/files" | tr '\n' ' ')
# yosys has no enum.next(): the same step written out, in a copy
sed 's/\(io_[a-z_]*\)\.next()/io_state_t'"'"'(\1 + 1)/' rtl/disk.sv > "$O/disk.sv"
if grep -q 'next()' "$O/disk.sv" || cmp -s rtl/disk.sv "$O/disk.sv"; then echo "FAILED: bk_lint, disk.sv has changed"; exit 1; fi
emu() { # NAME FILE COPY: emu with COPY in FILE's place; the findings go to $O/NAME.bad
	G=$(for f in $F; do [ "$f" = "$2" ] && printf '%s ' "$3" || printf '%s ' "$f"; done)
	yosys -m slang -p "read_slang --ast-compilation-only $SL $O/stubs.sv $G" > "$O/$1.slang.log" 2>&1 || :
	G=$(printf '%s' "$G" | sed "s#rtl/disk\.sv#$O/disk.sv#")
	yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare --blackboxed-module video_freak $SL $O/stubs.sv $G; hierarchy; proc; check" \
		> "$O/$1.yosys.log" 2>&1 || :
	python3 -I - "$O/$1.slang.log" "$O/$1.yosys.log" > "$O/$1.bad" <<'EOP'
import re, sys
# the framework's text, common to every core; its own benches cover it
FW = re.compile(r"sys/(hps_io\.sv|ddr_svc\.sv|video_mixer\.sv|gamma_corr\.sv|scandoubler\.v|hq2x\.sv|video_freak\.sv|video_freezer\.sv):\d+: ERROR: identifier '\w+' used before its declaration")
sl, ys = (open(f, errors='replace').read() for f in sys.argv[1:])
if not re.search(r'^Build (succeeded|failed)', sl, re.M): print('slang did not run: ' + sl[-300:])
for l in sl.splitlines():
    if not re.search(r'error: ', l, re.I) or FW.match(l) or 'Design elaboration failed' in l: continue
    print('slang ' + l)
if not re.search(r'^Found and reported \d+ problems', ys, re.M): print('yosys did not reach its check: ' + ys[-300:])
for l in ys.splitlines():
    if re.search(r'error: |multiple conflicting drivers|used but has no driver|logic loop|Latch inferred', l, re.I): print('yosys ' + l)
EOP
	[ ! -s "$O/$1.bad" ]
}
if emu emu - -; then echo "slang and yosys: no late, undriven, doubly driven net and no latch in emu"
else fail=1; sed 's/^/FAIL /' "$O/emu.bad" | cut -c1-260 | head -40; fi
plant() { # NAME FILE WHAT_MUST_BE_REPORTED OLD NEW
	mkdir -p "$O/$1"; c="$O/$1/$(basename "$2")"
	python3 -I -c "import sys; f, c, a, b = sys.argv[1:]; s = open(f, encoding='latin-1').read(); assert a in s; open(c, 'w', encoding='latin-1').write(s.replace(a, b, 1))" "$2" "$c" "$4" "$5" ||
		{ echo "FAIL fault $1 did not apply"; fail=1; return; }
	emu "$1" "$2" "$c" || :
	if grep -q "$3" "$O/$1.bad"; then echo "ok   fault $1: $(grep -m1 "$3" "$O/$1.bad" | sed "s#$O/##g" | cut -c1-170)"
	else echo "FAIL fault $1: not caught"; head -3 "$O/$1.bad" | cut -c1-200; fail=1; fi
}
plant late_memory rtl/memory.sv "'cold_addr' used before" 'wire  [7:0] cold_addr;' ''
plant ram_stb_undriven rtl/memory.sv 'ram_stb.*no driver' 'assign ram_stb =  bus_sync & valid & bus_stb;' ''
plant sd_pins_twice BK0011M.sv 'conflicting drivers.*SD_' 'assign {SD_SCK, SD_MOSI, SD_CS} = '"'Z;

assign LED_USER" 'assign {SD_SCK, SD_MOSI, SD_CS} = 3'"'b111; assign SD_CS = LED_USER;

assign LED_USER"
plant trply_latch rtl/memory.sv 'Latch inferred\|logic loop' 'assign TRPLY = RASEL | (dio & trply_q);' 'assign TRPLY = RASEL | (dio & TRPLY);'
[ $fail = 0 ] && echo "PASSED: bk_lint" || { echo "FAILED: bk_lint"; exit 1; }

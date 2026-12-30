#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# saturn_elab.sh: elaborates de25_top with the whole core as Saturn_DE25.qsf builds it (slang; IPs and VHDL as port-only
# modules). env: SAT_REV=Saturn_DS_DE25 the dual-SDRAM revision, DE25_TB_OUT (default tb/out/de25), SLANG, GHDL
set -eu
cd "$(dirname "$0")/../.."
REV=${SAT_REV:-Saturn_DE25}; O=${DE25_TB_OUT:-tb/out/de25}/$REV; mkdir -p "$O"
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
"${GHDL:-ghdl}" -s --std=08 -frelaxed de25/rtl/ram_a5.vhd rtl/CEGen.vhd sys/ascal.vhd > "$O/ghdl.log" 2>&1 || { cat "$O/ghdl.log"; echo "FAILED: saturn_elab (GHDL)"; exit 1; }
python3 -I - "$O" "$REV" <<'EOF'
import re, sys
O, REV = sys.argv[1:3]
qsf = open(REV + '.qsf').read()
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "([^"]+)"', qsf, re.M)
files = []
for q in re.findall(r'^set_global_assignment -name QIP_FILE (\S+)', qsf, re.M):
    for k, f in re.findall(r'^set_global_assignment -name (SYSTEMVERILOG_FILE|VERILOG_FILE)\s+\[file join \$::quartus\(qip_path\) (\S+)', open(q).read(), re.M):
        files.append(f[3:] if f.startswith('../') else 'de25/' + f)
# the framework's bench models of the IPs; the core's own PLL models replace its one-output de25_pll_core
t = open('tb/de25/de25_stubs.sv').read()
t = re.sub(r'^module (cos)\b.*?^endmodule\n', '', t, flags=re.M | re.S)
t = re.sub(r'^module de25_pll_core\(.*?^endmodule\n', '', t, flags=re.M | re.S)
open(O + '/stubs.sv', 'w').write(t)
# port-only modules of the VHDL entities
def ty(s):
    s = s.strip().lower()
    if s.startswith(('integer', 'natural')): return '[31:0] '
    m = re.search(r'\((.*?)\s+(downto|to)\s+(.*?)\)\s*$', s, re.S)
    if not m: return ''
    a, b = (m.group(1), m.group(3)) if m.group(2) == 'downto' else (m.group(3), m.group(1))
    return '[%s:%s] ' % (a, b)
out = ['`default_nettype wire']
for f in ('de25/rtl/ram_a5.vhd', 'rtl/CEGen.vhd', 'sys/ascal.vhd'):
    v = re.sub(r'--[^\n]*', '', open(f, encoding='latin1').read())
    for m in re.finditer(r'\bentity\s+(\w+)\s+is\b(.*?)\bend\b', v, re.I | re.S):
        name, body = m.group(1), m.group(2)
        def section(w):
            i = re.search(r'\b%s\s*\(' % w, body, re.I)
            if not i: return []
            j = i.end(); d = 1; k = j
            while d: d += {'(': 1, ')': -1}.get(body[k], 0); k += 1
            its, dd, cur = [], 0, ''
            for ch in body[j:k - 1]:
                dd += {'(': 1, ')': -1}.get(ch, 0)
                if ch == ';' and dd == 0: its.append(cur); cur = ''
                else: cur += ch
            return [x for x in its + [cur] if x.strip()]
        gen = []
        for it in section('generic'):
            n, r = it.split(':', 1); dv = r.split(':=')[1].strip().lower() if ':=' in r else '0'
            dv = {'true': '1', 'false': '0'}.get(dv, dv)
            dv = re.sub(r'^x"(\w+)"$', lambda k: "%d'h%s" % (4 * len(k.group(1)), k.group(1)), dv)
            if not re.match(r"^[\w'\" ]+$", dv): dv = '0'
            gen += ['parameter %s = %s' % (x.strip().upper() if name.lower() == 'ascal' else x.strip().lower(), dv) for x in n.split(',')]
        up = (lambda s: re.sub(r'[A-Za-z_]\w*', lambda k: k.group(0).upper(), s)) if name.lower() == 'ascal' else (lambda s: s)
        prt = []
        for it in section('port'):
            n, r = it.split(':', 1); mm = re.match(r'\s*(in|out|inout)\s+(.*)', r.split(':=')[0], re.I | re.S)
            dr = {'in': 'input', 'out': 'output', 'inout': 'inout'}[mm.group(1).lower()] if mm else 'input'
            prt += ['%s wire %s%s' % (dr, up(ty(mm.group(2) if mm else r)), x.strip()) for x in n.split(',')]
        out.append('module %s%s (\n%s);\nendmodule' % (name, ' #(%s)' % ', '.join(gen) if gen else '', ',\n'.join(prt)))
out.append('''module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 0, width_b = 1, widthad_b = 1,
	numwords_b = 0, width_byteena_a = 1, byte_size = 8, outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	address_reg_b = "", clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "",
	lpm_type = "") (input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	input wire [width_byteena_a-1:0] byteena_a, output wire [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b);
endmodule''')
open(O + '/vhdl_ports.sv', 'w').write('\n'.join(out) + '\n')
fl = ['-D ' + d for d in defs] + ['-D DE25_PIX_TX_PS=5555'] + \
     [O + '/stubs.sv', 'tb/de25/sat_pll_models.sv', 'tb/de25/lp4b_emif_stub.sv', 'tb/de25/hps_subsys_bfm.sv'] + \
     files + [O + '/vhdl_ports.sv']
open(O + '/saturn.f', 'w').write('\n'.join(fl) + '\n')
print('saturn_elab: %d macros, %d files of the build' % (len(defs), len(files)))
EOF
rc=0
"${SLANG:-slang}" --single-unit --translate-off-format synopsys,translate_off,translate_on -I sys -I sys/de25 -I . -I "$O" \
	--error-limit 0 --timescale 1ns/1ps --top de25_top -f "$O/saturn.f" > "$O/elab.log" 2>&1 || rc=$?
# a use before the declaration in sys/ is the framework's own order, which its Quartus builds accept
[ -s "$O/elab.log" ] || { echo "FAILED: saturn_elab (slang wrote nothing, status $rc)"; exit 1; }
grep -E 'error:|implicit' "$O/elab.log" | grep -vE '^sys/[^ ]+: error: identifier .* used before its declaration' | sort -u > "$O/elab.bad" || :
echo "saturn_elab: $(grep -cE '^sys/.*used before its declaration' "$O/elab.log" || :) uses before a declaration in the framework's files (not judged)"
[ ! -s "$O/elab.bad" ] && grep -q '^    de25_top$' "$O/elab.log" && echo "PASSED: saturn_elab $REV" || { head -40 "$O/elab.bad"; echo "FAILED: saturn_elab ($O/elab.log)"; exit 1; }

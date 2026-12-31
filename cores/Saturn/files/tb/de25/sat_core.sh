#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# sat_core.sh [scratch dir] [Verilator options]: the whole core on models of the board, running sat_core_prog.py's SH-2
# program over every memory at two clock rates. SAT_REV=Saturn_DS_DE25 takes the dual-SDRAM revision,
# SAT_MIX=seed sat_core_mix.py's random loads, stores and DMAs of both CPUs. Several minutes. SAT_RF=1 forces a refresh of
# work RAM-H every 64 clocks, so that many reads wait; SAT_RF=2 as well, but the SH-2 is not told (must fail)
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd)
REV=${SAT_REV:-Saturn_DE25}; export REV
W=${1:-$here/tb/de25/work/sat_core_$REV}; shift || :
mkdir -p "$W"; W=$(cd "$W" && pwd); cd "$here"
printf '`define BUILD_DATE "000000"\n' > "$W/build_id.v"
if [ -n "${SAT_MIX:-}" ]; then PYTHONDONTWRITEBYTECODE=1 python3 tb/de25/sat_core_mix.py "$W/prog.hex" "$SAT_MIX"; run="+GOOD=24 +MS=240"; else python3 -I tb/de25/sat_core_prog.py "$W/prog.hex"; run=; fi
"${GHDL:-ghdl}" --synth --std=08 -frelaxed --out=verilog rtl/CEGen.vhd -e CEGen > "$W/cegen.v" 2> "$W/cegen.err"
python3 -I - "$W" <<'EOF'
import os, re, sys
W = sys.argv[1]
defs = re.findall(r'^set_global_assignment -name VERILOG_MACRO "([^"]+)"', open(os.environ['REV'] + '.qsf').read(), re.M)
fl = ['+define+' + d for d in defs]
for f in re.findall(r'^set_global_assignment -name (?:SYSTEMVERILOG_FILE|VERILOG_FILE)\s+\[file join \$::quartus\(qip_path\) (\S+)', open('de25/files_ds_de25.qip' if '_DS_' in os.environ['REV'] else 'de25/files_de25.qip').read(), re.M):
    f = f[3:] if f.startswith('../') else 'de25/' + f
    t = open(f, encoding='latin1').read().replace('\r\n', '\n')
    t = re.sub(r'//\s*synopsys translate_off.*?//\s*synopsys translate_on[^\n]*', '', t, flags=re.S)   # as synthesis reads it
    if f == 'Saturn.sv':                                     # the SMPC's firmware boots for 0.5 s: four times its clock, here alone
        t, n = re.subn(r'(CEGen SMPC_CEGen.*?\.OUT_CLK\()\w+', r'\g<1>16000000', t, count=1, flags=re.S); assert n == 1
    rf = os.environ.get('SAT_RF', '')
    if rf and f == 'de25/rtl/sdram2_a5.sv': t, n = re.subn(r'rf_must <= rf_age\[12\] & rf_age\[11\]', 'rf_must <= |rf_age[12:6]', t); assert n == 1
    if rf == '2' and f == 'Saturn.sv': t, n = re.subn(r'\.MEM_HOLD\(sdr2_stall\)', ".MEM_HOLD(1'b0)", t); assert n == 1
    if 'FX68K' in f: t = t.replace('typedef struct {', 'typedef struct packed {')                      # Verilator's need alone
    g = os.path.join(W, 'src', f); os.makedirs(os.path.dirname(g), exist_ok=True)
    open(g, 'w', encoding='latin1').write(t); fl.append(g)
fl += ['sys/math.sv', 'sys/de25/de25_sdram_clk.sv', W + '/cegen.v']
fl += ['tb/de25/sat_pll_models.sv', 'tb/de25/sat_core_tb.sv']
open(W + '/core.f', 'w').write('\n'.join(fl) + '\n')
for m in ('rtl/Saturn/SMPC/smpc.mif', 'rtl/cdb105m.mif'):                # .mif -> $readmemh
    out = []
    for l in open(m).read().split('BEGIN')[1].split('END')[0].split(';'):
        x = re.match(r'\s*(?:\[([0-9A-Fa-f]+)\.\.([0-9A-Fa-f]+)\]|([0-9A-Fa-f]+))\s*:\s*([0-9A-Fa-f ]+)', l)
        if not x: continue
        a = int(x.group(1) or x.group(3), 16); v = x.group(4).split()
        n = int(x.group(2), 16) - a + 1 if x.group(2) else len(v)
        out += ['@%x %s' % (a + i, v[i % len(v)]) for i in range(n)]
    g = os.path.join(W, m + '.hex'); os.makedirs(os.path.dirname(g), exist_ok=True); open(g, 'w').write('\n'.join(out) + '\n')
for m in ('microrom.mem', 'nanorom.mem'): open(os.path.join(W, m), 'w').write(open('rtl/FX68K/' + m).read())
EOF
"${VERILATOR:-verilator}" --binary --timing --no-assert -j 2 -O3 -MAKEFLAGS "OPT_FAST=-O2" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-INITIALDLY --timescale-override 1ps/1ps --x-initial 0 --x-assign 0 \
	-Isys -I. -I"$W" --top sat_core_tb --Mdir "$W/obj" "$@" -f "$W/core.f" > "$W/build.log" 2>&1 || { grep -E '%Error|error:' "$W/build.log" | head -20; echo "FAILED: sat_core (build)"; exit 1; }
cd "$W" && ./obj/Vsat_core_tb $run > run.log 2>&1 || :
cat run.log
grep -q '^PASS sat_core' run.log

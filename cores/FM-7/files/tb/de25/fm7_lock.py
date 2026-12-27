#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes the two machines of tb/de25/fm7_lock.sh. OUT/a.sv: the core as FM-7_DE25 builds it. OUT/b.sv: BASE's text, every module
# renamed up_*, on the same RAM modules. usage: fm7_lock.py OUT BASE [same=MODULE,...] [fault=NAME]   (BASE: a revision or a directory)
# same: these modules come from the DE25 text on both sides. fault: one planted fault in a.sv (NAME of FAULTS below).
import os
import re
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
out, base = sys.argv[1:3]
opt = dict(a.split('=', 1) for a in sys.argv[3:])
same = set(filter(None, opt.get('same', '').split(',')))

# name: (file, text, replacement)
FAULTS = {
    'cpu_on_fall': ('rtl/mc6809s.v', '.s(CLK4), .rise(ev4), .fall()', '.s(CLK4), .rise(), .fall(ev4)'),
    'q_as_e': ('rtl/mc6809s.v', "(clk4_cnt == 2'b11) & rQ", "(clk4_cnt == 2'b10) & rQ"),
    'timer_early': ('rtl/CLKCTRL.v', "(m93 == 4'd7)", "(m93 == 4'd6)"),
    'tick_lost': ('rtl/CLKCTRL.v', '.s(SVIDEOCLK), .rise(ev_svid)', ".s(1'b0), .rise(ev_svid)"),
    'raster_on_fall': ('rtl/MB60H010.v', '.rise(ev_sft), .fall()', '.rise(), .fall(ev_sft)'),
    'pixel_on_fall': ('rtl/PAL.v', '.s(SFTCLK), .rise(ev_sft), .fall()', '.s(SFTCLK), .rise(), .fall(ev_sft)'),
    'no_load_event': ('rtl/PAL.v', '(ev_sft | lod_rise | clr1)', '(clr1)'),
    'no_clear': ('rtl/PAL.v', "  if (clr2) begin\n    R3SHIFT", "  if (1'b0) begin\n    R3SHIFT"),
    'palette_unheld': ('rtl/PAL.v', 'if (RE) Q <= raw', 'Q <= raw'),
    'key_mask_lost': ('rtl/KEYBOARD.v', '(~WFD02n & E_FALL)', "1'b0"),
    'ram_write_lost': ('rtl/core.v', 'AV_FM7PAGE_WRITE : ~WTQEn', "AV_FM7PAGE_WRITE : 1'b0"),
    'tape_on_fall': ('rtl/t77_decode.v', '.rise(ev_tick), .fall()', '.rise(), .fall(ev_tick)'),
}


def show(path):
    if os.path.isdir(base):                     # upstream's text without git, for a machine that has only the files
        return open(os.path.join(base, path), encoding='latin-1', newline='').read()
    return subprocess.run(['git', 'show', '%s:%s' % (base, path)], stdout=subprocess.PIPE, check=True).stdout.decode('latin-1')


def pick(text, on):
    """resolves MISTER_DE25 and VERILATOR (the DE10's own text, so undefined); every other conditional stays"""
    res, st = [], []
    for line in text.replace('\r', '').split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b\s*(\w*)', line)
        ours = False
        if m:
            k, n = m.groups()
            if k in ('ifdef', 'ifndef'):
                ours = n in ('MISTER_DE25', 'VERILATOR')
                st.append(((on and n == 'MISTER_DE25') == (k == 'ifdef')) if ours else None)
            else:
                ours = st[-1] is not None
                if ours and k == 'else':
                    st[-1] = not st[-1]
                if k == 'endif':
                    st.pop()
        res.append('' if ours or not all(s is None or s for s in st) else line)
    return '\n'.join(res)


qip = re.findall(r'VERILOG_FILE\s+\[file join \S+ (\S+) *\]', open('de25/files_de25.qip').read())
files = [f[3:] for f in qip if f.startswith('../rtl/')]
a, b, names = {}, {}, []
for f in files:
    a[f] = pick(open(f, encoding='latin-1', newline='').read(), True)
    b[f] = pick(show(f), False)
if 'fault' in opt:
    f, x, y = FAULTS[opt['fault']]
    if a[f].count(x) != 1:
        sys.exit('fault %s: its text is not there once' % opt['fault'])
    a[f] = a[f].replace(x, y)
MOD = re.compile(r'^[ \t]*module[ \t]+(\w+)', re.M)
for f in files:
    if set(MOD.findall(a[f])) & same:
        b[f] = a[f]
b['rtl/wd1793.sv'] = re.sub(r'\bmodule wd1793_dpram\b.*?\bendmodule\b', '', b['rtl/wd1793.sv'], flags=re.S)
names = sorted({n for t in b.values() for n in MOD.findall(t)}, key=len, reverse=True)
for f in files:
    b[f] = MOD.sub(lambda m: m.group(0)[:-len(m.group(1))] + 'up_' + m.group(1), b[f])
    b[f] = re.sub(r'^([ \t]*)(%s)(?=[ \t]*#[ \t]*\(|[ \t]+\w+[ \t]*\()' % '|'.join(names), r'\1up_\2', b[f], flags=re.M)
for n, d in (('a', a), ('b', b)):
    with open('%s/%s.sv' % (out, n), 'w', encoding='latin-1') as o:
        for f in files:
            o.write('// ---- %s\n%s\n' % (f, d[f]))
print('%d files, %d modules, same: %s, fault: %s' % (len(files), len(names), ' '.join(sorted(same)) or '-', opt.get('fault', '-')))

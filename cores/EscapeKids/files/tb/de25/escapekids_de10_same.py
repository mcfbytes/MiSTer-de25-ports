#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The DE10 build's text is upstream's: every Verilog file this branch changed outside sys/, de25/ and tb/ gives upstream's
tokens without MISTER_DE25, under the DE10 build's macros, under none, and under each name the file tests; and other tokens
with it. usage: escapekids_de10_same.py <scratch folder> [base commit]   needs git and iverilog"""
import os, re, shutil, subprocess, sys
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.chdir(ROOT)
OUT = os.path.abspath(sys.argv[1])
BASE = sys.argv[2] if len(sys.argv) > 2 else 'master'
TOK = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S', re.S)
# changed on purpose: none of them is a source of the DE10 build
OTHER = {'.gitignore'}
base = os.path.join(OUT, 'base')
if os.path.exists(base):
    sys.exit('%s is there already' % base)
os.makedirs(base)
tar = subprocess.run(['git', 'archive', BASE, 'rtl', 'EscapeKids.sv'], stdout=subprocess.PIPE, check=True).stdout
subprocess.run(['tar', '-x', '-C', base], input=tar, check=True)
shutil.copytree('sys', os.path.join(base, 'sys'))
# iverilog takes an include on a line of its own only: upstream's one-line header is split in the copy, as it is here
f = os.path.join(base, 'rtl/esckids/escape_kids_emu.sv')
text = open(f).read()
assert text.count('module emu(`include "sys/emu_ports.vh");') == 1
open(f, 'w').write(text.replace('module emu(`include "sys/emu_ports.vh");', 'module emu(\n`include "sys/emu_ports.vh"\n);'))
changed = subprocess.run(['git', 'diff', '--name-only', '--diff-filter=MDRT', BASE, '--', ':!sys', ':!de25', ':!tb', ':!docs'],
                         stdout=subprocess.PIPE, text=True, check=True).stdout.split()
macros = [m.partition('=')[::2] for m in re.findall(r'VERILOG_MACRO "([^"]+)"', open('EscapeKids.qsf').read()) if not m.startswith('MISTER_')]
de10 = ['%s=%s' % (k, v) if v else k for k, v in macros] + ['JTFRAME_BA0_LEN=32', 'JTFRAME_BA2_PRIO', 'JTFRAME_RFSH_HBLANK', 'JTKCPU_DEBUG']


def tokens(root, f, defs):
    out = os.path.join(OUT, 'same.pp')
    inc = ['.', 'rtl', 'rtl/vendor/jtcores/modules/jtframe/hdl/inc', 'rtl/vendor/jtcores/modules/jtkcpu/hdl', 'sys']
    r = subprocess.run(['iverilog', '-E', '-g2012', '-o', out] + ['-I' + i for i in inc] + ['-D' + d for d in defs] + [f], cwd=root,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    text = open(out, errors='replace').read() if r.returncode == 0 else None
    return None if text is None else [t for t in TOK.findall(text) if t[:2] not in ('//', '/*') and not t.startswith('`line')]


bad = n = 0
gone = subprocess.run(['git', 'diff', '--name-only', '--diff-filter=D', BASE, '--', ':!sys'], stdout=subprocess.PIPE, text=True, check=True).stdout.split()
for f in gone:
    print('FAIL %s: not there any more' % f)
    bad += 1
for f in changed:
    if not re.search(r'\.s?v$|\.vh$|\.inc$', f):
        ok = f in OTHER
        print('%s %s: not Verilog' % ('ok  ' if ok else 'FAIL', f))
        bad += not ok
        continue
    text = open(f, errors='replace').read()
    names = sorted(set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', text)) - {'MISTER_DE25'})
    sets = [de10, de10 + ['ALTERA_RESERVED_QIS'], []] + [[x + '=1'] for x in names]
    diff = 0
    for d in sets:
        a, b = tokens(ROOT, f, d), tokens(base, f, d)
        if a != b:
            diff += 1
            if diff == 1 and a and b:
                k = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), 0)
                print('     %s\n     %s' % (' '.join(a[k-5:k+9]), ' '.join(b[k-5:k+9])))
    q = de10 + ['ALTERA_RESERVED_QIS']
    live = tokens(ROOT, f, q + ['MISTER_DE25=1']) != tokens(ROOT, f, q)
    layout = f.endswith(('jtframe_dial.v',))
    ok = diff == 0 and tokens(base, f, de10) is not None and (live or layout)
    n += len(sets)
    bad += not ok
    print('%s %s: upstream\'s tokens under %d of %d macro sets, %s' % ('ok  ' if ok else 'FAIL', f, len(sets) - diff, len(sets),
          'others with MISTER_DE25' if live else 'a change of layout only' if layout else 'and the same with MISTER_DE25'))
shutil.rmtree(base)
print('escapekids_de10_same: %s, %d files, %d comparisons' % ('FAIL' if bad else 'PASS', len(changed), n))
sys.exit(bad != 0)

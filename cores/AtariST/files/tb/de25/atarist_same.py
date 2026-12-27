#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks of the port that need no simulator. usage: python3 -I tb/de25/atarist_same.py [BASE]   (default 9c66425, upstream)
#   1  the DE10 text: without MISTER_DE25 every file of the core reads as upstream's, token for token, under every set of
#      the macros it tests; and MISTER_DE25 does change the files that have it. No other upstream file is touched
#   2  the DE25 text: no name used before its declaration (tb/de25/fwdref_scan.py), none declared twice in a module, and
#      every port connected by name exists on the module it names
#   3  the file list: files.qip's and its sub-qips', in order, less what de25/files_de25.qip says it replaces
#   4  de25/rtl/usart_top_a5.vhd is upstream's usart_top.vhd but for `entity`; blt_pkg.sv has stBlitter.sv's type
import importlib.util, itertools, os, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
os.chdir(os.path.join(HERE, '../..'))
sys.dont_write_bytecode = True
BASE = sys.argv[1] if len(sys.argv) > 1 else '9c66425'
fails = checks = 0
def check(ok, msg):
    global fails, checks
    checks += 1
    if not ok: fails += 1; print('FAIL ' + msg)
def git(*a): return subprocess.run(['git', *a], stdout=subprocess.PIPE, check=True).stdout.decode('latin-1').replace('\r\n', '\n')
def read(f): return open(f, encoding='latin-1', newline='').read().replace('\r\n', '\n')
def pre(src, defs):
    out, st, live = [], [], True
    for l in src.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif)\b\s*(\w*)', l)
        if not m: out.append(l if live else ''); continue
        k, n = m.groups()
        if k in ('ifdef', 'ifndef'): c = (n in defs) == (k == 'ifdef'); st.append((c, live)); live = live and c
        elif k == 'elsif': t, p = st.pop(); c = not t and n in defs; st.append((t or c, p)); live = p and c
        elif k == 'else': t, p = st.pop(); st.append((True, p)); live = p and not t
        else: live = st.pop()[1]
        out.append('')
    assert not st
    return '\n'.join(out)
TOK = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S', re.S)
def tokens(t): return [x for x in TOK.findall(t) if not x.startswith(('//', '/*'))]

# 1
OK = {'.gitignore', 'README.md', 'AtariST.sv', 'hps_ext.v'}
changed = [l.split('\t') for l in git('diff', '--no-renames', '--name-status', BASE).splitlines()]
mine = sorted(f for s, f in changed if s != 'A' and not f.startswith('sys/'))
check(all(f in OK or (f.startswith('rtl/') and f.endswith(('.v', '.sv'))) for f in mine), 'upstream files touched: %s' % mine)
check(not [f for s, f in changed if s == 'D'], 'an upstream file is deleted')
n = 0
for f in [f for f in mine if f.endswith(('.v', '.sv'))]:
    old, new = git('show', '%s:%s' % (BASE, f)), read(f)
    names = sorted(set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', old + new)) - {'MISTER_DE25'})
    sets = [s for r in range(len(names) + 1) for s in itertools.combinations(names, r)]
    for s in sets: check(tokens(pre(old, set(s))) == tokens(pre(new, set(s))), '%s differs from %s with %s' % (f, BASE, s or 'no macro'))
    check(tokens(pre(new, {'MISTER_DE25'})) != tokens(pre(new, set())), '%s: MISTER_DE25 changes nothing' % f)
    n += len(sets)
print('1  %d files are upstream\'s text without MISTER_DE25, under %d macro sets' % (len([f for f in mine if f.endswith('v')]), n))

# 3 (before 2, which needs the list)
def qip(path, base):
    r = []
    for m in re.finditer(r'set_global_assignment -name (\w+)_FILE\s+(\[[^\]]*\]|\S+)', read(path)):
        g = re.search(r'qip_path\)\s+([^\] ]+)', m[2])
        f = os.path.normpath(os.path.join(base, g[1])) if g else m[2]
        if m[1] == 'QIP': r += qip(f, os.path.dirname(f))
        elif re.search('VERILOG|VHDL', m[1]): r.append(f)
    return r
want = [{'rtl/mfp/usart_top.vhd': 'de25/rtl/usart_top_a5.vhd'}.get(f, f) for f in qip('files.qip', '.')]
i, j = want.index('de25/rtl/usart_top_a5.vhd'), want.index('rtl/mfp/usart_tx.vhd'); want[i], want[j] = want[j], want[i]
have = qip('de25/files_de25.qip', 'de25')
frame = qip('de25/de25.qip', 'de25')
check([f for f in have if f in want] == want, 'de25/files_de25.qip does not list files.qip\'s files in its order')
check(not set(have) & set(frame) and len(have) == len(set(have)), 'a file listed twice')
for f in have: check(os.path.exists(f), 'no file ' + f)
print('3  de25/files_de25.qip: %d files, %d of them upstream\'s list' % (len(have), len(want)))

# 2
spec = importlib.util.spec_from_file_location('fwdref_scan', os.path.join(HERE, 'fwdref_scan.py'))
scan = importlib.util.module_from_spec(spec); spec.loader.exec_module(scan)
macros = scan.macros('AtariST_DE25.qsf')
core = [f for f in have if f.endswith('v') and not f.startswith('sys/')]
# false hits: a block's own integer `i` against a later genvar, and a block's own `rem` against a later register
FALSE = {('rtl/fdc1772/fdc1772.sv', 'i'), ('rtl/fdc1772/scp_track.sv', 'rem')}
ports = scan.module_ports(core, macros)
hits = [h for f in core for h in scan.scan(f, macros, ports) if (h[0], h[2]) not in FALSE]
for h in hits: check(False, '%s:%d: %s used before its declaration at %d' % (h[0], h[1], h[2], h[3]))
check(not hits, '%d forward references' % len(hits))
def clean(f): return re.sub(r'"(?:\\.|[^"\\\n])*"', '""', '\n'.join(scan.preprocess(read(f), set(macros))))
KW = r'\b(?:wire|reg|logic|integer|localparam|parameter)\b(?:\s+(?:signed|integer))?\s*(?:\[[^\]]*\]\s*)*([^;]*);'
mods, nd, np = {}, 0, 0
for f in [x for x in have + frame if x.endswith('v')]:
    t = clean(f)
    for m in re.finditer(r'\bmodule\s+(\w+)(.*?)\bendmodule\b', t, re.S): mods[m[1]] = (f, m[2])
for name, (f, body) in mods.items():
    if f not in core: continue
    d = 0; flat = []                        # module scope only: outside begin/end, functions and the header
    for tk in re.split(r'(\bbegin\b|\bend\b|\bfunction\b|\bendfunction\b|\btask\b|\bendtask\b)', body[body.index(';'):]):
        if tk in ('begin', 'function', 'task'): d += 1
        elif tk in ('end', 'endfunction', 'endtask'): d -= 1
        elif d == 0: flat.append(tk)
    seen = set()
    for m in re.finditer(KW, ' '.join(flat)):
        s = m[1]
        for _ in range(5): s = re.sub(r'\{[^{}]*\}|\([^()]*\)|\[[^\[\]]*\]', '', s)
        for p in s.split(','):
            g = re.match(r'\s*(\w+)', p)
            if g: check(g[1] not in seen, '%s: %s declared twice in %s' % (f, g[1], name)); seen.add(g[1]); nd += 1
for name, (f, body) in mods.items():
    if f not in core: continue
    for m in re.finditer(r'(?:^|;|\bbegin\b(?:\s*:\s*\w+)?|\bend\b)\s*(\w+)\s*(?:#\s*\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)\s*)?(\w+)\s*\(\s*((?:\.|\n).*?)\)\s*(?=;)', body, re.S):
        if m[1] not in mods or not m[3].lstrip().startswith('.'): continue
        hb = mods[m[1]][1]; head = hb[:hb.index(';')]
        for p in re.findall(r'\.(\w+)\b(?=\s*[(,)\n])', re.sub(r'\([^()]*(?:\([^()]*(?:\([^()]*\)[^()]*)*\)[^()]*)*\)', '()', m[3])):
            np += 1; check(re.search(r'\b%s\b' % p, head) or re.search(r'\b(?:input|output|inout)\b[^;]*\b%s\b' % p, hb),
                           '%s: %s has no port %s' % (f, m[1], p))
check(nd > 1500 and np > 500, 'the scan saw only %d declarations and %d connections' % (nd, np))
print('2  %d files: %d declarations, %d named connections' % (len(core), nd, np))

# 4
up = git('show', BASE + ':rtl/mfp/usart_top.vhd').replace('\r', '')
a5 = read('de25/rtl/usart_top_a5.vhd')
check(a5.split('\n', 3)[3] == up.replace(': work.USART', ': entity work.USART') and up.count(': work.USART') == 3, 'usart_top_a5.vhd')
st = lambda t: tokens(re.search(r'typedef struct \{.*?\} blt_clks;', t, re.S)[0])
check(st(read('de25/rtl/blt_pkg.sv')) == st(git('show', BASE + ':rtl/stBlitter.sv')), 'blt_pkg.sv: not stBlitter.sv\'s type')
print('4  usart_top_a5.vhd and blt_pkg.sv follow upstream')
print('%s: atarist_same, %d checks, %d failures' % ('FAILED' if fails else 'PASSED', checks, fails))
sys.exit(1 if fails else 0)

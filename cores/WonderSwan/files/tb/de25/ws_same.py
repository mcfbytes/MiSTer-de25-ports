#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks of the port that need no simulator. usage: python3 -I tb/de25/ws_same.py [BASE]   (default c964245, upstream main)
#   1  the DE10 text: without MISTER_DE25 every file of the core reads as upstream's, token for token, under every set of
#      the macros it tests; and MISTER_DE25 does change the files that have it. No other upstream file is touched.
#      One accepted difference: emu's port list is sys/emu_ports.vh, which the framework's sys_top.v needs
#   2  WonderSwan.sv as the DE25 build reads it: no net used before its declaration, none declared twice
#   3  the file list: files.qip's, in order, less what de25/files_de25.qip says it replaces; every file exists
#   5  without and with each macro set: emu has every port sys_top.v connects, HPS_BUS is hps_io's width, and the sys/
#      modules WonderSwan.sv uses have every port it connects
#   4  every dpram instance has the ports of de25/rtl/ws_ram_a5.vhd, and a clock_b that has all of clock_a's edges
import itertools, os, re, subprocess, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
BASE = sys.argv[1] if len(sys.argv) > 1 else 'c964245'
fails = checks = 0
def check(ok, msg):
    global fails, checks
    checks += 1
    if not ok: fails += 1; print('FAIL ' + msg)
def git(*a): return subprocess.run(['git', *a], stdout=subprocess.PIPE, text=True, check=True).stdout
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

def ports_out(t, lst):       # emu's port list replaced by lst
    m = re.search(r'module emu\s*\((.*?)^\);', t, re.S | re.M)
    return t[:m.start(1)] + lst + t[m.end(1):], m[1]

# 1
changed = [l.split('\t') for l in git('diff', '--no-renames', '--name-status', BASE).splitlines()]
mine = sorted(f for s, f in changed if s != 'A' and not f.startswith('sys/'))
check(mine == ['.gitignore', 'README.md', 'WonderSwan.sv', 'rtl/savestate_ui.sv', 'rtl/sdram.sv'], 'upstream files touched: %s' % mine)
for f in [f for f in mine if f.endswith('.sv')]:
    old, new = git('show', '%s:%s' % (BASE, f)), open(f).read()
    if f == 'WonderSwan.sv':
        old, new = ports_out(old, '')[0], ports_out(new, '')
        check(tokens(new[1]) == ['`include', '"sys/emu_ports.vh"'], 'emu\'s port list is not sys/emu_ports.vh alone')
        new = new[0]
    names = sorted(set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', old + new)) - {'MISTER_DE25'})
    sets = [s for r in range(len(names) + 1) for s in itertools.combinations(names, r)]
    for s in sets: check(tokens(pre(old, set(s))) == tokens(pre(new, set(s))), '%s differs from %s with %s' % (f, BASE, s or 'no macro'))
    check(tokens(pre(new, {'MISTER_DE25'})) != tokens(pre(new, set())), '%s: MISTER_DE25 changes nothing' % f)
    print('%s: upstream\'s text under %d macro sets' % (f, len(sets)))

# 2
qsf = open('WonderSwan_DE25.qsf').read()
macros = set(re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+)', qsf, re.M))
t = pre(open('WonderSwan.sv').read(), macros)
t = re.sub(r'/\*.*?\*/', lambda m: re.sub(r'[^\n]', ' ', m[0]), t, flags=re.S)
t = re.sub(r'"(?:\\.|[^"\\\n])*"', '""', re.sub(r'//[^\n]*', '', t))
start = re.search(r'^\);', t, re.M).start()
line = lambda p: t[:p].count('\n') + 1
decl = {}
for m in re.compile(r'\b(?:wire|reg|logic|integer|longint)\b(?:\s+signed)?\s*(?:\[[^\]]*\]\s*)?([^;]*);').finditer(t, start):
    s = m[1]
    for _ in range(4): s = re.sub(r'\{[^{}]*\}|\([^()]*\)', '', s)
    for p in s.split(','):
        n = re.match(r'\s*(\w+)', p)
        if n: decl.setdefault(n[1], []).append(m.start())
check(len(decl) > 150, 'the scan found only %d declarations' % len(decl))
for n, at in decl.items():
    check(len(at) == 1, 'WonderSwan.sv: %s declared at lines %s' % (n, [line(a) for a in at]))
    u = re.compile(r"(?<![\w.'`$])" + n + r'\b').search(t, start)
    check(u.start() >= at[0], 'WonderSwan.sv:%d: %s used before its declaration at %d' % (line(u.start()), n, line(at[0])))
print('WonderSwan.sv: %d names, each declared once and before its use' % len(decl))

# 3
def qip(path, base):
    r = []
    for m in re.finditer(r'^set_global_assignment -name \w*(?:VERILOG|VHDL)_FILE\s+(.*)$', open(path).read(), re.M):
        g = re.search(r'qip_path\)\s+([^\] ]+)', m[1])
        r.append(os.path.normpath(os.path.join(base, g[1])) if g else m[1].strip())
    return r
want = [{'rtl/dpram.vhd': 'de25/rtl/ws_ram_a5.vhd'}.get(f, f) for f in qip('files.qip', '.')]
have = qip('de25/files_de25.qip', 'de25')
check([f for f in have if f in want] == want, 'de25/files_de25.qip does not list files.qip\'s files in its order')
check(not set(have) & set(qip('de25/de25.qip', 'de25')), 'a file listed twice')
for f in have: check(os.path.exists(f), 'no file ' + f)
print('de25/files_de25.qip: %d files, %d of them upstream\'s list' % (len(have), len(want)))

# 4
ports = set(re.findall(r'^\t\t(\w+)\s*:\s*(?:in|out)', open('de25/rtl/ws_ram_a5.vhd').read().split('architecture')[0], re.M))
n = 0
for f in [f for f in want if f.endswith('.vhd') and f != 'de25/rtl/ws_ram_a5.vhd']:
    s = re.sub(r'--[^\n]*', '', open(f, errors='replace').read())
    for m in re.finditer(r'entity\s+work\.dpram\b(.*?);', s, re.S):
        body = m[1].split('port map')[1]; c = dict(re.findall(r'(\w+)\s*=>\s*([^,\n]+?)\s*(?:,|\n|$)', body)); n += 1
        check(set(c) <= ports, '%s: a dpram connects %s' % (f, sorted(set(c) - ports)))
        check((c['clock_a'], c['clock_b']) in (('clk', 'clk'), ('clk', 'clk_ram')), '%s: a dpram on %s and %s' % (f, c['clock_a'], c['clock_b']))
check(n == 6, '%d dpram instances, not 6' % n)

# 5
def header(t, mod):           # port name -> width text
    m = re.search(r'\bmodule\s+' + mod + r'\s*(?:#\s*\(.*?\)\s*)?\((.*?)\);', t, re.S)
    return ports(m[1])
def ports(t):
    t = re.sub(r'//[^\n]*', '', re.sub(r'^\s*`(?:define|include).*$', '', t, flags=re.M)); r = {}; w = ''
    for p in re.split(r',(?![^\[{(]*[\]})])', t):
        m = re.match(r'\s*(?:(input|output|inout)\b\s*(?:wire|reg|logic)?\s*(?:signed)?\s*((?:\[[^\]]*\])?))?\s*(\w+)', p)
        if m:
            if m[1]: w = re.sub(r'\s', '', m[2])
            r[m[3]] = w
    return r
def instances(t):             # module, connected port names
    t = re.sub(r'"(?:\\.|[^"\\\n])*"', '""', re.sub(r'//[^\n]*', '', t))
    for m in re.finditer(r'^[ \t]*(\w+)\s*(#\s*\()?', t, re.M):
        def close(i):
            d = 0
            for j in range(i, len(t)):
                d += (t[j] in '([{') - (t[j] in ')]}')
                if d == 0: return j + 1
            return len(t)
        e = close(m.end() - 1) if m[2] else m.end(1)
        n = re.match(r'\s+(\w+)\s*\(|\s*(\w+)\s*\(', t[e:])
        if not n or m[1] in ('module', 'assign', 'if', 'else', 'always', 'case', 'function', 'task', 'begin'): continue
        a = e + n.end() - 1; body = t[a + 1:close(a) - 1]
        if not re.match(r'\s*\.(?:\w+\s*\(|\*)', body): continue
        names, d = set(), 0
        for x in re.finditer(r'[(\[{]|[)\]}]|\.(\w+)\s*(?=\()', body):
            if x[0] in '([{': d += 1
            elif x[0] in ')]}': d -= 1
            elif d == 0: names.add(x[1])
        yield m[1], names
sysf = [f for f in git('ls-files', 'sys').split() if f.endswith(('.v', '.sv')) and '/de25/' not in f]
for top, s in (('sys/sys_top.v', set()), ('sys/sys_top.v', {'MISTER_FB'}), ('sys/sys_top.v', {'MISTER_DUAL_SDRAM'}),
               ('sys/de25/sys_top_de25.sv', macros)):
    have, seen = ports(pre(open('sys/emu_ports.vh').read(), s)), 0
    for mod, c in instances(pre(open(top).read(), s)):
        if mod == 'emu': seen += 1; check(c <= set(have), '%s connects %s, which emu does not have, with %s' % (top, sorted(c - set(have)), sorted(s) or 'no macro'))
    check(seen == 1, '%s: %d emu instances found' % (top, seen))
    lib = {}
    for f in sysf:
        x = pre(open(f, errors='replace').read(), s)
        for m in re.findall(r'^\s*module\s+(\w+)', x, re.M): lib[m] = x
    check(have['HPS_BUS'] == header(lib['hps_io'], 'hps_io')['HPS_BUS'], 'HPS_BUS: emu %s, hps_io differs' % have['HPS_BUS'])
    used = [(m, c) for m, c in instances(pre(open('WonderSwan.sv').read(), s)) if m in lib]
    check(len(used) >= 3, 'only %d sys modules found in WonderSwan.sv' % len(used))
    for m, c in used:
        p = set(header(lib[m], m)); check(c <= p, '%s has no port %s with %s' % (m, sorted(c - p), sorted(s) or 'no macro'))
    print('%s with %s: emu\'s %d ports fit; %s' % (top, 'the qsf\'s macros' if s is macros else sorted(s) or 'no macro', len(have), ', '.join(m for m, c in used)))
print('%s: ws_same, %d checks, %d failures' % ('FAILED' if fails else 'PASSED', checks, fails))
sys.exit(1 if fails else 0)

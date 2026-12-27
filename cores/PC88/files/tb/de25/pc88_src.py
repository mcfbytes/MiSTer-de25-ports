#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The PC-8801 core's own text, read by python3 and git alone (no simulator). FAIL on any of:
#   1. a DE10 file outside sys/ is not upstream's byte for byte once its MISTER_DE25 parts are taken out, or a changed one
#      has no such part; .gitignore and readme.md are listed, not compared
#   2. in the Verilog the DE25 build reads: a name used above its declaration (de25/tools/fwdref_scan.py), a net nobody
#      drives, two drivers, a `reg` only a submodule's port drives, a net set in an always block, a port that does not
#      exist, an instance input left open, a value given at a declaration inside an always block or a static function
#      or an instance of a module that no listed file has
#   3. a file of files.qip that is not in de25/files_de25.qip, not named below, and not in a directory left out as a whole
#   4. in the VHDL the DE25 build reads: a component whose file is not listed (but those of generates that are off), a
#      signal that is read and that nothing drives, a 'Z' outside the SDRAM pins, a Cyclone V library
#   5. with PC88.qsf's macros off or on, the DE10 text of more than 3 known Verilog files of sys/ is not upstream's
# It reads text, not Verilog semantics: an elaboration is still owed (de25/NOTES.md).
# usage: tb/de25/pc88_src.py [BASE]   (default 44d2f53, the upstream commit this port starts from)
import os, re, subprocess, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
BASE = sys.argv[1] if len(sys.argv) > 1 else '44d2f53'
fails = checks = 0
def check(ok, msg, more=()):
    global fails, checks
    checks += 1; fails += not ok
    print(('ok   ' if ok else 'FAIL ') + msg)
    if not ok:
        for m in more: print('     ' + m)
def git(*a): return subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout

# ---- 1
def de25_out(text, de25):
    out, st = [], []       # an entry per open conditional: None = not ours, else is this branch live
    for line in text.splitlines(keepends=True):
        m = re.match(rb'\s*`(ifdef|ifndef|else|endif)\b[ \t]*(\w*)', line); ours = False
        if m:
            k, n = m.groups()
            if k in (b'ifdef', b'ifndef'):
                ours = n == b'MISTER_DE25'; st.append([de25 == (k == b'ifdef')] if ours else None)
            else:
                ours = st[-1] is not None
                if ours and k == b'else': st[-1][0] = not st[-1][0]
                if k == b'endif': st.pop()
        if not ours and all(s is None or s[0] for s in st): out.append(line)
    return b''.join(out) if not st else b'unbalanced'
new, src, plain = [], [], []
for l in git('diff', '--name-status', '--no-renames', BASE).decode().splitlines():
    st, f = l.split('\t')
    if f.startswith(('sys/', 'de25/', 'docs/', 'tb/')): continue
    if st == 'A': new.append(f)
    elif f in ('.gitignore', 'readme.md'): plain.append(f)
    else: src.append(f)
check(set(new) <= {'COPYING.GPL3', 'PC88_DE25.qpf', 'PC88_DE25.qsf', 'PC88_DE25.sdc'}, 'new files outside the framework: ' + ' '.join(new))
print('note plain text changed: ' + ' '.join(plain))
for f in src:
    cur, base = open(f, 'rb').read(), git('show', '%s:%s' % (BASE, f))
    check(de25_out(cur, False) == base and de25_out(cur, True) != base, '%s without MISTER_DE25: %s byte for byte, and with it not' % (f, BASE))
check(len(src) >= 8, '%d core sources changed' % len(src))

# ---- 2
def qip(p, d):
    out = []
    for m in re.finditer(r'^\s*set_global_assignment\s+-name\s+(\w+_FILE)\s+(?:\[file join \$::quartus\(qip_path\) ([^\]\s]+)\s*\]|(\S+))', open(p).read(), re.M):
        out.append(os.path.normpath(d + '/' + m.group(2)) if m.group(2) else m.group(3))
    return out
de25 = qip('de25/files_de25.qip', 'de25')
v = [f for f in de25 if f.endswith(('.v', '.sv'))]
core = [f for f in v if not f.startswith('sys/') and f != 'de25/rtl/ram_a5.sv']
r = subprocess.run([sys.executable, '-I', 'de25/tools/fwdref_scan.py'] + core, stdout=subprocess.PIPE, universal_newlines=True)
hits = [l for l in r.stdout.splitlines()[:-1]]
check(not hits, 'fwdref_scan.py: no name used above its declaration in %d files' % len(core), hits)

defs = {m.group(1) for m in re.finditer(r'^set_global_assignment -name VERILOG_MACRO "(\w+)', open('PC88_DE25.qsf').read(), re.M)}
def pp(text):
    text = re.sub(r'/\*.*?\*/|//[^\n]*|"(?:\\.|[^"\\\n])*"', lambda m: '""' if m.group(0)[0] == '"' else re.sub(r'[^\n]', ' ', m.group(0)), text, flags=re.S)
    text = re.sub(r'\(\*(?!\)).*?\*\)', lambda m: ' ' * len(m.group(0)), text)
    out, st = [], []
    for l in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|elsif|endif|define)\b\s*(\w*)', l)
        if m and m.group(1) != 'define':
            d, n = m.groups()
            if d in ('ifdef', 'ifndef'): t = (n in defs) == (d == 'ifdef'); st.append([t, t])
            elif d == 'else': st[-1] = [not st[-1][1], True]
            elif d == 'elsif': t = not st[-1][1] and n in defs; st[-1] = [t, st[-1][1] or t]
            else: st.pop()
            out.append('')
        else: out.append(l if all(s[0] for s in st) else '')
    return '\n'.join(out)
ID = r'[A-Za-z_]\w*'
def split(t):                 # at commas of depth 0
    d, q, out = 0, 0, []
    for i, c in enumerate(t):
        if c in '([{': d += 1
        if c in ')]}': d -= 1
        if c == ',' and d == 0: out.append(t[q:i]); q = i + 1
    return out + [t[q:]]
def close(s, i):              # s[i] is '(': the index after its ')'
    d = 0
    while True:
        d += {'(': 1, ')': -1}.get(s[i], 0); i += 1
        if d == 0: return i
def header(s, i):             # ports of a module: {name: (dir, is a reg)}
    j = s.index('(', i)
    if '#' in s[i:j]: j = s.index('(', close(s, j))
    e = close(s, j); ports, d, reg = {}, None, False
    for t in split(s[j + 1:e - 1]):
        m = re.match(r'\s*(input|output|inout)\b\s*(reg|logic|wire)?', t)
        if m: d, reg = m.group(1), m.group(2) == 'reg'; t = t[m.end():]
        n = re.search(r'(%s)\s*(?:\[[^\]]*\]\s*)*(?:=.*)?$' % ID, t.strip(), re.S)
        if n and d: ports[n.group(1)] = (d, reg)
    return ports, e
MOD = {}; TEXT = {}
for f in v + ['sys/hps_io.sv', 'sys/de25/de25_sdram_clk.sv']:
    s = pp(re.sub(r'`include "sys/emu_ports.vh"', lambda m: open('sys/emu_ports.vh').read(), open(f, encoding='latin1').read()))
    for m in re.finditer(r'\bmodule\s+(%s)' % ID, s):
        end = s.index('endmodule', m.end()); p, h = header(s, m.end())
        MOD[m.group(1)] = p; TEXT[m.group(1)] = (f, s[:h].count('\n'), s[h:end])
for f in [f for f in de25 if f.endswith('.vhd')]:
    s = re.sub(r'--[^\n]*', '', open(f, encoding='latin1').read())
    for m in re.finditer(r'(?is)\bentity\s+(\w+)\s+is(.*?)\bend\b', s):
        b = m.group(2); k = re.search(r'(?i)\bport\s*\(', b); p = {}
        for t in b[k.end():].split(';'):
            q = re.match(r'(?is)\s*([\w\s,]+?)\s*:\s*(inout|in|out|buffer)\b', t)
            if q:
                for n in q.group(1).split(','): p[n.strip().lower()] = ({'in': 'input', 'inout': 'inout'}.get(q.group(2).lower(), 'output'), False, ':=' in t)
        MOD[m.group(1)] = p; MOD[m.group(1) + ' vhdl'] = True
MOD['de25_pll_core'] = {k: ('input' if k in ('refclk', 'rst') else 'output', False) for k in ('refclk', 'rst', 'outclk_0', 'outclk_1', 'outclk_2', 'locked')}
KEYWORD = set('assign wire reg logic generate endgenerate if else for case default begin end parameter localparam integer genvar function task'.split())
bad, nets, insts = [], 0, 0
for mod, (f, off, s) in TEXT.items():
    if f not in core: continue
    where = lambda i: '%s:%d' % (f, off + s[:i].count('\n') + 1)
    ports = MOD[mod]; kind = {n: ('reg' if p[1] else 'net') for n, p in ports.items()}
    drv = {n: ['port'] for n, p in ports.items() if p[0] != 'output'}
    # procedural blocks out of the way: their extent by begin/end matching
    procs, body = [], list(s)
    for m in re.finditer(r'\b(always(?:_ff|_comb|_latch)?|function|initial)\b', s):
        if procs and m.start() < procs[-1][1]: continue
        i = m.end()
        if m.group(1) == 'function': i = s.index('endfunction', i) + 11
        else:
            t = re.compile(r'\b(begin|end|case[xz]?|endcase)\b|;|\('); d = 0
            while True:
                q = t.search(s, i)
                if q.group(0) == '(': i = close(s, q.start()); continue
                i = q.end()
                if q.group(1) in ('begin', 'case', 'casex', 'casez'): d += 1
                elif q.group(1): d -= 1
                if d == 0:
                    e = re.compile(r'\s*else\b').match(s, i)
                    if not e: break
                    i = e.end()
        procs.append((m.start(), i, m.group(1)))
        for k in range(m.start(), i):
            if body[k] != '\n': body[k] = ' '
    top = ''.join(body)
    for a, b, k in procs:
        t = s[a:b]; loc = set()
        t = re.sub(r'\b(begin|fork)\s*:\s*\w+', lambda m: m.group(1) + ' ' * (len(m.group(0)) - 5), t)
        for m in re.finditer(r'\b(reg|integer|int|logic|state_t|bit)\b\s*(?:signed\s*)?(?:\[[^\]]*\]\s*)*([^;()]*?);', t):
            for x in split(m.group(2)):
                n = re.match(r'\s*(%s)' % ID, x)
                if n: loc.add(n.group(1))
                if '=' in x and 'automatic' not in t[:40] and not re.search(r'\bfor\s*\(\s*$', t[:m.start()]): bad.append('%s: a value at a declaration in a block: %s' % (where(a + m.start()), m.group(0).strip()))
        if k == 'function': continue
        lhs = set()
        for m in re.finditer(r'(?:^|[;:)]|\b(?:begin|else|end|endcase)\b)\s*(\{[^{}=;]*\}|%s)\s*((?:\[[^=;]*?\]\s*)*(?:\[[^;]*?[+-]:[^;]*?\]\s*)?)(<=|=(?!=))' % ID, t):
            lhs |= set(re.findall(ID, re.sub(r'\[[^\]]*\]', '', m.group(1))))
        for m in re.finditer(r'(?:^|[;:)]|\b(?:begin|else|end)\b)\s*(%s)\s*\[' % ID, t):       # indexed targets, however deep
            i = m.end() - 1
            while i < len(t) and t[i] == '[':
                d = 0
                while True:
                    d += {'[': 1, ']': -1}.get(t[i], 0); i += 1
                    if d == 0: break
                while t[i] in ' \t': i += 1
            if re.match(r'<=|=(?!=)', t[i:]): lhs.add(m.group(1))
        for n in lhs - loc: drv.setdefault(n, []).append('always@%d' % a)
        for n in lhs - loc:
            kind.setdefault(n, '?')
    for m in re.finditer(r'\b(wire|reg|logic|integer|genvar|localparam|parameter)\b([^;]*);', top):
        t = re.sub(r'^\s*(?:int\b\s*)?(?:signed\s*)?(?:\[[^\]]*\]\s*)*', '', m.group(2))
        for x in split(t):
            n = re.match(r'\s*(%s)' % ID, x)
            if not n: continue
            n = n.group(1)
            if n in kind and kind[n] != '?': bad.append('%s: %s declared twice' % (where(m.start()), n))
            kind[n] = {'wire': 'net', 'reg': 'reg'}.get(m.group(1), 'var')
            if m.group(1) in ('localparam', 'parameter', 'genvar') or (m.group(1) == 'wire' and '=' in x): drv.setdefault(n, []).append('decl')
    for m in re.finditer(r'\bassign\s+(\{[^=]*\}|%s\s*(?:\[[^=]*?\])*)\s*=' % ID, top):
        for n in re.findall(ID, re.sub(r'\[[^\]]*\]', '', m.group(1))): drv.setdefault(n, []).append('assign')
    for m in re.finditer(r'(?m)^\s*(%s)\s*(#\s*\()?' % ID, top):
        name = m.group(1)
        if name not in MOD:
            if name not in KEYWORD and re.compile(r'\s*%s\s*\(' % ID).match(top, close(top, m.end() - 1) if m.group(2) else m.end()):
                bad.append('%s: %s is in no listed file' % (where(m.start()), name))
            continue
        i = close(top, m.end() - 1) if m.group(2) else m.end()
        q = re.compile(r'\s*(%s)\s*\(' % ID).match(top, i)
        if not q: continue
        insts += 1
        e = close(top, q.end() - 1); con, pt = {}, MOD[name]; vh = name + ' vhdl' in MOD
        items = split(top[q.end():e - 1]); star = any(x.strip() == '.*' for x in items)
        for k, x in enumerate(items):
            c = re.match(r'\s*\.(\w+)\s*\((.*)\)\s*$', x, re.S)
            if c: con[c.group(1).lower() if vh else c.group(1)] = c.group(2).strip()
            elif x.strip() and x.strip() != '.*': con[list(pt)[k]] = x.strip()
        for n in con:
            if n not in pt: bad.append('%s: %s has no port %s' % (where(m.start()), name, n))
        for n, p in pt.items():
            x = con.get(n)
            if x is None and star:
                x = n
                if n not in kind: bad.append('%s: %s .*: nothing is named %s' % (where(m.start()), name, n))
            if p[0] == 'input':
                if not x and not (len(p) > 2 and p[2]) and name != 'hps_io': bad.append('%s: %s.%s, an input, is open' % (where(m.start()), name, n))
            elif x:
                for y in re.findall(ID, re.sub(r'\[[^\]]*\]', '', x)): drv.setdefault(y, []).append('inst')
    for n, d in sorted(drv.items()):
        k = kind.get(n)
        if k is None or k == '?': bad.append('%s: %s.%s is driven and declared nowhere' % (f, mod, n)); continue
        if k == 'reg' and set(d) == {'inst'}: bad.append('%s: %s.%s is a reg that only a port drives (13458)' % (f, mod, n))
        if k == 'reg' and 'assign' in d: bad.append('%s: %s.%s is a reg with an assign' % (f, mod, n))
        if k == 'net' and any(x.startswith('always') for x in d): bad.append('%s: %s.%s is a net set in an always block (13386)' % (f, mod, n))
        if ports.get(n, ('',))[0] != 'inout' and len(set(x for x in d if x != 'inst')) > 1 or (ports.get(n, ('',))[0] != 'inout' and 'inst' in d and len(set(d)) > 1):
            bad.append('%s: %s.%s has several drivers: %s' % (f, mod, n, ' '.join(d)))
    for n, k in kind.items():
        nets += 1
        if n not in drv and re.search(r'(?<!\.)\b%s\b' % n, re.sub(r'\b(wire|reg|logic|integer)\b[^;=]*;', '', s)): bad.append('%s: %s.%s is used and nothing drives it' % (f, mod, n))
        if n not in drv and ports.get(n, ('',))[0] == 'output': bad.append('%s: %s: nothing drives the output %s' % (f, mod, n))
allow = [l.split('|') for l in open('tb/de25/pc88_src.allow').read().splitlines() if l and l[0] != '#']
# jt12 writes the same net in generates and `ifdef arms of which one is built; this reader takes them all
bad = [b for b in bad if not (b.startswith('rtl/sound/jt12/') and re.search('has several drivers|declared twice', b))]
left = [b for b in bad if not any(a[0] in b for a in allow)]
check(not left, 'nets of %d core files: %d names, %d instances, %d findings allowed' % (len(core), nets, insts, len(bad) - len(left)), left)
ALL = bad

# ---- 3
OFF = 'only in generates that are off (USE_OPN is 5, sramuse is false), or used by those'
GONE = {f: OFF for f in ('rtl/sound/b7lev.vhd rtl/sound/mult16.vhd rtl/sound/sintbl.vhd rtl/sound/cosnrom.vhd rtl/sound/sinnrom.vhd rtl/sound/sinwrom.vhd'
    ' rtl/sound/noisegen.vhd rtl/LIB/susmult.vhd rtl/LIB/ssmult.vhd rtl/LIB/addsat.vhd rtl/diskemu_mister/sramcont.vhd rtl/diskemu_mister/sramram.vhd').split()}
GONE.update({f: 'nothing instantiates it' for f in ('rtl/sound/jt12/hdl/adpcm/jt10_adpcm_dbrom.v rtl/sound/jt12/hdl/adpcm/jt10_cen_burst.v'
    ' rtl/sound/jt12/hdl/jt12.vhd rtl/sound/jt12/hdl/jt12_pcm.v rtl/sound/jt12/hdl/jt12_sh24.v rtl/sound/jt49/hdl/jt49_bus.v'
    ' rtl/FDC/crctest.vhd rtl/FDC/dc2ry.vhd rtl/CPU/T80/T80a.vhd rtl/SPI/SPI_IF.vhd rtl/cpuclk.vhd'
    ' rtl/Cyc5/romcopy.vhd rtl/IO_WR.vhd rtl/IO_RW.vhd').split()})
GONE.update({f: 'de25/rtl/pc88_ram_a5.*' for f in ('rtl/TEXTRAM.vhd rtl/VIDEO/graphbuf.vhd rtl/Font/font8ram.vhd rtl/Font/fontram.vhd rtl/PS2KB/KBTBLE0.vhd'
    ' rtl/PS2KB/KBTBLN.vhd rtl/diskemu_mister/fecbuf.vhd rtl/diskemu_mister/sectram.vhd rtl/SUBunit/submem.vhd rtl/sound/OPN/RHYTHM/RHYTHM_ROM.v').split()})
# directories left out as a whole; parts 2 and 4 report an instance whose module or entity is then in no listed file
DIRS = ('sys/', 'rtl/pll', 'rtl/sound/OPN/', 'rtl/sound/OPNAADPCM/', 'rtl/sound/jt12/hdl/mixer/', 'rtl/sound/FMcommon/')
def left_out(f):
    if f in GONE or f.startswith(DIRS): return True
    if f == 'build_id.v' or not f.endswith(('.v', '.sv', '.vhd')): return True      # written by the build; not HDL
    return 'de25/rtl/' + os.path.basename(f)[:-4] + '_a5.vhd' in de25                # a checked copy: pc88_vhdl.py
de10 = [g for f in qip('files.qip', '.') if f != 'sys/sys.qip' for g in (qip(f, os.path.dirname(f)) if f.endswith('.qip') else [f])]
left = sorted({f for f in de10 if f not in de25 and not left_out(f)})
check(len(de10) > 150 and not left, 'files.qip: %d files, each listed, left out by name, in a directory left out whole (%d), or not HDL (%d)' % (len(set(de10)),
    sum(f.startswith(DIRS) for f in set(de10) - set(de25)), sum(not f.endswith(('.v', '.sv', '.vhd')) and not f.startswith(DIRS) for f in set(de10) - set(de25))), left)

# ---- 4
VHD = {f: re.sub(r'--[^\n]*', '', open(f, encoding='latin1').read()).lower() for f in de25 if f.endswith('.vhd')}
ENT = {}                       # entity or module: its ports in order, name -> (direction, declared here)
def vports(b):
    k = re.search(r'\bport\s*\(', b); p = {}
    if not k: return p
    for t in b[k.end():close(b, k.end() - 1) - 1].split(';'):
        q = re.match(r'(?s)\s*(?:signal\s+)?([\w\s,]+?)\s*:\s*(inout|in|out|buffer)\b', t)
        q = q or re.match(r'(?s)\s*(?:signal\s+)?([\w\s,]+?)\s*:\s*()', t)
        for n in q.group(1).split(',') if q else (): p[n.strip()] = q.group(2) or 'in'
    return p
for t in VHD.values():
    for m in re.finditer(r'\bentity\s+(\w+)\s+is(.*?)\bend\b', t, re.S): ENT[m.group(1)] = vports(m.group(2))
for n, p in MOD.items():
    if isinstance(p, dict): ENT.setdefault(n.lower(), {k.lower(): {'input': 'in', 'output': 'out'}.get(d[0], d[0]) for k, d in p.items()})
off = {'opn', 'opna', 'opnaadpcm', 'sramcont'}
bad, sigs, ninst = [], 0, 0
for f, t in VHD.items():
    if f == 'de25/rtl/ram_a5.vhd': continue
    if re.search(r'\b(altera_mf|lpm|cyclonev)\b', t): bad.append(f + ': a Cyclone V library')
    z = len(re.findall(r"'z'", t))
    if z != (1 if f == 'de25/rtl/sdramcde0cvDEMU2_a5.vhd' else 0): bad.append("%s: %d 'Z'" % (f, z))
    for m in re.finditer(r'\barchitecture\s+\w+\s+of\s+(\w+)\s+is(.*?)(?=\barchitecture\b|\bentity\s+\w+\s+is\b|\Z)', t, re.S):
        a = re.sub(r'\bcomponent\b.*?\bend\s+component\b', '', m.group(2), flags=re.S)
        driven = set(re.findall(r'(\w+)\s*(?=(?:\([^;=<>]*?\)\s*)*<=)', a))      # a comparison counts too: this errs to silence
        driven |= {x for y in re.findall(r'(?<![\w)])\(([\w\s,]+)\)\s*<=', a) for x in re.findall(r'\w+', y)}
        for i in re.finditer(r'(\w+)\s*:\s*(?:entity\s+work\s*\.\s*|component\s+)?(\w+)\s*(?:generic\s+map\s*\(|port\s+map\s*\()', a):
            ninst += 1; e = i.end() - 1
            if 'generic' in i.group(0): e = a.index('(', close(a, e))
            if i.group(2) in off: driven |= set(re.findall(r'\w+', a[e:close(a, e)])); continue
            if i.group(2) not in ENT: bad.append('%s: %s: %s is in no listed file' % (f, i.group(1), i.group(2))); continue
            pt = ENT[i.group(2)]
            for k, x in enumerate(split(a[e + 1:close(a, e) - 1])):
                formal, _, actual = x.partition('=>') if '=>' in x else (list(pt)[k], '', x)
                formal = re.match(r'\s*(\w+)', formal).group(1)
                if formal not in pt: bad.append('%s: %s: %s has no port %s' % (f, i.group(1), i.group(2), formal)); continue
                if '=>' in x and re.match(r'\s*\w+\s*\(', x.partition('=>')[0]): bad.append('%s: %s: a part of the formal %s (17821)' % (f, i.group(1), formal))
                if pt[formal] != 'in' and re.match(r'\s*(\w+)', actual): driven.add(re.match(r'\s*(\w+)', actual).group(1))
        bad += ['%s: %s: nothing drives the output %s' % (f, m.group(1), n) for n, d in ENT[m.group(1)].items() if d == 'out' and n not in driven]
        for d in re.finditer(r'\bsignal\s+([\w\s,]+?)\s*:([^;]*);', a):
            if ':=' in d.group(2): continue          # a constant, if nothing drives it
            for n in re.findall(r'\w+', d.group(1)):
                sigs += 1
                if n not in driven and len(re.findall(r'\b%s\b(?!\s*=>)' % n, a)) > 1: bad.append('%s: signal %s is read and nothing drives it' % (f, n))
left = [b for b in bad if not any(a[0] in b for a in allow)]
check(not left, 'VHDL of %d files: %d signals, %d instances, %d findings allowed' % (len(VHD) - 1, sigs, ninst, len(bad) - len(left)), left)
ALL += bad

# ---- 5
def arms10(t, defs):           # Verilog text after the conditionals, its own `define lines followed, spaces folded
    defs, out, st = set(defs), [], []
    for l in re.sub(r'/\*.*?\*/|//[^\n]*', ' ', t, flags=re.S).split('\n'):
        l = ' '.join(l.split()); m = re.match(r'`(ifdef|ifndef|elsif|else|endif|define|undef)\b\s*(\w*)', l); on = all(s[0] for s in st)
        k, n = m.groups() if m else ('', '')
        if k in ('ifdef', 'ifndef'): x = (n in defs) == (k == 'ifdef'); st.append([x, x])
        elif k == 'elsif': x = not st[-1][1] and n in defs; st[-1] = [x, st[-1][1] or x]
        elif k == 'else': st[-1] = [not st[-1][1], True]
        elif k == 'endif': st.pop()
        elif on and l:
            out.append(l)
            if k == 'define': defs.add(n)
            if k == 'undef': defs.discard(n)
    return out
sysv = [f for f in git('diff', '--name-only', '--diff-filter=M', BASE, '--', 'sys/').decode().split() if f.endswith(('.v', '.sv', '.vh'))]
for d in ((), ('MISTER_DEBUG_NOHDMI',), ('MISTER_FB',), ('MISTER_FB', 'MISTER_FB_PALETTE'), ('MISTER_DUAL_SDRAM',)):
    x = {f for f in sysv if arms10(git('show', BASE + ':' + f).decode('latin1'), d) != arms10(open(f, encoding='latin1').read(), d)}
    check(x == {'sys/arcade_video.v', 'sys/emu_ports.vh', 'sys/hps_io.sv'}, 'DE10 sys/ with %s: of %d changed Verilog files only 3 differ' % (' '.join(d) or 'no macro', len(sysv)), sorted(x))
stale = [a[0] for a in allow if not any(a[0] in b for b in ALL)]
check(not stale, 'every line of pc88_src.allow is still needed', stale)
print('%s pc88_src.py: %d checks, %d failures (base %s)' % ('FAILED' if fails else 'PASSED', checks, fails, BASE))
sys.exit(1 if fails else 0)

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The Archimedes core's own text, read by python3 and git alone (no simulator). FAIL on any of:
#   1. a DE10 file outside sys/ is not upstream's byte for byte once its MISTER_DE25 parts are taken out, or a changed one
#      has no such part; .gitignore and ReadMe.md are listed, not compared
#   2. in the Verilog the DE25 build reads: a name used above its declaration (de25/tools/fwdref_scan.py), a net nobody
#      drives, two drivers, a `reg` only a submodule's port drives, a net set in an always block, a port that does not
#      exist, an instance input left open, a value given at a declaration inside an always block or a static function
#   3. a file of files.qip that de25/files_de25.qip neither lists nor names below as replaced or unused
#   4. de25/rtl/cmos_even.hex and cmos_odd.hex are not rtl/cmos.mif
#   5. a register behind an SDRAM pin without its ALLOW_SYNCH_CTRL_USAGE line in Archie_DE25.qsf, or a line without a register
# It reads text, not Verilog semantics: an elaboration is still owed (de25/NOTES.md).
# usage: tb/de25/archie_src.py [BASE]   (default f12623a, the upstream commit this port starts from)
import os, re, subprocess, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
BASE = sys.argv[1] if len(sys.argv) > 1 else 'f12623a'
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
    elif f in ('.gitignore', 'ReadMe.md'): plain.append(f)
    else: src.append(f)
check(set(new) <= {'COPYING.GPL3', 'Archie_DE25.qpf', 'Archie_DE25.qsf', 'Archie_DE25.sdc'}, 'new files outside the framework: ' + ' '.join(new))
print('note plain text changed: ' + ' '.join(plain))
for f in src:
    cur, base = open(f, 'rb').read(), git('show', '%s:%s' % (BASE, f))
    check(de25_out(cur, False) == base and de25_out(cur, True) != base, '%s without MISTER_DE25: %s byte for byte, and with it not' % (f, BASE))
check(len(src) >= 10, '%d core sources changed' % len(src))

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
hits = [l for l in r.stdout.splitlines()[:-1] if not re.search(r'fdc1772.sv:\d+: i ', l)]      # a loop's own variable
check(not hits, 'fwdref_scan.py: no name used above its declaration in %d files' % len(core), hits)

defs = {m.group(1) for m in re.finditer(r'^set_global_assignment -name VERILOG_MACRO "(\w+)', open('Archie_DE25.qsf').read(), re.M)}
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
def ip(name, ins, outs): MOD[name] = {k: ('input' if k in ins.split() else 'output', False) for k in (ins + ' ' + outs).split()}
ip('de25_pll_core', 'refclk rst', 'outclk_0 outclk_1 outclk_2 locked'); ip('de25_pll_vid', 'refclk rst', 'outclk_0 outclk_1 locked')
ip('de25_pll_vid_alt', 'refclk rst', 'outclk_0 locked'); ip('de25_pll_vid_alt2', 'refclk rst', 'outclk_0 locked')
ip('de25_clkmux4', 'inclk0x inclk1x inclk2x inclk3x clkselect ena', 'outclk')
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
        for n in lhs - loc: drv.setdefault(n, []).append('decl' if k == 'initial' else 'always@%d' % a)
        for n in lhs - loc:
            kind.setdefault(n, '?')
    for m in re.finditer(r'\b(wire|reg|logic|integer|genvar|localparam|parameter)\b([^;]*);', top):
        t = re.sub(r'^\s*(?:signed\s*)?(?:\[[^\]]*\]\s*)*', '', m.group(2))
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
        if name not in MOD: continue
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
        if ports.get(n, ('',))[0] != 'inout' and len(set(x for x in d if x not in ('inst', 'decl'))) > 1 or (ports.get(n, ('',))[0] != 'inout' and 'inst' in d and len(set(d)) > 1):
            bad.append('%s: %s.%s has several drivers: %s' % (f, mod, n, ' '.join(d)))
    for n, k in kind.items():
        nets += 1
        if n not in drv and re.search(r'(?<!\.)\b%s\b' % n, re.sub(r'\b(wire|reg|logic|integer)\b[^;=]*;', '', s)): bad.append('%s: %s.%s is used and nothing drives it' % (f, mod, n))
        if n not in drv and ports.get(n, ('',))[0] == 'output': bad.append('%s: %s: nothing drives the output %s' % (f, mod, n))
allow = [l.split('|') for l in open('tb/de25/archie_src.allow').read().splitlines() if l and l[0] != '#']
left = [b for b in bad if not any(a[0] in b for a in allow)]
check(not left, 'nets of %d core files: %d names, %d instances, %d findings allowed' % (len(core), nets, insts, len(bad) - len(left)), left)
stale = [a[0] for a in allow if not any(a[0] in b for b in bad)]
check(not stale, 'every line of archie_src.allow is still needed', stale)

# ---- 3
GONE = {'Archie.sdc': 'de25/sdc_disposition', 'rtl/video_pll.v': 'de25/rtl/video_clk.sv', 'rtl/video_pll_profile.v': 'de25/rtl/video_clk.sv',
        'rtl/bram.vhd': 'de25/rtl/archie_ram_a5.sv', 'rtl/amber/sram_line_en.v': 'de25/rtl/archie_ram_a5.sv',
        'rtl/amber/sram_byte_en.v': 'de25/rtl/archie_ram_a5.sv', 'rtl/vidc/vidc_fifo.v': 'unused',
        'rtl/amber/a23_config_defines.v': 'macros only, included by its users'}
for g in ('rtl/pll.qip', 'rtl/pll/pll_0002.v'): GONE[g] = 'de25/rtl/pll.sv'
de10 = [g for f in qip('files.qip', '.') for g in (qip(f, os.path.dirname(f)) if f.endswith('.qip') else [f])]
left = sorted({f for f in de10 if f not in de25 and f not in GONE})
check(len(de10) > 30 and not left, 'files.qip: %d files, each listed in de25/files_de25.qip or left out by name' % len(set(de10)), left)
names = {f: m.group(1) for f in GONE if f.endswith('.v') and GONE[f] == 'unused' for m in [re.search(r'(?m)^module\s+(\w+)', open(f).read())]}
used = [f + ': ' + n for f in core for n in names.values() if re.search(r'(?m)^\s*%s\b' % n, pp(open(f, encoding='latin1').read()))]
check(names and not used, 'nothing instantiates ' + ' '.join(names.values()), used)

# ---- 4
mif, h = [0] * 256, lambda f: [int(x, 16) for x in open('de25/rtl/' + f).read().split()]
for l in re.findall(r'(?m)^\s*(\[?[0-9A-F.\]]+)\s*:\s*([0-9A-F ]+);', open('rtl/cmos.mif').read()):
    a = [int(x, 16) for x in l[0].strip('[]').split('..')]; d = [int(x, 16) for x in l[1].split()]
    for i in range(max(a[-1] - a[0] + 1, len(d))): mif[a[0] + i] = d[i % len(d)]
check(h('cmos_even.hex') == mif[0::2] and h('cmos_odd.hex') == mif[1::2] and any(mif), 'the CMOS contents are rtl/cmos.mif (%d bytes set)' % sum(map(bool, mif)))

# ---- 5: every register behind an SDRAM pin has its line in the qsf, and every line still names a register
pat = re.findall(r'ALLOW_SYNCH_CTRL_USAGE OFF -to "\*\|emu\|SDRAM\|(\w+)\*"', open('Archie_DE25.qsf').read())
txt, pins = pp(open('rtl/sdram.v', encoding='latin1').read()), ['sd_cmd', 'sd_addr', 'sd_ba', 'sd_dqm', 'dq_o', 'dq_oe', 'sd_dq_reg']
left = [r for r in pins if not re.search(r'\b%s\s*<=' % r, txt) or not any(r.startswith(p) for p in pat)] + [p for p in pat if not any(r.startswith(p) for r in pins)]
check(pat and not left, 'the SDRAM pin registers take no synchronous control: %d lines in the qsf' % len(pat), left)
print('%s archie_src.py: %d checks, %d failures (base %s)' % ('FAILED' if fails else 'PASSED', checks, fails, BASE))
sys.exit(1 if fails else 0)

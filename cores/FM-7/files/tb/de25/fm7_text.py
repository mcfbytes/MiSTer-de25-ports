#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The FM-7 core's text checks; python3 and git, no simulator and no parser. usage: python3 -I -B tb/de25/fm7_text.py [-v] [BASE]
# A: without MISTER_DE25 every changed core source is BASE's byte for byte, and nothing else the DE10 build reads changed.
# B: what Quartus Prime Pro reads its own way, in the core's Verilog as FM-7_DE25 builds it, with every `.*` written
# out: names used early or not declared, nets assigned in an always block, initial values inside one, nets without a
# driver or with two, instance ports. The control runs B on upstream's text and must find what the port cured (-v lists it).
# C: no register is clocked by an edge of a signal made in logic. D: every .mem file the core names is there.
import os
import re
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
BASE = next((a for a in sys.argv[1:] if a != '-v'), 'edf37e2')
fails = 0


def fail(msg):
    global fails
    fails += 1
    print('FAIL ' + msg)


def git(*a):
    return subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout


# ---- A
def evaluate(text, de25):
    """the text with the MISTER_DE25 conditionals resolved; every other line stays as it is"""
    out, stack = [], []             # an entry per open conditional: None = not ours, else is this branch live
    for n, line in enumerate(text.splitlines(keepends=True), 1):
        m = re.match(rb'\s*`(ifdef|ifndef|elsif|else|endif)\b[ \t]*(\w*)', line)
        ours = False
        if m:
            k, name = m.groups()
            if k in (b'ifdef', b'ifndef'):
                ours = name == b'MISTER_DE25'
                stack.append((de25 == (k == b'ifdef')) if ours else None)
            else:
                ours = stack[-1] is not None
                if ours and k == b'elsif':
                    sys.exit('line %d: `elsif on MISTER_DE25 is not handled' % n)
                if ours and k == b'else':
                    stack[-1] = not stack[-1]
                if k == b'endif':
                    stack.pop()
        if not ours and all(s is None or s for s in stack):
            out.append(line)
    if stack:
        sys.exit('unbalanced `ifdef')
    return b''.join(out)


srcs = []
for l in git('diff', '--name-status', '--no-renames', BASE).decode().splitlines():
    st, f = l.split('\t')
    if f.startswith(('sys/', 'de25/', 'docs/', 'tb/')) or (st == 'M' and f in ('.gitignore', 'Readme.md')):
        continue
    if st == 'A' and (re.match(r'[\w-]+_DE25\.\w+$', f) or f == 'COPYING.GPL3'):
        continue
    if st != 'M' or not re.search(r'\.s?vh?$', f):
        fail('A %s %s: the DE10 build reads this file, and it has no guard' % (st, f))
        continue
    srcs.append(f)
    cur, base = open(f, 'rb').read(), git('show', '%s:%s' % (BASE, f))
    if evaluate(cur, False) != base:
        fail('A %s: without MISTER_DE25 it is not %s' % (f, BASE))
    if evaluate(cur, True) == base:
        fail('A %s: MISTER_DE25 changes nothing' % f)
print('A: %d core sources changed: %s' % (len(srcs), ' '.join(srcs)))

# ---- B
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d*\s*\'[sS]?[bodhBODH]\s*[\w?]+|\d[\w.]*|\'[01xzXZ]|<=|>=|==|!=|&&|\|\||\S')
ID = re.compile(r'[A-Za-z_]\w*$')
NET = {'wire', 'tri'}
TYPE = NET | {'reg', 'logic', 'integer', 'genvar', 'localparam', 'parameter', 'bit', 'int'}
KEYS = TYPE | set('''module endmodule assign always always_comb always_ff always_latch initial begin end if else case casez casex endcase default
for posedge negedge or generate endgenerate automatic signed unsigned typedef enum input output inout'''.split())


def lines_of(path, defs, base):
    raw = git('show', BASE + ':' + path).decode('latin-1') if base else open(path, encoding='latin-1').read()
    raw = re.sub(r'/\*.*?\*/', lambda m: '\n' * m.group(0).count('\n'), raw, flags=re.S)
    raw = re.sub(r'("(?:\\.|[^"\\\n])*")|//[^\n]*|\(\*(?!\s*\)).*?\*\)', lambda m: m.group(1) or '', raw)
    out, stack = [], []
    for n, line in enumerate(raw.split('\n'), 1):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif|define|include|timescale|default_nettype)\b\s*(\S*)', line)
        k, arg = m.groups() if m else ('', '')
        if k in ('ifdef', 'ifndef'):
            stack.append((arg in defs) == (k == 'ifdef'))
        elif k == 'else':
            stack[-1] = not stack[-1]
        elif k == 'endif':
            stack.pop()
        elif all(stack):
            if k == 'define':
                defs.add(arg)
            elif k == 'include' and ('emu_ports' in arg or 'clocks.svh' in arg):
                out += [(x[0], n) for x in lines_of('sys/emu_ports.vh' if 'emu' in arg else 'rtl/clocks.svh', defs, base)]
            elif not k:
                out += [(t, n) for t in TOK.findall(line)]
    return out


def close(b, i):
    d = 0
    while True:
        d += (b[i][0] in ('(', '[', '{', "'{")) - (b[i][0] in (')', ']', '}'))
        if d == 0:
            return i
        i += 1


def split(b):
    out, d, s = [], 0, 0
    for k, (t, _) in enumerate(b):
        d += (t in '([{') - (t in ')]}')
        if d == 0 and t == ',':
            out.append(b[s:k])
            s = k + 1
    return [p for p in out + [b[s:]] if p]


def name_of(piece):
    """the declared name in `[3:0] NAME [dims] = value`"""
    i = 0
    while piece[i][0] == '[' or piece[i][0] in KEYS:
        i = close(piece, i) + 1 if piece[i][0] == '[' else i + 1
    return i


def header(b):
    ports, params, i, way = {}, [], 0, None
    if b[i][0] == '#':
        e = close(b, i + 1)
        params = [p[name_of(p)][0] for p in split(b[i + 2:e])]
        i = e + 1
    e = close(b, i)
    for p in split(b[i + 1:e]):
        way = next((t for t, _ in p if t in ('input', 'output', 'inout')), way)
        ports[p[name_of(p)][0]] = (way, any(t in ('reg', 'logic') for t, _ in p))
    return ports, params, e + 2


def stmt(b, i):
    """the last token of the statement that starts at i"""
    t = b[i][0]
    if t == 'begin' or t.startswith('case'):
        d, k = 0, i
        while True:
            d += (b[k][0] in ('begin', 'case', 'casez', 'casex')) - (b[k][0] in ('end', 'endcase'))
            if d == 0:
                return k
            k += 1
    if t in ('if', 'for'):
        e = stmt(b, close(b, i + 1) + 1)
        return stmt(b, e + 2) if t == 'if' and e + 1 < len(b) and b[e + 1][0] == 'else' else e
    return next(k for k in range(i, len(b)) if b[k][0] == ';')


def modules(files, defs, base):
    mods = {}
    for f in files:
        t = lines_of(f, set(defs), base)
        i = 0
        while i < len(t):
            if t[i][0] == 'module':
                j = next(j for j in range(i, len(t)) if t[j][0] == 'endmodule')
                if t[i + 1][0] in mods:
                    fail('B module %s is in %s and %s' % (t[i + 1][0], mods[t[i + 1][0]][0], f))
                mods[t[i + 1][0]] = (f, t[i + 2:j])
                i = j
            i += 1
    return mods


# read by hand: one driver in each arm of a generate
ARMS = {('mc6809i', n) for n in 'PostIllegalState MappedInstruction IsIllegalInstruction IllegalInstructionState'.split()} | \
       {('wd1793', n) for n in 'sd_buff_din buff_dout'.split()}
OPEN = set()


def scan(core, lib, ip, say):
    """core, lib: {module: (file, tokens)}; ip: {module: ports}; say(kind, text) for each finding"""
    count = [0, 0]
    allm = dict(lib)
    allm.update(core)
    for mod, (f, b) in sorted(core.items()):
        ports, params, i = header(b)
        decl = {n: (-1, 'var' if v or w == 'input' else 'net') for n, (w, v) in ports.items()}
        decl.update({n: (-1, 'par') for n in params})
        uses, drives = [], {n: [] for n in decl}
        decl.update({b[k][0]: (-1, 'par') for k in range(2, len(b)) if b[k - 1][0] == ':' and b[k - 2][0] == 'begin'})     # labels
        types = {b[k + 1][0] for k in range(2, len(b)) if b[k][0] == 'int' and b[k - 2][0] == 'for'}     # and loop variables
        wires = {}
        local = None                                 # names of the always block we are in, or None
        depth = floor = 0

        def where(k):
            return '%s:%d' % (f, b[k][1])

        def use(name, k):
            if ID.match(name) and name not in KEYS and not (local is not None and name in local):
                uses.append((name, k))

        def expr(a, z):
            for k in range(a, z):
                if b[k][0] != '.' and b[k - 1][0] not in ('.',):
                    use(b[k][0], k)

        while i < len(b):
            t = b[i][0]
            if t in ('function', 'task'):            # callable above its text; a task's body uses the module's names
                e = next(k for k in range(i, len(b)) if b[k][0] == 'end' + t)
                n = next(k for k in range(i, len(b)) if b[k][0] in ('(', ';')) - 1
                decl[b[n][0]] = (-1, 'par')
                if t == 'task':
                    expr(n + 1, e)
                i = e + 1
                continue
            if t == 'defparam':
                i = next(k for k in range(i, len(b)) if b[k][0] == ';') + 1
                continue
            if t == 'typedef':                       # typedef enum { A, B } name;
                a = next(k for k in range(i, len(b)) if b[k][0] == '{')
                e = close(b, a)
                for p in split(b[a + 1:e]):
                    decl[p[0][0]] = (a, 'par')
                types.add(b[e + 1][0])
                i = e + 3
                continue
            if t == 'begin' or t in ('case', 'casez', 'casex'):
                depth += 1
            if t in ('end', 'endcase'):
                depth -= 1
                if depth == floor and (i + 1 == len(b) or b[i + 1][0] != 'else'):
                    local = None
            if t in ('always', 'always_comb', 'always_ff', 'always_latch') and b[i - 1][0] != '.':
                local, floor = {}, depth
                e = i + 1                            # a block without begin ends at its ';'
                if b[e][0] == '@':
                    e = close(b, e + 1) + 1 if b[e + 1][0] == '(' else e + 2
                if t not in ('always_comb', 'always_latch'):
                    expr(i + 1, e)
                if b[e][0] == 'if' and b[close(b, e + 1) + 1][0] == 'begin':
                    expr(e, close(b, e + 1))
                    e = close(b, e + 1) + 1
                if b[e][0] != 'begin':
                    z = stmt(b, e)
                    for a in range(e, z):
                        if a == e or b[a - 1][0] in (':', ')', 'else', ';', 'begin', 'end'):
                            q = close(b, a) if b[a][0] == '{' else a
                            k = q + 1
                            while b[k][0] == '[':
                                k = close(b, k) + 1
                            if b[k][0] in ('=', '<='):
                                for m in range(a, q + 1):
                                    if ID.match(b[m][0]):
                                        drives.setdefault(b[m][0], []).append((m, 'always'))
                    expr(e, z)
                    i, local = z + 1, None
                    continue
                i = e
                continue
            if t in TYPE or t in types:
                z = next(k for k in range(i, len(b)) if b[k][0] == ';')
                k = i + 1
                while b[k][0] == '[' or b[k][0] in KEYS:
                    e = close(b, k) if b[k][0] == '[' else k
                    expr(k, e)
                    k = e + 1
                d, start = 0, True
                while k < z:
                    x = b[k][0]
                    if start:
                        nm, start = x, False
                        if local is not None:
                            local[nm] = k
                        else:
                            if nm in decl:
                                say('twice', '%s: %s is declared twice' % (where(k), nm))
                            decl[nm] = (k, 'par' if t in ('localparam', 'parameter', 'genvar') else 'net' if t in NET else 'var')
                            drives[nm] = drives.get(nm, [])
                            if t in NET:
                                wires[nm] = k
                        if any(b[q][0] == '=' for q in range(k, z)) :
                            q = k + 1
                            while b[q][0] == '[':
                                q = close(b, q) + 1
                            if b[q][0] == '=':
                                if local is not None:
                                    say('init', '%s: %s has its initial value inside an always block' % (where(k), nm))
                                elif t in NET:
                                    drives[nm].append((k, 'assign'))
                    else:
                        d += (x in '([{') - (x in ')]}')
                        if d == 0 and x == ',':
                            start = True
                        else:
                            use(x, k)
                    k += 1
                i = z + 1
                continue
            nxt = b[i + 1][0] if i + 1 < len(b) else ''
            if ID.match(t) and t not in KEYS and local is None and (nxt == '#' or (ID.match(nxt) and nxt not in KEYS)):
                if t in allm:
                    x = allm[t][1]
                    mp, mq = {n: v + (None,) for n, v in header(x)[0].items()}, header(x)[1]
                    mq = mq + [x[k + name_of(x[k:])][0] for k in range(len(x)) if x[k][0] == 'parameter']
                elif t in ip:
                    mp, mq = ip[t], None
                else:
                    say('module', '%s: module %s is in no file' % (where(i), t))
                    mp, mq = {}, None
                count[0] += 1
                k = i + 1
                if nxt == '#':
                    e = close(b, k + 1)
                    for q in range(k, e):
                        if b[q][0] == '.':
                            if mq is not None and b[q + 1][0] not in mq:
                                say('port', '%s: %s has no parameter %s' % (where(q), t, b[q + 1][0]))
                        elif b[q - 1][0] != '.':
                            use(b[q][0], q)
                    k = e + 1
                at = k
                k += 1
                e = close(b, k)
                conn, star = {}, False
                q = k + 1
                while q < e:
                    if b[q][0] == '.' and b[q + 1][0] == '*':
                        star, q = True, q + 2
                    elif b[q][0] == '.':
                        z = close(b, q + 2)
                        if b[q + 1][0] in conn:
                            say('port', '%s: %s.%s connected twice' % (where(q), t, b[q + 1][0]))
                        conn[b[q + 1][0]] = (q, b[q + 3:z], q + 3)
                        q = z + 1
                    else:
                        q += 1
                if star:
                    conn.update({n: (at, [(n, b[at][1])], None) for n in mp if n not in conn})
                for n, (q, act, st) in conn.items():
                    if mp and n not in mp:
                        say('port', '%s: %s has no port %s' % (where(q), t, n))
                        continue
                    way = mp[n][0] if mp else 'input'
                    for k2, (x, _) in enumerate(act):
                        if act[k2 - 1][0] != '.' or k2 == 0:
                            use(x, q)
                    if way != 'input' and act:
                        if act[0][0] == '{':
                            drv = [x for x, _ in act if ID.match(x)]
                        else:
                            drv = [act[0][0]]
                        for x in drv:
                            if ID.match(x):
                                drives.setdefault(x, []).append((q, way + ('' if len(act) == 1 else ' part')))
                            else:
                                say('outconst', '%s: output %s.%s is tied to %s' % (where(q), t, n, x))
                    if way == 'input' and not act:
                        say('open', '%s: input %s.%s is open' % (where(q), t, n))
                for n, v in mp.items():
                    if v[0] == 'input' and n not in conn and not v[2] and t != 'hps_io' and (t, n) not in OPEN:     # every core leaves some of its open
                        say('open', '%s: input %s.%s is not connected' % (where(at), t, n))
                i = e + 1
                continue
            if t == 'assign':
                a = i + 1
                e = close(b, a) if b[a][0] == '{' else a
                for q in range(a, e + 1):
                    if ID.match(b[q][0]):
                        part = b[q + 1][0] == '['
                        drives.setdefault(b[q][0], []).append((q, 'assign' + (' part' if part else '')))
                z = next(k for k in range(i, len(b)) if b[k][0] == ';')
                expr(a, z)
                i = z + 1
                continue
            if local is not None and b[i - 1][0] in ('begin', ';', 'end', ')', 'else', ':') and (t == '{' or (ID.match(t) and t not in KEYS)):
                e = close(b, i) if t == '{' else i   # a statement's left side
                k = e + 1
                while b[k][0] == '[':
                    k = close(b, k) + 1
                if b[k][0] in ('=', '<='):
                    for q in range(i, e + 1):
                        if ID.match(b[q][0]) and b[q][0] not in local:
                            drives.setdefault(b[q][0], []).append((q, 'always'))
            if b[i - 1][0] != '.':
                use(t, i)
            i += 1

        first = {}
        for n, k in uses:
            first[n] = min(first.get(n, 1 << 30), k)
        count[1] += len(first)
        for n, k in sorted(first.items(), key=lambda z: z[1]):
            if n not in decl:
                if n not in types:
                    say('undeclared', '%s: %s is not declared in %s' % (where(k), n, mod))
            elif decl[n][0] > k:
                say('early', '%s: %s is used above its declaration (line %d)' % (where(k), n, b[decl[n][0]][1]))
        for n, ds in drives.items():
            if n not in decl:
                continue
            whole = [k for k, w in ds if w in ('assign', 'output')]
            if decl[n][1] == 'net' and any(w == 'always' for _, w in ds):
                say('netproc', '%s: %s is a net and an always block assigns it' % (where(ds[0][0]), n))
            if len(whole) > 1 and (mod, n) not in ARMS:
                say('drivers', '%s: %s has %d drivers' % (where(whole[1]), n, len(whole)))
            if not ds and n in wires and n in first:
                say('nodriver', '%s: %s has no driver' % (where(wires[n]), n))
            if not ds and ports.get(n, ('',))[0] == 'output':
                say('nodriver', '%s: output %s of %s has no driver' % (f, n, mod))
    return count


def qip(path):
    t = open(path).read()
    return [re.sub(r'^de25/\.\./', '', 'de25/' + m) for m in re.findall(r'VERILOG_FILE\s+\[file join \S+ (\S+) *\]', t)]


macros = set(re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+)', open('FM-7_DE25.qsf').read(), re.M))
files = qip('de25/files_de25.qip')
own = [f for f in files if f != 'de25/rtl/ram_a5.sv']
shared = ['de25/rtl/ram_a5.sv', 'sys/hps_io.sv', 'sys/de25/de25_sdram_clk.sv', 'sys/de25/de25_rst_sync.sv']
ip = {'de25_pll_core': {n: (w, False, None) for n, w in (('refclk', 'input'), ('rst', 'input'), ('outclk_0', 'output'),
                                                       ('outclk_1', 'output'), ('locked', 'output'))}}
lib = modules(shared, macros, False)
# jt12 is a library upstream took unchanged and has many generate arms: names only. SCSYNCn: core.v does not read it.
JT_ARM = ('jt12_top.v:', 'jt12_kon.v:')         # op_result_hd and din, each in an arm that is not built; u_psg is an instance
SKIP = lambda k, s: 'rtl/jt12/' in s and (k not in ('early', 'undeclared') or any(x in s for x in JT_ARM)) or 'SCSYNCn' in s
n = scan(modules(own, macros, False), lib, ip, lambda k, s: SKIP(k, s) or fail('B [%s] %s' % (k, s)))
print('B: %d files, %d instances, %d names' % (len(own), n[0], n[1]))

ip.update({'pll': {n: (w, False, None) for n, w in (('refclk', 'input'), ('rst', 'input'), ('outclk_0', 'output'),
                                                    ('outclk_1', 'output'), ('locked', 'output'))},
           'altddio_out': {}, 'altsyncram': {}, 'ram_quartus': {}})
up = [f for f in own if not f.startswith('de25/')] + ['rtl/sdram.sv']
got = {}
scan(modules(up, set(), True), {k: v for k, v in lib.items() if not k.startswith('de25')} | modules(['rtl/wd1793_dpram.v'], {'VERILATOR'}, True),
     ip, lambda k, s: SKIP(k, s) or got.setdefault(k, []).append(s))
if '-v' in sys.argv:
    for k in got:
        print('\n'.join(got[k]))
print('B control, upstream\'s text: ' + ', '.join('%s %d' % (k, len(v)) for k, v in sorted(got.items())))
WANT = {'early': 44, 'init': 2, 'nodriver': 3, 'open': 2, 'undeclared': 8}
if {k: len(v) for k, v in got.items()} != WANT:
    fail('B: the control must find %s' % WANT)

# ---- C, D
CLOCKS = {'CLKSYS', 'clk_sys', 'clk', 'clock', 'WCLK', 'CLK', 'refclk', 'ref_clk'}
RESETS = {'rst', 'rst_n'}                       # jt12's asynchronous resets
def edges(fs, defs, base):
    found = set()
    for f in fs:
        t = lines_of(f, set(defs), base)
        found |= {(f, t[k + 1][0]) for k in range(len(t) - 1) if t[k][0] in ('posedge', 'negedge')}
        for m in {x.strip('"') for x, _ in t if x.endswith('.mem"')} if not base else ():
            if not any(os.path.exists(os.path.join(d, m)) for d in ('.', 'rtl')):
                fail('D %s: %s is not there' % (f, m))
    return {(f, n) for f, n in found if n not in CLOCKS and not (n in RESETS and '/jt12/' in f)}
for f, n in sorted(edges(own, macros, False)):
    fail('C %s: an edge of %s' % (f, n))
up_edges = edges(up, set(), True)
n = len(up_edges)
if '-v' in sys.argv:
    print('\n'.join('%s: %s' % x for x in sorted(up_edges)))
print("C: no register on an edge of a signal made in logic; upstream's text has %d such signals" % n)
if n != 31:
    fail('C: the control must find 31')
print('%s: fm7_text, %d failures' % ('FAILED' if fails else 'PASSED', fails))
sys.exit(1 if fails else 0)

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# What the DE25-Nano build's core text must hold, without a simulator: every name declared, once and before its use; every
# net with one driver; no net assigned in an always block (Error 13386), no register driven by an instance (13458); every
# instance's ports known and its inputs connected, VHDL entities too. The method is the Jupiter Ace
# port's, the text the CoCo 2 port's.
# usage: python3 -B tb/de25/coco3_text.py [uart]     (uart: with MISTER_DE25_UART)
import os
import re
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
sys.path.insert(0, 'de25/tools')
import qfiles  # noqa: E402

QSF = 'CoCo3_DE25.qsf'
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d*\s*\'[sS]?[bodhBODH]\s*[\w?]+|\d[\w.]*|\'[01xzXZ]|\S')
IDENT = re.compile(r'[A-Za-z_]\w*$')
fails = 0


def fail(msg):
    global fails
    fails += 1
    print('FAIL ' + msg)


def strip(text):
    # in one pass, so that the slashes of a `//****` line do not open a block comment
    return re.sub(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/',
                  lambda m: m.group(0) if m.group(0)[0] == '"' else ' ' + '\n' * m.group(0).count('\n'), text, flags=re.S)


def pre(text, defs, inc=None, name=''):
    # the conditional directives applied; with inc, `include expanded: a list of (line, file:number)
    out, stack, live = [], [], True
    for n, line in enumerate(strip(text).split('\n'), 1):
        m = re.match(r'\s*`(\w+)\s*(.*?)\s*$', line)
        k, rest = m.groups() if m else ('', '')
        if k in ('ifdef', 'ifndef'):
            take = (rest in defs) == (k == 'ifdef')
            stack.append((live, take))
            live = live and take
        elif k == 'elsif':
            up, done = stack.pop()
            live = up and not done and rest in defs
            stack.append((up, done or rest in defs))
        elif k == 'else':
            up, done = stack.pop()
            live = up and not done
            stack.append((up, True))
        elif k == 'endif':
            live = stack.pop()[0]
        elif live:
            if k == 'define':
                defs.add(rest.split()[0])
            elif k == 'undef':
                defs.discard(rest)
            f = re.match(r'"([^"]+)"', rest) if k == 'include' and inc else None
            f = f and next((p for p in (os.path.join(d, f.group(1)) for d in (os.path.dirname(name), '.')) if os.path.exists(p)), None)
            if f:
                out += pre(open(f).read(), defs, inc, f)
            elif not (inc and k in ('define', 'undef', 'include', 'default_nettype', 'timescale')):
                out.append((line, '%s:%d' % (name, n)))
    if stack:
        fail('%s: unbalanced `ifdef' % name)
    return out


def toks(lines):
    return [(t, w) for line, w in lines for t in TOK.findall(line)]


DECL = {'wire', 'reg', 'logic', 'integer', 'int', 'shortint', 'io_state_t', 'genvar', 'localparam', 'parameter', 'input', 'output', 'inout', 'tri0', 'tri1'}
KEYS = DECL | set('''module endmodule assign always always_comb always_ff initial begin end if else case casez casex endcase default
for posedge negedge or function endfunction generate endgenerate automatic signed unsigned return while disable static typedef enum unique'''.split())
entries = qfiles.parse(QSF)
files = [e.value for e in entries if e.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
macros = {e.value.split('=')[0] for e in entries if e.kind == 'VERILOG_MACRO'}
if sys.argv[1:] == ['uart']:
    macros.add('MISTER_DE25_UART')


def close(b, i):
    d = 0
    while True:
        d += (b[i][0] in '([{') - (b[i][0] in ')]}')
        if d == 0:
            return i
        i += 1


def split(b, i, j):
    # the comma-separated pieces of b[i:j]
    out, d, s = [], 0, i
    for k in range(i, j):
        d += (b[k][0] in '([{') - (b[k][0] in ')]}')
        if d == 0 and b[k][0] == ',':
            out.append(b[s:k])
            s = k + 1
    return out + [b[s:j]] if j > s else out


def header(b):
    # {port: direction} of an ANSI header, {parameter}, and the index after its ';'
    i, params, ports, way, regs = 0, [], {}, None, set()
    if b[0][0] == '#':
        e = close(b, 1)
        params = [[t for t, _ in p[:next((k for k, x in enumerate(p) if x[0] == '='), len(p))]][-1] for p in split(b, 2, e)]
        i = e + 1
    if b[i][0] == '(':
        e = close(b, i)
        for p in split(b, i + 1, e):
            way = next((t for t, _ in p if t in ('input', 'output', 'inout')), way)
            p = p[:next((k for k, x in enumerate(p) if x[0] == '='), len(p))]
            while p[-1][0] == ']':
                k = len(p) - 1
                while p[k][0] != '[':
                    k -= 1
                p = p[:k]
            ports[p[-1][0]] = way
            if any(t in ('reg', 'logic') for t, _ in p):
                regs.add(p[-1][0])
        i = e + 1
    if None in ports.values():
        k = i
        while k < len(b):
            if b[k][0] == 'function':
                k = next(j for j in range(k, len(b)) if b[j][0] == 'endfunction')
            if b[k][0] in ('input', 'output', 'inout'):
                way, e = b[k][0], next(j for j in range(k, len(b)) if b[j][0] == ';')
                for p in split(b, k + 1, e):
                    ports[p[-1][0]] = way
                k = e
            k += 1
        for x in [x for x, way in ports.items() if way is None]:
            fail('port %s has no direction' % x)
    return ports, params, i + 1, regs


# IP the build generates, by its ports (de25/ip/make-ip.sh), and every VHDL entity
IP = {'de25_pll_core': ({'refclk': 'input', 'rst': 'input', 'outclk_0': 'output', 'outclk_1': 'output', 'outclk_2': 'output',
                         'outclk_3': 'output', 'locked': 'output'}, []),
      'altera_syncram': ({'clock0': 'input', 'address_a': 'input', 'data_a': 'input', 'wren_a': 'input', 'q_a': 'output',
                          'clock1': 'input', 'address_b': 'input', 'q_b': 'output'}, None)}
for f in [e.value for e in entries if e.kind == 'VHDL_FILE']:
    text = re.sub(r'--[^\n]*', '', open(f, encoding='latin-1').read())
    for e in re.finditer(r'(?is)\bentity\s+(\w+)\s+is(.*?)\bend\b', text):
        g = re.search(r'(?is)\bport\s*\((.*)', e.group(2))
        gen = re.findall(r'(?i)(\w+)\s*:\s*(?:natural|string|boolean|integer|unsigned)', e.group(2)[:g.start()])
        IP[e.group(1)] = ({p.group(1): 'input' if p.group(2).lower() == 'in' else 'output'
                           for p in re.finditer(r'(?i)(\w+)\s*:\s*(in|out|buffer)\b', g.group(1))}, gen)

# nets with one driver in each arm of a generate `if`: (module, net, arms)
ARMS = {('a5_spram_sz', 'q0', 2), ('a5_dpram_difclk', 'qb', 2), ('wd1793', 'buff_dout', 2), ('wd1793', 'sd_buff_din', 2),
        ('mc6809x', 'PostIllegalState', 2), ('mc6809x', 'MappedInstruction', 2), ('mc6809x', 'IsIllegalInstruction', 2),
        ('mc6809x', 'IllegalInstructionState', 3)}


idle = []                                                            # nets upstream declares and never drives or reads


def names(macros, fail, quiet=None):
    # the names and instances of the core's modules as built with these macros; returns the counts
    mods = {}
    for f in files:
        if not os.path.exists(f):
            fail('%s: listed, not in the tree' % f)
            continue
        t = toks(pre(open(f).read(), set(macros), True, f))
        i = 0
        while i < len(t):
            if t[i][0] == 'module':
                j = next(j for j in range(i, len(t)) if t[j][0] == 'endmodule')
                if t[i + 1][0] in mods:
                    fail('module %s is in %s and %s' % (t[i + 1][0], mods[t[i + 1][0]][0], f))
                mods[t[i + 1][0]] = (f, t[i + 2:j])
                i = j
            i += 1

    core = {n for n, (f, _) in mods.items() if not f.startswith('sys/') and not f.startswith('de25/de25_top')}
    ninst = nname = 0
    for n in sorted(core):
        f, b = mods[n]
        ports, params, i, regs = header(b)
        decl = {x: -1 for x in list(ports) + params}
        used, drive, wires, driven, proc = {}, {}, {}, set(), {}
        while i < len(b):
            t, w = b[i]
            nxt = b[i + 1][0] if i + 1 < len(b) else ''
            if t == '(' and nxt == '*' and b[i + 2][0] != ')':          # an attribute
                while not (b[i][0] == '*' and b[i + 1][0] == ')'):
                    i += 1
                i += 2
                continue
            if t in ('begin',) and nxt == ':':
                i += 3
                continue
            if (t in mods or t in IP) and (nxt == '#' or (IDENT.match(nxt) and nxt not in KEYS)):
                mp, mq = header(mods[t][1])[:2] if t in mods else IP[t]
                i += 1
                ninst += 1
                if b[i][0] == '#':
                    e = close(b, i + 1)
                    for p in split(b, i + 2, e):
                        if p[0][0] == '.' and mq is not None and p[1][0] not in mq:
                            fail('%s: %s has no parameter %s' % (w, t, p[1][0]))
                        for x, xw in p[2:] if p[0][0] == '.' else p:
                            if IDENT.match(x):
                                used.setdefault(x, (i, xw))
                    i = e + 1
                i += 1
                e = close(b, i)
                seen = set()
                conn = split(b, i + 1, e)
                if any([x for x, _ in p] == ['.', '*'] for p in conn):   # .* is .NAME(NAME) for each port not named
                    named = {p[1][0] for p in conn}
                    conn = [p for p in conn if p[1][0] != '*']
                    conn += [[(x, w) for x in ('.', q, '(', q, ')')] for q in mp if q not in named]
                for p in conn:
                    if p[0][0] != '.':
                        fail('%s: %s connected by position' % (p[0][1], t))
                        continue
                    q = p[1][0]
                    if q not in mp:
                        fail('%s: %s has no port %s' % (p[0][1], t, q))
                    if q in seen:
                        fail('%s: %s.%s connected twice' % (p[0][1], t, q))
                    seen.add(q)
                    for x, xw in p[2:]:
                        if IDENT.match(x):
                            used.setdefault(x, (i, xw))
                    if mp.get(q) in ('output', 'inout'):
                        driven |= {x for x, _ in p[2:]}
                    if mp.get(q) == 'output' and len(p) == 5:
                        drive.setdefault(p[3][0], []).append(p[3][1])
                    if mp.get(q) == 'output' and len(p) > 3 and p[3][0] in regs:
                        fail('%s: register %s is driven by %s.%s' % (p[3][1], p[3][0], t, q))
                for q, way in mp.items():
                    if way == 'input' and q not in seen and t in core | {'video_mixer', 'de25_rst_sync'} | (set(IP) - {'altera_syncram'}):
                        fail('%s: %s input %s is not connected' % (w, t, q))
                i = e + 1
                continue
            if t == 'function':
                i += 1
                while b[i][0] not in ('(', ';'):
                    i += close(b, i) - i + 1 if b[i][0] == '[' else 1
                decl.setdefault(b[i - 1][0], -1)                         # a function may be called above its text
                regs.add(b[i - 1][0])
                i += 1
                continue
            if t in DECL and b[i - 1][0] != '.':
                i += 1
                while b[i][0] in DECL | {'signed', 'unsigned', 'automatic'} or b[i][0] == '[':
                    e = close(b, i) if b[i][0] == '[' else i
                    for x, xw in b[i:e]:
                        if IDENT.match(x):
                            used.setdefault(x, (i, xw))
                    i = e + 1
                net = t == 'wire'
                while True:                                              # NAME [dims] [= value] {, ...} up to ; or )
                    name = b[i][0]
                    decl.setdefault(name, i)
                    if net:
                        wires.setdefault(name, b[i][1])
                    elif t not in ('localparam', 'parameter', 'genvar'):
                        regs.add(name)
                    i += 1
                    d = 0
                    if net and b[i][0] == '=':
                        drive.setdefault(name, []).append(b[i][1])
                    while d > 0 or b[i][0] not in (',', ';', ')'):
                        d += (b[i][0] in '([{') - (b[i][0] in ')]}')
                        if IDENT.match(b[i][0]) and b[i][0] not in KEYS and b[i - 1][0] != '.':
                            used.setdefault(b[i][0], (i, b[i][1]))
                        i += 1
                    if b[i][0] != ',' or b[i + 1][0] in DECL:
                        break
                    i += 1
                continue
            if t in ('typedef', 'enum') and 'enum' in (t, nxt):          # the names in the braces, then the type's or the variable's
                while b[i + 2][0] != '{':
                    i += 1
                e = close(b, i + 2)
                for p in split(b, i + 3, e):
                    decl.setdefault(p[0][0], i)
                if t == 'enum':
                    decl.setdefault(b[e + 1][0], i)
                    regs.add(b[e + 1][0])
                i = e + 2
                continue
            if IDENT.match(t) and t not in KEYS and b[i - 1][0] in (';', 'begin', 'end', 'else', ')', ':', 'endcase', '}'):
                e = i + 1
                while b[e][0] == '[':
                    e = close(b, e) + 1
                if b[e][0] in ('=', '<=') or (b[e][0] == '<' and b[e + 1][0] == '='):
                    proc.setdefault(t, w)
            if t == 'assign':
                lhs = i + 1
                e = close(b, lhs) if b[lhs][0] == '{' else lhs
                driven |= {x for x, _ in b[lhs:e + 1]}
                for x, xw in b[lhs:e + 1]:
                    if IDENT.match(x) and b[lhs + 1][0] != '[':
                        drive.setdefault(x, []).append(xw)
            if IDENT.match(t) and t not in KEYS and b[i - 1][0] != '.':
                used.setdefault(t, (i, w))
            i += 1
        for x, (at, w) in sorted(used.items(), key=lambda z: z[1][0]):
            nname += 1
            if x in KEYS:
                continue
            if x not in decl:
                fail('%s: %s is not declared in %s' % (w, x, n))
            elif decl[x] > at:
                fail('%s: %s is used before its declaration at %s' % (w, x, b[decl[x]][1]))
        for x, w in wires.items():
            if x not in driven and x not in drive:
                if x in used:
                    fail('%s: %s has no driver in %s' % (w, x, n))
                elif quiet is None:
                    idle.append(x)
        for x, ws in drive.items():
            if len(ws) > 1 and (n, x, len(ws)) not in ARMS:
                fail('%s: %s has %d drivers (%s)' % (n, x, len(ws), ' '.join(ws)))
        for x, w in proc.items():
            if x in decl and x not in regs:
                fail('%s: net %s is assigned in an always block' % (w, x))
        for x, way in ports.items():
            if way == 'output' and x not in used:
                fail('%s: output %s is never assigned' % (n, x))
    return core, ninst, nname


core, ninst, nname = names(macros, fail)
print('%d modules of the core (%s), %d instances, %d names, %d nets with neither driver nor reader' % (len(core), ' '.join(sorted(core)), ninst, nname, len(idle)))
early = []
names(macros - {'MISTER_DE25'}, early.append, 1)                      # the control: upstream's text
early = sorted(set(early))
kinds = [sum(k in m for m in early) for k in ('before its declaration', 'in an always block', 'register ')]
print('control: without MISTER_DE25 %d names used early, %d nets assigned in always blocks, %d registers driven by instances' % tuple(kinds))
if kinds[0] < 100 or kinds[1] < 30 or kinds[2] < 10:
    fail('the control found too little')
if '-v' in sys.argv:
    print('\n'.join(early))
print('%s: coco3_text, %d failures' % ('FAILED' if fails else 'PASSED', fails))
sys.exit(1 if fails else 0)

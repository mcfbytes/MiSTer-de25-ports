# SPDX-License-Identifier: GPL-3.0-or-later
# The Laser 310 core's text checks; python3 and git, no simulator. usage: python3 -B tb/de25/laser_text.py [BASE]
# A: with MISTER_DE25 off every core file is BASE's token stream; B: names, drivers and instances of the DE25 text, with
# every `.*` written out (de25/NOTES.md). The method is the Jupiter Ace port's jupiter_text.py,
# with positional and non-ANSI ports, types, tasks, one-line `ifdefs, and registers that nothing assigns.
import itertools
import os
import re
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
sys.path.insert(0, 'de25/tools')
import qfiles  # noqa: E402

BASE = sys.argv[1] if len(sys.argv) > 1 else '333acf2'
QSF = 'Laser310_DE25.qsf'
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d*\s*\'[sS]?[bodhBODH]\s*[\w?]+|\d[\w.]*|\'[01xzXZ]|\S')
IDENT = re.compile(r'[A-Za-z_]\w*$')
fails = 0


def fail(msg):
    global fails
    fails += 1
    print('FAIL ' + msg)


def strip(text):
    text = re.sub(r'/\*.*?\*/', lambda m: ' ' + '\n' * m.group(0).count('\n'), text, flags=re.S)
    return re.sub(r'("(?:\\.|[^"\\\n])*")|//[^\n]*', lambda m: m.group(1) or '', text)


def pre(text, defs, inc=None, name=''):
    # the conditional directives applied; with inc, `include expanded: a list of (line, file:number)
    out, stack, live = [], [], True
    lines = []
    for n, line in enumerate(strip(text).split('\n'), 1):               # `ifdef X text `endif on one line, taken apart
        line = re.sub(r'`(ifdef|ifndef|elsif)\s+(\w+)[ \t]+(?=\S)', r'`\1 \2\n', line)
        lines += [(n, s) for s in re.sub(r'(?<=\S)\s*(`(?:else|endif)\b)', r'\n\1', line).split('\n')]
    for n, line in lines:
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


def git(*a):
    return subprocess.run(('git',) + a, capture_output=True, text=True, check=True).stdout


# ---- A
changed = [f for f in git('diff', '--name-only', BASE, '--', '.', ':!sys', ':!de25', ':!tb', ':!docs').split()
           if f.endswith(('.v', '.sv', '.svh', '.vh'))]
sets = 0
for f in changed:
    new, old = open(f).read(), git('show', BASE + ':' + f)
    names = sorted(set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', new + old)) - {'MISTER_DE25'})
    # no macro, each one alone, all, and all but each: LASER310_TOP.v tests too many for every set
    for r in range(len(names) + 1):
        for on in itertools.combinations(names, r) if min(r, len(names) - r) <= 1 else ():
            a, b = ([t for t, _ in toks(pre(x, set(on), None, f))] for x in (new, old))
            sets += 1
            if a != b:
                i = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
                fail('A %s [%s]: ... %s ... base ... %s' % (f, ' '.join(on), ' '.join(a[i - 4:i + 6]), ' '.join(b[i - 4:i + 6])))
    if [t for t, _ in toks(pre(new, {'MISTER_DE25'}, None, f))] == [t for t, _ in toks(pre(old, set(), None, f))]:
        fail('A %s: MISTER_DE25 changes nothing' % f)
print('A: %d changed files, %d macro sets against %s' % (len(changed), sets, BASE))

# ---- B
DECL = {'wire', 'reg', 'logic', 'integer', 'int', 'genvar', 'localparam', 'parameter', 'input', 'output', 'inout', 'tri0', 'tri1'}
KEYS = DECL | set('''typedef enum task endtask default_nettype module endmodule assign always always_comb always_ff initial begin end if else case casez casex endcase default
for posedge negedge or function endfunction generate endgenerate automatic signed unsigned return while disable static'''.split())
entries = qfiles.parse(QSF)
files = [e.value for e in entries if e.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
macros = {e.value.split('=')[0] for e in entries if e.kind == 'VERILOG_MACRO'}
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
    i, params, ports, way = 0, [], {}, None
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
        i = e + 1
    if ports and not any(ports.values()):                                # directions in the body: PORT is `input ... PORT, PORT;`
        k = i
        while k < len(b):
            if b[k][0] in ('input', 'output', 'inout') and b[k - 1][0] == ';':
                e = next(j for j in range(k, len(b)) if b[j][0] == ';')
                for x, _ in b[k:e]:
                    if x in ports:
                        ports[x] = b[k][0]
                k = e
            k += 1
    return ports, params, i + 1


# IP the build generates, by its ports (de25/ip/make-ip.sh), and the one VHDL entity Verilog instantiates
IP = {'de25_pll_core': ({'refclk': 'input', 'rst': 'input', 'outclk_0': 'output', 'locked': 'output'}, []),
      'altera_syncram': ({'clock0': 'input', 'address_a': 'input', 'data_a': 'input', 'wren_a': 'input', 'q_a': 'output',
                          'clock1': 'input', 'address_b': 'input', 'q_b': 'output'}, None)}
vhd = re.search(r'entity T80pa is(.*?)end T80pa;', re.sub(r'--[^\n]*', '', open('de25/rtl/T80pa_a5.vhd').read()), re.S).group(1)
IP['T80pa'] = ({m.group(1): m.group(2) + 'put' for m in re.finditer(r'(\w+)\s*:\s*(in|out)\s+std_logic', vhd)}, [])

# nets with one driver in each arm of a generate `if`: (module, net, arms)
ARMS = {('a5_spram_sz', 'q0', 2), ('a5_dpram_difclk', 'qb', 2), ('sprom', 'q0', 2)}


def names(macros, fail):
    # the names and instances of the core's modules as built with these macros; returns the counts
    mods = {}
    for f in files:
        if not os.path.exists(f):
            fail('B %s: listed, not in the tree' % f)
            continue
        t = toks(pre(open(f).read(), set(macros), True, f))
        i = 0
        while i < len(t):
            if t[i][0] == 'module':
                j = next(j for j in range(i, len(t)) if t[j][0] == 'endmodule')
                if t[i + 1][0] in mods:
                    fail('B module %s is in %s and %s' % (t[i + 1][0], mods[t[i + 1][0]][0], f))
                mods[t[i + 1][0]] = (f, t[i + 2:j])
                i = j
            i += 1

    core = {n for n, (f, _) in mods.items() if not f.startswith('sys/') and not f.startswith('de25/de25_top')}
    ninst = nname = 0
    for n in sorted(core):
        f, b = mods[n]
        ports, params, i = header(b)
        decl = {x: -1 for x in list(ports) + params}
        used, drive, wires, driven, regs, types = {}, {}, {}, set(), {}, set()
        written = set()                                                  # NAME [..] <= or =, and the names of {..} <= or =
        for k in range(i, len(b)):
            e = k
            if b[k][0] == '{' or IDENT.match(b[k][0]):
                e = close(b, k) + 1 if b[k][0] == '{' else k + 1
                while e < len(b) and b[e][0] == '[':
                    e = close(b, e) + 1
                s = [x for x, _ in b[e:e + 2]] + ['', '']
                if s[:2] == ['<', '='] or (s[0] == '=' and s[1] != '='):
                    written |= {x for x, _ in b[k:e]}
        while i < len(b):
            t, w = b[i]
            nxt = b[i + 1][0] if i + 1 < len(b) else ''
            if t == '(' and nxt == '*' and b[i + 2][0] != ')':          # an attribute
                while not (b[i][0] == '*' and b[i + 1][0] == ')'):
                    i += 1
                i += 2
                continue
            if t == 'typedef':                                           # typedef enum TYPE {NAME, ...} type;
                e = next(k for k in range(i, len(b)) if b[k][0] == '{')
                f = close(b, e)
                for p in split(b, e + 1, f):
                    decl.setdefault(p[0][0], i)
                types.add(b[f + 1][0])
                i = f + 2
                continue
            if t in ('begin',) and nxt == ':':
                i += 3
                continue
            if (t in mods or t in IP) and (nxt == '#' or (IDENT.match(nxt) and nxt not in KEYS)):
                mp, mq, _ = header(mods[t][1]) if t in mods else IP[t] + (0,)
                i += 1
                ninst += 1
                if b[i][0] == '#':
                    e = close(b, i + 1)
                    for p in split(b, i + 2, e):
                        if p[0][0] == '.' and mq is not None and p[1][0] not in mq:
                            fail('B %s: %s has no parameter %s' % (w, t, p[1][0]))
                        for x, xw in p[2:] if p[0][0] == '.' else p:
                            if IDENT.match(x):
                                used.setdefault(x, (i, xw))
                    i = e + 1
                i += 1
                e = close(b, i)
                seen = set()
                conn = split(b, i + 1, e)
                if conn and conn[0][0][0] != '.':                        # by position, in the header's order
                    if len(conn) != len(mp):
                        fail('B %s: %s has %d ports, %d are connected' % (w, t, len(mp), len(conn)))
                    conn = [[('.', p[0][1]), (q, w), ('(', w)] + p + [(')', w)] for q, p in zip(mp, conn)]
                if any([x for x, _ in p] == ['.', '*'] for p in conn):   # .* is .NAME(NAME) for each port not named
                    named = {p[1][0] for p in conn}
                    conn = [p for p in conn if p[1][0] != '*']
                    conn += [[(x, w) for x in ('.', q, '(', q, ')')] for q in mp if q not in named]
                for p in conn:
                    if p[0][0] != '.':
                        fail('B %s: %s connected by position' % (p[0][1], t))
                        continue
                    q = p[1][0]
                    if t == 'T80pa':                                     # VHDL names have no case
                        q = next((x for x in mp if x.lower() == q.lower()), q)
                    if q not in mp:
                        fail('B %s: %s has no port %s' % (p[0][1], t, q))
                    if q in seen:
                        fail('B %s: %s.%s connected twice' % (p[0][1], t, q))
                    seen.add(q)
                    for x, xw in p[2:]:
                        if IDENT.match(x):
                            used.setdefault(x, (i, xw))
                    if mp.get(q) in ('output', 'inout'):
                        driven |= {x for x, _ in p[2:]}
                    if mp.get(q) == 'output' and len(p) == 5:
                        drive.setdefault(p[3][0], []).append(p[3][1])
                for q, way in mp.items():
                    if way == 'input' and q not in seen and t in core | {'video_mixer', 'video_freak', 'T80pa'}:
                        fail('B %s: %s input %s is not connected' % (w, t, q))
                i = e + 1
                continue
            if t in ('function', 'task'):
                i += 1
                while b[i][0] not in ('(', ';'):
                    i += close(b, i) - i + 1 if b[i][0] == '[' else 1
                decl.setdefault(b[i - 1][0], -1)                         # a function may be called above its text
                i += 1
                continue
            if (t in DECL or (t in types and IDENT.match(nxt))) and b[i - 1][0] != '.':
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
                    elif t in ('reg', 'logic') or t in types:
                        regs.setdefault(name, b[i][1])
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
                fail('B %s: %s is not declared in %s' % (w, x, n))
            elif decl[x] > at:
                fail('B %s: %s is used before its declaration at %s' % (w, x, b[decl[x]][1]))
        for x, w in wires.items():
            if x not in driven and x not in drive:
                fail('B %s: %s has no driver in %s' % (w, x, n))
        for x, w in regs.items():
            if x not in written and x not in driven:
                fail('B %s: %s is never assigned in %s' % (w, x, n))
        for x, ws in drive.items():
            if len(ws) > 1 and (n, x, len(ws)) not in ARMS:
                fail('B %s: %s has %d drivers (%s)' % (n, x, len(ws), ' '.join(ws)))
        for x, way in ports.items():
            if way == 'output' and x not in used:
                fail('B %s: output %s is never assigned' % (n, x))
    return core, ninst, nname


core, ninst, nname = names(macros, fail)
print('B: %d modules of the core (%s), %d instances, %d names' % (len(core), ' '.join(sorted(core)), ninst, nname))
early = []
names(macros - {'MISTER_DE25'}, early.append)                        # the control: upstream's text
order = [m for m in early if 'before its declaration' in m]
print('B control: without MISTER_DE25 %d names used early, %d more findings' % (len(order), len(early) - len(order)))
if len(order) != 41 or not any('PRESS has no driver' in m for m in early):
    fail('B: the control found %d early names, not the 41 of upstream, or missed PRESS' % len(order))
print('%s: laser_text, %d failures' % ('FAILED' if fails else 'PASSED', fails))
sys.exit(1 if fails else 0)

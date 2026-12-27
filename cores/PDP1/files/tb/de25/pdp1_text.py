# SPDX-License-Identifier: GPL-3.0-or-later
# The PDP-1 core's text checks; needs python3 and git, no simulator. usage: python3 -B tb/de25/pdp1_text.py [BASE]
# A: with MISTER_DE25 off every core file is BASE's token stream; B: names, drivers and instances of the DE25 text;
# C: macros file by file, and nets assigned in an always block (de25/NOTES.md). The method is the Studio II port's.
import itertools
import os
import re
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
sys.path.insert(0, 'de25/tools')
import qfiles  # noqa: E402

BASE = sys.argv[1] if len(sys.argv) > 1 else 'b8059fe'
QSF = 'PDP1_DE25.qsf'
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


def pre(text, defs, inc=None, name='', bodies=None):
    # the conditional directives applied; with inc, `include expanded: a list of (line, file:number)
    # with bodies (a dict), the file's own `defines without arguments are written out too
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
                defs.add(re.match(r'\w+', rest).group(0))
                if bodies is not None and not re.match(r'\w+\(', rest):
                    n0, _, v = rest.partition(' ')
                    bodies[n0] = v.strip()
            elif k == 'undef':
                defs.discard(rest)
            f = re.match(r'"([^"]+)"', rest) if k == 'include' and inc else None
            f = f and next((p for p in (os.path.join(d, f.group(1)) for d in (os.path.dirname(name), '.')) if os.path.exists(p)), None)
            if f:
                out += pre(open(f).read(), defs, inc, f, bodies)
            elif not (inc and k in ('define', 'undef', 'include', 'default_nettype', 'timescale')):
                if bodies:
                    line = re.sub(r'`(\w+)', lambda m: bodies.get(m.group(1), m.group(0)), line)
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
    for r in range(len(names) + 1):
        for on in itertools.combinations(names, r):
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
KEYS = DECL | set('''module endmodule assign always always_comb always_ff initial begin end if else case casez casex endcase default
task endtask for posedge negedge or function endfunction generate endgenerate automatic signed unsigned return while disable static'''.split())
entries = qfiles.parse(QSF)
files = [e.value for e in entries if e.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
macros = {e.value.split('=')[0] for e in entries if e.kind == 'VERILOG_MACRO'}
FRAMEWORK = ('sys/', 'de25/de25_top', 'de25/rtl/ram_a5')              # their modules are known, their text is not checked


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
    return ports, params, i + 1


# IP the build generates, by its ports (de25/ip/make-ip.sh)
IP = {'de25_pll_core': ({'refclk': 'input', 'rst': 'input', 'outclk_0': 'output', 'locked': 'output'}, [])}


def names(macros, fail):
    # the names and instances of the core's modules as built with these macros; returns the counts
    mods = {}
    for f in files:
        if not os.path.exists(f):
            fail('B %s: listed, not in the tree' % f)
            continue
        t = toks(pre(open(f).read(), set(macros), True, f, {}))
        i = 0
        while i < len(t):
            if t[i][0] == 'module':
                j = next(j for j in range(i, len(t)) if t[j][0] == 'endmodule')
                if t[i + 1][0] in mods:
                    fail('B module %s is in %s and %s' % (t[i + 1][0], mods[t[i + 1][0]][0], f))
                mods[t[i + 1][0]] = (f, t[i + 2:j])
                i = j
            i += 1

    core = {n for n, (f, _) in mods.items() if not f.startswith(FRAMEWORK)}
    ninst = nname = 0
    for n in sorted(core):
        f, b = mods[n]
        ports, params, i = header(b)
        decl = {x: -1 for x in list(ports) + params}
        used, drive = {}, {}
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
                mp, mq, _ = header(mods[t][1]) if t in mods else IP[t] + (0,)
                i += 1
                ninst += 1
                if b[i][0] == '#':
                    e = close(b, i + 1)
                    for p in split(b, i + 2, e):
                        if p[0][0] == '.' and p[1][0] not in mq:
                            fail('B %s: %s has no parameter %s' % (w, t, p[1][0]))
                        for x, xw in p[2:] if p[0][0] == '.' else p:
                            if IDENT.match(x):
                                used.setdefault(x, (i, xw))
                    i = e + 1
                i += 1
                e = close(b, i)
                seen = set()
                for p in split(b, i + 1, e):
                    if p[0][0] != '.':
                        fail('B %s: %s connected by position' % (p[0][1], t))
                        continue
                    q = p[1][0]
                    if q not in mp:
                        fail('B %s: %s has no port %s' % (p[0][1], t, q))
                    if q in seen:
                        fail('B %s: %s.%s connected twice' % (p[0][1], t, q))
                    seen.add(q)
                    for x, xw in p[2:]:
                        if IDENT.match(x):
                            used.setdefault(x, (i, xw))
                    if mp.get(q) == 'output' and len(p) == 5:
                        drive.setdefault(p[3][0], []).append(p[3][1])
                for q, way in mp.items():
                    if way == 'input' and q not in seen and (t in core or t.startswith('a5_')):
                        fail('B %s: %s input %s is not connected' % (w, t, q))
                i = e + 1
                continue
            if t in ('function', 'task'):
                i += 1
                while b[i][0] not in ('(', ';'):
                    i += close(b, i) - i + 1 if b[i][0] == '[' else 1
                decl.setdefault(b[i - 1][0], -1)                         # it may be called above its text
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
        for x, ws in drive.items():
            if len(ws) > 1:
                fail('B %s: %s has %d drivers (%s)' % (n, x, len(ws), ' '.join(ws)))
        for x, way in ports.items():
            if way == 'output' and x not in used:
                fail('B %s: output %s is never assigned' % (n, x))
    return core, ninst, nname


core, ninst, nname = names(macros, fail)
print('B: %d modules of the core (%s), %d instances, %d names' % (len(core), ' '.join(sorted(core)), ninst, nname))
early = []
names(macros - {'MISTER_DE25'}, early.append)                        # the control: upstream's text has 11 such names
early = [m for m in early if 'before its declaration' in m]
print('B control: %d names used early without MISTER_DE25' % len(early))
if len(early) != 11:
    fail('B: the control found %d early names, not 11' % len(early))

# ---- C
def units(macros, fail):
    # each core file as its own compilation unit; returns the counts of macro uses and of procedural targets
    uses = targets = 0
    for f in files:
        if f.startswith(FRAMEWORK):
            continue
        defs = set(macros)
        body = toks(pre(open(f).read(), defs, True, f))              # pre adds the file's own `defines to defs
        for t, w in body:
            if t[0] == '`':
                uses += 1
                if t[1:] not in defs:
                    fail('C %s: `%s is not defined in its file' % (w, t[1:]))
        i = 0
        while i < len(body):
            if body[i][0] != 'module':
                i += 1
                continue
            j = next(j for j in range(i, len(body)) if body[j][0] == 'endmodule')
            b, var = body[i + 2:j], set()
            for k, (t, w) in enumerate(b):                            # reg, logic, integer, int NAME {, NAME}
                if t in ('reg', 'logic', 'integer', 'int'):
                    k += 1
                    while b[k][0] == '[':
                        k = close(b, k) + 1
                    d = 0
                    name = True
                    while d or b[k][0] not in (';', ')'):
                        if name:
                            var.add(b[k][0])
                            name = False
                        elif b[k][0] == ',' and not d:
                            if b[k + 1][0] in KEYS:
                                break
                            name = True
                        d += (b[k][0] in '([{') - (b[k][0] in ')]}')
                        k += 1
            for k, (t, w) in enumerate(b):                            # what "<=" at the start of a statement writes
                if t == '<' and b[k + 1][0] == '=':
                    e = k - 1
                    while b[e][0] == ']':
                        while b[e][0] != '[':
                            e -= 1
                        e -= 1
                    s0 = e
                    if b[e][0] == '}':
                        while b[s0][0] != '{':
                            s0 -= 1
                    if b[s0 - 1][0] not in (';', 'begin', 'else', ')', ':', 'end', 'endcase', '`endif'):
                        continue
                    for x, xw in b[s0:e + 1]:
                        if IDENT.match(x) and x not in KEYS:
                            targets += 1
                            if x not in var and x not in ('buffer_write_ptr',):
                                fail('C %s: %s is assigned in an always block and is a net' % (xw, x))
            i = j + 1
    return uses, targets


uses, targets = units(macros, fail)
print('C: %d macro uses, %d registers written' % (uses, targets))
ctl = []
units(macros - {'MISTER_DE25'}, ctl.append)                          # the control: upstream's text has both faults
nm = len({m.split(':')[0][2:] for m in ctl if 'not defined' in m})
nn = len({m.split(': ')[1].split()[0] for m in ctl if 'is a net' in m})
print('C control: %d files without their macros, %d nets assigned, without MISTER_DE25' % (nm, nn))
if nm != 5 or nn != 6:
    fail('C: the control found %d files and %d nets, not 5 and 6' % (nm, nn))
print('%s: pdp1_text, %d failures' % ('FAILED' if fails else 'PASSED', fails))
sys.exit(1 if fails else 0)

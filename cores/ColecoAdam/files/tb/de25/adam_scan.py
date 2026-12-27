#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A text scan of the core's Verilog as the DE25 build reads it (de25/files_de25.qip, the macros of ColecoAdam_DE25.qsf); no parser,
# no simulator. Quartus Prime Pro compiles each file alone and turns a name it does not know yet into an undriven 1-bit net.
# (1) a name used above its declaration, user types and interfaces included; (2) a name declared nowhere in its module;
# (3) a name that another file declares outside every module or package, used without an import;
# (4) an initial value on a variable inside an always block; (5) a Cyclone V primitive or an M10K attribute.
# (6) a net assigned in a procedure; (7) a variable or net with two drivers; (8) a net or variable with no driver;
# (9) an asynchronous reset that loads a signal, not a constant.
# (6) to (9) go by module and by name: bits of one vector and generate branches are not told apart.
# usage: python3 -I tb/de25/adam_scan.py [-v] [--base]   (--base: files.qip without MISTER_DE25, to see what the port cured)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
BASE = '--base' in sys.argv
VERB = '-v' in sys.argv

BUILTIN = set('wire reg logic bit integer int tri tri0 tri1 wand wor supply0 supply1 real byte shortint longint genvar string time'.split())
KEYW = BUILTIN | set('''always always_ff always_comb always_latch initial final signed unsigned automatic static var const module
endmodule input output inout ref assign begin end if else case casez casex endcase default for foreach while repeat forever posedge negedge
edge or and not nand nor xor xnor buf function endfunction task endtask generate endgenerate fork join unique unique0 priority return
typedef struct union enum packed void defparam disable wait event import export package endpackage interface endinterface modport
parameter localparam inside do break continue iff'''.split())
TOK = re.compile(r"\d*'[sS]?[bodhBODH][0-9a-fA-F_xXzZ?]+|'[01xzXZ]\b|\d[\w.]*|\$\w+|`\w+|[A-Za-z_]\w*|::|\S")


def qip(path):
    d, out = os.path.dirname(path), []
    for l in open(path, encoding='latin1'):
        m = re.match(r'\s*set_global_assignment\s+(?:-library\s+\S+\s+)?-name\s+(\w+)\s+(.*)', l)
        if not m:
            continue
        k, v = m.groups()
        a = re.search(r'qip_path\)\s*"?([^"\]\s]+)', v)
        p = os.path.normpath(os.path.join(d, a.group(1))) if a else v.strip().strip('"')
        if k == 'QIP_FILE':
            out += qip(p)
        elif k in ('VERILOG_FILE', 'SYSTEMVERILOG_FILE'):
            out.append(p)
    return out


def blank(m):
    return re.sub(r'[^\n]', ' ', m.group(0))


def read(f, defs):
    s = open(f, encoding='latin1').read()
    s = re.sub(r'^\s*`include "(sys/\w+\.vh)"',      # on one line, so the line numbers stay
               lambda m: ' '.join(read(m.group(1), set(defs)).split('\n')), s, flags=re.M)
    s = re.sub(r'"(?:[^"\\\n]|\\.)*"|/\*.*?\*/|//[^\n]*',
               lambda m: '"' + ' ' * (len(m.group(0)) - 2) + '"' if m.group(0)[0] == '"' else blank(m), s, flags=re.S)
    s = re.sub(r'\(\*(?!\s*\)).*?\*\)', blank, s, flags=re.S)       # attributes
    out, st = [], []
    for l in s.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif)\b\s*(\w*)', l)
        if m:
            k, n = m.groups()
            if k in ('ifdef', 'ifndef'):
                st.append([(n in defs) == (k == 'ifdef')] * 2)
            elif k == 'elsif':
                st[-1] = [not st[-1][1] and n in defs, st[-1][1] or n in defs]
            elif k == 'else':
                st[-1] = [not st[-1][1], True]
            else:
                st.pop()
            l = ''
        elif not all(x[0] for x in st):
            l = ''
        else:
            m = re.match(r'\s*`define\s+(\w+)', l)
            if m:
                defs.add(m.group(1))
                l = ''
            elif re.match(r'\s*`(include|timescale|default_nettype|undef|resetall)', l):
                l = ''
        out.append(l)
    return '\n'.join(out)


def split(b):
    d = st = 0
    for i, c in enumerate(b):
        if c in '([{':
            d += 1
        elif c in ')]}':
            d -= 1
        elif c == ',' and d == 0:
            yield st, b[st:i]
            st = i + 1
    yield st, b[st:]


defs = set()
if not BASE:
    for l in open('ColecoAdam_DE25.qsf'):
        m = re.match(r'\s*set_global_assignment\s+-name\s+VERILOG_MACRO\s+"(\w+)', l)
        if m:
            defs.add(m.group(1))
allf = qip('files.qip' if BASE else 'de25/files_de25.qip')
VHDL = set()
for q in ('files.qip', 'de25/files_de25.qip'):          # the entities the Verilog instantiates
    for v in re.findall(r'\bVHDL_FILE\s+(?:\[file join \$::quartus\(qip_path\) )?([^\s\]]+)', open(q).read()):
        v = os.path.normpath(os.path.join(os.path.dirname(q), v))
        if os.path.exists(v):
            VHDL |= set(re.findall(r'^\s*entity\s+(\w+)\s+is', open(v, encoding='latin1').read(), flags=re.M | re.I))
if BASE:                                                # upstream's list names two files that do not exist
    print('missing: ' + ' '.join(f for f in allf if not os.path.exists(f)))
files = [f for f in qip('files.qip' if BASE else 'de25/files_de25.qip') if not f.startswith('sys/') and not f.startswith('rtl/pll') and os.path.exists(f)]
raw = {f: open(f, encoding='latin1').read() for f in files}
T = {f: read(f, set(defs)) for f in files}
allt = '\n'.join(T.values())
FN = set(re.findall(r'\bfunction\b[^;(]*?(\w+)\s*[;(]', allt))
MODS = set(re.findall(r'\bmodule\s+(\w+)', allt)) | {'pll'} | VHDL | ({'spram', 'dpram', 'altddio_out'} if BASE else set())
for d in ('sys', 'sys/de25', 'de25/rtl'):
    for n in os.listdir(d):
        if n.endswith(('.v', '.sv')):
            MODS |= set(re.findall(r'^\s*module\s+(\w+)', open(d + '/' + n, encoding='latin1').read(), flags=re.M))
MODS |= {'altera_syncram', 'de25_pll_core'}       # the device's own RAM and the generated IP
IFS = set(re.findall(r'\binterface\s+(\w+)', allt))
TDEF = set(re.findall(r'\btypedef\b[^;{]*(?:\{[^}]*\})?\s*\b(\w+)\s*(?:\[[^\]]*\]\s*)*;', allt)) | set(re.findall(r'\}\s*(\w+)\s*;', allt))
FIELDS = set()
for m in re.finditer(r'\bstruct\b[^{]*\{(.*?)\}', allt, flags=re.S):
    FIELDS |= set(re.findall(r'(\w+)\s*(?:\[[^\]]*\]\s*)*[;,]', m.group(1)))
TYPES = BUILTIN | TDEF | IFS


def enums(s):
    for m in re.finditer(r'\benum\b[^{;]*\{([^}]*)\}', s):
        for o, e in split(m.group(1)):
            n = re.match(r'\s*(\w+)', e)
            if n:
                yield m.start(1) + o + n.start(1), n.group(1)
                c = re.match(r'\s*\w+\s*\[(\d+)\]\s*$', e)      # NAME[4] declares NAME0 to NAME3
                for i in range(int(c.group(1)) if c else 0):
                    yield m.start(1) + o + n.start(1), n.group(1) + str(i)


def package_names(s):
    n = {b for _, b in enums(s)} | set(re.findall(r'\btypedef\b[^;{]*(?:\{[^}]*\})?\s*\b(\w+)\s*(?:\[[^\]]*\]\s*)*;', s))
    n |= set(re.findall(r'\}\s*(\w+)\s*;', s)) | set(re.findall(r'\bfunction\b[^;(]*?(\w+)\s*[;(]', s))
    return n | {x for m in re.finditer(r'\b(?:local)?param(?:eter)?\b([^;=]*?)(\w+)\s*(?:\[[^\]]*\]\s*)*=', s) for x in [m.group(2)]}


PKG, UNIT = {}, {}
for f, s in T.items():
    for m in re.finditer(r'\bpackage\s+(\w+)\s*;(.*?)\bendpackage\b', s, flags=re.S):
        PKG[m.group(1)] = package_names(m.group(2))
    r = re.sub(r'\b(module|interface|package)\b.*?\bend\1\b', blank, s, flags=re.S)
    for n in package_names(r):
        UNIT[n] = f

hits = {k: [] for k in range(1, 10)}


def close(b, p, a='(', z=')'):
    """the index behind the bracket that closes the one at b[p]"""
    d = 0
    for i in range(p, len(b)):
        d += (b[i] == a) - (b[i] == z)
        if d == 0:
            return i + 1
    return len(b)


def stmt(b, p):
    """the end of the statement that starts at p: a block, an if with its elses, a case, or up to the semicolon"""
    m = re.compile(r'\s*(?:(begin|case[xz]?|if|for|always\w*|initial)\b|@)?').match(b, p)
    k, q = m.group(1), m.end()
    if k in ('begin', 'case', 'casex', 'casez'):
        d = 1
        for t in re.compile(r'\b(begin|end|case[xz]?|endcase)\b').finditer(b, q):
            d += 1 if t.group(1) in ('begin', 'case', 'casex', 'casez') else -1
            if d == 0:
                return t.end()
    if k in ('if', 'for'):
        q = stmt(b, close(b, b.index('(', q)))
        e = re.compile(r'\s*else\b').match(b, q)
        return stmt(b, e.end()) if k == 'if' and e else q
    if m.group(0).endswith('@'):
        e = re.compile(r'\s*\*').match(b, q)
        return stmt(b, e.end() if e else close(b, b.index('(', q)))
    return stmt(b, q) if k else b.index(';', q) + 1


LHS = re.compile(r'(?:(?<=[;:)])|(?<=begin)|(?<=else)|(?<=end)|(?<=endcase)|^)\s*(?::\s*\w+\s*)?(\w+|\{[\w\s,.\[\]:+\'-]*\})\s*((?:\[[^\]]*\]|\.\w+|\s)*)(<=|=)(?!=)')


def names(x):
    return re.findall(r'[A-Za-z_]\w*', re.sub(r'\[[^\]]*\]|\.\w+', '', x))


def drivers(f, b, h, line):
    """(6) to (9) for one module: b its text, h the end of its header"""
    head, body = b[:h], b[h:]
    body = re.sub(r'\b(function|task)\b.*?\bend\1\b', blank, body, flags=re.S)
    flat = re.sub(r'\b(?:struct|union|enum)\b[^{;]*\{[^}]*\}', blank, body)          # fields are not variables
    for m in list(re.finditer(r'\b(?:always\w*|initial)\b', flat)):                   # nor are a block's own
        flat = flat[:m.end()] + blank(re.match(r'(?s).*', flat[m.end():stmt(body, m.end())])) + flat[stmt(body, m.end()):]
    path, st = [], []                                    # the labelled generate blocks around each position
    for m in re.finditer(r'\bbegin\b(?:\s*:\s*(\w+))?|\bend\b(?!\s*:\s*\w+\s*\()', flat):
        if m.group(0).startswith('begin'):
            st.append('%s@%d' % (m.group(1), m.start()))
        elif st:
            st.pop()
        path.append((m.start(), tuple(st)))

    def where(p):
        w = ()
        for q, x in path:
            if q > p:
                break
            w = x
        return w

    def clash(d):
        """two drivers in one generate block, or one in a block around the other's"""
        w = [where(x[0]) for x in d]
        return any(a[:len(b)] == b or b[:len(a)] == a for i, a in enumerate(w) for b in w[i + 1:])
    kind, init = {}, set()
    for m in re.finditer(r'\b(input|output|inout)\b([^,;)]*?)(\w+)\s*((?:\[[^\]]*\]\s*)*)(?==|,|$|\)|\binput|\boutput)', head):
        kind[m.group(3)] = 'in' if m.group(1) == 'input' else 'inout' if m.group(1) == 'inout' else \
            'var' if re.search(r'\b(reg|logic|bit|\w+_t)\b', m.group(2)) else 'net'
    for m in re.finditer(r'(?<=[;\s])(wire|tri[01]?|reg|logic|bit|integer|int|\w+_t)\b((?:\s*signed)?\s*(?:\[[^\]]*\]\s*)*)(?=[A-Za-z_])([^;]*);', flat):
        if m.group(1) not in TYPES or re.search(r'\b(localparam|parameter|const|typedef)\s*$', body[max(0, m.start() - 12):m.start()]):
            continue
        for _, p in split(m.group(3)):
            n = re.match(r'\s*(\w+)\s*(?:\[[^\]]*\]\s*)*(=)?', p)
            if n and n.group(1) not in kind:
                kind[n.group(1)] = 'net' if m.group(1)[0] in 'wt' and m.group(1)[:3] in ('wir', 'tri') else 'var'
                if n.group(2):
                    init.add(n.group(1))
    drv, inits = {}, set()
    for m in re.finditer(r'\b(always\w*|initial|assign)\b', body):
        p = m.start()
        if m.group(1) == 'assign':
            e = body.index(';', p)
            for _, x in split(body[m.end():e]):
                for n in names(x.split('=')[0]):
                    drv.setdefault(n, set()).add((p, 'assign'))
            continue
        e = stmt(body, m.end())
        t = body[m.end():e]
        loc = set(re.findall(r'\b(?:reg|logic|int|integer|bit)\b\s*(?:signed\s*)?(?:\[[^\]]*\]\s*)*(\w+)', t))
        loc |= {x for l in re.findall(r'\b(?:reg|logic|int|integer|bit)\b([^;=]*);', t) for x in names(l)}
        for x in LHS.finditer(t):
            for n in names(x.group(1)):
                if n not in loc and n in kind:
                    (inits.add(n) if m.group(1) == 'initial' else drv.setdefault(n, set()).add((p, m.group(1))))
        for x in re.findall(r'\$readmem\w\s*\([^,]*,\s*(\w+)', t):
            inits.add(x)
        ev = re.match(r'\s*@\s*\(([^)]*)\)', t)
        if ev and len(re.findall(r'\b(?:pos|neg)edge\b', ev.group(1))) > 1:
            i = re.compile(r'\bif\s*\(').search(t)
            q = close(t, i.end() - 1)
            for x in re.finditer(r'(\w+)[^=;]*?<?=\s*([^;=][^;]*);', t[q:stmt(t, q)]):
                r = [n for n in re.findall(r"(?<![\w'.])[A-Za-z_]\w*", x.group(2)) if n in kind and n not in loc]
                if r:
                    hits[9].append((f, line(h + m.end() + q + x.start()), x.group(1), 'from ' + ' '.join(r)))
    conn = set()
    for m in re.finditer(r'\.(\w+)\s*\(', body):                 # a port of an instance may drive it
        conn |= set(names(re.sub(r"\d*'[sS]?[bdhoBDHO]\w+", '', body[m.end():close(body, m.end() - 1) - 1])))
    conn |= set(re.findall(r'\.(\w+)\s*(?=[,)])', body))           # .name
    star = '.*' in body
    for n, k in kind.items():
        d = drv.get(n, set())
        w = next((m.start() for m in re.finditer(r'\b%s\b' % n, b)), 0)
        if k == 'net' and any(x[1] != 'assign' for x in d):
            hits[6].append((f, line(w), n, ''))
        if any(x[1] != 'assign' for x in d) and clash(sorted(d)):       # several assigns: usually a vector's bits
            hits[7].append((f, line(w), n, '%d drivers' % len(d)))
        used = n in head or len(re.findall(r'\b%s\b' % n, body)) > 1
        if k in ('net', 'var') and used and not d and n not in conn and not star and n not in init and n not in inits:
            hits[8].append((f, line(w), n, ''))

for f, s in T.items():
    line = lambda p: s.count('\n', 0, p) + 1
    outer = re.sub(r'\bmodule\b.*?\bendmodule\b', blank, s, flags=re.S)
    imp = set()
    for p in re.findall(r'\bimport\s+(\w+)::\*', outer):
        imp |= PKG.get(p, set())
    own = {n for n, g in UNIT.items() if g == f}
    if not BASE:                                # (5), on the text with its strings
        src = re.sub(r'//[^\n]*', '', raw[f])
        for m in re.finditer(r'\b(altsyncram|altddio_\w+|altera_pll|altpll|lpm_\w+|scfifo|dcfifo|cyclonev_\w+)\b\s*(?:#|\w+\s*\()|"[^"\n]*M10K[^"\n]*"', src):
            ln = src.count('\n', 0, m.start()) + 1
            if T[f].split('\n')[ln - 1].strip():
                hits[5].append((f, ln, m.group(0).strip()))
    for mod in re.finditer(r'\bmodule\b.*?\bendmodule\b', s, flags=re.S):
        b, o = mod.group(0), mod.start()
        mi = set()
        for p in re.findall(r'\bimport\s+(\w+)::\*', b):
            mi |= PKG.get(p, set())
        dec = {}

        def add(n, p):
            if n not in KEYW and p < dec.get(n, 1 << 60):
                dec[n] = p
        i = re.match(r'module\s+(?:automatic\s+)?\w+', b).end()       # the header's parameters and ports
        d, h = 0, i
        while not (b[h] == ';' and d == 0):
            d += (b[h] in '([{') - (b[h] in ')]}')
            h += 1
        q = i
        while True:
            q = b.find('(', q, h)
            if q < 0:
                break
            d, e = 0, q
            while True:
                d += (b[e] in '([{') - (b[e] in ')]}')
                if d == 0:
                    break
                e += 1
            for off, p in split(b[q + 1:e]):
                p2 = re.sub(r'\[[^\[\]]*\]', blank, p.split('=')[0])
                n = re.findall(r'[A-Za-z_]\w*', p2)
                if n:
                    add(n[-1], q + 1 + off)
            q = e
        for p, n in enums(b):
            add(n, p)
        for m in re.finditer(r'\btypedef\b[^;{]*(?:\{[^}]*\})?\s*\b(\w+)\s*(?:\[[^\]]*\]\s*)*;', b):
            add(m.group(1), m.start(1))
        for m in re.finditer(r'\b(?:function|task)\b[^;(]*?(\w+)\s*[;(]', b):
            add(m.group(1), m.start(1))
        for m in re.finditer(r'\b(?:begin|end|fork|join)\s*:\s*(\w+)', b):
            add(m.group(1), m.start(1))
        for m in re.finditer(r'\b(\w+)\s*(?:#\s*\(|\b)', b):          # instances: TYPE [#(...)] name [dims] (
            if m.group(1) not in MODS | IFS:
                continue
            e = m.end()
            if b[e - 1] == '(':
                d = 1
                while d:
                    d += (b[e] == '(') - (b[e] == ')')
                    e += 1
            n = re.match(r'\s*(\w+)\s*(?:\[[^\]]*\]\s*)*\(', b[e:])
            if n:
                add(n.group(1), e + n.start(1))
        # declarations: a type or a parameter keyword, or a direction without a type (a non-ANSI header, a function's port)
        for m in re.finditer(r'(?<![\w.$`:])(?:(?:\w+\s*::\s*)?(\w+)(?:\s*\.\s*\w+)?)((?:\s*\b(?:signed|unsigned)\b)?(?:\s*\[[^\];]*\])*)(?=\s*[A-Za-z_])', b):
            t = m.group(1)
            if not (t in TYPES or t in ('parameter', 'localparam', 'input', 'output', 'inout')) or m.end() == m.start():
                continue
            if b[m.end():m.end() + 1].isalnum() and not m.group(2).rstrip().endswith(']'):
                continue
            q, d = m.end(), 0
            while q < len(b) and not (d == 0 and b[q] in ';)'):
                d += (b[q] in '([{') - (b[q] in ')]}')
                q += 1
            for off, p in split(b[m.end():q]):
                n = re.match(r'\s*([A-Za-z_]\w*)\s*(?:\[[^\]]*\]\s*)*(=(?!=)|$)', p)
                if not n or n.group(1) in KEYW or n.group(1) in TYPES and re.match(r'\s*\w+\s+\w', p):
                    break
                add(n.group(1), m.end() + off + n.start(1))
        for m in re.finditer(r'\}\s*((?:\w+\s*(?:\[[^\]]*\]\s*)*,\s*)*\w+)\s*(?:\[[^\]]*\]\s*)*(?==|;)', b):  # enum/struct {...} a, b;
            for n in re.finditer(r'\w+', re.sub(r'\[[^\]]*\]', blank, m.group(1))):
                if not n.group(0)[0].isdigit():
                    add(n.group(0), m.start(1) + n.start())
        toks = [(t.group(0), t.start()) for t in TOK.finditer(b)]
        first = {}
        for k, (t, p) in enumerate(toks):
            if not re.match(r'[A-Za-z_]\w*$', t) or t in KEYW:
                continue
            pre, nxt = toks[k - 1][0], toks[k + 1][0] if k + 1 < len(toks) else ''
            if pre in ('.', '::') or nxt == '::' or t in MODS | IFS or pre == 'import':
                continue
            if nxt == ':' and t in FIELDS and pre in (',', '{'):
                continue
            first.setdefault(t, p)
        for n, p in first.items():
            if n in dec:
                if p < h and re.search(r'\blocalparam\b[^;]*$', b[:dec[n]]):
                    continue                    # a range in the port list, as hps_io.sv has: Pro 26.3 takes it
                if p < dec[n] and not (n in TDEF or n in mi or n in FN):
                    # a loop variable or block local above a second declaration of the name is not a use of it
                    hits[1].append((f, line(o + p), n, 'declared at line %d' % line(o + dec[n])))
            elif n in mi or n in own or n in imp:
                pass
            elif n in UNIT:
                hits[3].append((f, line(o + p), n, 'from ' + UNIT[n]))
            else:
                hits[2].append((f, line(o + p), n, ''))
        if f != 'de25/rtl/ram_a5.sv':             # the framework's: its two-port RAM has two writers by design
            drivers(f, b, h, lambda p: line(o + p))
        for m in re.finditer(r'\balways\w*\b', b):
            e, d = m.end(), 0
            for t in re.finditer(r'\b(begin|end|case[xz]?|endcase)\b|;', b[m.end():]):
                g = t.group(0)
                d += (g == 'begin' or g.startswith('case')) - (g in ('end', 'endcase'))
                if d == 0:
                    e = m.end() + t.end()
                    break
            for t in re.finditer(r'(?<![\w.$`:(])(?:\w+\s*::\s*)?(\w+)((?:\s+signed)?(?:\s*\[[^\];]*\])*)\s+(\w+)\s*(?:\[[^\]]*\]\s*)*=(?!=)', b[m.end():e]):
                before = b[m.end() + t.start() - 40:m.end() + t.start()]
                if t.group(1) in TYPES and not re.search(r'automatic\s*$|for\s*\(\s*$', before):
                    hits[4].append((f, line(o + m.end() + t.start()), t.group(3), ''))
NAMES = {1: 'used above their declaration', 2: 'declared nowhere in the module', 3: 'taken from another file without an import',
         4: 'initial values inside an always block', 5: 'Cyclone V primitives and M10K attributes', 6: 'nets assigned in a procedure',
         7: 'two drivers', 8: 'no driver', 9: 'an asynchronous reset that loads a signal'}
bad = 0
for k, v in hits.items():
    print('(%d) %-45s %d' % (k, NAMES[k], len(v)))
    bad += len(v)
    for h in sorted(v)[:None if VERB else 40]:
        print('     %s:%d: %s %s' % (h[0], h[1], h[2], h[3] if len(h) > 3 else ''))
print('%s: adam_scan, %d files' % ('FAILED' if bad else 'PASSED', len(files)))
sys.exit(1 if bad else 0)

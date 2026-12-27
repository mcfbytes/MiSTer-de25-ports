#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A text scan of the core's Verilog as the DE25 build reads it (de25/files_de25.qip, the macros of PET2001_DE25.qsf); no parser,
# no simulator. Quartus Prime Pro compiles each file alone and turns a name it does not know yet into an undriven 1-bit net.
# (1) a name used above its declaration, user types and interfaces included; (2) a name declared nowhere in its module;
# (3) a name that another file declares outside every module or package, used without an import;
# (4) an initial value on a variable inside an always block; (5) a Cyclone V primitive or an M10K attribute;
# (6) a net assigned in an always block (Error 13386); (7) a `reg` driven by an instance's output port (Error 13458).
# usage: python3 -I tb/de25/pet_scan.py [-v] [--base]   (--base: files.qip without MISTER_DE25, to see what the port cured)
# Made from the MSX port's msx_scan.py: (6) and (7) are new, the rest is its text.
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
BASE = '--base' in sys.argv
VERB = '-v' in sys.argv

BUILTIN = set('wire reg logic bit integer int tri wand wor supply0 supply1 real byte shortint longint genvar string time'.split())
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
    out, st, cont = [], [], False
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
            if out and cont:                    # the rest of a `define of several lines
                cont, l = l.rstrip().endswith('\\'), ''
            m = re.match(r'\s*`define\s+(\w+)', l)
            if m:
                cont = l.rstrip().endswith('\\')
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
    for l in open('PET2001_DE25.qsf'):
        m = re.match(r'\s*set_global_assignment\s+-name\s+VERILOG_MACRO\s+"(\w+)', l)
        if m:
            defs.add(m.group(1))
files = [f for f in qip('files.qip' if BASE else 'de25/files_de25.qip') if not f.startswith('sys/') and not f.startswith('rtl/pll')]
raw = {f: open(f, encoding='latin1').read() for f in files}
T = {f: read(f, set(defs)) for f in files}
allt = '\n'.join(T.values())
FN = set(re.findall(r'\bfunction\b[^;(]*?(\w+)\s*[;(]', allt))
MODS = set(re.findall(r'\bmodule\s+(\w+)', allt)) | {'pll'} | ({'spram', 'dpram', 'altddio_out'} if BASE else set())
for d in ('sys', 'sys/de25', 'de25/rtl'):
    for n in os.listdir(d):
        if n.endswith(('.v', '.sv')):
            MODS |= set(re.findall(r'^\s*module\s+(\w+)', open(d + '/' + n, encoding='latin1').read(), flags=re.M))
MODS |= {'altera_syncram', 'de25_pll_core', 'T65'}  # the device's own RAM, the generated IP, the VHDL CPU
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

KINDS = {}                                      # module -> {port or name: (direction, kind)}, for (6) and (7)
SYS = {f: read(f, set(defs)) for f in ('sys/video_mixer.sv', 'sys/video_freak.sv', 'sys/hps_io.sv')}
for f, s in list(T.items()) + list(SYS.items()):
    for mod in re.finditer(r'\bmodule\s+(?:automatic\s+)?(\w+)(.*?)\bendmodule\b', s, flags=re.S):
        k, b = {}, mod.group(2)
        for m in re.finditer(r'\b(input|output|inout)\b\s*(wire|reg|logic|var|\w+(?=\s+\w))?((?:\s*\[[^\]]*\])*)\s*(\w+)', b):
            k.setdefault(m.group(4), (m.group(1), m.group(2) or 'net'))
        for m in re.finditer(r'(?<![\w.])(wire|reg)\b((?:\s*\[[^\]]*\])*)([^;=()]*)[;=]', b):
            if re.search(r'\b(input|output|inout)\s*$', b[:m.start()]):
                continue
            for n in re.sub(r'\[[^\]]*\]', '', m.group(3)).split(','):
                if re.match(r'\s*\w+\s*$', n):
                    k.setdefault(n.strip(), ('', 'net' if m.group(1) == 'wire' else 'reg'))
        KINDS[mod.group(1)] = k

hits = {k: [] for k in range(1, 8)}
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
        mname = re.match(r'module\s+(?:automatic\s+)?(\w+)', b).group(1)
        for m in re.finditer(r'\b(\w+)\s*(?:#\s*\([^;]*?\)\s*)?\b(\w+)\s*\(\s*\.', b):     # instances with named ports
            pk = KINDS.get(m.group(1))
            if not pk:
                continue
            end = b.index(';', m.end())
            pins = re.findall(r'\.(\w+)\s*\(\s*(\w+)\s*(?:\[[^\]]*\]\s*)?\)', b[m.end() - 1:end])
            if re.search(r'\.\*', b[m.end() - 1:end]):
                named = set(re.findall(r'\.(\w+)\s*\(', b[m.end() - 1:end]))
                pins += [(p, p) for p, k in pk.items() if k[0] == 'output' and p not in named]
                for p, k in pk.items():         # .* uses every port's name here: (1) again
                    if k[0] and p not in named and m.start() < dec.get(p, 0):
                        hits[1].append((f, line(o + m.start()), p, '(.*) declared at line %d' % line(o + dec[p])))
            for p, n in pins:
                if pk.get(p, ('',))[0] == 'output' and KINDS[mname].get(n, ('', ''))[1] == 'reg':
                    hits[7].append((f, line(o + m.start()), n, 'driven by %s.%s' % (m.group(1), p)))
        for m in re.finditer(r'\balways\w*\b', b):
            e, d = m.end(), 0
            for t in re.finditer(r'\b(begin|end|case[xz]?|endcase)\b|;', b[m.end():]):
                g = t.group(0)
                d += (g == 'begin' or g.startswith('case')) - (g in ('end', 'endcase'))
                if d == 0:
                    e = m.end() + t.end()
                    break
            local = set(re.findall(r'\b(?:reg|logic|int|integer|bit)\b(?:\s*\[[^\]]*\])*\s*(\w+)', b[m.end():e]))
            for t in re.finditer(r'(?:^|[;:)]|\bbegin|\belse)\s*(\w+)\s*(?:\[[^\];]*\]\s*)*<?=(?!=)', b[m.end():e]):
                if t.group(1) not in local and KINDS[mname].get(t.group(1), ('', ''))[1] in ('net', 'wire'):
                    hits[6].append((f, line(o + m.end() + t.start(1)), t.group(1), ''))
            for t in re.finditer(r'(?<![\w.$`:(])(?:\w+\s*::\s*)?(\w+)((?:\s+signed)?(?:\s*\[[^\];]*\])*)\s+(\w+)\s*(?:\[[^\]]*\]\s*)*=(?!=)', b[m.end():e]):
                before = b[m.end() + t.start() - 40:m.end() + t.start()]
                if t.group(1) in TYPES and not re.search(r'automatic\s*$|for\s*\(\s*$', before):
                    hits[4].append((f, line(o + m.end() + t.start()), t.group(3), ''))
NAMES = {1: 'used above their declaration', 2: 'declared nowhere in the module', 3: 'taken from another file without an import',
         4: 'initial values inside an always block', 5: 'Cyclone V primitives and M10K attributes', 6: 'nets assigned in an always block', 7: 'reg driven by an instance'}
bad = 0
for k, v in hits.items():
    print('(%d) %-45s %d' % (k, NAMES[k], len(v)))
    bad += len(v)
    for h in sorted(v)[:None if VERB else 40]:
        print('     %s:%d: %s %s' % (h[0], h[1], h[2], h[3] if len(h) > 3 else ''))
print('%s: pet_scan, %d files' % ('FAILED' if bad else 'PASSED', len(files)))
sys.exit(1 if bad else 0)

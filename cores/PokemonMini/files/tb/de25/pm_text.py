#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The Pokemon Mini core's text, checked without a simulator (python3 and git only):
#   A  the DE10 text: every Verilog file changed outside de25/, sys/, docs/ and tb/, preprocessed with MISTER_DE25 undefined,
#      is the base's token stream (comments and white space aside) under every macro set built from the names either
#      revision tests: none, each alone, all, all but each. With MISTER_DE25 the stream must differ (the edits are live).
#      No other DE10 file changed, but .gitignore and README.md.
#   B  the DE25 text: in every core file the DE25 build lists, no name declared in a module is used above its
#      declaration (Quartus Prime Pro makes an undriven net of one) or loses its declaration, and no register has an initial value inside a block
#   C  the data files the RTL names by a path from the project's root are there, and the BIOS's checksums are right
# usage: python3 -I tb/de25/pm_text.py [BASE]   (default 4c0baf3, the upstream commit this port starts from)
import os
import re
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
sys.path.insert(0, os.path.abspath('de25/tools'))
sys.dont_write_bytecode = True
import qfiles  # noqa: E402

BASE = sys.argv[1] if len(sys.argv) > 1 else '4c0baf3'
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S', re.S)
COMMENT = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', re.S)
fails = 0


def fail(msg):
    global fails
    fails += 1
    print('FAIL ' + msg)


def git(*a):
    return subprocess.run(('git',) + a, check=True, capture_output=True, text=True).stdout


def pp(text, defs, where):
    # conditionals, object-like `define and its uses; the line count is kept; an `include stays as text
    text = COMMENT.sub(lambda m: m.group(0) if m.group(0)[0] == '"' else ' ' + '\n' * m.group(0).count('\n'), text)
    macros, out, stack, live = {d: '1' for d in defs}, [], [], True
    for line in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif|define|undef)\b\s*(\w*)(.*)', line)
        if not m:
            out.append(re.sub(r'`(\w+)', lambda q: macros.get(q.group(1), q.group(0)), line) if live else '')
            continue
        out.append('')
        k, name, rest = m.groups()
        if k in ('ifdef', 'ifndef'):
            c = (name in macros) == (k == 'ifdef')
            stack.append([live, live and c])
            live = live and c
        elif k == 'elsif':
            c = stack[-1][0] and not stack[-1][1] and name in macros
            stack[-1][1] |= c
            live = c
        elif k == 'else':
            live = stack[-1][0] and not stack[-1][1]
            stack[-1][1] = True
        elif k == 'endif':
            live = stack.pop()[0]
        elif live and k == 'define':
            if rest.startswith('('):
                fail('%s: a macro with arguments, which this reader does not expand: %s' % (where, name))
            macros[name] = rest.strip()
        elif live:
            macros.pop(name, None)
    if stack:
        fail('%s: `ifdef without `endif' % where)
    return '\n'.join(out)


# ---- A
changed = git('diff', '--name-status', '--no-renames', BASE, '--', ':!de25', ':!sys', ':!docs', ':!tb').split('\n')
shared = []
for row in filter(None, changed):
    st, f = row.split('\t')
    if st == 'M' and f.endswith(('.v', '.sv', '.vh')):
        shared.append(f)
    elif st != 'A' and f not in ('.gitignore', 'README.md'):
        fail('%s: a DE10 file changed (%s)' % (f, st))
sets = 0
for f in shared:
    cur, base = open(f).read(), git('show', '%s:%s' % (BASE, f))
    names = set()
    for t in (cur, base):
        names |= set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', t))
    names = sorted(names - {'MISTER_DE25'})
    bad = False
    for defs in [[]] + [[n] for n in names] + [names] + [[m for m in names if m != n] for n in names]:
        a, b = TOK.findall(pp(cur, defs, f)), TOK.findall(pp(base, defs, f))
        sets += 1
        if a != b:
            n = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
            fail('%s %s: token %d: "%s", the base has "%s"' % (f, defs, n, ' '.join(a[n - 3:n + 6]), ' '.join(b[n - 3:n + 6])))
            bad = True
            break
    if TOK.findall(pp(cur, ['MISTER_DE25'], f)) == TOK.findall(pp(base, [], f)):
        fail('%s: the same with MISTER_DE25: its edits are not live' % f)
    elif not bad:
        print('ok   A %s: the base\'s text with MISTER_DE25 off, another with it on' % f)

# ---- B
KW = r'(?:wire|reg|logic|integer|int|bit|localparam|parameter|genvar)'
DECL = re.compile(r'(?m)(?<![\w.])' + KW + r'\b(?:\s+(?:bit|logic|reg|signed|unsigned))*\s*((?:\[[^\]]*\]\s*)*)([^;)]*?(?:\([^;]*)?);')
entries = qfiles.parse('PokemonMini_DE25.qsf')
defs = [x.value.split('=')[0] for x in entries if x.kind == 'VERILOG_MACRO']
core = [x.value for x in entries if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE') and
        not x.value.startswith('sys/') and x.value != 'de25/de25_top.sv']


def split_top(s):
    d, cur, start, parts = 0, '', 0, []
    for i, c in enumerate(s):
        d += (c in '([{') - (c in ')]}')
        if c == ',' and d == 0:
            parts.append((start, cur))
            cur, start = '', i + 1
        else:
            cur += c
    return parts + [(start, cur)]


nd = 0
for f in core:
    text = re.sub(r'"[^"\n]*"', lambda m: '"' + ' ' * (len(m.group(0)) - 2) + '"', pp(open(f).read(), defs, f))
    for mod in re.finditer(r'\bmodule\s+(\w+).*?\bendmodule\b', text, re.S):
        body, off = mod.group(0), text[:mod.start()].count('\n') + 1
        head = body.index(';')                     # the port list ends at the first ;
        decl = {}
        for m in DECL.finditer(body, head):
            for st, p in split_top(m.group(2)):
                n = re.match(r'\s*(\w+)', p)
                if n:
                    decl.setdefault(n.group(1), m.start(2) + st + n.start(1))
        if f in shared:                            # a declaration under `ifndef needs its twin under `ifdef
            old = re.search(r'\bmodule\s+' + mod.group(1) + r'\b.*?\bendmodule\b', pp(open(f).read(), [], f), re.S).group(0)
            for m in DECL.finditer(old, old.index(';')):
                for st, p in split_top(m.group(2)):
                    n = re.match(r'\s*(\w+)', p)
                    if n and n.group(1) not in decl and re.search(r'(?<![\w.$\'`])' + n.group(1) + r'\b', body[head:]):
                        fail('%s: %s is used and not declared with MISTER_DE25' % (f, n.group(1)))
        for n, at in sorted(decl.items(), key=lambda x: x[1]):
            nd += 1
            u = re.search(r'(?<![\w.$\'`])' + n + r'\b', body[head:at])
            if u and n != mod.group(1):
                fail('%s:%d: %s is declared at line %d' % (f, off + body[:head + u.start()].count('\n'), n,
                                                            off + body[:at].count('\n')))
        for m in re.finditer(r'\b(always\w*|initial|task|function)\b', body):
            i, kw = m.end(), m.group(1)
            d = 1 if kw in ('task', 'function') else 0
            end = body.find(';', i) + 1                # a block of one statement
            for k in re.finditer(r'\b(begin|case[xz]?|end|endcase|endtask|endfunction)\b', body[i:]):
                if d == 0 and i + k.start() > end:
                    break
                d += 1 if k.group(1)[:3] in ('beg', 'cas') else -1
                end = i + k.end()
                if d <= 0:
                    break
            for r in re.finditer(r'(?m)^\s*(?:reg|logic|integer|bit|int)\b[^;()]*?=', body[i:end]):
                fail('%s:%d: an initial value inside a block' % (f, off + body[:i + r.end()].count('\n')))
if not fails:
    print('ok   B %d files, %d declarations, each above its first use; no initial value inside a block' % (len(core), nd))

# ---- C
for f in core:
    for p in re.findall(r'"([\w/.]+\.(?:mem|hex|mif|vh))"', pp(open(f).read(), defs, f)):
        if not os.path.exists(p):
            fail('%s names %s, which is not there' % (f, p))
        else:
            print('ok   C %s: %s' % (f, p))
seen = 0
for line in open('verilator/data/freebios.hex'):
    b = bytes.fromhex(line.strip()[1:])
    if sum(b) & 255:
        fail('freebios.hex: a bad checksum: ' + line.strip())
    seen += b[0] if b[3] == 0 else 0
print('ok   C freebios.hex holds %d bytes' % seen)
print('%s: pm_text, %d files, %d macro sets, %d failures (base %s)' %
      ('FAILED' if fails else 'PASSED', len(shared), sets, fails, BASE))
sys.exit(1 if fails else 0)

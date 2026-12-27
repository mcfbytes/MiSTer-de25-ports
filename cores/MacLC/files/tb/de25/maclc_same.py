#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks of the port that need no simulator. usage: python3 -I tb/de25/maclc_same.py [-v] [BASE]   (default 0b6db88, upstream)
#   1  the DE10 text: without MISTER_DE25 every file of the core reads as upstream's, token for token, under every set of
#      the macros it tests; and MISTER_DE25 does change the files that have it. No other upstream file is touched
#   2  the DE25 text of a file whose declarations were only moved (MOVES): the same statements as upstream's, a net
#      declared with a value being a declaration and an assign, everything but declarations and assigns in its order.
#      The other files' differences are counted against EDITS, and -v prints them for a reader
#   3  the file list: files.qip's and its sub-qips', and the end of MacLC.qsf's, less what de25/files_de25.qip replaces
#   4  no name used before its declaration (tb/de25/fwdref_scan.py, and in a port list), none declared twice in a module,
#      no initial value inside an always block, and every port connected by name exists on the module it names
import collections, importlib.util, itertools, os, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
os.chdir(os.path.join(HERE, '../..'))
sys.dont_write_bytecode = True
args = [a for a in sys.argv[1:] if a != '-v']
VERB = '-v' in sys.argv
BASE = args[0] if args else '0b6db88'
fails = checks = 0
def check(ok, msg):
    global fails, checks
    checks += 1
    if not ok: fails += 1; print('FAIL ' + msg)
def git(*a): return subprocess.run(['git', *a], stdout=subprocess.PIPE, check=True).stdout.decode('latin-1').replace('\r\n', '\n')
def read(f): return open(f, encoding='latin-1', newline='').read().replace('\r\n', '\n')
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

# 1
OK = {'.gitignore', 'readme.md', 'MacLC.sv'}
changed = [l.split('\t') for l in git('diff', '--no-renames', '--name-status', BASE).splitlines()]
mine = sorted(f for s, f in changed if s != 'A' and not f.startswith('sys/'))
check(all(f in OK or (f.startswith('rtl/') and f.endswith(('.v', '.sv'))) for f in mine), 'upstream files touched: %s' % mine)
check(not [f for s, f in changed if s == 'D'], 'an upstream file is deleted')
texts = [f for f in mine if f.endswith(('.v', '.sv'))]
n = 0
for f in texts:
    old, new = git('show', '%s:%s' % (BASE, f)), read(f)
    names = sorted(set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', old + new)) - {'MISTER_DE25'})
    sizes = range(len(names) + 1) if len(names) < 9 else (0, 1, 2, len(names))
    sets = [s for r in sizes for s in itertools.combinations(names, r)]
    for s in sets: check(tokens(pre(old, set(s))) == tokens(pre(new, set(s))), '%s differs from %s with %s' % (f, BASE, s or 'no macro'))
    check(tokens(pre(new, {'MISTER_DE25'})) != tokens(pre(new, set())), '%s: MISTER_DE25 changes nothing' % f)
    n += len(sets)
print('1  %d files are upstream\'s text without MISTER_DE25, under %d macro sets' % (len(texts), n))

# 2
KWD = {'wire', 'reg', 'logic', 'integer', 'int', 'localparam', 'parameter', 'genvar'}
def split(ts):
    # one token list into the lists between its commas outside brackets
    r, cur, d = [], [], 0
    for t in ts:
        d += (t in '([{') - (t in ')]}')
        if t == ',' and d == 0: r.append(cur); cur = []
        else: cur.append(t)
    return r + [cur]
def canon(t):
    # (declarations and assigns outside begin/end and functions, as a bag; the other tokens, in order)
    ts, bag, rest, d, i, prev = tokens(t), collections.Counter(), [], 0, 0, ';'
    hdr = False
    while i < len(ts):
        k = ts[i]
        if k == 'module': hdr = True
        if hdr:
            rest.append(k); hdr = k != ';'; prev = k; i += 1; continue
        d += (k in ('begin', 'function', 'task')) - (k in ('end', 'endfunction', 'endtask'))
        if d == 0 and (k in KWD or k == 'assign' or k == '(' and ts[i + 1] == '*') and prev in (';', 'end', 'endfunction', 'endtask', 'generate', 'endgenerate'):
            j = i
            while ts[j] != ';': j += 1
            st = ts[i:j]
            if k == 'assign': bag[' '.join(st)] += 1
            else:
                a = 0
                if k == '(': a = st.index(')') + 1
                at, st = ' '.join(st[:a]), st[a:]
                if st[0] not in KWD: rest += ts[i:j + 1]; prev = ';'; i = j + 1; continue
                b = 1
                while st[b] in ('signed', 'integer') or st[b] == '[':
                    if st[b] == '[':
                        e = 0
                        while True:
                            e += (st[b] == '[') - (st[b] == ']')
                            if e == 0: break
                            b += 1
                    b += 1
                kind = ' '.join(st[:b])
                for p in split(st[b:]):
                    if st[0] in ('wire', 'logic') and '=' in p:
                        q = p.index('='); bag['%s %s %s' % (at, kind, ' '.join(p[:q]))] += 1; bag['assign ' + ' '.join(p)] += 1
                    else: bag['%s %s %s' % (at, kind, ' '.join(p))] += 1
            prev = ';'; i = j + 1; continue
        rest.append(k); prev = k; i += 1
    return bag, rest
# the number of declarations and assigns (removed, added) and of the other tokens a hand edit changes, by file
EDITS = {}
exec(open(os.path.join(HERE, 'maclc_edits.py')).read())
import difflib
moved = 0
for f in texts:
    new = pre(read(f), {'MISTER_DE25', 'USE_ASC_AUDIO'}); old = pre(git('show', '%s:%s' % (BASE, f)), {'MISTER_DE25', 'USE_ASC_AUDIO'})
    (b0, r0), (b1, r1) = canon(old), canon(new)
    gone, came = b0 - b1, b1 - b0
    ops = [o for o in difflib.SequenceMatcher(None, r0, r1, autojunk=False).get_opcodes() if o[0] != 'equal'] if r0 != r1 else []
    got = (sum(gone.values()), sum(came.values()), sum(o[2] - o[1] for o in ops), sum(o[4] - o[3] for o in ops))
    if VERB and any(got):
        print('---- %s %s' % (f, got))
        for x in gone: print('  - ' + x[:240])
        for x in came: print('  + ' + x[:240])
        for o in ops: print('  ~ %s\n  > %s' % (' '.join(r0[o[1]:o[2]])[:600], ' '.join(r1[o[3]:o[4]])[:600]))
    check(got == EDITS.get(f, (0, 0, 0, 0)), '%s: statements differ from upstream\'s by %s, listed %s' % (f, got, EDITS.get(f, 'as moved only')))
    moved += not any(got)
print('2  %d files have only moved declarations; %d have edits, as many as listed' % (moved, len(texts) - moved))

# 3
def qip(path, base):
    r = []
    for m in re.finditer(r'^\s*set_global_assignment -name (\w+)_FILE\s+(\[[^\]]*\]|\S+)', read(path), re.M):
        g = re.search(r'qip_path\)\s+([^\] ]+)', m[2])
        f = os.path.normpath(os.path.join(base, g[1])) if g else m[2]
        if m[1] == 'QIP': r += qip(f, os.path.dirname(f)) if not f.startswith('sys/') else []
        elif re.search('VERILOG|VHDL', m[1]): r.append(f)
    return r
GONE = {'rtl/dbg_probes.sv', 'rtl/egret_behavioral.sv', 'rtl/pll_video.v'}
want = [f for f in qip('files.qip', '.') if f not in GONE]
check(set(qip('MacLC.qsf', '.')) - GONE <= set(want), 'MacLC.qsf names a file files.qip does not')
have = qip('de25/files_de25.qip', 'de25')
frame = qip('de25/de25.qip', 'de25')
novhd = lambda l: [f for f in l if not f.endswith('.vhd')]
check(novhd([f for f in have if f in want]) == novhd(want), 'de25/files_de25.qip does not list files.qip\'s files in its order')
check(set(want) <= set(have), 'missing: %s' % sorted(set(want) - set(have)))
check([f for f in have if f.endswith('.vhd')][0].endswith('TG68K_Pack.vhd'), 'TG68K_Pack.vhd is not the first VHDL file')
check(not set(have) & set(frame) and len(have) == len(set(have)), 'a file listed twice')
for f in have: check(os.path.exists(f), 'no file ' + f)
print('3  de25/files_de25.qip: %d files, %d of them upstream\'s list' % (len(have), len(want)))

# 4
spec = importlib.util.spec_from_file_location('fwdref_scan', os.path.join(HERE, 'fwdref_scan.py'))
scan = importlib.util.module_from_spec(spec); spec.loader.exec_module(scan)
macros = scan.macros('MacLC_DE25.qsf')
core = [f for f in have if f.endswith('v') and not f.startswith('sys/')]
# false hits: a block's own variable of the name of a later net
FALSE = set(FALSE_HITS)
ports = scan.module_ports(core, macros)
hits = [h for f in core for h in scan.scan(f, macros, ports) if (h[0], h[2]) not in FALSE]
for h in hits: check(False, '%s:%d: %s used before its declaration at %d' % (h[0], h[1], h[2], h[3]))
check(not hits, '%d forward references' % len(hits))
def clean(f): return re.sub(r'"(?:\\.|[^"\\\n])*"', '""', '\n'.join(scan.preprocess(read(f), set(macros))))
KW = r'\b(?:wire|reg|logic|integer|localparam|parameter)\b(?:\s+(?:signed|integer))?\s*(?:\[[^\]]*\]\s*)*([^;]*);'
mods, nd, np = {}, 0, 0
for f in [x for x in have + frame if x.endswith('v')]:
    t = clean(f)
    for m in re.finditer(r'\bmodule\s+(\w+)(.*?)\bendmodule\b', t, re.S): mods[m[1]] = (f, m[2])
for name, (f, body) in mods.items():
    if f not in core: continue
    d = 0; flat = []                        # module scope only: outside begin/end, functions and the header
    for tk in re.split(r'(\bbegin\b|\bend\b|\bfunction\b|\bendfunction\b|\btask\b|\bendtask\b)', body[body.index(';'):]):
        if tk in ('begin', 'function', 'task'): d += 1
        elif tk in ('end', 'endfunction', 'endtask'): d -= 1
        elif d == 0: flat.append(tk)
    seen, head = set(), set(re.findall(r'\w+', body[:body.index(';')]))
    hp = re.match(r'\s*#\s*\((.*?)\)\s*\(', body, re.S); hp = set(re.findall(r'\w+', hp[1])) if hp else set()
    for m in re.finditer(KW, ' '.join(flat)):
        s = m[1]
        for _ in range(5): s = re.sub(r'\{[^{}]*\}|\([^()]*\)|\[[^\[\]]*\]', '', s)
        for p in s.split(','):
            g = re.match(r'\s*(\w+)', p)
            if g:
                check(g[1] not in seen, '%s: %s declared twice in %s' % (f, g[1], name)); seen.add(g[1]); nd += 1
                check(g[1] not in head or body[:body.index(';')].count('(') == 1 and '[' not in body[:body.index(';')],
                      '%s: %s is in the port list of %s and declared in its body' % (f, g[1], name))
    for m in re.finditer(r'\balways\w*\b[^;]*?\bbegin\b', body):
        d, i = 1, m.end()
        for x in re.finditer(r'\b(begin|end|case[zx]?|endcase)\b', body[i:]):
            d += (x[1] == 'begin') - (x[1] == 'end')
            if d == 0: break
        blk = body[i:i + x.start()]
        for v in re.finditer(r'(?:^|;|\bbegin\b(?:\s*:\s*\w+)?)\s*(?:reg|integer|int|logic)\b[^;=]*=(?!=)[^;]*;', blk):
            check(False, '%s: %s: an initial value inside an always block: %s' % (f, name, ' '.join(v[0].split())))
for name, (f, body) in mods.items():
    if f not in core: continue
    for m in re.finditer(r'(?:^|;|\bbegin\b(?:\s*:\s*\w+)?|\bend\b)\s*(\w+)\s*(?:#\s*\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)\s*)?(\w+)\s*\(\s*((?:\.|\n).*?)\)\s*(?=;)', body, re.S):
        if m[1] not in mods or not m[3].lstrip().startswith('.'): continue
        hb = mods[m[1]][1]; head = hb[:hb.index(';')]
        for p in re.findall(r'\.(\w+)\b(?=\s*[(,)\n])', re.sub(r'\([^()]*(?:\([^()]*(?:\([^()]*\)[^()]*)*\)[^()]*)*\)', '()', m[3])):
            np += 1; check(re.search(r'\b%s\b' % p, head) or re.search(r'\b(?:input|output|inout)\b[^;]*\b%s\b' % p, hb),
                           '%s: %s has no port %s' % (f, m[1], p))
check(nd > 1500 and np > 500, 'the scan saw only %d declarations and %d connections' % (nd, np))
print('4  %d files: %d declarations, %d named connections' % (len(core), nd, np))
print('%s: maclc_same, %d checks, %d failures' % ('FAILED' if fails else 'PASSED', checks, fails))
sys.exit(1 if fails else 0)

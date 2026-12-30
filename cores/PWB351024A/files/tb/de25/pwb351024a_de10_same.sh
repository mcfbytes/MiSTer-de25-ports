#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# This core's DE10 text is upstream's. python3 and git only: the reader below applies the conditional
# directives itself and leaves every `include, `define and macro use in the text as a token.
#   1  every file of the base outside sys/ is there and byte-identical, but the ones this branch edited
#   2  each edited file, preprocessed with MISTER_DE25 undefined, is the base's token stream (comments and whitespace aside)
#      under every macro set built from the names either revision tests: none, each alone, all, and all but each
#   3  the control: with MISTER_DE25 the stream differs
#   4  the SDRAM bank is the base's with JTFRAME's own fix (jtcores cb38d5f2f, Chris Watson) and no other byte, on both boards
# An imported sys/ is the framework's (tb/offstate.sh in its own repository shows its DE10 text).
# usage: tb/de25/pwb351024a_de10_same.sh [BASE]   (default master, upstream unchanged)
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-master}" <<'PYEOF'
import os, re, subprocess, sys
BASE = sys.argv[1]
def git(*a): return subprocess.run(('git',) + a, stdout=subprocess.PIPE, check=True).stdout
SKIP = ('.gitignore', 'README.md', 'COPYING.GPL3', 'releases/') + (('sys/',) if 'sys' else ())
EDITED = [f for f in git('diff', '--name-only', '--diff-filter=M', BASE).decode().split('\n') if f.endswith(('.v', '.sv', '.vh', '.svh')) and not f.startswith(SKIP)]
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S')
COMMENT = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', re.S)
def live(text, defs):
    text = COMMENT.sub(lambda m: m.group(0) if m.group(0)[0] == '"' else ' ' + '\n' * m.group(0).count('\n'), text)
    out, stack, on, defs = [], [], True, set(defs)
    for n, l in enumerate(text.split('\n'), 1):
        m = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif)\b\s*(\w*)\s*(.*)$', l)
        if not m:
            if re.search(r'`(ifdef|ifndef|elsif|else|endif)\b', l): sys.exit('line %d: a conditional not at its start' % n)
            if on:
                out.append(l)
                d = re.match(r'\s*`(define|undef)\s+(\w+)', l)
                if d: (defs.add if d.group(1) == 'define' else defs.discard)(d.group(2))
            continue
        k, name, rest = m.groups()
        if (rest if k in ('ifdef', 'ifndef', 'elsif') else name + rest).strip(): sys.exit('line %d: text after `%s' % (n, k))
        if k in ('ifdef', 'ifndef'):
            c = (name in defs) == (k == 'ifdef'); stack.append([on, c]); on = on and c
        elif k == 'elsif':
            c = not stack[-1][1] and name in defs; stack[-1][1] |= c; on = stack[-1][0] and c
        elif k == 'else':
            on = stack[-1][0] and not stack[-1][1]; stack[-1][1] = True
        else: on = stack.pop()[0]
    if stack: sys.exit('an `ifdef without its `endif')
    return TOK.findall('\n'.join(out))
FIXED = {'rtl/framework/sdram/jtframe_sdram64_bank.v': (
    (b'(st[IDLE]&&rd_wr);', b'(st[IDLE]&&rd_wr&&!help);'),
    (b'do_act  = ((st[IDLE] & rd_wr & prechd', b'do_act  = ((st[IDLE] & rd_wr & ~help & prechd'),
    (b'do_read = ((st[IDLE] & rd_wr & row_match)', b'do_read = ((st[IDLE] & rd_wr & ~help & row_match)'))}
checks = fails = 0
def check(ok, msg):
    global checks, fails
    checks += 1
    if not ok: fails += 1; print('FAIL ' + msg)
    return ok
n = 0
for f in git('ls-tree', '-r', '--name-only', BASE).decode().split('\n'):
    if not f or f.startswith(SKIP) or f in EDITED: continue
    n += 1
    check(os.path.isfile(f) and open(f, 'rb').read() == git('show', '%s:%s' % (BASE, f)), '%s differs from %s' % (f, BASE))
print('%d files byte-identical to %s' % (n, BASE) if not fails else 'files differ')
for f, subst in FIXED.items():
    want = git('show', '%s:%s' % (BASE, f))
    for a, b in subst:
        check(want.count(a) == 1, '%s: the base has not one %s' % (f, a)); want = want.replace(a, b)
    check(open(f, 'rb').read() == want, '%s is not the base with the fix' % f)
for f in EDITED:
    if f in FIXED: continue
    cur, base = open(f, newline='', encoding='latin-1').read(), git('show', '%s:%s' % (BASE, f)).decode('latin-1')
    names = set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', cur + '\n' + base)) - {'MISTER_DE25'}
    names = sorted(names)
    sets = [[]] + [[x] for x in names] + [names] + [[y for y in names if y != x] for x in names]
    for s in sets:
        a, b = live(cur, s), live(base, s)
        i = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
        check(a == b, '%s %s: token %d: ... %s ... base: ... %s ...' % (f, s, i, ' '.join(a[i-5:i+5]), ' '.join(b[i-5:i+5])))
    check(live(cur, names + ['MISTER_DE25']) != live(cur, names), '%s: MISTER_DE25 changes nothing' % f)
    print('%s: %d tokens, %d macro sets of %s' % (f, len(live(cur, [])), len(sets), names))
print('%s: pwb351024a_de10_same, %d checks, %d failures (base %s)' % ('FAILED' if fails else 'PASSED', checks, fails, BASE))
sys.exit(1 if fails else 0)
PYEOF

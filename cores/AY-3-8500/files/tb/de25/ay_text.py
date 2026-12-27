#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The AY-3-8500 core's text checks for the DE25-Nano port. They read files only: no simulator, no elaboration.
"""usage: python3 -I tb/de25/ay_text.py [--faults] [BASE]     (default base 2588235, the upstream commit of this port)

  same     AY-3-8500.sv and rtl/ay38500NTSC.v with MISTER_DE25 undefined are the base's token stream, and no other DE10
           file outside sys/ changed (README.md and .gitignore aside)
  names    in the text the DE25 build reads, every name of the core's modules is declared, and above its first use
  chip     the DE25 text of rtl/ay38500NTSC.v has the base's assignments, always blocks and registers, each exactly
           once: only the place of the declarations differs
  drivers  each net of the DE25 text of the chip has one assign, and each register one always block
  modules  every module below emu, through the files of the DE25 list, is in that list or is the generated core PLL

--faults plants one edit per check, in memory, and fails unless the check reports it."""
import os
import re
import subprocess
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
EMU, CHIP, PLL = 'AY-3-8500.sv', 'rtl/ay38500NTSC.v', 'de25/rtl/pll.sv'
SYNC = 'sys/de25/sync_fix.sv'
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d*\'[sS]?[bodhBODH][\da-fA-FxXzZ_?]+|\'[01zZxX]\b|\d[\w.]*|'
                 r'[<>=!]=|<<|>>|&&|\|\||\S', re.S)
KEY = set('module endmodule input output inout wire reg logic assign always posedge negedge begin end if else case endcase '
          'default localparam parameter generate endgenerate initial integer signed or'.split())
FAULTS = {}


def read(p):
    t = open(os.path.join(ROOT, p), errors='replace').read()
    for a, b in FAULTS.get(p, []):
        if a not in t:
            sys.exit('ay_text: the planted edit no longer applies to %s: %s' % (p, a))
        t = t.replace(a, b, 1)
    return t


def git(*a):
    return subprocess.run(('git', '-C', ROOT) + a, stdout=subprocess.PIPE, check=True).stdout.decode(errors='replace')


def uncomment(t):
    return re.sub(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/',
                  lambda m: m.group(0) if m.group(0)[0] == '"' else ' ' + '\n' * m.group(0).count('\n'), t, flags=re.S)


def pp(text, defs, include=False):
    # conditionals against DEFS, and this text's own argument-less `define names expanded; other macros stay as they are
    defs, mac, out, st = set(defs), {}, [], []
    for l in uncomment(text).split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|elsif|else|endif|define|undef|include)\b\s*("[^"]*"|\w*)\s*(.*)', l)
        live = all(s[0] for s in st)
        if not m:
            if live:
                out.append(re.sub(r'`(\w+)', lambda q: mac.get(q.group(1), q.group(0)), l))
            else:
                out.append('')
            continue
        k, n, rest = m.groups()
        if k in ('ifdef', 'ifndef'):
            c = (n in defs) == (k == 'ifdef')
            st.append([c, c])
        elif k == 'elsif':
            c = not st[-1][1] and n in defs
            st[-1] = [c, st[-1][1] or c]
        elif k == 'else':
            st[-1] = [not st[-1][1], True]
        elif k == 'endif':
            st.pop()
        elif live and k == 'define':
            defs.add(n)
            mac[n] = rest.strip()
        elif live and k == 'undef':
            defs.discard(n)
            mac.pop(n, None)
        elif live and k == 'include' and include and n == '"sys/emu_ports.vh"':
            out.append(pp(read('sys/emu_ports.vh'), defs))
            continue
        elif live and k == 'include':
            out.append(l)
            continue
        out.append('')
    if st:
        sys.exit('ay_text: an `ifdef without an `endif')
    return '\n'.join(out)


def macros():
    return re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+)=', read('AY-3-8500_DE25.qsf'), re.M)


def first_diff(a, b):
    i = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
    return 'token %d: %s / %s' % (i, ' '.join(a[max(0, i - 4):i + 6]), ' '.join(b[max(0, i - 4):i + 6]))


def modules(text):
    return {m.group(1): m.group(0) for m in re.finditer(r'\bmodule\s+(\w+).*?\bendmodule\b', text, re.S)}


def check_same(base):
    bad = []
    for f in (EMU, CHIP):
        tested = set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', read(f)))
        if tested != {'MISTER_DE25'}:
            bad.append('%s tests %s, not MISTER_DE25 alone' % (f, sorted(tested)))
        a, b = TOK.findall(pp(read(f), ())), TOK.findall(pp(git('show', base + ':' + f), ()))
        if a != b:
            bad.append('%s: the DE10 text differs, %s' % (f, first_diff(a, b)))
        if a == TOK.findall(pp(read(f), macros())):
            bad.append('%s: the same with MISTER_DE25 (the edits are not live)' % f)
    other = [f for f in git('diff', '--name-only', '--no-renames', base, '--', ':!sys').split()
             if f not in (EMU, CHIP, 'README.md', '.gitignore')
             and subprocess.run(('git', '-C', ROOT, 'cat-file', '-e', base + ':' + f), stderr=subprocess.DEVNULL).returncode == 0]
    return bad + ['changed DE10 file: ' + f for f in other]


def declarations(toks):
    # {name: token index of its declaration}: wire/reg/ports/localparam/parameter, comma lists, not their initial values
    d, i = {}, 0
    while i < len(toks):
        if toks[i] in ('input', 'output', 'inout', 'wire', 'reg', 'logic', 'localparam', 'parameter'):
            depth, want = 0, True
            i += 1
            while i < len(toks):
                t = toks[i]
                if t in '([{':
                    depth += 1
                elif t in ')]}' and depth:
                    depth -= 1
                elif depth == 0 and (t in (';', ')') or t in ('input', 'output', 'inout')):
                    break
                elif depth == 0 and t == ',':
                    want = True
                elif depth == 0 and want and t not in KEY and re.match(r'[A-Za-z_]', t):
                    d.setdefault(t, i)
                    want = False
                i += 1
            continue
        i += 1
    return d


def check_names():
    bad = []
    for f in (EMU, CHIP, PLL):
        for name, text in modules(pp(read(f), macros(), include=True)).items():
            toks = TOK.findall(text)
            decl, inst, seen = declarations(toks), {name}, set()
            for i, t in enumerate(toks[:-1]):         # MODULE NAME ( and MODULE #(...) NAME (
                if re.match(r'[A-Za-z_]\w*$', t) and t not in KEY and i and toks[i - 1] in (';', ')', 'end', 'endgenerate', 'endcase'):
                    j = i + 1
                    if toks[j] == '#':
                        depth, j = 0, j + 1
                        while True:
                            depth += (toks[j] == '(') - (toks[j] == ')')
                            j += 1
                            if depth == 0:
                                break
                    if re.match(r'[A-Za-z_]\w*$', toks[j]) and toks[j] not in KEY and toks[j + 1] == '(':
                        inst |= {(i, t), (j, toks[j])}
            for i, t in enumerate(toks):
                if not re.match(r'[A-Za-z_]\w*$', t) or t in KEY or t in seen or t == name or (i, t) in inst:
                    continue
                if i and toks[i - 1] == '.':          # a port or parameter name of an instance
                    continue
                seen.add(t)
                if t not in decl:
                    bad.append('%s: %s in %s is not declared' % (f, t, name))
                elif decl[t] > i:
                    bad.append('%s: %s in %s is used above its declaration' % (f, t, name))
    return bad


def items(text):
    # the chip's module as a set of items: assigns (a `wire X = E` counted as one), always blocks, registers
    toks = TOK.findall(modules(text)['ay38500NTSC'])
    out, i = [], toks.index(';') + 1
    head = ' '.join(toks[:i])
    while toks[i] != 'endmodule':
        j = i
        if toks[i] == 'always':
            depth = 0
            while True:
                depth += (toks[j] == 'begin') - (toks[j] == 'end')
                j += 1
                if depth == 0 and toks[j - 1] == 'end':
                    break
        else:
            j = toks.index(';', i) + 1
        it = toks[i:j]
        if it[0] == 'wire' and '=' in it:
            it = ['assign'] + it[1:]
        if it[0] == 'wire':
            out += ['wire ' + x for x in it[1:-1] if x != ',']
        else:
            out.append(' '.join(it))
        i = j
    return head, Counter(out)


def check_chip(base):
    (h1, a), (h2, b) = items(pp(git('show', base + ':' + CHIP), ())), items(pp(read(CHIP), macros()))
    nets = {x.split()[1] for x in a if x.startswith('assign ')} - set(re.findall(r'output (\w+)', h1))
    b2 = Counter({k: n for k, n in b.items() if not k.startswith('wire ')})
    bad = [] if h1 == h2 else ['the port list differs']
    bad += ['in the base only: ' + k for k in (a - b2)] + ['in the DE25 text only: ' + k for k in (b2 - a)]
    if {k[5:]: n for k, n in b.items() if k.startswith('wire ')} != {n: 1 for n in nets}:
        bad.append('the declared nets are not the base\'s %d' % len(nets))
    return bad


def check_drivers():
    head, it = items(pp(read(CHIP), macros()))
    drv, regs, nets = Counter(), set(), set(re.findall(r'output (\w+)', head))
    for k in it:
        if k.startswith('wire '):
            nets.add(k[5:])
        elif k.startswith('reg '):
            regs.add(re.match(r'reg (?:\[[^]]*\] )?(\w+) = 0 ;$', k).group(1))
        elif k.startswith('assign '):
            drv[k.split()[1]] += it[k]
        else:
            for r in set(re.findall(r'(?:^|[;)] |begin |else )(\w+) (?:\[[^]]*\] )?<(?: )?=', k)):
                drv[r] += it[k]
    return ['%s has %d drivers' % (n, drv[n]) for n in sorted(nets | regs) if drv[n] != 1] + \
           ['%s is driven and not declared' % n for n in drv if n not in nets | regs]


def check_modules():
    sys.path.insert(0, os.path.join(ROOT, 'de25', 'tools'))
    sys.dont_write_bytecode = True
    import qfiles
    entries = qfiles.parse('AY-3-8500_DE25.qsf', ROOT)
    defs, uses, now = set(qfiles.macros(entries)), {'de25_pll_core': {}}, None
    word = re.compile(r'[A-Za-z_]\w*$')
    skip = KEY | set('function task automatic return for while repeat casez casex unique priority genvar'.split())
    for e in entries:
        if e.kind not in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE'):
            continue
        toks = TOK.findall(qfiles.preprocess(uncomment(read(e.value)), defs))
        for i, t in enumerate(toks[:-3]):
            if t == 'module':
                now = uses.setdefault(toks[i + 1], {})
            if not word.match(t) or t in skip or (i and toks[i - 1] not in (';', ')', 'end', 'begin', 'endgenerate', 'generate')
                                                  and not (toks[i - 2] == ':' and toks[i - 3] == 'begin')):
                continue
            j = i + 1
            if toks[j] == '#' and toks[j + 1] == '(':
                depth, j = 0, j + 1
                while True:
                    depth += (toks[j] == '(') - (toks[j] == ')')
                    j += 1
                    if depth == 0:
                        break
            if word.match(toks[j]) and toks[j] not in skip | {'guard'} and toks[j + 1] == '(':   # guard: stops a wrong build
                now.setdefault(t, '%s, instance %s' % (e.value, toks[j]))
    bad, todo, seen = [], ['emu'], {'emu'}
    while todo:
        for m, where in uses[todo.pop()].items():
            if m not in uses:
                bad.append('no file has the module %s (%s)' % (m, where))
            elif m not in seen:
                seen.add(m)
                todo.append(m)
    return bad if {'ay38500NTSC', 'hps_io', 'Hq2x', 'sync_fix', 'pll'} <= seen else bad + ['reached only ' + ' '.join(sorted(seen))]


def main():
    args = sys.argv[1:]
    faults = '--faults' in args
    base = ([a for a in args if a != '--faults'] or ['2588235'])[0]
    checks = {'same': lambda: check_same(base), 'names': check_names, 'chip': lambda: check_chip(base),
              'drivers': check_drivers, 'modules': check_modules}
    fail = 0
    for n, c in checks.items():
        bad = c()
        fail += len(bad)
        print('%s %s' % ('FAIL' if bad else 'ok  ', n))
        for b in bad[:20]:
            print('     ' + b)
    if faults:
        for n, f, a, b in (
                ('same', EMU, "assign VGA_F1    = 0;", "assign VGA_F1    = 1;"),
                ('same', CHIP, '`define AY_NET wire', '`define AY_NET assign'),
                ('names', EMU, 'wire hs, vs;', ''),
                ('names', CHIP, '\treg flop2 = 0;\n\treg flop6', '\treg flop6'),
                ('names', CHIP, ' or28, or29,', ' or28,'),
                ('chip', CHIP, 'or2 = !or13 | or196', 'or2 = !or13 | or195'),
                ('chip', CHIP, 'flop4 <= 0;', 'flop4 <= 1;'),
                ('chip', CHIP, ' or28, or29,', ' or28,'),
                ('drivers', CHIP, '\t`AY_NET or9 =', '\t`AY_NET or10 ='),
                ('modules', SYNC, 'module sync_fix', 'module sync_fixx')):
            FAULTS.clear()
            FAULTS[f] = [(a, b)]
            hit = bool(checks[n]())
            fail += not hit
            print('%s fault in %s found by %s: %s' % ('ok  ' if hit else 'FAIL', f, n, a.strip()))
        FAULTS.clear()
    print('ay_text: %s' % ('FAILED' if fail else 'PASSED'))
    sys.exit(1 if fail else 0)


main()

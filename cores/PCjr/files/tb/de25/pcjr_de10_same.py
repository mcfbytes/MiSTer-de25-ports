#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The PCjr core's DE10 text, without a simulator: every core file this branch changed, its MISTER_DE25 blocks
# resolved as undefined and nothing else touched, must equal upstream's byte for byte. Files with no preprocessor may not change.
# One exception, checked by itself: PCjr.sv's port list is sys/emu_ports.vh on both boards. It must hold upstream's ports, each
# with its width and direction, and no others but the framework's LFB_* ones.
# usage: python3 -I tb/de25/pcjr_de10_same.py [BASE]   (default 0c3e124, the upstream commit this port starts from)
import re, subprocess, sys
BASE = sys.argv[1] if len(sys.argv) > 1 else '0c3e124'
DIRECTIVE = re.compile(rb'^\s*`(ifdef|ifndef|elsif|else|endif|define|undef)\b\s*(\w+)?')
OURS = (':!de25', ':!sys', ':!tb')
SHARED = {'.gitignore', 'README.md'}                      # text, reviewed by eye


def git(*a):
    return subprocess.run(('git',) + a, check=True, stdout=subprocess.PIPE).stdout


def undefined(text, name):
    """text with the conditionals on MISTER_DE25 taken as undefined; every other line is kept as it is"""
    out, stack = [], []                                   # stack: None = another macro's, else [keep, ours_else_seen]
    for n, line in enumerate(text.splitlines(True), 1):
        m = DIRECTIVE.match(line)
        word, arg = (m.group(1), m.group(2)) if m else (None, None)
        live = all(s is None or s[0] for s in stack)
        if arg and arg.startswith(b'MISTER_DE25') and word in (b'define', b'undef', b'elsif'):
            raise SystemExit(f'{name}:{n}: `{word.decode()} {arg.decode()} is not handled')
        if word in (b'ifdef', b'ifndef'):
            if arg == b'MISTER_DE25':
                stack.append([word == b'ifndef', False])
                continue
            stack.append(None)
        elif word == b'else' and stack and stack[-1] is not None:
            stack[-1] = [not stack[-1][0], True]
            continue
        elif word == b'elsif' and stack and stack[-1] is not None:
            raise SystemExit(f'{name}:{n}: `elsif in a MISTER_DE25 block')
        elif word == b'endif':
            if stack.pop() is not None:
                continue
        if live:
            out.append(line)
    if stack:
        raise SystemExit(f'{name}: unbalanced conditionals')
    return b''.join(out)


INCLUDE = b'`include "sys/emu_ports.vh"\n'


def ports(text):
    """{(guards, name): (direction, width)} of a port list"""
    out, st = {}, []
    for line in re.sub(rb'/\*.*?\*/', b'', text, flags=re.S).splitlines():
        line = re.sub(rb'//.*', b'', line).strip()
        m = DIRECTIVE.match(line)
        if m:
            if m.group(1) in (b'ifdef', b'ifndef'): st.append((m.group(1), m.group(2)))
            elif m.group(1) == b'else': st[-1] = (b'else', st[-1][1])
            elif m.group(1) == b'endif': st.pop()
            continue
        m = re.match(rb'(input|output|inout)\s+(?:reg|wire|logic)?\s*(\[[^]]*\])?\s*(\w+)\s*,?$', line)
        if m: out[(tuple(st), m.group(3))] = (m.group(1), re.sub(rb'\s', b'', m.group(2) or b''))
        elif line: raise SystemExit(f'port list line not read: {line.decode()}')
    return out


def own_ports(new, old):
    """PCjr.sv: upstream's port list in place of the include, if the two lists agree; returns (text, note)"""
    a = old.index(b'        //Master input clock\n')
    b = old.index(b'    );\n', a)
    if new.count(INCLUDE) != 1: raise SystemExit('PCjr.sv: one include of sys/emu_ports.vh expected')
    was, now = ports(old[a:b]), ports(ports_of_framework())
    # HPS_BUS joins hps_io.sv to sys_top.v, both the framework's: three bits narrower at the top than upstream's sys/
    lost = [k for k in was if now.get(k) != was[k] and (k[1], now.get(k)) != (b'HPS_BUS', (b'inout', b'[45:0]'))]
    more = sorted(k[1].decode() for k in now if k not in was)
    for k in lost: print('FAIL port', k, was[k], now.get(k))
    if lost or not all(n.startswith('LFB_') for n in more): return new, f'ports differ: added {more}'
    return new.replace(INCLUDE, old[a:b]), f'; {len(was)} ports as upstream, added by the framework: ' + ' '.join(more)


def ports_of_framework():
    # the DE10's view: no MISTER_* macro of this framework, only the three upstream's own list knows
    keep = {b'MISTER_FB', b'MISTER_FB_PALETTE', b'MISTER_DUAL_SDRAM'}
    out, st = [], []
    for line in open('sys/emu_ports.vh', 'rb').read().splitlines(True):
        m = DIRECTIVE.match(line)
        word = m.group(1) if m else None
        if word in (b'ifdef', b'ifndef'):
            st.append(None if m.group(2) in keep else word == b'ifndef')
            if st[-1] is None: out.append(line)
        elif word == b'else':
            if st[-1] is None: out.append(line)
            else: st[-1] = not st[-1]
        elif word == b'endif':
            if st.pop() is None: out.append(line)
        elif word is None and all(x is None or x for x in st):
            out.append(line)
    return b''.join(out)


bad = checks = 0
status = git('diff', '--no-renames', '--name-status', BASE, '--', '.', *OURS).decode().split('\n')
for row in filter(None, status):
    kind, path = row.split('\t')
    checks += 1
    if kind == 'A':
        ok = '_DE25.' in path or path.startswith('docs/') or path == 'COPYING.GPL3'
        why = 'new file, which the DE10 project does not list' if ok else 'new file outside the DE25 names'
    elif kind != 'M':
        ok, why = False, f'status {kind}'
    elif path in SHARED:
        ok, why = True, 'text, not compiled'
    elif not path.endswith(('.sv', '.v', '.vh')):
        ok, why = False, 'changed, and it has no preprocessor'
    else:
        old, new = git('show', f'{BASE}:{path}'), open(path, 'rb').read()
        new, note = own_ports(new, old) if path == 'PCjr.sv' else (new, '')
        ok = undefined(new, path) == old
        why = 'equals upstream with MISTER_DE25 undefined' + note if ok else 'DIFFERS from upstream with MISTER_DE25 undefined'
        if new.count(b'MISTER_DE25') == 0:
            ok, why = False, 'changed without a MISTER_DE25 block'
    bad += not ok
    print(f"{'ok  ' if ok else 'FAIL'} {path}: {why}")
print(f"pcjr_de10_same: {'PASSED' if not bad else 'FAILED'}, {checks} files, {bad} bad")
sys.exit(bool(bad))

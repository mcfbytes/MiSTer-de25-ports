#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The PCXT core's DE10 text, without a simulator: every core file this branch changed, its MISTER_DE25 blocks
# resolved as undefined and nothing else touched, must equal upstream's byte for byte. Files with no preprocessor may not change.
# The copies of vendor/pc_common files in de25/rtl/*_a5 must resolve to their originals in the same way.
# usage: python3 -I tb/de25/pcxt_de10_same.py [BASE]   (default bd02ffa, the upstream commit this port starts from)
import re, subprocess, sys
BASE = sys.argv[1] if len(sys.argv) > 1 else 'bd02ffa'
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
        ok = undefined(new, path) == old
        why = 'equals upstream with MISTER_DE25 undefined' if ok else 'DIFFERS from upstream with MISTER_DE25 undefined'
        if new.count(b'MISTER_DE25') == 0:
            ok, why = False, 'changed without a MISTER_DE25 block'
    bad += not ok
    print(f"{'ok  ' if ok else 'FAIL'} {path}: {why}")
for path in ('UM6845R.v', 'ega_fb_capture.v', 'ega_fb_readout.v', 'video_monochrome_converter.sv', 'video_scandoubler.v'):
    src, new = 'vendor/pc_common/rtl/ega/' + path, 'de25/rtl/' + path.replace('.', '_a5.')
    ok = undefined(open(new, 'rb').read(), new) == open(src, 'rb').read()
    checks, bad = checks + 1, bad + (not ok)
    print(f"{'ok  ' if ok else 'FAIL'} {new}: {'equals' if ok else 'DIFFERS from'} {src} with MISTER_DE25 undefined")
print(f"pcxt_de10_same: {'PASSED' if not bad else 'FAILED'}, {checks} files, {bad} bad")
sys.exit(bool(bad))

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Both texts of core files side by side in one bench: OUT gets the FILES with MISTER_DE25 resolved as defined (de25) or
# undefined (de10) and every module they declare renamed NAME_de25 or NAME_de10, inside them too. Other macros are kept.
# usage: python3 -I tb/de25/tandy_pair.py OUT de25|de10 FILE...
import re, sys
D = re.compile(r'^\s*`(ifdef|ifndef|elsif|else|endif)\b\s*(\w+)?')


def resolve(text, on, name):
    out, st = [], []                               # None = another macro's conditional, else whether this arm is kept
    for n, line in enumerate(text.splitlines(True), 1):
        m = D.match(line)
        word, arg = m.groups() if m else (None, None)
        if word in ('ifdef', 'ifndef'):
            if arg == 'MISTER_DE25':
                st.append((word == 'ifdef') == on)
                continue
            st.append(None)
        elif word == 'elsif' and (st[-1] is not None or arg == 'MISTER_DE25'):
            raise SystemExit(f'{name}:{n}: `elsif is not handled')
        elif word == 'else' and st[-1] is not None:
            st[-1] = not st[-1]
            continue
        elif word == 'endif' and st.pop() is not None:
            continue
        if all(x is None or x for x in st):
            out.append(line)
    assert not st, name
    return ''.join(out)


out, side, files = sys.argv[1], sys.argv[2], sys.argv[3:]
assert side in ('de25', 'de10')
text = ''.join(resolve(open(f, encoding='latin-1').read(), side == 'de25', f) + '\n' for f in files)
names = set(re.findall(r'^\s*module\s+(\w+)', text, re.M))
assert names, 'no module read'
# strings are left alone: file names of memory contents look like module names
text = re.sub(r'"(?:\\.|[^"\\\n])*"|\b\w+\b', lambda m: m[0] + '_' + side if m[0] in names else m[0], text)
open(out, 'w').write(text)

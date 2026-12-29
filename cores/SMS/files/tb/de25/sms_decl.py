#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sms_decl.vh against SMS.sv's DE10 text: every name there with the same packed range and the same initial
# value, and each wire that had its value in the declaration has the same expression in one `assign` under MISTER_DE25.
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
def view(text, on):
    out, st = [], []
    for l in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b\s*(\w*)', l)
        if m:
            k, n = m.groups()
            if k in ('ifdef', 'ifndef'): st.append((on if k == 'ifdef' else not on) if n == 'MISTER_DE25' else k == 'ifndef')
            elif k == 'else': st[-1] = not st[-1]
            else: st.pop()
        elif all(st): out.append(re.sub(r'//.*', '', l))
    return '\n'.join(out)
def decls(t):
    d = {}
    for m in re.finditer(r'^\s*(wire|reg)\s*((?:\[[^\]]*\]\s*)*)([^;]*);', t, re.M):
        rng = re.sub(r'\s', '', m.group(2)); body = m.group(3)
        parts = [body] if m.group(1) == 'wire' and '=' in body else body.split(',')
        for p in parts:
            n, _, v = p.partition('=')
            if re.fullmatch(r'\s*\w+\s*', n): d.setdefault(n.strip(), (m.group(1), rng, re.sub(r'\s+', '', v)))
    return d
src = open('SMS.sv').read()
ten, five = decls(view(src, False)), view(src, True)
new = decls(re.sub(r'//.*', '', open('de25/rtl/sms_decl.vh').read()))
REG = {'joya', 'joyb', 'joya_th', 'joyb_th'}     # assigned in always blocks, wires in the DE10 text
CONST = {'gg_link', 'raw_serial'}                # this board has no user port: constant 0
bad = 0
def fail(s):
    global bad; bad += 1; print('FAIL ' + s)
here = decls(five)
for n, (kind, rng, val) in new.items():
    if n not in ten: fail(n + ': not in the DE10 text'); continue
    k0, r0, v0 = ten[n]
    if r0 != rng: fail('%s: range %s, DE10 %s' % (n, rng, r0))
    if k0 != kind and not (n in REG and kind == 'reg'): fail('%s: %s, DE10 %s' % (n, kind, k0))
    if n in here: fail(n + ': declared twice in the DE25 text')
    if k0 == 'reg' and v0 != val: fail('%s: initial value %s, DE10 %s' % (n, val, v0))
    if k0 == 'wire' and v0:
        a = re.findall(r'^\s*assign\s+' + n + r'\s*=([^;]*);', five, re.M)
        if [re.sub(r'\s+', '', x) for x in a] != ["1'b0" if n in CONST else v0]: fail('%s: its expression is not the DE10 text\'s' % n)
print('%s: sms_decl, %d names' % ('FAILED' if bad else 'PASSED', len(new)))
sys.exit(bool(bad))

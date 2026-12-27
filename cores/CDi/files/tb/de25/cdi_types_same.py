#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/cdi_types.sv holds the same tokens as the DE10 text of rtl/include's four files. usage: tb/de25/cdi_types_same.py
import os
import re
import sys

os.chdir(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))


def tokens(text):
    return re.findall(r"[\w$`']+|\S", re.sub(r'//[^\n]*', '', text))


want = []
for name in ('videotypes', 'audiotypes', 'vmpeg_util', 'bus'):
    text = open('rtl/include/%s.svh' % name).read()
    m = re.search(r'(?s)`(?:else|ifndef MISTER_DE25)[^\n]*\n(.*)`endif\s*`endif\s*$', text)
    if not m or '`' in m[1]:
        sys.exit('FAIL cdi_types_same: %s.svh is not in the expected form' % name)
    want += tokens(m[1])
got = tokens(open('de25/rtl/cdi_types.sv').read())
for t in (['package', 'cdi_types', ';'], ['endpackage']):
    n = [i for i in range(len(got)) if got[i:i + len(t)] == t]
    if len(n) != 1:
        sys.exit('FAIL cdi_types_same: no single "%s"' % ' '.join(t))
    del got[n[0]:n[0] + len(t)]
if got != want:
    i = next((i for i, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
    sys.exit('FAIL cdi_types_same: at "%s", wanted "%s"' % (' '.join(got[i:i + 8]), ' '.join(want[i:i + 8])))
print('PASS cdi_types_same: %d tokens' % len(want))

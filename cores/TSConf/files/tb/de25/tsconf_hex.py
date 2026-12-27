# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/CMOS.hex and video_cram.hex are the $readmemh forms of upstream's two .mif files. Python only.
# usage: python3 -I tb/de25/tsconf_hex.py [write]     without `write` it compares and fails on a difference
import os
import re
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
FILES = (('rtl/periph/CMOS.mif', 'de25/rtl/CMOS.hex', 8), ('rtl/video/video_cram.mif', 'de25/rtl/video_cram.hex', 16))


def mif(path, width):
    t = re.sub(r'--[^\n]*|%[^%]*%', '', open(path, encoding='latin1').read())
    head, body = re.split(r'(?i)\bBEGIN\b', t, maxsplit=1)
    head = dict(re.findall(r'(\w+)\s*=\s*(\w+)\s*;', head.upper()))
    assert (int(head['DEPTH']), int(head['WIDTH'])) == (256, width), head
    assert head['ADDRESS_RADIX'] == 'HEX' and head['DATA_RADIX'] == 'HEX', head
    mem = {}
    for a, b, d in re.findall(r'\[?([0-9A-Fa-f]+)(?:\.\.([0-9A-Fa-f]+)\])?\s*:\s*([0-9A-Fa-f\s]+);', re.split(r'(?i)\bEND\b', body)[0]):
        d = [int(x, 16) for x in d.split()]
        n = int(b, 16) - int(a, 16) + 1 if b else len(d)
        for i in range(n):
            assert int(a, 16) + i not in mem, a
            mem[int(a, 16) + i] = d[i % len(d)]
    assert sorted(mem) == list(range(256)) and max(mem.values()) < 1 << width, path
    return [mem[i] for i in range(256)]


bad = 0
for m, h, w in FILES:
    text = ''.join('%0*x\n' % (w // 4, x) for x in mif(m, w))
    if sys.argv[1:] == ['write']:
        open(h, 'w').write(text)
    elif not os.path.exists(h) or open(h).read() != text:
        print('FAIL %s is not %s' % (h, m))
        bad = 1
print('tsconf_hex: %s' % ('FAILED' if bad else 'PASSED'))
sys.exit(bad)

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes the .mif files de25/rtl/gb_ram_a5.sv names (ram_init_file) as OUT/lut.hex and OUT/boot.hex for $readmemh, after
# checking that each is there from the project's root, has the array's depth and width, and gives words.
# usage: gb_mif.py OUT   (run from the repository's root)
import re, sys
def mif(p, out, depth, width):
    t = re.sub(r'--[^\n]*', '', open(p).read())
    d, w = (int(re.search(k + r'\s*=\s*(\d+)', t).group(1)) for k in ('DEPTH', 'WIDTH'))
    m = {}
    for a, b in re.findall(r'^\s*([0-9A-Fa-f]+)\s*:\s*([0-9A-Fa-f\s]+);', t, re.M):
        for k, x in enumerate(b.split()): m[int(a, 16) + k] = x
    for a, b, x in re.findall(r'^\s*\[([0-9A-Fa-f]+)\.\.([0-9A-Fa-f]+)\]\s*:\s*([0-9A-Fa-f]+)\s*;', t, re.M):
        for k in range(int(a, 16), int(b, 16) + 1): m[k] = x
    if (d, w) != (depth, width) or not m: sys.exit('gb_mif: FAIL %s is %d x %d, %d words' % (p, d, w, len(m)))
    open(out, 'w').write('\n'.join(m.get(k, '0') for k in range(depth)) + '\n')
    print('gb_mif: %s %d x %d, %d words given' % (p, d, w, len(m)))
p = re.findall(r'ram_init_file = "([^"]+)"', open('de25/rtl/gb_ram_a5.sv').read())
if len(p) != 2: sys.exit('gb_mif: FAIL %d init files named' % len(p))
mif(p[0], sys.argv[1] + '/lut.hex', 32768, 24)
mif(p[1], sys.argv[1] + '/boot.hex', 4096, 8)

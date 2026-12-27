#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes the DE25 build's two ROM contents as .mif, the form the framework's RAMs are known to load, from upstream's
# Intel HEX files. Each HEX address is a word address of the memory (Quartus's own convention), 16 bits wide in one, 8 in the other.
# usage: python3 -I de25/tools/ql_mif.py [--check]   (from the project root; --check compares and writes nothing)
import sys

ROMS = (('rtl/mgc_rom/mgc_rom.hex', 'de25/rtl/mgc_rom.mif', 32768, 2), ('rtl/ipc8049-hermes.hex', 'de25/rtl/ipc8049.mif', 2048, 1))


def words(path, depth, size):
    mem, high, end = {}, 0, False
    for n, line in enumerate(open(path), 1):
        rec = bytes.fromhex(line.strip()[1:])
        if sum(rec) & 255 or len(rec) != rec[0] + 5 or end:
            sys.exit('%s:%d: a bad record' % (path, n))
        addr, kind, data = rec[1] << 8 | rec[2], rec[3], rec[4:-1]
        if kind == 1:
            end = True
        elif kind == 4:
            high = int.from_bytes(data, 'big') << 16
        elif kind == 0:
            for i in range(0, len(data), size):
                a = high + addr + i // size
                if a in mem:
                    sys.exit('%s:%d: address %d twice' % (path, n, a))
                mem[a] = int.from_bytes(data[i:i + size], 'big')
        else:
            sys.exit('%s:%d: record type %d' % (path, n, kind))
    if not end or sorted(mem) != list(range(depth)):
        sys.exit('%s: not %d words from 0' % (path, depth))
    return [mem[a] for a in range(depth)]


def mif(src, vals, size):
    out = ['-- %s, by de25/tools/ql_mif.py: do not edit' % src, 'WIDTH=%d;' % (8 * size), 'DEPTH=%d;' % len(vals),
           'ADDRESS_RADIX=HEX;', 'DATA_RADIX=HEX;', 'CONTENT BEGIN']
    a = 0
    while a < len(vals):
        b = a
        while b + 1 < len(vals) and vals[b + 1] == vals[a]:
            b += 1
        out.append(('%04X : ' % a if a == b else '[%04X..%04X] : ' % (a, b)) + '%0*X;' % (2 * size, vals[a]))
        a = b + 1
    return '\n'.join(out + ['END;']) + '\n'


bad = 0
for src, dst, depth, size in ROMS:
    vals = words(src, depth, size)
    text = mif(src, vals, size)
    if sys.argv[1:] == ['--check']:
        same = open(dst).read() == text
        bad += not same
        print('%s %s: %d words of %s, %d not 0' % ('ok  ' if same else 'FAIL', dst, depth, src, sum(v != 0 for v in vals)))
    else:
        open(dst, 'w').write(text)
        print('wrote %s: %d words' % (dst, depth))
sys.exit(1 if bad else 0)

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Spare clocks of one native 720x720 line: arithmetic on the clock edges traced in de25/NOTES.md, "The line budget".
# It is not a simulation of the RTL (that is tb/de25/gnw_sdram.sh's job); it says what the RTL's edges add up to.
"""usage: gnw_linebudget.py [--min N]   exit 1 if the DE25 text has fewer than N spare clocks (default 38, the DE10's)"""
import sys

WORDS, PITCH = 2160, 3          # words a line; clk_sys clocks a pixel
POP0 = 110                      # S0 (the edge that sees hblank rise) to the edge that pops pixel 0
REFRESH = 740                   # a refresh command to the edge that first sees needs_refresh


def line(y, late, cl, fifo):
    """late: clocks from the pins to the reader; fifo: clocks from a word's write to its first read"""
    col0 = y * WORDS % 1024
    stop = 1023 - (cl - 1)
    r = 2                       # the line's own refresh: hblank rise S0, sd_rd S1, REFRESH S2
    act = r + 8                 # tRFC, then the queued read
    n, spare = 0, 10 ** 9
    while True:
        cap = act + 3 + cl      # upstream's capture edge of the burst's first word: ACTIVE, READ +2, CL + 1
        c = (col0 + n) % 1024
        page = cap + 1 + (stop - 1 - c)              # the READ_OUTPUT edge with burst_addr + 1 == stop
        ref = max(r + REFRESH, cap + 1)              # the first READ_OUTPUT edge that sees needs_refresh
        by_ref = ref < page and stop - (c + ref - cap - 1) > 16
        e = ref if by_ref else page                  # PRECHARGE
        take = min(e + cl - 1 - cap + 1, WORDS - n)  # words to the reader, CL - 1 of them after the stop
        for w in range(n, n + take):
            if w % 3 == 2:                           # the pixel is written one clock after its third word
                spare = min(spare, POP0 + PITCH * (w // 3) - (cap + late + w - n + 1 + fifo))
        n += take
        if n >= WORDS:
            return spare, cap + late + take - 1
        if by_ref:
            r = e + 3                                # tRP, REFRESH
            act = r + 8
        else:
            # tRP; the reader's request is queued (DE10) or live (DE25), and it follows the last word: CL3 is one later
            go = e + 4 + (cl - 2 if late else 0)
            if go >= r + REFRESH:
                r = max(e + 4, r + REFRESH)
                act = r + 8
            else:
                act = go


def worst(**kw):
    r = [line(y, **kw) for y in range(720)]
    m = min(r)
    return m[0], r.index(m), max(x[1] for x in r)


rows = [('DE10 text (CL2, dcfifo)', dict(late=0, cl=2, fifo=5)),
        ('DE25 text (CL2)', dict(late=1, cl=2, fifo=1)),
        ('DE25 text at CL3, the fallback', dict(late=1, cl=3, fifo=1))]
need = int(sys.argv[2]) if sys.argv[1:2] == ['--min'] else 38
ok = True
for name, kw in rows:
    s, y, end = worst(**kw)
    print('%-34s %3d spare clocks at line %d; last word at S%d of 2268' % (name, s, y, end))
    if name == 'DE25 text (CL2)':
        ok = s >= need
    if name == 'DE25 text (CL2)' or 'CL3' in name:
        print('  gnw_sdram.sh should measure %d' % (s + 1))
print('%s: gnw_linebudget' % ('PASSED' if ok else 'FAILED'))
sys.exit(0 if ok else 1)

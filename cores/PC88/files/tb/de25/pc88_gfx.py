#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# What the late video window of edit c (de25/NOTES.md, "SDRAM") costs GRAPHSCR's line fetch: a hand model, clock by clock, of
# GRAPHSCR.vhd's BUFSTATE loop, VTIMING.vhd's dot enables and the controller's VIDRD handshake. It is a model of the text, not
# the text: the bench is still owed. Each byte must be in the line buffer three dots before textscr2/GRAPHSCR read it.
# usage: tb/de25/pc88_gfx.py
import random, sys
def line(num, den, hiv, chars, phase, acc, late):
    """clk by clk: (least lead of a byte over its display, in clocks; clocks of the whole fetch; rounds a byte at worst)"""
    ck, st, rd, wait, job = phase, 'IDLE', 0, 0, 0
    hist = [0, 0]                # lVIDRD
    taken = shift = False        # this round's window 3 reads; it runs a clock late
    nlate = late(); n = dot = t = 0; done = []; last = 0; worst = 0; shown = []
    while len(done) < chars or dot < (hiv + chars) * 8:
        acc += num; ce = acc >= den
        if ce: acc -= den
        nrd, nst, nwait, njob = rd, st, wait, job
        # the controller: release, then a new request (a request wins)
        if ck == (1 if shift else 0) and taken: nwait = 0; taken = False
        if hist == [0, 1] and rd: nwait = 1; njob = 1
        if ck == 6: nlate = late()
        if ck == 11:
            if job: taken = True; shift = nlate; njob = 0
        hist = [hist[1], rd]
        if ce:
            if st == 'IDLE' and dot == 0: nst, nrd = 'RWAIT', 1
            elif st == 'RWAIT' and wait: nst = 'READ'
            elif st == 'READ' and not wait: nst, nrd = 'WRITE', 0
            elif st == 'WRITE':
                done.append(t); worst = max(worst, t - last) if n else 0; last = t; n += 1
                nst, nrd = ('RWAIT', 1) if n < chars else ('END', rd)
            if dot >= hiv * 8 and dot % 8 == 4 and len(shown) < chars: shown.append(t)
            dot += 1
        rd, st, wait, job = nrd, nst, nwait, njob
        ck = (ck + 1) % 19; t += 1
        if t > 20000: return -9999, t, 99
    dotclk = den / num
    return min(s - 3 * dotclk - d for s, d in zip(shown, done)), done[-1], worst / 19
random.seed(1)
bad = 0
MODES = (('31 kHz', 1, 3, 20, 100), ('24 kHz', 448, 1615, 18, 106), ('15 kHz', 223, 1182, 32, 112))   # blank and total characters
print('%-7s %-9s %12s %14s %12s %12s' % ('', 'window 3', 'least lead', 'longest fetch', 'line', 'worst byte'))
for name, num, den, hiv, total in MODES:
    for k, f in (('upstream', lambda: False), ('late', lambda: True), ('mixed', lambda: random.random() < .5)):
        r = [line(num, den, hiv, 80, p, a, f) for p in range(19) for a in range(0, den, max(1, den // 29))]
        lead, fetch, worst = min(x[0] for x in r), max(x[1] for x in r), max(x[2] for x in r)
        clocks = total * 8 * den / num
        ok = lead > 0 and fetch < clocks; bad += not ok
        print('%-7s %-9s %5d clocks %7d clocks %5d clocks %5.1f rounds  %s' % (name, k, lead, fetch, clocks, worst, 'ok' if ok else 'FAIL'))
print('FAILED: pc88_gfx' if bad else 'PASSED: pc88_gfx (a model, not a simulation)')
sys.exit(1 if bad else 0)

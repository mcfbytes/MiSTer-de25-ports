#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The CPU clock of zxnext_top as a table walk: upstream's flops with asynchronous resets against the enables that
# tb/de25/zxn_vhdl.py puts in their place. Every state both can reach is visited, with every value of the inputs at every
# half clock of CLK_28 (cpu_speed, the pixel lsb, contention), so the result holds for every order of speed changes.
# It is a transcription of both texts by hand, not a simulation of them: zxn_cpuclk.sh does that (de25/NOTES.md, "Owed").
# usage: python3 -I tb/de25/zxn_cpuclk_model.py [--fault]
import sys
FAULT = '--fault' in sys.argv       # the enables without q1's hold on q0_enable: must be found


def next_i0(sp2, div, i0, lsb, cont):
    if sp2 == 0:
        if div == 0:
            if lsb and not cont:
                return 0
            if not lsb:
                return 1
        return i0
    return div >> 1 if sp2 == 1 else div & 1


def old_edge(s, rise, sp, i0n):
    """upstream: (q0, q1, q0_enable, q1_enable, i0) and the values CLK_CPU passes through at this edge"""
    q0, q1, e0, e1, i0 = s
    fast = sp == 3
    if rise:
        n1 = int(fast and e1)                       # q1, on CLK_28
        up, down = i0 < i0n, i0 > i0n
        mid = i0n if q0 else 1                      # CLK_28 is 1; q0 follows CLK_i0's edge
        n0 = int(not fast and e0) if up else q0     # q0, on CLK_i0, sees q0_enable before q1 clears it
        e0 = 0 if n1 else 1 if down else e0         # q1's release comes before CLK_i0's edge: VHDL's order
        e1 = 0 if n0 else e1
        return (n0, n1, e0, e1, i0n), (mid, i0n if n0 else 1)
    e1 = 0 if q0 else 1
    out = i0 if q0 else 0 if q1 else 1
    return (q0, q1, e0, e1, i0), (out, out)


def new_edge(s, rise, sp, i0n):
    """the enables: (q0, q1, q0_enable, q1_enable, i0) and cpu_n"""
    q0, q1, e0, e1, i0 = s
    fast = sp == 3
    if rise:
        n0 = int(not fast and e0) if (i0 == 0 and i0n == 1) else q0
        n1 = int(fast and e1)
        cpu = int(i0n or not n0)
        if n1 and not FAULT:
            e0 = 0
        elif i0 == 1 and i0n == 0:
            e0 = 1
        if n0:
            e1 = 0
        return (n0, n1, e0, e1, i0n), cpu
    return (q0, q1, e0, int(not q0), i0), int((q0 and i0) or not (q0 or q1))


# what ZXNext_DE25.sdc's exceptions rest on: a rising edge of the CPU clock comes only with one of CLK_28, and contention
# is read (speed 0, div 0) only when the CPU clock has not moved in the half clock of CLK_28 before
start = ((0, 0, 0, 0, 0), (0, 0, 0, 0, 0), 0, 0, 0, 1, 1, 0, 0)   # old, new, div, sp2, cpu_speed, both clocks, next is a rise, the CPU clock just moved
seen, todo, bad, edges, runt, odd, near = {start}, [start], 0, 0, 0, 0, 0
while todo:
    old, new, div, sp2, sp, co, cn, rise, moved = todo.pop()
    for lsb, cont in ((0, 0), (0, 1), (1, 0), (1, 1)) if rise and sp2 == 0 else ((0, 0),):
        i0n = next_i0(sp2, div, old[4], lsb, cont) if rise else old[4]
        o, (mid, oo) = old_edge(old, rise, sp, i0n)
        n, nn = new_edge(new, rise, sp, i0n)
        edges += 1
        odd += nn > cn and not rise
        near += rise and sp2 == 0 and div == 0 and moved
        runt += mid not in (co, oo)                  # a pulse of upstream's that the enables could not show
        if o != n or oo != nn:
            bad += 1
            if bad < 4:
                print('FAIL', old, new, 'div', div, 'speed', sp2, sp, 'rise' if rise else 'fall', oo, nn)
            continue
        d2, s2 = ((div + 1) & 3, sp if div == 3 else sp2) if rise else (div, sp2)
        for sp_ in range(4):                         # cpu_speed may change after any edge
            t = (o, n, d2, s2, sp_, oo, nn, 1 - rise, int(nn != cn))
            if t not in seen:
                seen.add(t)
                todo.append(t)
print('%s: zxn_cpuclk_model, %d states, %d edges, %d differences, %d pulses inside an edge, %d rising edges off CLK_28, %d contention samples a half clock after an edge' % ('FAILED' if bad or runt or odd or near else 'PASSED', len(seen), edges, bad, runt, odd, near))
sys.exit(1 if bad or runt or odd or near else 0)

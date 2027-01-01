#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Every number of ../clock-math.md: which clocks an integer PLL of the DE25-Nano reaches from 50 MHz, and how close.

  clock_math.py            work the tables out again and write them into clock-math.md and clock-fitting.md (about half a minute)
  clock_math.py --check    work them out and compare; also looks for the numbers in the running text and in README.md
  clock_math.py fit ...    a plan for a set of clocks; "clock_math.py fit" alone says how

Frequencies are ratios to the board's 50 MHz inside, MHz outside. Errors are relative to the wanted frequency, in ppm.
clock_math_pictures.py draws the pictures from the functions here."""
import math, multiprocessing, pathlib, random, re, shlex, sys
from bisect import bisect_left, bisect_right
from fractions import Fraction as Fr

HERE = pathlib.Path(__file__).resolve().parent
PAGE, GUIDE, README = HERE.parent / 'clock-math.md', HERE.parent / 'clock-fitting.md', HERE.parent / 'README.md'
REF, M_MAX, N_MAX, C_MAX = 50, 320, 5, 510                     # N 1..110, but 50 MHz / N must stay at 10 MHz or more
VCO_LO, VCO_HI, PFD_LO, PFD_HI = 12, 64, Fr(1, 5), Fr(13, 2)   # 600..3200 and 10..325 MHz, in units of 50 MHz
LO, HI = 10, 120                                               # the range of wanted clocks, MHz
LEVELS = (1, 10, 30, 50, 100)

# ---- one PLL ----
VCO = sorted({Fr(m, n) for n in range(1, N_MAX + 1) for m in range(4, M_MAX + 1) if VCO_LO <= Fr(m, n) <= VCO_HI})
VCOF = [float(v) for v in VCO]

def nearest(mhz, cmax=C_MAX):
    """The nearest clock of one PLL by brute force over every VCO: (error in ppm, M/N, C)."""
    r, best = mhz / REF, (9e9, None, None)
    for i, v in enumerate(VCOF):
        for c in (int(v / r), int(v / r) + 1):
            if 1 <= c <= cmax and abs(v / c / r - 1) < abs(best[0]):
                best = (v / c / r - 1, VCO[i], c)
    return best[0] * 1e6, best[1], best[2]

def grid(lo=LO, hi=HI, cmax=C_MAX):
    """Every clock that one PLL reaches between lo and hi MHz, exact, sorted, as ratios to 50 MHz."""
    lo, hi, out = Fr(lo) / REF, Fr(hi) / REF, set()
    for v in VCO:
        out.update(v / c for c in range(max(1, math.ceil(v / hi)), min(cmax, math.floor(v / lo)) + 1))
    return sorted(out)

def share(eps, g, log=False):
    """The exact share of wanted clocks between g[0] and g[-1] whose nearest g is at most eps away (relative)."""
    t = 0
    for a, b in zip(g, g[1:]):
        m = (a + b) / 2
        p, q = min(a / (1 - eps), m), max(b / (1 + eps), m)
        t += math.log(p / a * b / q) if log else p - a + b - q
    return t / (math.log(g[-1] / g[0]) if log else g[-1] - g[0])

def quantile(p, g, log=False):
    lo, hi = 0.0, 0.05
    for _ in range(26):
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if share(mid, g, log) < p else (lo, mid)
    return hi * 1e6

def gaps(g):
    """(largest error in the gap in ppm, lower end, upper end), the worst first. The largest error is at the middle."""
    return sorted(((float((b - a) / (a + b)) * 1e6, a, b) for a, b in zip(g, g[1:])), reverse=True)

def bound(mhz):
    """Proposition 2: no wanted clock from 6.3 MHz up has a larger error with one PLL."""
    return 1e6 / (2 * (M_MAX - N_MAX * mhz / REF))

def exact(r):
    """Proposition 3: one PLL makes 50 MHz x p/q exactly if, and only if, p is at most 64 n, n the largest of 1 to 5 that divides q."""
    return r.numerator <= VCO_HI * max(n for n in range(1, N_MAX + 1) if r.denominator % n == 0)

def spread(g):
    """For sorted clocks: (share(eps), the exact share of wishes between the first and the last that are at most eps off; the widest gap as (error, a, b))."""
    gp = sorted(((b - a) / (a + b), a, b) for a, b in zip(g, g[1:]))
    E, L, A, B = [x[0] for x in gp], [0.0], [0.0], [0.0]
    for _, a, b in gp:
        L.append(L[-1] + b - a); A.append(A[-1] + a); B.append(B[-1] + b)
    def share(eps):
        i = bisect_right(E, eps)
        return (L[i] + eps / (1 - eps) * (A[-1] - A[i]) + eps / (1 + eps) * (B[-1] - B[i])) / (g[-1] - g[0])
    return share, gp[-1]

def level(p, share):
    lo, hi = 0.0, 0.05
    for _ in range(40):
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if share(mid) < p else (lo, mid)
    return hi * 1e6

# ---- a multiple of a slower clock ----
def ticks(d, jmin, g):
    """The machine needs 1/d of the wanted clock at most, and a tick is every j-th pulse of a PLL clock in g, j >= jmin:
    the clocks that stand for the wanted one, sorted (each is a clock of g x d / j)."""
    lo, hi, out = g[0], g[-1], set()
    for x in g:
        out.update(x * d / j for j in range(max(jmin, math.ceil(x * d / hi - 1e-9)), int(x * d / lo + 1e-9) + 1))
    return sorted(out)

def ticks_again(mhz, d, jmin):
    """The same by brute force: the error in ppm of the best multiple j x mhz / d, over every VCO, with the made clock in LO..HI."""
    best = 9.0
    for j in range(max(jmin, int(LO * d / mhz)), math.ceil(HI * d / mhz) + 1):
        r = j * mhz / d / REF
        for v in VCOF:
            for c in (int(v / r), int(v / r) + 1):
                if c and LO <= v / c * REF <= HI: best = min(best, abs(v / c / r - 1))
    return best * 1e6

def _ticks(a):
    share, (e, lo, hi) = spread(ticks(a[0], a[1], [float(x) for x in grid()]))
    return [level(p, share) for p in (.5, .9, .99)] + [e * 1e6, (lo + hi) / 2 * REF]

def enable(p, q, pulses):
    """A fractional enable: add p at every pulse, give a tick and take q away when the sum reaches q. (ticks, the spacings seen)"""
    acc, n, last, seen = 0, 0, None, set()
    for i in range(pulses):
        acc += p
        if acc >= q:
            acc -= q; n += 1
            if last is not None: seen.add(i - last)
            last = i
    return n, seen

# ---- two PLLs in a row ----
UP = sorted({v / c for v in VCO for c in range(1, C_MAX + 1) if PFD_LO <= v / c <= PFD_HI})
UPF = [float(u) for u in UP]

def cascade(mhz, cmax=C_MAX):
    """The nearest clock of two PLLs in a row: (error in ppm, the first one's output, M, C of the second)."""
    r, best, hit = mhz / REF, 9e9, None
    for c in range(max(1, math.ceil(VCO_LO / r)), min(cmax, int(VCO_HI / r)) + 1):
        for m in range(max(4, math.ceil(r * c / 6.5)), min(M_MAX, int(r * c * 5)) + 1):
            x = r * c / m
            i = bisect_left(UPF, x)
            for j in (i - 1, i):
                if 0 <= j < len(UPF):
                    e = UPF[j] / x - 1
                    if abs(e) < best and VCO_LO <= UPF[j] * m <= VCO_HI:
                        best, hit = abs(e), (e * 1e6, UP[j], m, c)
    return hit

def cascade_again(mhz):
    """The same by another way, in whole numbers: for each first VCO and second M the product C1 x C2 next to the wish."""
    r, best = Fr(mhz).limit_denominator(10 ** 9) / REF, Fr(9)
    for v in VCO:
        for m in range(4, M_MAX + 1):
            x = v * m / r
            for d in (math.floor(x), math.floor(x) + 1):
                e = abs(x / d - 1) if d else best
                if e < best:
                    f = v * m / d
                    for c in range(math.ceil(VCO_LO / f), min(C_MAX, math.floor(VCO_HI / f)) + 1):
                        if d % c == 0 and d // c <= C_MAX and PFD_LO <= v / (d // c) <= PFD_HI:
                            best = e
                            break
    return float(best) * 1e6

def cascade_bound(mhz):
    """Proposition 6: two PLLs in a row reach every wanted clock from 10 to 120 MHz at least this closely."""
    x = N_MAX * mhz / REF
    return 2e6 / ((M_MAX - 1 - x) * (M_MAX - 4 - x))

def cascade_built(mhz):
    """The setting in the derivation of Proposition 6, with its limits tested: (error in ppm, M1, C1, M2, C2); N1 = 5."""
    r = Fr(mhz) / REF
    c2 = math.floor((M_MAX - 1) / (N_MAX * r))
    w = N_MAX * c2 * r
    m2 = math.floor(w) - 1
    c1 = math.floor(m2 / (w - m2) + Fr(1, 2))
    u, made = Fr(c1 + 1, N_MAX * c1), Fr((c1 + 1) * m2, N_MAX * c1 * c2)
    assert VCO_LO * N_MAX <= c1 + 1 <= M_MAX and PFD_LO <= u <= PFD_HI and VCO_LO <= u * m2 <= VCO_HI and 4 <= m2 <= M_MAX and 1 <= c2 <= C_MAX
    return float(made / r - 1) * 1e6, c1 + 1, c1, m2, c2

def cascade_gaps(span, least=1.0):
    """All gaps of the cascade in a stretch of clocks in which the error passes `least` ppm: a thinned list, then the full search."""
    lo, hi = span[0] / REF, span[1] / REF
    pts = {lo, hi}
    for v in (64.0, 63.8, 63.6, 63.4, 62.6, 61.0):
        for c1 in range(math.ceil(v / 6.5), int(v * 5 + 1e-9) + 1):
            u = v / c1
            for c in range(math.ceil(VCO_LO / hi), int(VCO_HI / lo) + 1):
                for m in range(max(4, math.ceil(lo * c / u)), min(M_MAX, int(hi * c / u), int(VCO_HI / u + 1e-9)) + 1):
                    if u * m >= VCO_LO:
                        pts.add(u * m / c)
    pts, found = sorted(pts), []
    todo = [(a, b) for a, b in zip(pts, pts[1:]) if (b - a) / (a + b) * 1e6 > least]
    while todo:
        a, b = todo.pop()
        e = cascade((a + b) / 2 * REF)[0] / 1e6
        f = (a + b) / 2 * (1 + e)
        if a * (1 + 1e-12) < f < b * (1 - 1e-12):
            todo += [(x, y) for x, y in ((a, f), (f, b)) if (y - x) / (x + y) * 1e6 > least]
        else:
            found.append(((b - a) / (a + b) * 1e6, a * REF, b * REF))
    return found

# ---- several clocks ----
SETS = [('one clock', (1,), 1), ('1 : 2', (2, 1), 1), ('1 : 2 : 4', (4, 2, 1), 1), ('1 : 3', (3, 1), 1),
        ('1 : 2 : 3', (6, 3, 2), 2), ('3 : 4', (4, 3), 3), ('1 : 4 : 5', (20, 5, 4), 4)]   # name, counters per step, common multiple / fastest

def two_clocks(a, b):
    """Two unrelated clocks: the smallest possible larger error, from one integer PLL and from one fractional PLL (600..1600 MHz)."""
    ra, rb, one = a / REF, b / REF, 9.0
    for v in VCOF:
        e = max(min(abs(v / c / r - 1) for c in (max(1, int(v / r)), int(v / r) + 1)) for r in (ra, rb))
        one = min(one, e)
    frac = 9.0
    for c in range(math.ceil(600 / a), int(1600 / a) + 1):
        d = max(1, round(a * c / b))
        x = b * d / (a * c)
        frac = min(frac, abs(x - 1) / (x + 1))
    return one * 1e6, frac * 1e6

# ---- the released cores ----
def cores():
    """name, wanted (DE10) MHz, offset in ppm, of each released core in de25-clocks.md."""
    for line in (HERE.parent / 'de25-clocks.md').read_text().splitlines():
        c = [x.strip() for x in line.strip('| ').split('|')]
        if len(c) > 6 and c[4][:1] in '+-0' and c[4].strip('-'):
            yield c[0], float(c[2]), float(c[4])

# the cores with 1 ppm or more: the clocks that must keep their ratio, as the common multiple of all / the clock in the table (from each NOTES.md)
MULTIPLE = {'Atari 7800': 20, 'Commodore 64': 6, 'Commodore 128': 6, 'Commodore 16 and Plus/4': 2, 'Commodore VIC-20': 2, 'NES / Famicom': 6,
            'Sega Saturn': 2, 'Sega Saturn, with an SDRAM module on JP2': 2, 'Irem M72': 3}
X68000 = (69.55199, 38.86363, 50.35, 75.24864)      # its four picture clocks on the DE10-Nano
M72 = Fr(REF * 181, 91)                             # the DE10-Nano's 57 Hz setting

def crystals():
    return [int(w) / 1e6 for l in (HERE / 'crystals.txt').read_text().splitlines() if l[:1] != '#' for w in l.split()]

def crystal_clocks():
    return sorted({round(k * x, 6) for x in crystals() for k in (1, 2, 3, 4, 6, 8) if 20 <= k * x <= 120})

# not in the list of released cores; the machine as MAME's list names it. The clock is the smallest multiple from 40 MHz up.
EXAMPLES = [(12.096, 'early 1980s Atari boards'), (14.7456, 'Namco System 12'), (17.734475, '4 x the PAL colour clock'), (18.432, 'very common on arcade boards'),
            (24.0, '1980s Konami and Data East boards'), (25.1748, 'Sega System 16'), (26.686, '1990s Taito boards'), (28.636363, '8 x the NTSC colour clock'),
            (30.47618, 'Taito F3'), (32.2159, 'Sega System 32'), (33.8688, '1990s sound chips'), (38.76922, 'Namco System 21'),
            (45.1584, 'Sega Model 2A video'), (48.384, 'Namco NB-1'), (50.113, 'Namco NA-1'), (51.2, 'Namco Super System 22'), (66.6667, 'later Midway boards'),
            (101.4912, 'Namco System 10')]

# ---- a plan for a set of clocks: clock_math.py fit ----
FIT = """clock_math.py fit [--core LO-HI] [--pulses J] [--plls P] [--ref MHZ] CLOCKS [CLOCKS ...]

A plan for a set of clocks from integer PLLs, within the limits of clock-math.md. It is for planning:
it knows nothing of PLL places, routes or timing, and Quartus has the last word on every setting.

CLOCKS    clocks in MHz that must keep their ratio exactly, with commas between them: one PLL for them.
          A clock is a number or a product: 50.113/4, 315/88*12. ":W" at the end gives the set a weight
          (1 if left out). The PLL makes j x their common multiple, and each clock is a whole division of that.
--core    the range that the PLL's clock may have, in MHz (10-120)
--pulses  the smallest j (1)
--plls    how many PLLs there are (as many as sets); with fewer, sets share a PLL, and the best way is searched
--ref     the PLLs' reference in MHz (50); a clock of another PLL here gives the second PLL of a cascade"""

def clock(s):
    x, op = Fr(1), '*'
    if not re.fullmatch(r'[0-9.]+([*/][0-9.]+)*', s) or not re.search('[1-9]', s): sys.exit(f'not a clock: {s!r}')
    for tok in re.findall(r'[*/]|[^*/]+', s):
        if tok in '*/': op = tok
        else: x = x * Fr(tok) if op == '*' else x / Fr(tok)
    return x

def pll_vcos(ref):
    """The VCO clocks in MHz of one PLL behind a reference of ref MHz, each with one (M, N)."""
    out = {}
    for n in range(1, 111):
        for m in range(4, M_MAX + 1):
            if PFD_LO * REF <= ref / n <= PFD_HI * REF and VCO_LO * REF <= ref * m / n <= VCO_HI * REF: out.setdefault(ref * m / n, (m, n))
    return sorted(out.items())

def hole(r):
    """The simple ratio p/q (q up to 12) in whose hole r lies by Proposition 1, or None."""
    for q in range(1, 13):
        s = Fr(round(r * q), q)
        if s and s.denominator == q and s != r and exact(s) and abs(r / s - 1) * M_MAX * q < 1: return s

def ppm(e):
    return 'exact' if e == 0 else f'{float(e) * 1e6:+,.0f}' if abs(e) >= 1e-4 else f'{float(e) * 1e6:+.2f}' if abs(e) >= 1e-7 else f'{float(e) * 1e6:+.3f}'

def share_pll(vcos, sets):
    """One PLL for all these sets: (largest weighted error, its sets, [(error, j, C)], VCO, (M, N)) with the errors as exact fractions."""
    best = None
    for v, mn in vcos:
        vf, rows = float(v), []
        for g in sets:
            rows.append(min(((vf / c / t - 1, j, c) for j, t in g['opts'] for c in (int(vf / t), int(vf / t) + 1) if 1 <= c <= C_MAX),
                            key=lambda x: (abs(x[0]), x[1]), default=None))
        if None in rows: continue
        key = (round(max(g['w'] * abs(r[0]) for g, r in zip(sets, rows)), 13), round(sum(abs(r[0]) for r in rows), 13), sum(r[1] for r in rows), -vf)
        if not best or key < best[0]: best = (key, v, mn, rows)
    if not best: return None
    _, v, mn, rows = best
    rows = [(v / c / (j * g['base']) - 1, j, c) for g, (_, j, c) in zip(sets, rows)]
    return max(g['w'] * abs(r[0]) for g, r in zip(sets, rows)), sets, rows, v, mn

def groupings(items, most):
    if not items:
        yield []
        return
    for rest in groupings(items[1:], most):
        for i in range(len(rest)): yield rest[:i] + [[items[0]] + rest[i]] + rest[i + 1:]
        if len(rest) < most: yield [[items[0]]] + rest

def fit(args):
    """The text that "clock_math.py fit" prints."""
    opt, sets, out = {'--core': '10-120', '--pulses': '1', '--plls': '', '--ref': '50'}, [], []
    todo = list(args)
    while todo:
        a = todo.pop(0)
        if a in opt and todo: opt[a] = todo.pop(0)
        elif a.startswith('--'): return FIT
        else:
            body, _, w = a.partition(':')
            cs = [clock(c) for c in body.split(',')]
            base = Fr(math.lcm(*(c.numerator for c in cs)), math.gcd(*(c.denominator for c in cs)))
            sets.append({'n': len(sets) + 1, 'clocks': cs, 'base': base, 'w': Fr(w or 1)})
    if not sets: return FIT
    lo, hi = map(Fr, opt['--core'].split('-'))
    ref, vcos = Fr(opt['--ref']), pll_vcos(Fr(opt['--ref']))
    for g in sets:
        g['opts'] = [(j, float(j * g['base'])) for j in range(max(int(opt['--pulses']), math.ceil(lo / g['base'])), math.floor(hi / g['base']) + 1)]
        if not g['opts']: return f"set {g['n']}: no multiple of {float(g['base']):.9g} MHz from {opt['--pulses']} pulses up lies in {opt['--core']} MHz"
        r = g['base'] / ref
        out.append(f"set {g['n']}: " + ', '.join(f'{float(c):.9g}' for c in g['clocks']) + ' MHz' + f"; common multiple {float(g['base']):.9g} MHz" * (len(g['clocks']) > 1)
                   + f" = {float(ref):.9g} MHz x {r.numerator}/{r.denominator}"
                   + (f", weight {g['w']}" if g['w'] != 1 else ''))
        rows = []
        for j, t in g['opts']:
            below = above = None
            for v, mn in vcos:
                for c in (int(v / t), int(v / t) + 1):
                    e = v / c / (j * g['base']) - 1 if 1 <= c <= C_MAX else None
                    if e is not None and e <= 0 and (not below or e >= below[0]): below = (e, mn, c)
                    if e is not None and e > 0 and (not above or e <= above[0]): above = (e, mn, c)
            near, far = sorted((x for x in (below, above) if x), key=lambda x: abs(x[0]))[:2] + [None] * (not (below and above))
            rows.append((abs(near[0]), j, t, near, far))
        out.append('  pulses   clock, MHz      one PLL  M / N / C       other side' + '  two in a row' * (ref == REF))
        for _, j, t, (e, (m, n), c), far in sorted(sorted(rows)[:8], key=lambda x: x[1]):
            h = hole(j * r) if e and ref == REF else None
            out.append((f"  {j:>6}  {t:>11.9g}  {ppm(e):>11}  {f'{m} / {n} / {c}':<14}  {ppm(far[0]) if far and e else '-':>10}  "
                        + (f'{ppm(Fr(cascade(t)[0]) / 10 ** 6) if e else "-":>12}' if ref == REF else '')
                        + (f'  in the hole beside {float(ref * h):.6g} MHz ({h.numerator}/{h.denominator})' if h else '')).rstrip())
        if len(rows) > 8: out.append(f'  ({len(rows) - 8} more multiples, none of them closer)')
    plls = int(opt['--plls'] or len(sets))
    seen, best = {}, None
    for way in groupings(sets, plls):
        got = []
        for block in way:
            key = tuple(g['n'] for g in block)
            if key not in seen: seen[key] = share_pll(vcos, block)
            got.append(seen[key])
        if None in got: continue
        key = (max(x[0] for x in got), sum(abs(r[0]) for x in got for r in x[2]), len(got))
        if not best or key < best[0]: best = (key, got)
    if not best: return '\n'.join(out + ['no plan within the limits'])
    out.append(f"plan with {len(best[1])} PLL{'s' * (len(best[1]) > 1)}" + (f' of {plls}' if len(best[1]) < plls else '') + f", largest {'weighted ' * any(g['w'] != 1 for g in sets)}error "
               + (ppm(best[0][0]).lstrip('+') + ' ppm' if best[0][0] else '0') + ':')
    for _, block, rows, v, (m, n) in sorted(best[1], key=lambda x: x[1][0]['n']):
        out.append(f"  M {m} / N {n} (VCO {float(v):.9g} MHz): " + '; '.join(f"set {g['n']} at {float(v / c):.9g} MHz (C {c}" + (f', {j} pulses' if j > 1 else '') + f'), {ppm(e)}'
                                                                   + ' ppm' * (e != 0) for g, (e, j, c) in zip(block, rows)))
    worst = max(best[1], key=lambda x: x[0])
    if worst[0] and ref == REF:
        if len(worst[1]) == 1:
            g, (_, j, _) = worst[1][0], worst[2][0]
            z = min((cascade(t) for _, t in g['opts']), key=lambda x: abs(x[0]))
            z = ppm(Fr(z[0]) / 10 ** 6)
            out.append(f"the cascade pays most for set {g['n']}: two PLLs in a row reach " + ('it exactly' if z == 'exact' else z + ' ppm') + ' (one PLL more, or a clock of the core as the reference: --ref)')
        else:
            out.append('the largest error is on a shared PLL: a cascade for sets ' + ' and '.join(str(g['n']) for g in worst[1]) + ' together is not searched here')
    return '\n'.join(out)

MULT = ((2, 1), (2, 2), (4, 1), (4, 2), (4, 4), (8, 2), (8, 4), (8, 8))   # 1/d of the wanted clock is enough, j or more pulses for a tick
LINE2 = (4, 2)                                                            # the one in the picture
NA1 = 50.113                                                              # the Namco NA-1's crystal, MHz

def _cascade(x): return cascade(*x)
def _ticks_again(x): return ticks_again(*x)

def compute():
    n, t = {}, {}                                   # n: numbers, t: tables
    pool = multiprocessing.Pool(min(10, multiprocessing.cpu_count()))
    steps = [LO * (HI / LO) ** (i / 240) for i in range(241)]
    cg = pool.map_async(cascade_gaps, list(zip(steps, steps[1:])), 1)
    rnd = random.Random(20261231)
    wish = n['wish'] = [rnd.uniform(LO, HI) for _ in range(20000)]
    casc = pool.map_async(_cascade, [(f,) for f in wish], 50)
    casc123 = pool.map_async(_cascade, [(2 * f, C_MAX // 6) for f in wish[:4000]], 50)
    mjob = pool.map_async(_ticks, MULT, 1)
    again = pool.map_async(_ticks_again, [(f, *LINE2) for f in wish[:300]], 10)
    fits = {a: pool.apply_async(fit, (shlex.split(a),)) for a in re.findall(r'<!-- fit (.*?) -->', GUIDE.read_text())}
    G = n['grid'] = grid()
    g = [float(x) for x in G]
    pct = lambda x: f'{100 * x:.1f} %'
    num = lambda x: f'{x:,.0f}' if x >= 100 else f'{x:.1f}' if x >= 10 else f'{x:.2f}' if x >= .1 else f'{x:.3f}'

    # one PLL
    n['points'], n['vcos'], n['top'] = len(G), len(VCO), gaps(G)
    q = n['q'] = {log: [quantile(p, g, log) for p in (.5, .9, .99, .999)] for log in (False, True)}
    s = n['s'] = {log: [share(e / 1e6, g, log) for e in LEVELS] for log in (False, True)}
    top = n['top'][0][0]
    t['one'] = ['| wanted clocks spread evenly over | median | 90 % | 99 % | 99.9 % | largest |', '|---|---|---|---|---|---|'] + [
        f'| {name} | ' + ' | '.join(num(x) for x in q[log]) + f' | {top:,.0f} |' for name, log in (('the frequency, 10 to 120 MHz', False), ('its logarithm', True))]
    t['gaps'] = ['| largest error, ppm | at, MHz | between | and | derived limit there, ppm |', '|---|---|---|---|---|']
    for e, a, b in n['top'][:8]:
        mid = float(a + b) * REF / 2
        t['gaps'].append(f'| {e:,.0f} | {mid:.3f} | {float(a) * REF:.4f} = 50 x {a} | {float(b) * REF:.4f} = 50 x {b} | {bound(mid):,.0f} |')
    t['simple'] = ['| beside 50 MHz x | MHz | derived: at least | enumerated: just below it | enumerated: just above it |', '|---|---|---|---|---|']
    for r in (Fr(1), Fr(2), Fr(3, 2), Fr(4, 3), Fr(5, 4), Fr(6, 5), Fr(8, 7), Fr(12, 11), Fr(23, 21), Fr(173, 176)):
        i = G.index(r)
        lo, hi = float((r - G[i - 1]) / (r + G[i - 1])) * 1e6, float((G[i + 1] - r) / (G[i + 1] + r)) * 1e6
        n['simple', r] = (1e6 / (2 * M_MAX * r.denominator + 1), lo, hi)
        t['simple'].append(f'| {r} | {float(r) * REF:.4g} | {n["simple", r][0]:,.0f} | {lo:,.0f} | {hi:,.0f} |')
    t['bands'] = ['| wanted clock, MHz | median | 99 % | largest | derived limit |', '|---|---|---|---|---|']
    n['bandmed'] = []
    for a, b in ((10, 20), (20, 40), (40, 60), (60, 80), (80, 100), (100, 120)):
        h = grid(a, b)
        hf = [float(x) for x in h]
        n['bandmed'].append(quantile(.5, hf) / ((a + b) / 2))
        t['bands'].append(f'| {a} to {b} | {num(quantile(.5, hf))} | {num(quantile(.99, hf))} | {gaps(h)[0][0]:,.0f} | {bound(b):,.0f} |')
    n['bound'] = bound(HI)
    inside = set(G)
    fr = [Fr(a, b) for a in range(1, M_MAX + 80) for b in range(math.ceil(a * REF / HI), a * REF // LO + 1) if math.gcd(a, b) == 1]
    n['exact_n'], n['exact_ok'] = len(fr), all(exact(r) == (r in inside) for r in fr)
    n['gap_ok'] = all((b - a) / b * M_MAX * a.denominator >= 1 and (b - a) / a * M_MAX * b.denominator >= 1 for a, b in zip(G, G[1:]))
    n['bound_ok'] = all(e <= bound(float(a + b) * REF / 2) for e, a, b in n['top'])
    n['brute'] = max(abs(abs(nearest(f)[0]) - min(abs(g[j] * REF / f - 1) for j in (bisect_left(g, f / REF) - 1, bisect_left(g, f / REF))) * 1e6)
                     for f in wish[:3000])
    smp = sorted(abs(nearest(f)[0]) for f in wish)
    n['sample'] = [smp[int(p * len(smp))] for p in (.5, .9, .99)]

    # fixed ratios
    t['ratios'] = ['| clocks from one PLL | common multiple / fastest clock | median | 90 % | 99 % | largest |', '|---|---|---|---|---|---|']
    for name, cs, mult in SETS:
        h = G if name == 'one clock' else grid(LO * mult, HI * mult, C_MAX // max(cs))
        hf = [float(x) for x in h]
        qs = [quantile(p, hf) for p in (.5, .9, .99)]
        n[name] = qs + [gaps(h)[0][0]]
        t['ratios'].append(f'| {name} | {mult} | ' + ' | '.join(map(num, qs)) + f' | {gaps(h)[0][0]:,.0f} |')

    # two unrelated clocks
    pairs = [(rnd.uniform(LO, HI), rnd.uniform(LO, HI)) for _ in range(3000)]
    two = [two_clocks(a, b) for a, b in pairs]
    own = [max(abs(nearest(a)[0]), abs(nearest(b)[0])) for a, b in pairs]
    t['two'] = ['| two unrelated clocks, 3,000 random pairs | median | 90 % | 99 % |', '|---|---|---|---|']
    n['two'] = {}
    for key, name, vals in (('one', 'DE25-Nano, one integer PLL for both', [x for x, _ in two]), ('two', 'DE25-Nano, one integer PLL for each', own),
                            ('frac', 'DE10-Nano, one fractional PLL for both', [x for _, x in two])):
        vals = sorted(vals)
        n['two'][key] = [vals[int(p * len(vals))] for p in (.5, .9, .99)]
        t['two'].append(f'| {name} | ' + ' | '.join(map(num, n['two'][key])) + ' |')

    # cascade
    n['casc'] = [x[0] for x in casc.get()]
    c = sorted(map(abs, n['casc']))
    c3 = sorted(abs(x[0]) for x in casc123.get())
    n['cq'] = [c[int(p * len(c))] for p in (.5, .9, .99, .999)]
    n['cgaps'] = sorted((x for part in cg.get() for x in part), reverse=True)
    n['cq123'] = [c3[int(p * len(c3))] for p in (.5, .9, .99)]
    t['cascade'] = ['| two PLLs in a row | median | 90 % | 99 % | 99.9 % | largest |', '|---|---|---|---|---|---|',
                    '| one clock (or 1 : 2, 1 : 4, 1 : 3), 20,000 samples | ' + ' | '.join(f'{x:.3f}' for x in n['cq']) + f' | {n["cgaps"][0][0]:.2f} (enumerated) |',
                    '| 1 : 2 : 3, 4,000 samples | ' + ' | '.join(f'{x:.3f}' for x in n['cq123']) + ' | - | - |']
    t['cascgaps'] = ['| largest error, ppm | at, MHz |', '|---|---|'] + [f'| {e:.2f} | {(a + b) / 2:.5f} |' for e, a, b in n['cgaps'][:6]]
    built = [cascade_built(f)[0] for f in wish[:3000]]
    n['cbound'] = (cascade_bound(LO), cascade_bound(HI), 1e6 / (2 * M_MAX ** 2 + 1))
    n['cbound_ok'] = (all(abs(z) <= abs(b) + 1e-6 and abs(b) < cascade_bound(f) for f, b, z in zip(wish, built, n['casc'])) and all(e < cascade_bound((a + b) / 2) for e, a, b in n['cgaps'])
                      and n['cbound'][2] < n['cgaps'][0][0] < n['cbound'][0])
    n['cbuilt'] = cascade_built((n['cgaps'][0][1] + n['cgaps'][0][2]) / 2)
    n['cb'] = [cascade_built(f)[2] for f in wish[:3000] + [LO, HI]]

    # a multiple of a slower clock
    n["mult"] = dict(zip(MULT, mjob.get()))
    t['multiple'] = ['| all clocks of the machine are whole divisions of | pulses for a tick | median | 90 % | 99 % | largest |', '|---|---|---|---|---|---|',
                     '| the wanted clock | 1 or more | ' + ' | '.join(map(num, q[False][:3])) + f' | {top:,.0f} |']
    for (d, j), v in n['mult'].items():
        t['multiple'].append(f'| 1/{d} of it | {j} or more | ' + ' | '.join(map(num, v[:3])) + f' | {v[3]:,.0f} |')
    tk = ticks(*LINE2, g)
    n['ticks2'] = max(abs(e - min(abs(tk[j] * REF / f - 1) for j in (bisect_left(tk, f / REF) - 1, bisect_left(tk, f / REF))) * 1e6) for f, e in zip(wish, again.get()))
    n['prop7_ok'] = all(abs(nearest(j * f / 8)[0]) >= abs(nearest(f / 8)[0]) - 1e-9 for f in wish[:500] if f / 8 >= REF * VCO_HI / C_MAX for j in range(2, int(HI * 8 / f) + 1))
    na1 = n['na1'] = {j: nearest(j * NA1 / 4) for j in range(1, int(HI * 4 / NA1) + 1)}
    t['na1'] = ['| pulses for a tick of 12.52825 MHz | clock, MHz | one PLL misses by, ppm | its counter C |', '|---|---|---|---|'] + [
        f'| {j}{" (the crystal)" * (j == 4)} | {j * NA1 / 4:.8g} | {e:+,.1f} | {c} |' for j, (e, v, c) in na1.items()]
    n['na1z'] = cascade(NA1)[0]

    t['holes'] = ['| $q_0$ | the holes are beside, MHz | and reach at least this far, ppm |', '|---|---|---|'] + [
        f'| {k} | ' + ', '.join(f'{float(r) * REF:.2f}'.rstrip('0').rstrip('.') for r in G if r.denominator == k and r.numerator <= 12) + f' | {1e6 / M_MAX / k:,.0f} |' for k in range(1, 6)]

    # a fractional enable
    t['enable'] = ['| core and rate | the PLL\'s clock, MHz | pulses from tick to tick | and sometimes | one pulse, ns |', '|---|---|---|---|---|']
    n['enable'] = {}
    ppm_of = {a: (f, e) for a, f, e in cores()}
    for name, made, want in (('Sega Saturn, NTSC 320', ppm_of['Sega Saturn'][0] * (1 + ppm_of['Sega Saturn'][1] / 1e6), ppm_of['Sega Saturn'][0]),
                             ('Sharp X68000, 15 and 24 kHz', ppm_of['Sharp X68000'][0] * (1 + ppm_of['Sharp X68000'][1] / 1e6), ppm_of['Sharp X68000'][0]),
                             ('a clock just above 100 MHz, the widest hole', float(G[G.index(Fr(2)) + 1]) * REF, 100.0), ('Namco NA-1, 12.52825 MHz from 75 MHz', 75.0, NA1 / 4)):
        k, part = divmod(made / want, 1)
        often, usual, rare = (1 / part, k, k + 1) if part < .5 else (1 / (1 - part), k + 1, k)
        n['enable'][name] = (made, usual, rare, often, 1000 / made)
        t['enable'].append(f'| {name} | {made:.6g} | {usual:.0f} | {rare:.0f}, once in {often:,.0f} ticks | {1000 / made:.1f} |')
    ticks_, seen = enable(50113, 300000, 3000000)
    n['enable_ok'] = (ticks_, seen) == (501130, {5, 6}) and enable(310, 311, 31100) == (31000, {1, 2}) and G[G.index(Fr(2)) + 1] == Fr(311, 155)

    n['casc2'] = max(abs(cascade_again(f) - abs(cascade(f)[0])) for f in (38.86363, 53.7481999, 100.663296, 50.0002, 77.123457, 100.0005236))

    # the DE10-Nano's own step
    n['step'] = {k: REF * 1e6 / 2 ** k for k in (24, 32)}
    n['de10'] = {k: v / 2 / 600e6 * 1e6 for k, v in n['step'].items()}

    # the released cores
    cs = n['cores'] = list(cores())
    n['within'] = {e: sum(abs(p) <= e for _, _, p in cs) for e in LEVELS + (13, 20, 40)}
    n['same'] = sum(p == 0 for _, _, p in cs)
    n['127'] = sum(abs(p - .127) < .0005 for _, _, p in cs)
    distinct = sorted({f for _, f, _ in cs})
    n['distinct'] = len(distinct)
    n['distinct1'] = len({f for _, f, p in cs if abs(p) < 1})
    n['simple_cores'] = sum(abs(nearest(f)[0]) < .02 for f in distinct)
    t['cores'] = ['| core and mode | DE10-Nano, MHz | port, ppm | best single PLL, ppm | its ratio to 50 MHz | cascade, ppm | why the port is where it is |', '|---|---|---|---|---|---|---|']
    casc_note = 'one PLL; the cascade was not used'
    why = {'Sharp X68000': 'four picture clocks, no PLL left: two share one', 'Irem M72': 'one PLL for this mode; a cascade was not tried',
           'Sega Saturn': 'the cascade is spent on another mode', 'Sega Saturn, with an SDRAM module on JP2': 'the cascade is spent on another mode',
           'Nintendo 64': 'the cascade is spent on NTSC', 'PlayStation': 'the cascade is spent on the CPU clock',
           'Magnavox Odyssey 2 / Videopac': 'the cascade is spent on another mode'}
    n['ported'] = {}
    for name, f, p in sorted((x for x in cs if abs(x[2]) >= 1), key=lambda x: -abs(x[2])):
        k = MULTIPLE.get(name, 1)
        e, v, c0 = nearest(f * k)
        z = cascade(f * k)[0]
        n['ported'][name] = (p, e, z)
        t['cores'].append(f'| {name} | {f:g} | {p:+.1f} | {e:+.1f} | {v / c0 / k} | {z:+.3f} | {why.get(name, casc_note)} |'.replace('-0.000', '0.000').replace('+0.000', '0.000'))
    n['x68'] = [nearest(f)[0] for f in X68000]
    n['m72casc'] = Fr(2400, 156) * 181 / 28 - M72

    # crystals
    cl = crystal_clocks()
    one = [abs(nearest(f)[0]) for f in cl]
    two = [abs(x[0]) for x in pool.map(_cascade, [(f,) for f in cl], 8)]
    n['ncrystals'], n['nclocks'], n['xone'], n['xcasc'] = len(crystals()), len(cl), one, two
    part = lambda v, e: sum(x <= e for x in v) / len(v)
    low = n['xlow'] = [min(abs(nearest(k * x)[0]) for k in range(math.ceil(20 / x), int(HI / x) + 1)) for x in crystals() if x <= HI]
    n['xs'] = [part(one, e) for e in LEVELS]
    n['xrest'] = sorted(x for x in one if x >= .1)
    h = [float(x) for x in grid(20, HI)]
    n['xmodel'] = [quantile(.5, h, True), quantile(.5, h)]
    head = '| share of clocks within | ' + ' | '.join(f'{e} ppm' for e in LEVELS) + ' | largest |'
    t['future'] = [head, '|---' * (len(LEVELS) + 2) + '|',
                   '| (a) random clock, 10 to 120 MHz, one PLL | ' + ' | '.join(map(pct, s[False])) + f' | {top:,.0f} ppm |',
                   f'| (b) {len(cl)} clocks from real crystals, one PLL | ' + ' | '.join(map(pct, n['xs'])) + f' | {max(one):,.0f} ppm |',
                   f'| (c) the {len(low)} crystals, each at its best multiple from 20 MHz up, one PLL | ' + ' | '.join(pct(part(low, e)) for e in LEVELS) + f' | {max(low):,.0f} ppm |',
                   '| (a) with a cascade | ' + ' | '.join(pct(part(c, e)) for e in LEVELS) + f' | {n["cgaps"][0][0]:.1f} ppm |',
                   '| (b) with a cascade | ' + ' | '.join(pct(part(two, e)) for e in LEVELS) + f' | {max(two):.2f} ppm |',
                   '| for comparison: the 210 released cores | ' + ' | '.join(pct(n['within'][e] / len(cs)) for e in LEVELS) + f' | {max(abs(p) for _, _, p in cs):.0f} ppm |']
    t['several'] = ['| unrelated clocks in the core | all within 10 ppm | all within 30 ppm | all within 50 ppm | all within 100 ppm |', '|---|---|---|---|---|']
    n['several'] = {}
    for m in (1, 2, 3, 4):
        ps = [n['xs'][LEVELS.index(e)] for e in (10, 30, 50, 100)]
        n['several'][m] = [p ** m + m * p ** (m - 1) * (1 - p) for p in ps]
        n['several', m] = [p ** m for p in ps]
        t['several'].append(f'| {m} | ' + ' | '.join(f'{100 * a:.0f} % ({100 * b:.0f} %)' for a, b in zip(n['several'][m], n['several', m])) + ' |')
    t['examples'] = ['| crystal, MHz | seen in | clock used, MHz | one PLL, ppm | ratio to 50 MHz | cascade, ppm |', '|---|---|---|---|---|---|']
    n['ex'] = {}
    for x, who in EXAMPLES:
        k = max(1, math.ceil(40 / x))
        e, v, c0 = nearest(x * k)
        z = cascade(x * k)[0]
        n['ex'][x] = (e, z)
        zero = lambda s: re.sub(r'^[+-](0\.0+)$', '0', s)
        t['examples'].append(f'| {x:g} | {who} | {round(x * k, 6):.10g} (x {k}) | {zero(f"{e:+.2f}")} | {v / c0} | {zero(f"{z:+.3f}")} |')

    # crystal tolerance
    t['tolerance'] = ['| within | released cores | outside |', '|---|---|---|']
    short = lambda name: name.replace('Sega Saturn, with an SDRAM module on JP2', 'Saturn with an SDRAM module').replace('Magnavox ', '').replace('Commodore ', '').replace('Sega ', '')
    for e in LEVELS:
        out = [f'{short(a)} ({p:+.0f})' for a, _, p in sorted(cs, key=lambda x: -abs(x[2])) if abs(p) > e]
        t['tolerance'].append(f'| ±{e} ppm | {n["within"][e]} of {len(cs)} ({pct(n["within"][e] / len(cs))}) | ' + (f'{len(out)} cores, all in the table of section 9' if e == 1 else ', '.join(out) or 'none') + ' |')
    n['apart'] = {d: (1 - d / 100) ** 2 for d in (33, 60, 71)}
    n['fits'] = {a: r.get() for a, r in fits.items()}
    pool.close()
    return n, t

def phrases(n):
    """Numbers in running text: (file, the words that must stand there)."""
    w, x, cs, q = n['within'], n['x68'], n['cores'], n['q'][False]
    big, late = n['top'][0], n['cgaps'][0]
    up = lambda v: math.ceil(v * 10) / 10
    ports = len([f for k in ('core_up', 'vid_casc') for f in (HERE.parent / 'cores').glob(f'*/files/de25/{k}')])
    worst = {a: p for a, _, p in cs}
    x68k, m72 = worst['Sharp X68000'], worst['Irem M72']
    ti = [(f / 10.738635 - 1) * 1e6 for f in (10.738098, 10.739172)]
    assert all(abs(abs(v) - 50) < .01 for v in ti) and abs((3.579535 / 3.579545 - 1) * 1e6 + 2.8) < .01
    assert n['m72casc'] == 0 and 2400 / 156 >= 10 and 600 <= 2400 / 156 * 181 <= 3200
    assert max(map(abs, x)) < 18.1 and n['several'][1] == [1] * 4
    mhz = sorted(f for _, f, _ in cs)
    assert (round(mhz[0], 1), round(mhz[-1])) == (3.6, 106) and 17 < mhz[10] and mhz[-11] < 85           # section 2
    assert (round(q[0]), round(n['1 : 2 : 3'][0]), round(late[0], 1)) == (27, 56, 5.2)                   # the words in the picture of section 5
    page = [f"{n['same']} of the 210 released cores run at exactly", f"{w[1]} are less than 1 ppm", f"and {w[50]} are within 50 ppm",
            f'the Sharp X68000 ({x68k:+.0f} ppm', f'Irem M72 ({m72:+.0f} ppm', f'miss a clock by up to {big[0]:,.0f} ppm, about {big[0] * .0036:.0f} seconds in an hour',
            f'miss a single clock by at most {up(late[0])} ppm, usually by about {n["cq"][0]:.2f} ppm',
            f"leave {n['vcos']} different VCO clocks, and {n['points']:,} different clocks between", f'nothing can be closer than {1e6 / M_MAX:,.0f} ppm',
            f'at least $1/641$, or {1e6 / 641:,.0f} ppm', f'Up to 120 MHz this gives {n["bound"]:,.0f} ppm',
            f'**{big[0]:,.0f} ppm, at {float(big[1] + big[2]) * 25:.2f} MHz**', f'which is ${1e6 / 320 ** 2:.1f}/q$ ppm',
            f'{ports} ports in this repository', f"At 10 ppm one PLL has met {100 * n['s'][False][1]:.0f} % of random clocks", f"starts at {100 * n['same'] / len(cs):.0f} %, because {n['same']} cores",
            f"the step is {n['step'][32]:.3f} Hz and the error at most {n['de10'][32]:.5f} ppm; for 24 bits it is {n['step'][24]:.1f} Hz and {n['de10'][24]:.4f} ppm",
            f"In {n['127']} rows of", f"one PLL would meet {100 * n['s'][False][0]:.1f} % of them", f"The list has {n['distinct']} different clocks. One PLL makes {n['simple_cores']} of these",
            f'could be within 18.1 ppm ({x[0]:+.1f}, {x[1]:+.1f}, {x[2]:+.1f} and {x[3]:+.1f})', f'99.4505 MHz' if f'{float(M72):.4f}' == '99.4505' else '?',
            f"{w[50]} of {len(cs)} cores differ from the DE10-Nano by less", f"more than 33 ppm in {100 * n['apart'][33]:.0f} % of cases, by more than 60 ppm in {100 * n['apart'][60]:.0f} %, and by more than 71 ppm in {100 * n['apart'][71]:.0f} %",
            f'would give ±{math.sqrt(50 ** 2 + 50 ** 2 + 5 ** 2):.0f} ppm', f"{n['ncrystals']} of them from 1 MHz up", f"kept the {n['nclocks']:,} clocks from 20 to 120 MHz",
            f"{n['nclocks'] - len(n['xrest'])} clocks ({100 - 100 * len(n['xrest']) / n['nclocks']:.0f} %) are met", f"The other {len(n['xrest']):,} behave",
            f"median error is {n['xrest'][len(n['xrest']) // 2]:.1f} ppm, and the model gives {n['xmodel'][0]:.0f} to {n['xmodel'][1]:.0f} ppm",
            f"{sum(e > 100 for e in n['xone'])} of the {n['nclocks']:,} ({100 * sum(e > 100 for e in n['xone']) / n['nclocks']:.0f} %) miss by more than 100 ppm",
            f"misses it by {n['ex'][50.113][0]:.0f} ppm, {n['ex'][50.113][0] / 50:.0f} times", f"it is {n['ex'][50.113][1]:.3f} ppm off",
            f'about {33868800 / 50 * 32e-6:.0f} of {33868800 / 50 / 1000:.0f},000', f'{100 * (1 - 42.666 / (945 / 22)):.2f} % slower',
            f"came out as {n['sample'][0]:.1f} ppm; the exact value is {q[0]:.1f} ppm", f"median {n['sample'][0]:.1f} against {q[0]:.1f} ppm", f"all {n['points'] - 1:,} gaps"]
    m, cb, na1, en, fits = n['mult'], n['cbound'], n['na1'], n['enable'], n['fits']
    found = lambda args, pattern: re.findall(pattern, fits[args] if args in fits else fit(shlex.split(args)))
    at = lambda k: m[k][4]
    assert 153 <= min(n['cb']) and max(n['cb']) <= 318 and (na1[1][2], na1[2][2]) == (178, 89) and n['cbuilt'][1:] == (309, 308, 309, 31)
    assert abs(1200 * math.log2(1 + 33e-6) - .06) < .005 and abs(60 * 3600 / 1e6 - .2) < .02 and all(.4 < x < .6 for x in n['bandmed'][1:]) and 3.5 < q[1] / q[0] < 4.5
    assert (round(min(v[4] for v in en.values())), round(max(v[4] for v in en.values()))) == (10, 26) and min(q[0], m[LINE2][0]) / n['cq'][0] > 800
    sat = worst['Sega Saturn']
    page += [f'falls from {q[0]:.0f} to {m[LINE2][0]:.0f} ppm and the largest from {big[0]:,.0f} to {m[LINE2][3]:,.0f} ppm', f'which is {cb[2]:.2f} ppm for $q = 1$',
             f'which is {cb[0]:.1f} ppm at 10 MHz and {cb[1]:.1f} ppm at 120 MHz', f'runs within {cb[1]:.1f} ppm of',
             f'lies between {cb[2]:.2f} and {cb[1]:.1f} ppm by derivation. The enumeration finds **{late[0]:.2f} ppm**', f'give the same {abs(n["cbuilt"][0]):.2f} ppm',
             f"every one of the {n['exact_n']:,} fractions", f"{n['exact_n']:,} fractions: no difference",
             f'the median is {m[4, 1][0]:.1f}, {m[4, 2][0]:.1f} and {m[4, 4][0]:.1f} ppm for one, two and four pulses',
             f'half of {at((2, 1)):.2f} MHz is {at((2, 1)) / 2:.2f} MHz', f'the worst is {m[4, 2][3]:,.0f} ppm at {at((4, 2)):.2f} MHz: two, three and',
             f'pulses mean {at((4, 2)) / 2:.2f}, {at((4, 2)) * 3 / 4:.2f} and {at((4, 2)):.2f} MHz',
             f'one PLL misses it by {na1[4][0]:.0f} ppm. According', f'one and two pulses reach {na1[1][0]:.1f} ppm', f'the better one ({n["na1z"]:.3f} ppm)',
             f'one PLL is {abs(na1[2][0]):.1f} ppm off (section 6)', f'do not have the {sat:.1f} ppm', f"each of the {len(n['xlow'])} crystals up to 120 MHz",
             f'enumeration, {late[0]:.2f} ppm | Propositions 5 and 6, between {cb[2]:.2f} and {cb[1]:.1f} ppm']
    pal = nearest(106.75)[0]
    guide = [f'it is {(NA1 / REF - 1) * 1e6:,.0f} ppm from 50 MHz', f'The product $320 \\times {NA1 / REF - 1:.5f}$ is {M_MAX * (NA1 / REF - 1):.2f}', f'at least about {1e6 / M_MAX - (NA1 / REF - 1) * 1e6:.0f} ppm off',
             f'Two pulses give {na1[2][0]:.2f} ppm', 'Each clock alone is within 18.1 ppm', f"the best pair is {found('--plls 3 69.55199 38.86363 50.35 75.24864', r'largest error (.+) ppm')[0]} ppm off",
             'the released setting, {:+.0f} and {:+.0f} ppm'.format(*(float(v) for v in found('--plls 1 --ref 123.076923 38.86363 50.35', r'\), ([+-][\d.]+) ppm'))),
             'a closer pair, {:+.0f} and {:+.0f} ppm'.format(*(float(v) for v in found('--plls 1 --ref 11.598513 38.86363 50.35', r'\), ([+-][\d.]+) ppm'))),
             f'PAL 320 is {abs(pal):.0f} ppm off and NTSC 320 is {sat:.1f} ppm off', f'keeps its {sat:.1f} ppm', f"the larger error is {n['two']['one'][0]:.0f} ppm",
             f"to about {n['cq'][0]:.2f} ppm, and never leaves more than {up(late[0])} ppm"]
    readme = [f'{w[50]} of the {len(cs)} cores are within ±50 ppm', f'Sharp X68000 ({x68k:+.0f} ppm', f'Irem M72 ({m72:+.0f} ppm', f'to within {up(late[0])} ppm, usually far closer',
              f'({big[0]:,.0f} ppm with one PLL, {up(late[0])} ppm with two in a row)']
    return [(PAGE, p) for p in page] + [(GUIDE, p) for p in guide] + [(README, p) for p in readme]

def main():
    if sys.argv[1:2] == ['fit']:
        print(fit(sys.argv[2:]))
        return 0
    n, t = compute()
    bad, text = [], {f: f.read_text() for f in (PAGE, GUIDE)}
    for name, lines in t.items():
        mark = re.compile(rf'(<!-- {name} -->\n)(?:\|[^\n]*\n)*(<!-- end -->)')
        if not any(mark.search(x) for x in text.values()):
            bad.append(f'no place for table "{name}"')
        text = {f: mark.sub(lambda m: m[1] + '\n'.join(lines) + '\n' + m[2], x) for f, x in text.items()}
    for args, out in n['fits'].items():
        mark = re.compile(rf'(<!-- fit {re.escape(args)} -->\n```text\n).*?(```\n<!-- end -->)', re.S)
        text[GUIDE] = mark.sub(lambda m: f'{m[1]}$ python3 img/clock_math.py fit {args}\n{out}\n{m[2]}', text[GUIDE])
    for f, x in text.items():
        if '--check' not in sys.argv:
            f.write_text(x)
        elif x != f.read_text():
            bad.append(f'a table in {f.name} differs')
    flat = {f: ' '.join(f.read_text().split()) for f in (PAGE, GUIDE, README)}
    bad += [f'not in {f.name}: {words}' for f, words in phrases(n) if words not in flat[f]]
    for ok, what in ((n['gap_ok'], 'proposition 1 against every gap'), (n['bound_ok'], 'proposition 2 against every gap'), (n['exact_ok'], 'proposition 3 against the list of clocks'),
                     (n['cbound_ok'], 'propositions 5 and 6 against the cascade'), (n['prop7_ok'], 'proposition 7 on random clocks'), (n['enable_ok'], 'proposition 8, pulse by pulse'),
                     (n['brute'] < 1e-6, 'sorted list against brute force'), (n['casc2'] < 1e-6, 'cascade, two ways'), (n['ticks2'] < 1e-6, 'multiples, two ways')):
        bad += [] if ok else ['FAILED: ' + what]
    print('\n'.join(bad) if bad else 'ok')
    return bool(bad)

if __name__ == '__main__':
    sys.exit(main())

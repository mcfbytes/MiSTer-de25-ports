#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Every number of ../clock-math.md: which clocks an integer PLL of the DE25-Nano reaches from 50 MHz, and how close.

  clock_math.py            work the tables out again and write them into clock-math.md (about half a minute)
  clock_math.py --check    work them out and compare; also looks for the numbers in the running text and in README.md

Frequencies are ratios to the board's 50 MHz inside, MHz outside. Errors are relative to the wanted frequency, in ppm.
clock_math_pictures.py draws the pictures from the functions here."""
import math, multiprocessing, pathlib, random, re, sys
from bisect import bisect_left
from fractions import Fraction as Fr

HERE = pathlib.Path(__file__).resolve().parent
PAGE, README = HERE.parent / 'clock-math.md', HERE.parent / 'README.md'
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

def _cascade(x): return cascade(*x)

def compute():
    n, t = {}, {}                                   # n: numbers, t: tables
    pool = multiprocessing.Pool(min(10, multiprocessing.cpu_count()))
    steps = [LO * (HI / LO) ** (i / 240) for i in range(241)]
    cg = pool.map_async(cascade_gaps, list(zip(steps, steps[1:])), 1)
    rnd = random.Random(20261231)
    wish = n['wish'] = [rnd.uniform(LO, HI) for _ in range(20000)]
    casc = pool.map_async(_cascade, [(f,) for f in wish], 50)
    casc123 = pool.map_async(_cascade, [(2 * f, C_MAX // 6) for f in wish[:4000]], 50)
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
    t['simple'] = ['| beside 50 MHz x | MHz | derived: at least | enumerated: below | enumerated: above | largest error there |', '|---|---|---|---|---|---|']
    for r in (Fr(1), Fr(2), Fr(3, 2), Fr(4, 3), Fr(5, 4), Fr(6, 5), Fr(8, 7), Fr(12, 11), Fr(23, 21), Fr(173, 176)):
        i = G.index(r)
        lo, hi = (float(1 - G[i - 1] / r) * 1e6, float(G[i + 1] / r - 1) * 1e6)
        t['simple'].append(f'| {r} | {float(r) * REF:.4g} | {1e6 / M_MAX / r.denominator:,.0f} | {lo:,.0f} | {hi:,.0f} | {max(float((r - G[i - 1]) / (r + G[i - 1])), float((G[i + 1] - r) / (G[i + 1] + r))) * 1e6:,.0f} |')
    t['bands'] = ['| wanted clock, MHz | median | 99 % | largest | derived limit |', '|---|---|---|---|---|']
    n['bandmed'] = []
    for a, b in ((10, 20), (20, 40), (40, 60), (60, 80), (80, 100), (100, 120)):
        h = grid(a, b)
        hf = [float(x) for x in h]
        n['bandmed'].append(quantile(.5, hf) / ((a + b) / 2))
        t['bands'].append(f'| {a} to {b} | {num(quantile(.5, hf))} | {num(quantile(.99, hf))} | {gaps(h)[0][0]:,.0f} | {bound(b):,.0f} |')
    n['bound'] = bound(HI)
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
    n['xs'] = [part(one, e) for e in LEVELS]
    n['xrest'] = sorted(x for x in one if x >= .1)
    h = [float(x) for x in grid(20, HI)]
    n['xmodel'] = [quantile(.5, h, True), quantile(.5, h)]
    head = '| share of clocks within | ' + ' | '.join(f'{e} ppm' for e in LEVELS) + ' | largest |'
    t['future'] = [head, '|---' * (len(LEVELS) + 2) + '|',
                   '| (a) random clock, 10 to 120 MHz, one PLL | ' + ' | '.join(map(pct, s[False])) + f' | {top:,.0f} ppm |',
                   f'| (b) {len(cl)} clocks from real crystals, one PLL | ' + ' | '.join(map(pct, n['xs'])) + f' | {max(one):,.0f} ppm |',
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
        t['tolerance'].append(f'| ±{e} ppm | {n["within"][e]} of {len(cs)} ({pct(n["within"][e] / len(cs))}) | ' + (f'{len(out)} cores, all in the table of section 7' if e == 1 else ', '.join(out) or 'none') + ' |')
    n['apart'] = {d: (1 - d / 100) ** 2 for d in (33, 60, 71)}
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
            f'**{big[0]:,.0f} ppm, at {float(big[1] + big[2]) * 25:.2f} MHz**', f'which is ${1e6 / 320 ** 2:.1f}/q$ ppm', f'about {1e6 / 320 ** 2 / 2:.1f} ppm or more',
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
    readme = [f'{w[50]} of the {len(cs)} cores are within ±50 ppm', f'Sharp X68000 ({x68k:+.0f} ppm', f'Irem M72 ({m72:+.0f} ppm', f'to within {up(late[0])} ppm, usually far closer',
              f'({big[0]:,.0f} ppm with one PLL, {up(late[0])} ppm with two in a row)']
    return [(PAGE, p) for p in page] + [(README, p) for p in readme]

def main():
    n, t = compute()
    page, bad = PAGE.read_text(), []
    for name, lines in t.items():
        mark = re.compile(rf'(<!-- {name} -->\n)(?:\|[^\n]*\n)*(<!-- end -->)')
        if not mark.search(page):
            bad.append(f'no place for table "{name}"')
        page = mark.sub(lambda m: m[1] + '\n'.join(lines) + '\n' + m[2], page)
    if '--check' not in sys.argv:
        PAGE.write_text(page)
    elif page != PAGE.read_text():
        bad.append('a table in clock-math.md differs')
    flat = {f: ' '.join(f.read_text().split()) for f in (PAGE, README)}
    bad += [f'not in {f.name}: {words}' for f, words in phrases(n) if words not in flat[f]]
    for ok, what in ((n['gap_ok'], 'proposition 1 against every gap'), (n['bound_ok'], 'proposition 2 against every gap'),
                     (n['brute'] < 1e-6, 'sorted list against brute force'), (n['casc2'] < 1e-6, 'cascade, two ways')):
        bad += [] if ok else ['FAILED: ' + what]
    print('\n'.join(bad) if bad else 'ok')
    return bool(bad)

if __name__ == '__main__':
    sys.exit(main())

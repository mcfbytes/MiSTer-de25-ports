#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draws the pictures of ../clock-math.md, light and dark, from clock_math.py: ranges, errors, largest, three, closeups.
Run it after a change; --check only says whether they are up to date. About twenty seconds."""
import math, multiprocessing, random, sys
from fractions import Fraction as Fr
from xml.sax.saxutils import escape
import clock_math as cm

#          ground     ink        soft       axis       blue       orange     aqua       band
THEMES = {'light': ('#ffffff', '#191919', '#666666', '#c2c2c2', '#257de0', '#f47230', '#00b894', '#efefef'),
          'dark': ('#191919', '#efefef', '#9c9c9c', '#474747', '#338ced', '#e76624', '#00a888', '#2a2a2a')}
FONT = '-apple-system, Segoe UI, Helvetica, Arial, sans-serif'

class Svg:
    def __init__(self, theme, height, title, head, sub):
        self.ground, self.ink, self.soft, self.axis, self.blue, self.orange, self.aqua, self.band = THEMES[theme]
        self.out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 820 {height}" width="820" height="{height}" role="img" aria-labelledby="t" '
                    f'font-family="{FONT}" font-size="12">', f'<title id="t">{escape(title)}</title>',
                    f'<rect width="820" height="{height}" rx="6" fill="{self.ground}"/>']
        self.text(20, 32, head, size=17, bold=True)
        for i, line in enumerate(sub):
            self.text(20, 54 + 17 * i, line, self.soft, 13)
    def text(self, x, y, s, fill=None, size=12, anchor='start', bold=False):
        self.out.append(f'<text x="{x:.1f}" y="{y:.1f}" fill="{fill or self.ink}" font-size="{size}"' + (f' text-anchor="{anchor}"' if anchor != 'start' else '')
                        + (' font-weight="600"' if bold else '') + f'>{escape(s)}</text>')
    def line(self, x1, y1, x2, y2, stroke=None, width=1, dash=''):
        self.out.append(f'<path d="M{x1:.1f} {y1:.1f}L{x2:.1f} {y2:.1f}" stroke="{stroke or self.axis}" stroke-width="{width}"' + (f' stroke-dasharray="{dash}"' if dash else '') + '/>')
    def path(self, pts, stroke, width=2, fill='none', extra=''):
        self.out.append('<path d="M' + 'L'.join(f'{x:.1f} {y:.1f}' for x, y in pts) + f'" stroke="{stroke}" stroke-width="{width}" fill="{fill}" stroke-linejoin="round"{extra}/>')
    def rect(self, x, y, w, h, fill, r=0, stroke='', extra=''):
        self.out.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" fill="{fill}"' + (f' rx="{r}"' if r else '') + (f' stroke="{stroke}" stroke-width="1.5"' if stroke else '') + extra + '/>')
    def dot(self, x, y, fill, r=4.5, stroke=''):
        self.out.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r}" fill="{fill}" stroke="{stroke or self.ground}" stroke-width="{1.5 if stroke else 2}"/>')
    def arrow(self, x, y, way, stroke):
        self.path([(x, y), (x + way * 16, y)], stroke)
        self.path([(x + way * 10, y - 5), (x + way * 16, y), (x + way * 10, y + 5)], stroke)
    def done(self):
        return '\n'.join(self.out + ['</svg>', ''])

def ranges(theme, d):
    """One ppm axis: what a maker allows, what others reported, what we measured, what the PLLs add."""
    s = Svg(theme, 540, 'Clock variation of quartz crystals, original machines and both boards, beside the offsets of the DE25-Nano cores: '
            '208 of 210 cores within 50 ppm, X68000 +71 and Irem M72 +60', 'How far clocks are off, and what the DE25-Nano adds',
            ['Parts per million (ppm) from the nominal frequency; 50 ppm is 0.18 seconds in an hour.',
             'A bar is the range that a data sheet allows; it does not say how often a value occurs. Arrows: off the scale.'])
    X = lambda p: 545 + p * 2
    top, y = 96, 0
    s.rect(X(-50), top, X(50) - X(-50), 398, s.band)
    for p in (-100, -50, 0, 50, 100):
        s.line(X(p), top, X(p), 494)
        s.text(X(p), 512, f'{p:+d}' if p else '0', s.soft, anchor='middle')
    s.text(X(0), 530, 'ppm; the grey band is ±50 ppm, a new standard crystal', s.soft, anchor='middle')
    def head(y, words): s.text(20, y, words, bold=True, size=13)
    def label(y, words, note=''):
        s.text(32, y + 4, words)
        if note: s.text(32, y + 18, note, s.soft, 11)
    def bar(y, p, words, note='', hollow=False):
        label(y, words, note)
        s.rect(X(-p), y - 5, 2 * p * 2, 10, 'none' if hollow else s.blue, 4 if p > 3 else 0, s.blue if hollow else '')
        s.text(X(p) + 6, y + 4, f'±{p}', s.soft, 11)
    head(108, 'Allowed by a maker (data sheets)')
    bar(128, 50, 'New standard crystal, at 25 °C')
    bar(150, 50, 'Temperature, 0 to 70 °C, on top')
    bar(172, 5, 'First year of ageing, on top')
    bar(194, 105, 'All three at their limit, added', hollow=True)
    bar(216, 50, 'Clock of TI\'s video chip, 1982', 'TI-99/4A, MSX, SG-1000 and others')
    head(262, 'Reported by others')
    label(282, 'NES, listed by NESdev, no method given')
    s.rect(X(-2), 277, 8, 10, s.ground, 0, s.ink); s.text(X(2) + 8, 286, '±2', s.soft, 11)
    label(304, 'PAL PSone, one crystal for all clocks'); s.arrow(X(-104), 304, -1, s.ink); s.text(X(-100) + 6, 308, '-357', s.soft, 11)
    label(326, 'Super Nintendo sound, no quartz'); s.arrow(X(104), 326, 1, s.ink); s.text(X(100) - 6, 330, 'up to +5,700', s.soft, 11, 'end')
    head(358, 'Measured by us, one board each')
    label(378, 'DE10-Nano'); s.dot(X(-17.7), 378, s.aqua, 5); s.text(X(-17.7) - 9, 382, '-17.7', s.soft, 11, 'end')
    label(400, 'DE25-Nano'); s.dot(X(-4.7), 400, s.aqua, 5); s.text(X(-4.7) - 9, 404, '-4.7', s.soft, 11, 'end')
    head(432, 'Calculated: the 210 cores\' PLL settings')
    label(460, 'DE25-Nano against DE10-Nano', 'every board of a kind has the same offset')
    seen = {}
    for name, _, p in d['cores']:
        seen.setdefault(round(p), []).append(name)
    lo, hi = min(p for _, _, p in d['cores']), max(p for _, _, p in d['cores'])
    s.line(X(lo), 460, X(hi), 460, s.orange, 2)
    for p in sorted(seen): s.dot(X(p), 460, s.orange, 5)
    s.text(X(0), 444, f'{sum(abs(p) < 1 for _, _, p in d["cores"])} within ±1', size=11, anchor='middle')
    s.text(X(lo), 480, 'N64 PAL', size=11, anchor='middle')
    s.text(X(25), 480, 'NES, GBA, Saturn', size=11, anchor='middle')
    s.text(X(60) - 4, 446, 'M72', size=11, anchor='middle'); s.text(X(71.2), 480, 'X68000', size=11, anchor='middle')
    return s.done()

def errors(theme, d):
    """Cumulative: which share of clocks is at most this far off."""
    s = Svg(theme, 420, 'Share of clocks within an error in ppm, for one integer PLL, for three clocks 1 : 2 : 3, for two PLLs in a row, and for the 210 released cores',
            'One PLL often misses by tens of ppm, two in a row almost never by 1',
            ['Share of wanted clocks, 10 to 120 MHz, that an integer PLL meets within the error below. Calculated.'])
    x0, x1, y0, y1, a, b = 70, 790, 366, 84, -3, math.log10(2000)
    X = lambda e: x0 + (math.log10(e) - a) / (b - a) * (x1 - x0)
    Y = lambda p: y0 - p * (y0 - y1)
    for p in (0, .25, .5, .75, 1):
        s.line(x0, Y(p), x1, Y(p)); s.text(x0 - 8, Y(p) + 4, f'{100 * p:.0f} %', s.soft, anchor='end')
    for e, w in ((.001, '0.001'), (.01, '0.01'), (.1, '0.1'), (1, '1'), (10, '10'), (100, '100'), (1000, '1,000')):
        s.line(X(e), y0, X(e), y0 + 5); s.text(X(e), y0 + 20, w, s.soft, anchor='middle')
    s.text((x0 + x1) / 2, y0 + 40, 'error in ppm, each step ten times the last', s.soft, anchor='middle')
    es = [10 ** (a + (b - a) * i / 180) for i in range(181)]
    s.path([(X(e), Y(p)) for e, p in zip(es, d['one'])], s.blue)
    s.path([(X(e), Y(p)) for e, p in zip(es, d['one123'])], s.orange)
    c = sorted(map(abs, d['casc']))
    s.path([(X(max(c[i], .001)), Y(i / len(c))) for i in range(0, len(c), len(c) // 200) if c[i] >= .001] + [(X(c[-1]), Y(1)), (x1, Y(1))], s.aqua)
    real, pts, share = sorted(abs(p) for _, _, p in d['cores']), [], 0
    for i, p in enumerate(real):
        if p > .001:
            pts += [(X(p), Y(i / 210)), (X(p), Y((i + 1) / 210))]
    s.path([(x0, Y(sum(p <= .001 for p in real) / 210))] + pts, s.ink)
    s.text(X(.0013), Y(.8) - 8, 'the 210 released cores', bold=True)
    s.text(X(.016), Y(.41), 'two PLLs in a row', bold=True); s.text(X(.016), Y(.41) + 15, 'half within 0.01 ppm, worst 5.2', s.soft, 11)
    s.text(X(26), Y(.65), 'one PLL', bold=True, anchor='end'); s.text(X(26), Y(.65) + 15, 'half within 27 ppm, worst 1,610', s.soft, 11, 'end')
    s.text(X(52), Y(.41), 'one PLL, clocks 1 : 2 : 3', bold=True); s.text(X(52), Y(.41) + 15, 'half within 56 ppm', s.soft, 11)
    return s.done()

def largest(theme, d):
    """The largest error in each quarter of a MHz, the derived limit, and the clocks of real crystals."""
    s = Svg(theme, 440, 'Largest error of one integer PLL against the wanted clock from 10 to 120 MHz, with spikes beside 25, 33.3, 50, 66.7, 75 and 100 MHz',
            'The large errors sit beside simple fractions of 50 MHz',
            ['Error of the nearest clock that one PLL reaches. Dots: multiples of real crystals, 20 to 120 MHz, that miss by 1 ppm or more. Calculated.'])
    x0, x1, y0, y1 = 70, 790, 386, 84
    X = lambda f: x0 + (f - 10) / 110 * (x1 - x0)
    Y = lambda e: y0 - math.log10(max(e, 1)) / math.log10(4000) * (y0 - y1)
    for e in (1, 10, 100, 1000):
        s.line(x0, Y(e), x1, Y(e)); s.text(x0 - 8, Y(e) + 4, f'{e:,}', s.soft, anchor='end')
    s.text(x0 - 8, Y(3000), 'ppm', s.soft, anchor='end')
    for f in range(20, 121, 20):
        s.line(X(f), y0, X(f), y0 + 5); s.text(X(f), y0 + 20, str(f), s.soft, anchor='middle')
    s.text((x0 + x1) / 2, y0 + 40, 'wanted clock, MHz', s.soft, anchor='middle')
    for f, e in zip(d['clocks'], d['clock_err']):
        if abs(e) >= 1: s.out.append(f'<circle cx="{X(f):.0f}" cy="{Y(abs(e)):.0f}" r="2" fill="{s.orange}" fill-opacity=".45"/>')
    s.path([p for i, e in enumerate(d['env']) for p in ((X(10 + i / 4), Y(e)), (X(10 + i / 4 + .25), Y(e)))], s.blue, 1.5)
    s.path([(X(f), Y(cm.bound(f))) for f in range(10, 121, 10)], s.ink, 1.5)
    s.text(X(11), Y(cm.bound(10)) - 7, 'derived limit: never above this line', bold=True)
    for f, w in ((25, '25'), (100 / 3, '33.3'), (50, '50'), (200 / 3, '66.7'), (75, '75'), (100, '100')):
        e = max(d['env'][round((f - 10) * 4) - 2:round((f - 10) * 4) + 2])
        if e < 700: s.text(X(f), Y(e) - 6, w, size=11, anchor='middle')
        else: s.text(X(f) - 9, Y(e) + 13, w, size=11, anchor='end')
    x, e = 50.113, 912.5
    s.dot(X(x), Y(e), s.orange, 4.5); s.text(X(x) + 9, Y(1150), 'Namco NA-1, 50.113 MHz', size=11)
    s.rect(X(82) - 6, Y(5.2) - 14, 146, 34, s.ground, 4, extra=' fill-opacity=".85"')
    s.text(X(82), Y(5.2), 'clocks of real crystals', bold=True); s.text(X(82), Y(5.2) + 15, 'one dot each', s.soft, 11)
    return s.done()

def closeups(theme, d):
    """Number lines: the clocks that one PLL reaches beside a wanted one."""
    s = Svg(theme, 408, 'Close-up of the clocks that one integer PLL reaches: a gap of 3,100 ppm on each side of 50 MHz, the nearest clock 60 ppm from the Irem M72 wish, '
            'and one 0.2 ppm from the X68000 wish', 'Three close-ups of the clocks that one PLL reaches',
            ['Each upright line is a reachable clock, with its ratio to 50 MHz. The dot is the wanted clock. Calculated.'])
    rows = [('Beside 50 MHz the grid has its largest holes', 50.0, 4200, 1000, [(50.113, 'Namco NA-1 wants 50.113 MHz: 913 ppm to the next line')], 1),
            ('Irem M72, 57 Hz option: 99.4505 MHz lies almost in the middle of a gap', float(cm.M72), 260, 100, [(float(cm.M72), 'wanted: 181/91 x 50 MHz')], 1),
            ('Sharp X68000, 15 and 24 kHz: 38.8636 MHz can be reached, but the port has no PLL left for it', 38.86363, 260, 100, [(38.86363, 'wanted')], 1)]
    for i, (head, mid, span, step, marks, _) in enumerate(rows):
        y = 144 + i * 112
        X = lambda f: 410 + (f / mid - 1) * 1e6 / span * 380
        s.text(20, y - 58, head, bold=True, size=13)
        s.line(30, y, 790, y)
        for f, w in marks:
            s.text(X(f) + (9 if i else -9), y - 32, w, size=11, anchor='start' if i else 'end'); s.line(X(f), y - 36, X(f), y, s.orange, 1.5)
        for p in range(-span // step * step + step, span, step):
            if abs(p) <= span: s.line(X(mid * (1 + p / 1e6)), y, X(mid * (1 + p / 1e6)), y + 4); s.text(X(mid * (1 + p / 1e6)), y + 30, f'{p:+,d}' if p else '0 ppm', s.soft, 11, 'middle')
        last = -99
        for r in cm.grid(mid * (1 - span / 1e6), mid * (1 + span / 1e6)):
            x = X(float(r) * 50)
            s.line(x, y - 16, x, y, s.blue, 2)
            near = abs(float(r) * 50 / mid - 1) * 1e6 < (4000 if i == 0 else 260)
            if near and x - last > 44 and (i or r in (Fr(1), Fr(319, 320), Fr(316, 315))):
                s.text(x, y + 15, str(r), size=11, anchor='middle'); last = x
        for f, w in marks: s.dot(X(f), y - 36, s.orange, 5)
        if i == 2:
            x = X(38.866397)
            s.rect(x - 4, y - 12, 8, 8, s.ground, 0, s.orange); s.line(x, y - 14, x, y - 30, s.soft); s.text(x + 5, y - 26, 'the port: +71', size=11)
    return s.done()

def three(theme, d):
    """The wanted clock against the error, for one PLL, one PLL with a free multiple, and two PLLs in a row: largest and median in each MHz."""
    s = Svg(theme, 648, 'Error against the wanted clock from 10 to 120 MHz in steps of 1 MHz, largest and median, for one integer PLL, for one PLL whose clock is a free '
            'multiple of a quarter of the wanted clock, and for two PLLs in a row', 'A free multiple helps a little, a second PLL helps a lot',
            ['Error of the nearest clock in each step of 1 MHz of the wanted clock. Calculated; the median of two PLLs in a row is sampled.'])
    x0, x1 = 70, 790
    X = lambda f: x0 + (f - 10) / 110 * (x1 - x0)
    names = (('one PLL', s.blue), (f'one PLL, free multiple of 1/{cm.LINE2[0]} of the wanted clock ({cm.LINE2[1]} or more pulses for a tick)', s.orange), ('two PLLs in a row', s.aqua))
    x = 20
    for name, colour in names:
        s.line(x, 82, x + 18, 82, colour, 2); s.text(x + 24, 86, name); x += 24 + 6.1 * len(name) + 22
    def panel(y1, y0, lo, hi, ticks, head, rows):
        Y = lambda e: y0 - (math.log10(min(max(e, lo), hi)) - math.log10(lo)) / (math.log10(hi) - math.log10(lo)) * (y0 - y1)
        s.text(20, y1 - 14, head, bold=True, size=13)
        for e, w in ticks:
            s.line(x0, Y(e), x1, Y(e)); s.text(x0 - 8, Y(e) + 4, w, s.soft, anchor='end')
        for f in range(20, 121, 20):
            s.line(X(f), y0, X(f), y0 + 5); s.text(X(f), y0 + 20, str(f), s.soft, anchor='middle')
        for vals, colour in rows:
            s.path([q for i, e in enumerate(vals) for q in ((X(10 + i), Y(e)), (X(11 + i), Y(e)))], colour, 2 if colour != s.blue else 1.5)
        return Y
    Y = panel(128, 318, 1, 4000, ((1, '1'), (10, '10'), (100, '100'), (1000, '1,000')), 'The largest error in each step, ppm',
              ((d['top3'], s.aqua), (d['top2'], s.orange), (d['top1'], s.blue)))
    s.text(X(11), Y(24), 'two PLLs in a row: below 1 ppm in every step but those drawn, and 5.2 ppm at most', size=11)
    s.text(X(52), Y(2350), '50', s.soft, 11); s.text(X(101.5), Y(2350), '100', s.soft, 11)
    Y = panel(392, 582, .001, 300, ((.001, '0.001'), (.01, '0.01'), (.1, '0.1'), (1, '1'), (10, '10'), (100, '100')), 'The median error in each step, ppm',
              ((d['med3'], s.aqua), (d['med2'], s.orange), (d['med1'], s.blue)))
    s.text((x0 + x1) / 2, 622, 'wanted clock, MHz', s.soft, anchor='middle')
    return s.done()

def steps(g, n=110):
    """For sorted clocks (ratios to 50 MHz): the largest and the median error of a wanted clock in each step of 1 MHz from 10 MHz up."""
    top, parts = [0.0] * n, [[] for _ in range(n)]
    for a, b in zip(g, g[1:]):
        lo, hi = a * cm.REF, b * cm.REF
        for i in range(max(0, int(lo - 10)), min(n - 1, int(hi - 10 - 1e-12)) + 1):
            p, q = max(lo, 10 + i), min(hi, 11 + i)
            if q > p:
                f = min(max((lo + hi) / 2, p), q)
                top[i] = max(top[i], min(f - lo, hi - f) / f * 1e6)
                parts[i].append((lo, hi, p, q))
    med = []
    for ps in parts:
        a, b = 0.0, 0.05
        for _ in range(30):
            e = (a + b) / 2
            got = sum(q - p if lo / (1 - e) >= hi / (1 + e) else max(0.0, min(q, lo / (1 - e)) - p) + max(0.0, q - max(p, hi / (1 + e))) for lo, hi, p, q in ps)
            a, b = (e, b) if got < .5 else (a, e)
        med.append(b * 1e6)
    return top, med

def data():
    d = {'cores': list(cm.cores())}
    es = [10 ** (-3 + (math.log10(2000) + 3) * i / 180) / 1e6 for i in range(181)]
    G = cm.grid()
    g, h = [float(x) for x in G], [float(x) for x in cm.grid(20, 240, cm.C_MAX // 6)]
    d['one'], d['one123'] = [cm.share(e, g) for e in es], [cm.share(e, h) for e in es]
    d['env'] = [0.0] * 440
    for a, b in zip(g, g[1:]):
        lo, hi, mid = a * 50, b * 50, (a + b) * 25
        for i in range(int((lo - 10) * 4 + 1e-9), min(439, int((hi - 10) * 4 - 1e-9)) + 1):
            f = min(max(mid, 10 + i / 4), 10.25 + i / 4)
            d['env'][i] = max(d['env'][i], min(f - lo, hi - f) / f * 1e6)
    d['clocks'] = cm.crystal_clocks()
    rnd = random.Random(20261231)
    with multiprocessing.Pool(min(10, multiprocessing.cpu_count())) as pool:
        d['wish'] = [rnd.uniform(cm.LO, cm.HI) for _ in range(20000)]
        d['casc'] = [x[0] for x in pool.map(cm._cascade, [(f,) for f in d['wish']], 50)]
        stp = [cm.LO * (cm.HI / cm.LO) ** (i / 240) for i in range(241)]
        cg = [x for part in pool.map(cm.cascade_gaps, list(zip(stp, stp[1:])), 1) for x in part]
    d['clock_err'] = [cm.nearest(f)[0] for f in d['clocks']]
    (d['top1'], d['med1']), (d['top2'], d['med2']) = steps(g), steps(cm.ticks(*cm.LINE2, g))
    d['top3'], byf = [1.0] * 110, [[] for _ in range(110)]
    for e, a, b in cg:
        i = min(109, int((a + b) / 2 - 10)); d['top3'][i] = max(d['top3'][i], e)
    for f, e in zip(d['wish'], d['casc']): byf[int(f - 10)].append(abs(e))
    d['med3'] = [sorted(v)[len(v) // 2] for v in byf]
    return d

def main():
    d, stale = data(), []
    for name, draw in (('ranges', ranges), ('errors', errors), ('largest', largest), ('three', three), ('closeups', closeups)):
        for t in THEMES:
            path, svg = cm.HERE / f'clock-math-{name}-{t}.svg', draw(t, d)
            if '--check' not in sys.argv: path.write_text(svg)
            elif not path.exists() or path.read_text() != svg: stale.append(path.name)
    print('out of date: ' + ', '.join(stale) if stale else 'ok')
    return bool(stale)

if __name__ == '__main__':
    sys.exit(main())

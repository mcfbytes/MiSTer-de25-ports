#!/usr/bin/env python3
"""Draws clocks-light.svg and clocks-dark.svg from ../de25-clocks.md: how many cores differ how much from the DE10-Nano.
Run it after a change of the table; --check only says whether the pictures are up to date."""
import pathlib, sys
from xml.sax.saxutils import escape

HERE = pathlib.Path(__file__).resolve().parent
SHORT = {'Magnavox Odyssey 2 / Videopac': 'Odyssey 2', 'Commodore 16 and Plus/4': 'C16', 'Commodore 128': 'C128', 'Commodore 64': 'C64',
         'Commodore VIC-20': 'VIC-20', 'TRS-80 Model I': 'TRS-80', 'ColecoVision, SG-1000': 'ColecoVision', 'NES / Famicom': 'NES',
         'Acorn Archimedes': 'Archimedes', 'Sega Saturn, with an SDRAM module on JP2': 'Saturn (dual SDRAM)', 'Sega Saturn': 'Saturn',
         'Game Boy Advance': 'GBA', 'Nintendo 64': 'N64', 'Sharp X68000': 'X68000', 'Sharp MZ': 'Sharp MZ'}
# name, what it is in an hour at 60 Hz, upper limit in ppm (not included), name the cores?
BUCKETS = [('Same clock', 'no difference', 0, False), ('Under 1 ppm', 'under 0.2 frames an hour', 1, False),
           ('1 to 10 ppm', '0.2 to 2 frames an hour', 10, True), ('10 to 20 ppm', '2 to 4 frames an hour', 20, True),
           ('20 to 40 ppm', '4 to 9 frames an hour', 40, True), ('Over 40 ppm', 'over 9 frames an hour', 1e9, True)]
THEMES = {'light': ('#ffffff', '#191919', '#666666', '#c2c2c2', '#257de0'), 'dark': ('#191919', '#efefef', '#9c9c9c', '#474747', '#338ced')}

def cores():
    for line in (HERE.parent / 'de25-clocks.md').read_text().splitlines():
        cell = [c.strip() for c in line.strip('| ').split('|')]
        if len(cell) > 6 and cell[4][:1] in '+-0' and cell[4].strip('-'):
            yield cell[0], abs(float(cell[4]))

def draw(theme, groups):
    ground, ink, soft, axis, blue = THEMES[theme]
    total, x0, full, top, step = sum(map(len, groups)), 200, 540, 84, 46
    height = top + step * len(groups) + 14
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 820 {height}" width="820" height="{height}" role="img" aria-labelledby="t" '
           'font-family="-apple-system, Segoe UI, Helvetica, Arial, sans-serif" font-size="13">',
           f'<title id="t">Clock difference from the DE10-Nano: ' + ', '.join(f'{b[0]}: {len(g)}' for b, g in zip(BUCKETS, groups)) + '</title>',
           f'<rect width="820" height="{height}" rx="6" fill="{ground}"/>',
           f'<text x="20" y="32" fill="{ink}" font-size="17" font-weight="600">{len(groups[0])} of {total} cores run at exactly the DE10-Nano\'s clock</text>',
           f'<text x="20" y="54" fill="{soft}">Cores by difference in clock, faster or slower; a core with several modes counts with its largest. Calculated.</text>']
    for i, ((name, hour, _, show), group) in enumerate(zip(BUCKETS, groups)):
        y, wide = top + i * step, full * len(group) / max(map(len, groups))
        r = min(4, wide)
        out += [f'<text x="{x0 - 12}" y="{y + 13}" fill="{ink}" text-anchor="end">{name}</text>',
                f'<text x="{x0 - 12}" y="{y + 29}" fill="{soft}" font-size="11" text-anchor="end">{hour}</text>']
        if group:
            out.append(f'<path d="M{x0} {y + 4}h{wide - r:.1f}q{r} 0 {r} {r}v{24 - 2 * r}q0 {r} -{r} {r}h-{wide - r:.1f}z" fill="{blue}"/>')
        out.append(f'<text x="{x0 + wide + 8:.1f}" y="{y + 21}" fill="{ink}" font-weight="600">{len(group)}</text>')
        if show:
            out.append(f'<text x="{x0 + wide + 32:.1f}" y="{y + 20}" fill="{soft}" font-size="12">{escape(", ".join(SHORT.get(n, n) for n in group))}</text>')
    out += [f'<path d="M{x0 - .5} {top - 4}V{height - 14}" stroke="{axis}"/>', '</svg>', '']
    return '\n'.join(out)

groups = [[] for _ in BUCKETS]
for core, ppm in sorted(cores(), key=lambda c: c[1]):
    groups[next(i for i, b in enumerate(BUCKETS) if ppm < b[2] or ppm == b[2] == 0)].append(core)
stale = [t for t in THEMES if '--check' in sys.argv and (HERE / f'clocks-{t}.svg').read_text() != draw(t, groups)]
if '--check' not in sys.argv:
    for t in THEMES:
        (HERE / f'clocks-{t}.svg').write_text(draw(t, groups))
print([len(g) for g in groups], 'out of date: ' + ', '.join(stale) if stale else 'ok')
sys.exit(bool(stale))

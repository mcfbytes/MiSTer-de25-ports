#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Cuts the core's own text out for the Archimedes benches, so that they cannot drift from it, and takes upstream's text
# from git as the reference. Exits non-zero if a cut finds nothing. usage: tb/de25/archie_text.py OUTDIR  ->
#   sdram.v           rtl/sdram.v with MISTER_DE25             sdram_eq.v   the same with upstream's tRFC and no early refresh
#   sdram_up.v        upstream's sdram.v as sdram_up           loader.vh    Archie.sv's loader, bus muxes and wait (4 KB cleared)
#   translator_up.v   upstream's memc_translator.v             cmos.hex     rtl/cmos.mif's 256 bytes in order
import os, re, subprocess, sys
BASE, OUT = 'f12623a', sys.argv[1]
# ARCHIE_BASEDIR: a directory with upstream's files, for a machine without the history
def base(f):
    if os.environ.get('ARCHIE_BASEDIR'): return open(os.environ['ARCHIE_BASEDIR'] + '/' + f, newline='', encoding='latin1').read().replace('\r', '')
    return subprocess.run(['git', 'show', '%s:%s' % (BASE, f)], stdout=subprocess.PIPE, check=True).stdout.decode('latin1').replace('\r', '')
def new(f): return open(f, newline='', encoding='latin1').read().replace('\r', '')
def sub(s, a, b, n=1):
    s, k = re.subn(a, lambda m: b, s)
    if k != n: sys.exit('archie_text.py: %d matches for %s, %d expected' % (k, a, n))
    return s
def write(f, s): open(OUT + '/' + f, 'w', encoding='latin1').write(s)
def de25(s):
    out, st = [], []
    for l in s.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b\s*(\w*)', l)
        if m:
            k = m.group(1)
            if k[:2] == 'if': st.append((k == 'ifdef') == (m.group(2) == 'MISTER_DE25'))
            elif k == 'else': st[-1] = not st[-1]
            else: st.pop()
        elif all(st): out.append(l)
    return '\n'.join(out)
s = de25(new('rtl/sdram.v'))
write('sdram.v', s)
s = sub(s, r'module sdram\b', 'module sdram_eq')
s = sub(s, r"RFC_DELAY      = 4'd10", "RFC_DELAY      = 4'd7")
write('sdram_eq.v', sub(s, r"EARLY_REFRESH = 10'd480", "EARLY_REFRESH = 10'd1023"))
u = sub(base('rtl/sdram.v'), r'module sdram\b', 'module sdram_up')
u = sub(u, r'inout  reg\[15:0\] sd_dq,', 'inout     [15:0] sd_dq,')
u = sub(u, r'\bsd_dq(?=\s*<=)', 'sd_dq_r', 3)
write('sdram_up.v', sub(u, r'reg  \[9:0\] sd_refresh = ', 'reg [15:0] sd_dq_r;\nassign sd_dq = sd_dq_r;\nreg  [9:0] sd_refresh = '))
a = de25(new('Archie.sv'))
i, j = a.index('assign riscos_dl = '), a.index('//////////////////  RTC/CMOS')
l = sub(a[i:j], r'reg \[21:2\] erase_addr;', 'reg [11:2] erase_addr = 0;')
w = re.findall(r'\.ioctl_wait\((.*)\),', a)
if len(w) != 1: sys.exit('archie_text.py: %d ioctl_wait connections' % len(w))
write('loader.vh', l + '\nassign lane_wait = %s;\n' % w[0])
write('translator_up.v', sub(base('rtl/memc_translator.v'), r'module memc_translator\b', 'module memc_translator_up'))
mif = [0] * 256
for a, d in re.findall(r'(?m)^\s*([0-9A-F]+)\s*:\s*([0-9A-F ]+);', base('rtl/cmos.mif')):
    for i, x in enumerate(d.split()): mif[int(a, 16) + i] = int(x, 16)
if not any(mif): sys.exit('archie_text.py: rtl/cmos.mif has no contents')
write('cmos.hex', '\n'.join('%02X' % x for x in mif) + '\n')
for f in ('rtl/amber/sram_line_en.v', 'rtl/amber/sram_byte_en.v'):   # what the models in archie_units_tb.sv stand for
    t = base(f)
    for x in ('outdata_reg_a = "CLOCK0"', 'read_during_write_mode_port_a = "NEW_DATA_NO_NBE_READ"', 'power_up_uninitialized = "FALSE"'):
        if x not in t: sys.exit('archie_text.py: %s has no %s' % (f, x))

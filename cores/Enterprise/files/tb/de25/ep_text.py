#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's own text cut out for the benches, so that they cannot drift from it. Written to OUTDIR:
#   glue.svh       Enterprise.sv under MISTER_DE25: the reset with its refresh gate, and the start-up copy with the SDRAM's muxes
#   ce.svh         ep.v's clock enables of the 32 MHz side
#   sdram_up.v     rtl/sdram.v as module sdram_up
#   audio_*.v, wd17xx_*.v   the DE25 text (module as named) and the DE10's (module *_up), each with the FPGA's power-up zeros
# usage: python3 -I tb/de25/ep_text.py OUTDIR
import re, sys


def branch(text, de25):          # what a build with or without MISTER_DE25 reads; other macros count as undefined
    out, live = [], []
    for l in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b\s*(\w*)', l)
        if not m:
            if all(live): out.append(l)
        elif m.group(1) in ('ifdef', 'ifndef'): live.append((de25 and m.group(2) == 'MISTER_DE25') == (m.group(1) == 'ifdef'))
        elif m.group(1) == 'else': live[-1] = not live[-1]
        else: live.pop()
    return '\n'.join(out)


def cut(text, a, b, where):      # from the line that starts with a up to, without, the line that starts with b
    i, j = text.find('\n' + a), 0
    if i >= 0: j = text.find('\n' + b, i + 1)
    if i < 0 or j < 0 or text.count('\n' + a) != 1: sys.exit('ep_text.py: %s: no single text from %r to %r' % (where, a, b))
    return text[i + 1:j + 1]


def zeros(text):                 # every module-scope register without a value starts at 0, as in the FPGA (X in a simulator)
    names, mems, depth, i = [], [], 0, text.index('endmodule')
    for l in re.sub(r'//[^\n]*', '', text[:i]).split('\n'):
        w = re.findall(r'\b(?:begin|end|case[xz]?|endcase|function|endfunction)\b', l)
        if depth == 0:
            m = re.match(r'\s*(?:output\s+)?(?:reg|integer)\b\s*(?:\[[^\]]*\]\s*)?([^;]*);?', l)
            if m and not re.match(r'\s*(?:always|assign)', l):
                for x in m.group(1).split(','):
                    x = x.strip()
                    q = re.match(r'(\w+)\s*\[(\d+):(\d+)\]$', x)
                    if q: mems.append((q.group(1), max(int(q.group(2)), int(q.group(3)))))
                    elif re.match(r'\w+$', x): names.append(x)
        depth += sum(1 if x in ('begin', 'case', 'casex', 'casez', 'function') else -1 for x in w)
    t = ''.join('%s = 0; ' % n for n in names) + ''.join('for (zz = 0; zz <= %d; zz = zz + 1) %s[zz] = 0; ' % (k, n) for n, k in mems)
    return text[:i] + 'integer zz;\ninitial begin ' + t + 'end\n' + text[i:]


out = sys.argv[1] + '/'
s = branch(open('Enterprise.sv').read(), True)
g = cut(s, 'reg[3:0] rsr = 4\'d0;', 'wire[1:0] speed', 'Enterprise.sv')
g += cut(s, 'wire[7:0] maxram', 'sdram sdram', 'Enterprise.sv')
open(out + 'glue.svh', 'w').write(g)
open(out + 'ce.svh', 'w').write(cut(branch(open('rtl/ep.v').read(), True), 'reg ne16M, pe16M;', 'assign cep1x', 'rtl/ep.v'))
u, n = re.subn(r'\bmodule sdram\b', 'module sdram_up', open('rtl/sdram.v').read())
if n != 1: sys.exit('ep_text.py: rtl/sdram.v has no single module sdram')
open(out + 'sdram_up.v', 'w').write(u)
for f in ('audio', 'wd17xx'):
    t = open('rtl/%s.v' % f).read()
    for de25, name in ((True, f), (False, f + '_up')):
        x, n = re.subn(r'\bmodule %s\b' % f, 'module ' + name, branch(t, de25))
        if not de25: x = x.replace('wd177x_dpram', 'wd177x_dpram_up')
        if f == 'audio' and not de25:   # its clock is a multiplexer's output: 1 ns to settle, or the simulator sees edges of no width
            x, k = re.subn(r'\bwire nClk =', 'wire #1 nClk =', x)
            if k != 1: sys.exit('ep_text.py: rtl/audio.v has no single wire nClk')
        if n != 1: sys.exit('ep_text.py: rtl/%s.v has no single module %s' % (f, f))
        open(out + '%s_%s.v' % (f, 'new' if de25 else 'up'), 'w').write(zeros(x))

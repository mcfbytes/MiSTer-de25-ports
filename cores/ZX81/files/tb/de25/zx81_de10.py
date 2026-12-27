# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's text of ZX81.sv and ym2149.sv in an order Verilator takes, for zx81_boot.sh: MISTER_DE25 resolved as off, and
# the module's one-line declarations moved to its top. Logic and values stay. usage: python3 -I tb/de25/zx81_de10.py OUT
import re
import sys

ALWAYS_COMB = ('cpu_din', 'io_dout', 'mem_out', 'ram_a', 'i,g,r,b')    # wires that upstream assigns in always_comb
DECL = re.compile(r'(wire|reg)\b((?:\s*\[[^\]]*\])?)\s*([^;]*);')


def off(text):
    # the lines left with MISTER_DE25 not defined; other conditions stay as they are
    out, stack = [], []
    for line in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif|elsif)\b\s*(\w*)', line)
        k = m.group(1) if m else ''
        if k in ('ifdef', 'ifndef'):
            ours = m.group(2) == 'MISTER_DE25'
            stack.append([ours, k == 'ifndef' or not ours])
            if ours:
                continue
        elif k == 'elsif' and stack[-1][0]:
            sys.exit('zx81_de10: FAIL `elsif of MISTER_DE25')
        elif k == 'else' and stack[-1][0]:
            stack[-1][1] = not stack[-1][1]
            continue
        elif k == 'endif' and stack.pop()[0]:
            continue
        if all(live for _, live in stack):
            out.append(line)
    return out


def hoist(name, comb):
    lines = off(open(name).read())
    end = lines.index(');') + 1                     # the end of the port list
    top, body, seen = [], [], []
    for line in lines[end:]:
        m = DECL.match(re.sub(r'\s*//.*', '', line))    # the module's own declarations start in column 1
        if not m:
            body.append(line)
            continue
        kind, dim, rest = m.groups()
        if rest in comb:
            kind = 'logic'
            seen.append(rest)
        eq = re.match(r"(\w+)\s*=(?!=)\s*(.*)$", rest)
        if kind == 'wire' and eq:
            top.append('wire%s %s;' % (dim, eq.group(1)))
            body.append('assign %s = %s;' % eq.groups())
        else:
            top.append('%s%s %s;' % (kind, dim, rest))
    if sorted(seen) != sorted(comb):
        sys.exit('zx81_de10: FAIL %s: %s, wanted %s' % (name, seen, comb))
    return '\n'.join(lines[:end] + top + body), len(top)


for name, comb, out in (('ZX81.sv', ALWAYS_COMB, 'de10.sv'), ('rtl/ym2149.sv', (), 'de10_ym2149.sv')):
    text, n = hoist(name, comb)
    open(sys.argv[1] + '/' + out, 'w').write(text)
    print('zx81_de10: %s, %d declarations at the top' % (out, n))

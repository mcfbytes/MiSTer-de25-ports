#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Names of GHDL 7's netlist as upstream's simulation (made for GHDL 5) and yosys expect them: `\lanes[0]_ram ` becomes
# lanes_n1_ram, other escaped names lose their dots and brackets. A driven signal with a start value is written as
# `always @* s = n;` beside `initial s = 0;`: Verilator never runs the first when n is a constant, and the machine then had no
# picture, upstream's text too. It becomes `assign s = n;`. usage: python3 -I tb/de25/sharpmz_nl.py NETLIST.v
import re
import sys

t = open(sys.argv[1]).read()


def plain(m):
    n = re.sub(r'lanes\[(\d)\]', lambda k: 'lanes_n%d' % (int(k[1]) + 1), m[1])
    n = re.sub(r'\W', '_', n)
    return n + ' '


new = re.sub(r'\\(\S+) ', plain, t)
old, made = set(re.findall(r'\\(\S+) ', t)), set()
for n in old:
    made.add(plain(re.match(r'(.*)', n)))
if len(made) != len(old):
    sys.exit('sharpmz_nl.py: two names became one')
new, n = re.subn(r'  always @\*\n    (\w+) = ([^;\n]+); // \(isignal\)\n  initial\n    \1 = [^;\n]+;\n', r'  assign \1 = \2;\n', new)
left = len(re.findall(r'\(isignal\)', new))
if n == 0 or left:
    sys.exit('sharpmz_nl.py: %d signals with a start value changed, %d not' % (n, left))


def wires(m):                     # an assigned name must be a wire, in its own module
    names = set(re.findall(r'^  assign (\w+) = ', m, re.M))
    return re.sub(r'(?m)^  reg ((?:signed )?(?:\[[^\]]*\] )?)(\w+)( ?);', lambda d: ('  wire ' if d[2] in names else '  reg ') + d[1] + d[2] + ';', m)


new = ''.join(wires(m) for m in re.split(r'(?m)^(?=module )', new))
print('sharpmz_nl.py: %d signals with a start value' % n)
open(sys.argv[1], 'w').write(new)

# SPDX-License-Identifier: GPL-3.0-or-later
"""The core's VHDL entity as a Verilog module around GHDL's netlist (X_nl), for mlc_top.sh and mlc_moves.sh.
VHDL has no case: each port is spelled as the instance spells it."""
import re, sys


def evaluate(text, de25):
    """the text with the MISTER_DE25 conditionals resolved; every other line, other directives too, stays as it is"""
    out, stack = [], []   # an entry per open conditional: None = not ours (kept), else [is this branch live]
    for n, line in enumerate(text.splitlines(keepends=True), 1):
        m = re.match(rb'\s*`(ifdef|ifndef|elsif|else|endif)\b[ \t]*(\w*)', line)
        ours = False
        if m:
            k, name = m.groups()
            if k in (b'ifdef', b'ifndef'):
                ours = name == b'MISTER_DE25'
                stack.append([de25 == (k == b'ifdef')] if ours else None)
            else:
                if not stack: sys.exit('line %d: unbalanced `%s' % (n, k.decode()))
                ours = stack[-1] is not None
                if ours and k == b'elsif': sys.exit('line %d: `elsif on MISTER_DE25 is not handled' % n)
                if ours and k == b'else': stack[-1][0] = not stack[-1][0]
                if k == b'endif': stack.pop()
        if not ours and all(s is None or s[0] for s in stack):
            out.append(line)
    if stack: sys.exit('unbalanced `ifdef')
    return b''.join(out)


def no_pragma(t):
    """a comment of upstream's that begins with the folder verilator/ is an unknown command to Verilator"""
    return re.sub(r'(//[ \t]+)(verilator/)', r'\1./\2', t)


# yosys-slang takes no non-blocking assignment in an initial block: rtl/dataController_top.sv's power-up value
NBA = ("resetDelay <= 20'hFFFFF;\n`endif\n\tend", "resetDelay = 20'hFFFFF;\n`endif\n\tend")


def boxes(empty=False):
    boxes = ''
    for ent, vhd, user in (('TG68KdotC_Kernel', 'rtl/tg68k/TG68KdotC_Kernel.vhd', 'rtl/tg68k/tg68k.v'),):
        v = re.sub(r'--[^\n]*', '', open(vhd, encoding='latin1').read())
        body = re.search(r'(?is)\bentity\s+%s\s+is(.*?)\bend\b' % ent, v).group(1)
        k = re.search(r'(?i)\bport\s*\(', body)
        u = open(user, encoding='latin1').read().replace('\r', '')
        u = u[re.search(r'(?m)^\s*%s\b' % ent, u).start():]
        u = u[:re.search(r'\)\s*;', u).start() + 1]
        used = {n.lower(): n for n in re.findall(r'\.(\w+)\s*\(', u)}
        gen = re.findall(r'(\w+)\s*:\s*integer', body[:k.start()], re.I)
        for g in gen: used.pop(g.lower(), None)
        p, con = [], []
        for x in body[k.end():].split(';'):
            m = re.match(r'(?is)\s*([\w\s,]+?)\s*:\s*(in|out|buffer)\s+\w+(?:\s*\(\s*(\d+)\s+downto\s+0\s*\))?', x)
            if not m: continue
            for n in m.group(1).split(','):
                n = used.pop(n.strip().lower(), n.strip())
                p.append('\t%s wire %s %s' % ('input' if m.group(2).lower() == 'in' else 'output', '[%s:0]' % m.group(3) if m.group(3) else '', n))
                con.append(n)
        if not p or used: sys.exit('FAIL mlc_boxes: %s has no port %s' % (ent, used))
        boxes += 'module %s%s (\n%s\n);\n%s\nendmodule\n' % (ent, ' #(parameter %s)' % ', '.join(g + ' = 0' for g in gen) if gen else '', ',\n'.join(p), '' if empty else '%s_nl nl(%s);' % (ent, ', '.join(con)))
    return boxes


def full_cases(t):
    """GHDL writes a VHDL case as a one-hot case of comparisons, and `when others => null` as a default that holds the old value: a
    loop to a checker. Where the comparisons cover every code of the selector the default is never taken; the last label
    takes its place. A case that does not cover them all keeps its hold, and stays a finding."""
    asg = dict(re.findall(r"^  assign (\w+) = ([^;]*);", t, re.M))

    def codes(n):                                          # {(selector, code)} for which the bit n is 1, or None
        e = asg.get(n, '')
        m = re.fullmatch(r"(\w+) == \d+'b([01]+)", e)
        if m: return {(m[1], m[2])}
        parts = re.fullmatch(r"\w+( \| \w+)+", e)
        if not parts: return None
        r = [codes(x) for x in e.split(' | ')]
        return None if None in r else set().union(*r)

    done = []

    def one(m):
        bits = re.fullmatch(r"\{(\w+(?:, \w+)*)\}", asg.get(m[1], ''))
        if not bits: return m[0]
        r = [codes(x) for x in bits[1].split(', ')]
        if None in r: return m[0]
        c = [x for s in r for x in s]
        if len({s for s, _ in c}) != 1 or len(c) != len(set(c)) or len(c) != 2 ** len(c[0][1]): return m[0]
        items = re.findall(r"^( +)(\S+): (\w+ = [^;]*;)\n", m[2], re.M)
        if len(items) != len(r) + 1 or items[-1][1] != 'default': return m[0]
        done.append(m[1])
        last = items[-2]
        return m[0].replace("%s%s: %s\n" % items[-1], '').replace("%s%s: %s\n" % last, "%sdefault: %s\n" % (last[0], last[2]))

    t = re.sub(r"^    case \((\w+)\)\n(.*?)^    endcase", one, t, flags=re.M | re.S)
    return t, len(done)

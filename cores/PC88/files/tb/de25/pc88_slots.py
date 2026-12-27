#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The SDRAM controller's fixed round, read from the VHDL text (no simulator): every pair of rounds that its two arbitrations can
# give is laid out command by command and held to the IS42VM16320G-6's times. usage: tb/de25/pc88_slots.py [FILE.vhd]
# Without a file: the DE25 copy must have no fault, and upstream's file must show the known ones (the check's own check).
# It knows command slots, not addresses, data or the clients' handshakes: the bench is still owed (de25/NOTES.md).
import itertools, os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
T = 1000 / 75.892857
LIM = dict(tRCD=18.0, tRAS=42.0, tRP=18.0, tRC=60.0, tRFC=80.0, tWR=15.0)
CMD = {'0011': 'ACT', '0101': 'RD', '0100': 'WR', '0010': 'PRE', '0001': 'REF', '0000': 'MRS'}
WIN1 = ['ST_' + s for s in ('REFRSH READ WRITE VREAD VWRITE SUBREAD SUBWRITE FDEREAD FDEWRITE FECREAD FECWRITE SNDREAD SNDWRITE').split()]

def command(b):
    v = {}
    for m in re.finditer(r"\b(MEMCS_N|MEMRAS_N|MEMCAS_N|MEMWE_N|MEMDATOE)\s*<='([01])';", b): v[m.group(1)] = m.group(2)
    if 'MEMCS_N' not in v: return None
    c = 'NOP' if v['MEMCS_N'] == '1' else CMD[''.join(v[k] for k in ('MEMCS_N', 'MEMRAS_N', 'MEMCAS_N', 'MEMWE_N'))]
    return c, v.get('MEMDATOE', '0') == '1'
def arms(body, tabs):           # {state: text}, None for others, of a `case STATE is` whose arms have so many tabs
    out = {}
    for p in re.split(r'(?m)^\t{%d}when ' % tabs, body)[1:]:
        k, b = p.split('=>', 1)
        for s in re.findall(r'\w+', k): out[None if s == 'others' else s] = b
    return out
def read(f):
    t = open(f, encoding='latin1', newline='').read().replace('\r\n', '\n')
    t = re.sub(r'--[^\n]*', '', t)
    a = t.index('\t\t\t\tcase clkcount is\n'); b = t.index('\t\t\t\tif(clkcount=18)then\n', a); m = t[a:b]
    late = ''
    if "\t\t\t\tif(VIDLATE='1' and clkcount>=12" in m: m, late = m.split("\t\t\t\tif(VIDLATE='1' and clkcount>=12", 1)
    slot = {}
    for p in re.split(r'(?m)^\t{4}when ', m)[1:]:
        k, x = p.split('=>', 1); slot[None if k.strip() == 'others' else int(k)] = x
    return slot, late
def cond(c):                    # a VHDL condition of slot 6 as Python
    c = c.replace('CPUADRb(AWIDTH-1 downto 15)/=ADDR_GVRAM(AWIDTH-1 downto 15)', 'GV==0').replace("CPURDV2b='1'", 'V2==1')
    c = re.sub(r'(\w+)/=(\w+)', r'\1!=\2', c); c = re.sub(r'(?<![=!])=(?!=)', '==', c)
    return re.sub(r'\b((?:ST|JOB)_\w+)', r'"\1"', c)
def rounds(slot, late):
    six = slot[6]; six = six[six.index('if(STATE=ST_VWRITE)then'):]
    br = [(cond(m.group(1)) if m.group(1) else 'True', m.group(2)) for m in
          re.finditer(r'(?ms)^(?:\t{5})?(?:els)?(?:if\((.*?)\)then|e(?=lse\n)lse)[ \t]*\n(.*?)(?=^\t{5}(?:elsif|else|end if))', six)]
    if len(br) < 6: sys.exit('slot 6: %d branches read' % len(br))
    out = set()
    for s1, sj, cj, rc, gv, v2 in itertools.product(WIN1, ('JOB_NOP', 'JOB_RD', 'JOB_WR'), ('JOB_NOP', 'JOB_RD', 'JOB_WR'), (0, 1), (0, 1), (0, 1)):
        env = dict(STATE=s1, SUBJOB=sj, CPUJOB=cj, REFCNT=rc, GV=gv, V2=v2)
        b = next(x for c, x in br if eval(c, {}, env))
        c6 = command(b); ns = re.findall(r'STATE<=(ST_\w+);', b)
        for s2 in (ns or [s1]) if ns else [s1]:
            for s3 in ('ST_VIDREAD', 'ST_REFRSH'):
                r, islate = [], "VIDLATE\t\t<='1'" in b
                for k in range(19):
                    st = s1 if k <= 6 else s2 if k <= 11 else s3
                    if k == 6: c = c6
                    elif k not in slot: c = command(slot[None])
                    elif 'case STATE is' in slot[k]: x = arms(slot[k], 5); c = command(x.get(st, x.get(None, '')))
                    else: c = command(slot[k])
                    if islate and 12 <= k <= 17:
                        c = ('NOP', False); w = re.search(r'when %d =>(.*?)(?=when|\Z)' % k, late, re.S)
                        if s3 == 'ST_VIDREAD' and w and 'MEMCS_N' in w.group(1):
                            v = dict.fromkeys(('MEMRAS_N', 'MEMCAS_N', 'MEMWE_N'), '1'); v.update(re.findall(r"(MEM\w+_N)\s*<='([01])'", w.group(1)))
                            c = (CMD['0' + v['MEMRAS_N'] + v['MEMCAS_N'] + v['MEMWE_N']], False)
                    if c is None: sys.exit('slot %d, %s: no command read' % (k, st))
                    if c != ('NOP', False): r.append((k, c[0], c[1], 'V' if st == 'ST_VWRITE' else ''))
                out.add((s1, s2 if s2 != s1 else '', s3, tuple(r)))
    return sorted(out)
def faults(two):
    act = pre = ref = rd = wr = None; is_open = False; bad = []
    def gap(name, since, now):
        if since is not None and (now - since) * T < LIM[name] - 1e-6: bad.append('%s %.2f ns, needs %.0f' % (name, (now - since) * T, LIM[name]))
    for k, c, oe, v in two:
        if oe and rd is not None and k - rd < 5: bad.append('DQ driven %d clocks after a READ' % (k - rd))
        if c == 'NOP': continue
        gap('tRFC', ref, k)
        if c in ('ACT', 'REF'):
            if is_open: bad.append(c + ' with a row open')
            gap('tRP', pre, k); gap('tRC', act, k)
        if c == 'ACT': act, is_open = k, True
        elif c == 'REF': ref = k
        elif c in ('RD', 'WR'):
            if not is_open: bad.append(c + ' with no row open')
            gap('tRCD', act, k)
            if c == 'RD': rd = k
            else: wr = k + (1 if v else 0)          # the last word written: single writes mask their second
        elif c == 'PRE':
            if is_open: gap('tRAS', act, k); gap('tWR', wr, k)
            if rd is not None and is_open and rd > act and k - rd < 2: bad.append('PRECHARGE %d clocks after a READ' % (k - rd))
            pre, is_open = k, False
    if is_open: bad.append('a row open at the end of the round')
    return bad
def check(f):
    slot, late = read(f); rs = rounds(slot, late); seen = {}
    for a in rs:
        for b in rs:
            for x in faults([*a[3], *[(k + 19, c, o, v) for k, c, o, v in b[3]]]): seen.setdefault(x, []).append((a[:3], b[:3]))
    print('%s: %d rounds, %d pairs' % (f, len(rs), len(rs) ** 2))
    for x, l in sorted(seen.items()): print('     %-36s %5d pairs, first %s then %s' % (x, len(l), *l[0]))
    return seen
if len(sys.argv) > 1: sys.exit(1 if check(sys.argv[1]) else 0)
new, old = check('de25/rtl/sdramcde0cvDEMU2_a5.vhd'), check('rtl/sdramcde0cvDEMU2.vhd')
known = {'tWR 13.18 ns, needs 15', 'tRAS 39.53 ns, needs 42', 'tRFC 79.06 ns, needs 80', 'DQ driven 4 clocks after a READ'}
ok = not new and set(old) == known
print(('PASSED' if ok else 'FAILED') + ': pc88_slots: the copy has %d faults, upstream has %s' % (len(new), 'the four known' if set(old) == known else 'others than the four known'))
sys.exit(0 if ok else 1)

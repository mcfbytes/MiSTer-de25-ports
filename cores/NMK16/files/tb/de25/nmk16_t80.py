# SPDX-License-Identifier: GPL-3.0-or-later
# Helper of nmk16_t80.sh: stim FILE CLOCKS | nets JSON T80S.V ALLOW | cmp VHDL_TRACE VERILOG_TRACE
import json, random, re, sys
def stim(f, n):
    r = random.Random(80)
    # registers first, so that nothing unknown is left: both sets, AF by POP, IX, IY, SP
    ld = [0x01, 0x34, 0x12, 0x11, 0x78, 0x56, 0x21, 0xbc, 0x9a, 0xf1]
    prog = [0x31, 0x00, 0x80] + ld + [0x08, 0xd9] + ld + [0xdd, 0x21, 0x11, 0x22, 0xfd, 0x21, 0x33, 0x44, 0x3a, 0x00, 0x20, 0xed, 0x4f, 0xed, 0x47]
    out = []
    for i in range(n):
        boot = i < 700
        # cen waits, interrupts, bus requests, OUT0 and resets change at random after the preamble
        rst = 0 if i < 8 or (not boot and r.random() < 0.0004) else 1
        out.append('%d%d%d%d%d%d%d%d%s' % (boot, rst, boot or r.random() < 0.7, boot or r.random() < 0.9, boot or r.random() < 0.9,
            boot or r.random() < 0.99, boot or r.random() < 0.97, r.random() < 0.5, format(pick(r), '08b')))
    open(f, 'w').write('\n'.join(out) + '\n')
    open(f + '.rom', 'w').write('\n'.join(format(prog[i] if i < len(prog) else 0, '08b') for i in range(256)) + '\n')
def pick(r):
    return r.choice((0xcb, 0xed, 0xdd, 0xfd)) if r.random() < 0.2 else r.randrange(256)
def nets(js, v, allow):
    d = json.load(open(js))['modules']
    want = [l.split()[1] for l in open(allow) if l.startswith('T80s.v ')]
    left, bits, bad = set(want), 0, 0
    for n, m in d.items():
        drv, use = set(), set()
        for q in m['ports'].values():
            (drv if q['direction'] == 'input' else use).update(q['bits'])
        for c in m['cells'].values():
            for p, b in c['connections'].items():
                o = c.get('port_directions', {}).get(p) or d[c['type']]['ports'][p]['direction']
                (drv if o == 'output' else use).update(b)
        for b in use:
            if b in ('x', 'z') or not isinstance(b, str) and b not in drv:
                bad += 1
        for name in list(left):
            k = m['netnames'].get(re.sub(r'\[\d+\]$', '', name))
            if k:
                und = [b for b in k['bits'] if not isinstance(b, str) and b not in drv]
                if und and not any(b in use for b in und):
                    left.discard(name); bits += len(und)
    print('nets: %d allowed nets, %d bits of them without a driver; bits without a driver that a cell or a port reads: %d; allowed but not such a net: %d' % (len(want), bits, bad, len(left)))
    return bad == 0 and not left and len(want) > 0
def cmp(a, b):
    A, B = open(a).read().split('\n'), open(b).read().split('\n')
    n = bad = 0; ops = set(); pre = ''
    for i, (x, y) in enumerate(zip(A, B)):
        if len(x) < 20 or len(y) < 20 or i < 600: continue
        n += 1
        if x != y or re.search('[^01 ]', x + y):
            bad += 1
            if bad <= 3: print('unlike at clock %d: VHDL %s, Verilog %s' % (i, x, y))
    print('cmp: %d clocks, %d unlike, lengths %d %d' % (n, bad, len(A), len(B)))
    return bad == 0 and len(A) == len(B) and n > 100000
a = sys.argv
ok = {'stim': lambda: stim(a[2], int(a[3])) is None, 'nets': lambda: nets(*a[2:5]), 'cmp': lambda: cmp(*a[2:4])}[a[1]]()
sys.exit(0 if ok else 1)

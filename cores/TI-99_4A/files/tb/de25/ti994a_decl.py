#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The declarations that moved up for Quartus Prime Pro kept their width, sign, depth and start value: every net and
# variable of the four changed sources, with MISTER_DE25 and without. An elaboration sees none of these faults.
# ALLOW holds each wanted difference with its reason. usage: tb/de25/ti994a_decl.py [show|faults]
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
SRC = ('Ti994a.sv', 'rtl/fdc1772/fdc1772.sv', 'rtl/fdc1772/floppy.v', 'rtl/mecmouse.v')
# "file:name": why it may differ
TAPE = 'the cassette averager, off until TI994A_TAPE_ADC'
NV = 'the NVRAM file\'s own registers, in place of slot 3 of the sd_* nets'
RST = 'a synchroniser of the resets, high from the start'
ALLOW = {'Ti994a.sv:' + n: w for w, ns in (
    (TAPE, 'adc_avg adc_data adc_sync adc_sync_d adc_total adc_val adc_value ii'),
    (NV, 'nv_din nv_lba nv_loads nv_rd nv_wr'),
    ('nothing drives or reads it upstream', 'fd_din old_nv_addr'),
    ('upstream\'s switch between the floppies and the NVRAM file, gone here', 'sd_data_path'),
    ('new here: the SDRAM pin\'s clock, the answer to the pause', 'clk_sdram cpu_paused'),
    ('new here: the clearing of the SDRAM\'s old data', 'clear_n clear_wr clearing'),
    (RST, 'download_reset_r download_reset_s reset_s locked_s'),
    ('1 before the PLL locks, as the first clock sets it upstream', 'init_reset')) for n in ns.split()}
ALLOW.update({'rtl/fdc1772/fdc1772.sv:' + n: 'in fdc1772_dpram, which de25/rtl/fdc1772_dpram_a5.sv replaces' for n in ('q_a', 'ram')})
def text(t, on):
    t = re.sub(r'/\*.*?\*/', lambda m: '\n' * m.group(0).count('\n'), t, flags=re.S)
    out, st = [], []
    for l in t.split('\n'):
        l = re.sub(r'//.*', '', l)
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b\s*(\w*)', l)
        if m:
            k, n = m.groups()
            if k == 'ifdef': st.append(n == 'MISTER_DE25' and on)
            elif k == 'ifndef': st.append(not (n == 'MISTER_DE25' and on))
            elif k == 'else': st[-1] = not st[-1]
            else: st.pop()
        elif all(st): out.append(l)
    return '\n'.join(out)
def decls(t):
    """(module, name, n-th of that name) -> (width, sign, depth, start)"""
    d, mod = {}, '-'
    for m in re.finditer(r'\b(module)\s+(\w+)|(?:^|[;(,)]|\bbegin\b)\s*((?:input|output|inout)\s+)?(wire|reg|integer|logic)\b\s*(signed)?\s*((?:\[[^\]]*\]\s*)*)([^;]*)', t, re.M):
        if m.group(1): mod = m.group(2); continue
        port, kind, sign, width, rest = m.group(3), m.group(4), m.group(5) or '', re.sub(r'\s', '', m.group(6)), m.group(7)
        parts, depth, cur = [], 0, ''
        for c in rest:
            if c in '([{': depth += 1
            if c in ')]}':
                depth -= 1
                if depth < 0: break
            if c == ',' and depth == 0:
                parts.append(cur); cur = ''
                if port: break
            else: cur += c
        parts.append(cur)
        for p in parts:
            q = re.match(r'\s*(\w+)\s*((?:\[[^\]]*\]\s*)*)(?:=\s*(.*))?$', p, re.S)
            if not q or q.group(1) in ('input', 'output', 'inout', 'wire', 'reg'): continue
            val = re.sub(r'\s', '', q.group(3) or '') if kind != 'wire' else ''
            v = re.fullmatch(r"(?:\d*'[sS]?[bdhoBDHO])?([0-9a-fA-F_]+)", val)
            val = 0 if v and not int(v.group(1).replace('_', ''), 16) else val
            d.setdefault((mod, q.group(1)), []).append((('[31:0]' if kind == 'integer' else width), sign, re.sub(r'\s', '', q.group(2)), 0 if val == '' else val))
    return {k: sorted(set(map(str, v))) for k, v in d.items()}
def compare(srcs, show=False):
    bad = n = 0; used = set()
    for f in SRC:
        a, b = decls(text(srcs[f], 0)), decls(text(srcs[f], 1))
        n += len(b)
        for k in sorted(set(a) | set(b)):
            if a.get(k) == b.get(k): continue
            key = f + ':' + k[1]
            why = ALLOW.get(key)
            used.add(key)
            if not why: bad += 1
            if show or not why: print('%s %s: upstream %s, DE25 %s%s' % ('ok  ' if why else 'DIFF', key, a.get(k, 'none'), b.get(k, 'none'), '   # ' + why if why else ''))
    return bad, n, sorted(set(ALLOW) - used)
srcs = {f: open(f, newline='').read().replace('\r\n', '\n') for f in SRC}
if 'faults' in sys.argv:
    miss = 0
    for f, a, b in (('Ti994a.sv', 'reg    [7:0] m99CartType = \'d0;', 'reg    [6:0] m99CartType = \'d0;'), ('Ti994a.sv', 'reg          erasing = 0;', 'reg          erasing = 1;'),
                    ('rtl/fdc1772/fdc1772.sv', 'reg   [7:0] sector;', 'reg   signed [7:0] sector;'), ('Ti994a.sv', 'wire   [5:0] sd_blk_cnt[4];', 'wire   [5:0] sd_blk_cnt[3];')):
        if srcs[f].count(a) != 1: sys.exit('FAIL: %d of %r in %s' % (srcs[f].count(a), a, f))
        found = compare({**srcs, f: srcs[f].replace(a, b)})[0]
        print('%s %s' % ('ok   found:' if found else 'FAIL not found:', b)); miss += not found
    print('FAILED: ti994a_decl faults' if miss else 'PASSED: ti994a_decl faults'); sys.exit(miss)
bad, n, stale = compare(srcs, 'show' in sys.argv)
for s in stale: print('FAIL the allowance for %s is not needed any more' % s)
print('FAILED: ti994a_decl' if bad or stale else 'PASSED: ti994a_decl, %d names, %d differ on purpose' % (n, len(ALLOW)))
sys.exit(1 if bad or stale else 0)

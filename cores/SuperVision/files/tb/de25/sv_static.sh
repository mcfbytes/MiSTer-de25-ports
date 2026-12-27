#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# What Quartus Prime Pro takes silently or refuses, read from the core's own text under SuperVision_DE25.qsf's macros, and
# the CPU copies against upstream's files. No simulator; de25/NOTES.md, "Checks", says what each part looks for.

# usage: tb/de25/sv_static.sh   (python3)
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - <<'EOF'
import re, sys
sys.path.insert(0, 'de25/tools')
import qfiles
qf = qfiles.parse('SuperVision_DE25.qsf', '.')
MACROS = set(qfiles.macros(qf))
CORE = [e.value for e in qf if e.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE') and
        not e.value.startswith('sys/') and e.value not in ('de25/de25_top.sv', 'de25/rtl/ram_a5.sv')]
KW = set('''module endmodule input output inout wire reg logic bit integer genvar parameter localparam typedef enum signed
 always always_ff always_comb initial assign begin end if else case casex casez endcase for posedge negedge or and not
 default generate endgenerate function endfunction'''.split())
TOK = re.compile(r'"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d*\'[sS]?[bodhBODH]?[\w?]+|\d[\w.]*|<=|\S')
DECL = {'input', 'output', 'inout', 'wire', 'reg', 'logic', 'bit', 'integer', 'parameter', 'localparam'}

def blank(m): return re.sub(r'[^\n]', ' ', m.group(0))

def toks(path, defs):
    t = re.sub(r'/\*.*?\*/', blank, open(path, encoding='latin1').read(), flags=re.S)
    t = qfiles.preprocess(re.sub(r'//[^\n]*', '', t), set(defs))
    return [(x, n) for n, l in enumerate(t.split('\n'), 1) for x in TOK.findall(l)]

def check(path, defs):
    out, T = [], toks(path, defs)
    decl, first, proc, ini, ffs, drv = {}, {}, {}, set(), set(), {}
    i = depth = brk = 0
    block = None                  # the always or initial block being read, and its begin/end depth
    while i < len(T):
        t, n = T[i]
        if t == 'module':
            decl, first, proc, ini, ffs, drv = {}, {}, {}, set(), set(), {}
            i += 2; continue
        if t == 'endmodule':
            for v, (l, kind) in decl.items():
                if v in first and first[v] < l: out.append((1, v))
                if kind == 'net' and v in proc: out.append((2, v))
                if v in ini and v in ffs: out.append((3, v))
            out += [(4, v) for v, c in drv.items() if c > 1]
            i += 1; continue
        if t == 'typedef':        # enum constants: declared at their name
            while T[i][0] != ';':
                x, l = T[i]
                if re.match(r'[A-Za-z_]', x) and x not in KW: decl.setdefault(x, (l, 'const'))
                i += 1
            continue
        if t in DECL and not (block and block[2]):
            words = [t]; i += 1
            while T[i][0] in DECL | {'signed'}: words.append(T[i][0]); i += 1
            kind = 'var' if set(words) & {'reg', 'logic', 'bit', 'integer'} else 'const' if 'parameter' in words or 'localparam' in words else 'net'
            d = 0; want = True
            while i < len(T):
                x, l = T[i]
                if d == 0 and (x == ';' or x == ')' or (want and x in DECL)): break
                if x in '([{' and len(x) == 1: d += 1
                elif x in ')]}' and len(x) == 1: d -= 1
                elif d == 0 and x == ',': want = True
                elif d == 0 and x == '=': want = False
                elif re.match(r'[A-Za-z_]\w*$', x) and x not in KW:
                    if d == 0 and want:
                        if not (block and depth): decl.setdefault(x, (l, kind))
                        else: decl.setdefault('.' + x, (l, kind))
                        if T[i + 1][0] == '=' and kind == 'net': drv[x] = drv.get(x, 0) + 1
                        want = False
                    elif T[i - 1][0] != '.': first.setdefault(x, l)
                i += 1
            continue
        if t in ('always', 'always_ff', 'always_comb', 'initial'): block = [t, 0, False]; depth = 0; brk = 0
        elif t in ('begin', 'case', 'casex', 'casez'): depth += 1
        elif t in ('end', 'endcase'):
            depth -= 1
            if block and depth == 0 and T[i + 1][0] != 'else': block = None
        elif t == 'assign':
            lhs = []
            j = i + 1
            while T[j][0] != '=': lhs.append(T[j][0]); j += 1
            if '[' not in lhs or lhs[0] == '{':
                d = 0
                for x in lhs:
                    d += (x == '[') - (x == ']')
                    if d == 0 and re.match(r'[A-Za-z_]', x) and '[' not in lhs: drv[x] = drv.get(x, 0) + 1
        elif re.match(r'[A-Za-z_]\w*$', t) and t not in KW and T[i - 1][0] != '.':
            first.setdefault(t, n)
            if block and brk == 0 and (T[i - 1][0] in (';', 'begin', 'end', 'else', ')', ':', 'always_comb', 'endcase', '{', ',')):
                j = i + 1
                while T[j][0] == '[':
                    d = 0
                    while True:
                        d += (T[j][0] == '[') - (T[j][0] == ']'); j += 1
                        if d == 0: break
                if T[j][0] in ('<=', '=') and '.' + t not in decl:
                    proc[t] = n
                    if block[0] == 'initial': ini.add(t)
                    if block[0] == 'always_ff': ffs.add(t)
        if t == '(': brk += 1
        elif t == ')': brk -= 1
        elif t == ';' and block and depth == 0: block = None
        i += 1
    return sorted(set(out))

fails = 0
WHAT = {1: 'used before its declaration', 2: 'a net assigned in a procedural block', 3: 'an initial block and an always_ff',
        4: 'two continuous drivers'}
for f in CORE:
    for k, v in check(f, MACROS):
        fails += 1; print('FAIL %s: %s: %s' % (f, v, WHAT[k]))
got = {(f, k, v) for f in CORE + ['rtl/sdram.sv'] if not f.startswith('de25/') for k, v in check(f, MACROS - {'MISTER_DE25'})}
KNOWN = {('Supervision.sv', 1, v) for v in ('clk_sys', 'scale', 'status')} | \
        {('Supervision.sv', 2, v) for v in ('red', 'green', 'blue', 'last_pixel')} | \
        {('rtl/sv_top.sv', 1, v) for v in ('AB', 'DII')} | {('rtl/sv_top.sv', 2, 'sys_dout')} | \
        {('rtl/audio.sv', 2, v) for v in ('CH1_dc', 'CH2_dc')} | \
        {('rtl/lcd.sv', 3, v) for v in ('hblank_end', 'vblank_end', 'vpos', 'hpos', 'lcd_xsize', 'lcd_ysize', 'frame_len')} | \
        {('rtl/sdram.sv', 1, v) for v in ('mode', 'reset', 'MODE_NORMAL')}
if got != KNOWN:
    fails += 1; print('FAIL the control: missed %s; new %s' % (sorted(KNOWN - got), sorted(got - KNOWN)))

LIB = 'library r65c02_tc;'
CFG = re.compile(r'\s*-- Optional embedded configurations|\s*-- pragma synthesis_(off|on)|\s*for all : \w+ use entity r65c02_tc\.\w+;')
for name in ('core', 'r65c02_tc'):
    up = open('rtl/r65c02_tc/%s.vhd' % name, encoding='latin1').read().split('\n')
    de = open('de25/rtl/%s_a5.vhd' % name, encoding='latin1').read().split('\n')
    want = [l for l in up if l.strip() and l != LIB and not CFG.fullmatch(l)]
    if [l for l in de[2:] if l.strip()] != want or up.count(LIB) != 1 or not all(l.startswith('-- ') for l in de[:2]):
        fails += 1; print('FAIL de25/rtl/%s_a5.vhd is not rtl/r65c02_tc/%s.vhd less its library clause and configurations' % (name, name))
print('%s: sv_static, %d files, %d known faults of upstream\'s text found with the macro off, 2 VHDL copies' %
      ('FAILED' if fails else 'PASSED', len(CORE), len(got & KNOWN)))
sys.exit(1 if fails else 0)
EOF

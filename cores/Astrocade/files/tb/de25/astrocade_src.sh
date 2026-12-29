#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's own text, read by python3 alone (no simulator). FAIL on any of:
#   1. Astrocade.sv with MISTER_DE25 undefined is not the base's token stream, or is the same with it defined
#   2. a DE10 file outside sys/ changed, but for Astrocade.sv, .gitignore and README.md
#   3. a VHDL copy in de25/rtl/ differs from its DE10 file in any line not named below
#   4. in the text the DE25 build reads (Astrocade.sv, rtl/Astrocade_input.sv), a net or variable used above its
#      declaration, named in no declaration (an implicit net), a declared net nobody drives, or a wire set in an always block
#   5. a file of the DE10 files.qip that de25/files_de25.qip neither lists nor replaces
# sys/ is not compared: it is the framework's, newer than the base's (de25/NOTES.md, "The DE10-Nano build").
# usage: tb/de25/astrocade_src.sh [BASE]   (default 5173e50, the upstream commit this port starts from)
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-5173e50}" <<'PYEOF'
import re, subprocess, sys
BASE = sys.argv[1]
fails = checks = 0
def check(ok, good, bad=''):
    global fails, checks
    checks += 1
    if ok: print('ok   ' + good)
    else: fails += 1; print('FAIL ' + good + (': ' + bad if bad else ''))
def base(p): return subprocess.run(['git', 'show', '%s:%s' % (BASE, p)], capture_output=True, check=True).stdout.decode('latin1')
def here(p): return open(p, encoding='latin1', newline='').read()
TOK = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S', re.S)
def tokens(t): return [x for x in TOK.findall(t) if not x.startswith(('//', '/*'))]
def pp(text, defs):          # `ifdef/`ifndef/`else/`endif only; the core uses no other conditional
    out, st = [], []
    for l in text.split('\n'):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif|elsif)\b\s*(\w*)', l)
        if m:
            d, n = m.groups()
            if d == 'elsif': sys.exit('FAIL astrocade_src.sh does not read `elsif')
            if d == 'ifdef': st.append(n in defs)
            elif d == 'ifndef': st.append(n not in defs)
            elif d == 'else': st[-1] = not st[-1]
            else: st.pop()
            out.append('')   # line numbers stay the file's
        else: out.append(l if all(st) else '')
    if st: sys.exit('FAIL an `ifdef without `endif')
    return '\n'.join(out)

# 1
b, h = base('Astrocade.sv'), here('Astrocade.sv')
off, ref = tokens(pp(h, set())), tokens(pp(b, set()))
i = next((i for i, (x, y) in enumerate(zip(off, ref)) if x != y), min(len(off), len(ref)))
check(off == ref, 'Astrocade.sv without MISTER_DE25: the base\'s %d tokens' % len(ref), 'token %d: %s' % (i, ' '.join(off[max(0, i-5):i+5])))
check(tokens(pp(h, {'MISTER_DE25'})) != ref, 'Astrocade.sv differs with MISTER_DE25')
check('MISTER_' not in b, 'the base text tests no macro of the framework')
# 2
ch = subprocess.run(['git', 'diff', '--name-only', '--diff-filter=MDRT', BASE, '--', ':!sys'], capture_output=True, text=True, check=True).stdout.split()
ch = [f for f in ch if f not in ('Astrocade.sv', '.gitignore', 'README.md')]
check(not ch, 'no other DE10 file changed', ' '.join(ch))
# 3
E = lambda u, n: ('%s : work.%s' % (u, n), '%s : entity work.%s' % (u, n))
COPIES = {
    'rtl/T80/T80.vhd': ('T80_a5.vhd', [E('mcode', 'T80_MCode'), E('alu', 'T80_ALU'), E('Regs', 'T80_Reg'),
        ('(ioq and x"7") xor', '(ioq and "000000111") xor')]),
    'rtl/T80/T80s.vhd': ('T80s_a5.vhd', [E('u0', 'T80')]),
    'rtl/bally_io.vhd': ('bally_io_a5.vhd', [('vol(3) := (noise_gen(7 downto 7) and r_snd(7)(7 downto 4));',
        'vol(3) := "000" & (noise_gen(7) and r_snd(7)(4));')])}
for src, (dst, subs) in COPIES.items():
    t = base(src); ok = True
    for x, y in subs:
        ok = ok and t.count(x) == 1; t = t.replace(x, y)
    c = here('de25/rtl/' + dst).split('\n', 1)
    check(ok and c[0].startswith('-- DE25 copy of %s:' % src) and c[1] == t, 'de25/rtl/%s: %s but for %d lines' % (dst, src, len(subs)))
# 4
KW = set('''module endmodule begin end if else case endcase default always always_comb assign wire reg logic input output inout parameter
posedge negedge or integer localparam'''.split())
def lint(p, ports, outs):
    s = pp(here(p), {'MISTER_DE25'})
    blank = lambda m: re.sub(r'[^\n]', ' ', m.group(0))
    s = re.sub(r'//[^\n]*|/\*.*?\*/', blank, s, flags=re.S)
    s = re.sub(r'"[^"\n]*"', blank, s); s = re.sub(r'`\w+', blank, s)
    line = lambda i: s.count('\n', 0, i) + 1
    decl, kind, used, driven = {}, {}, {}, set()
    for m in re.finditer(r'\b(wire|reg|logic|integer|parameter|localparam|input|output|inout)\b', s):
        if re.search(r'\b(input|output|inout)\s+$', s[max(0, m.start() - 12):m.start()]): continue
        j = m.end(); end = min(x for x in (s.find(';', j), s.find('\n', j) if m.group(1) in ('input', 'output', 'inout') else s.find(';', j)) if x >= 0)
        d, k, q, first = 0, j, j, True
        items = []
        while k <= end:
            if s[k] in '([{' : d += 1
            if s[k] in ')]}' : d -= 1
            if (s[k] == ',' and d == 0) or k == end: items.append((q, s[q:k])); q = k + 1
            k += 1
        for q, t in items:
            v = re.match(r'\s*(?:(?:reg|wire|logic)\b\s*)?(?:\[[^\]]*\]\s*)*([A-Za-z_]\w*)', t)
            if not v or v.group(1) in KW: continue
            n = v.group(1)
            if n in decl: bad.append('%s:%d: %s declared twice' % (p, line(q + v.start(1)), n))
            decl[n] = q + v.start(1); kind[n] = m.group(1)
            if '=' in t or m.group(1) in ('input', 'inout', 'parameter', 'localparam'): driven.add(n)
    names = re.finditer(r"(?<![\w.$'])([A-Za-z_]\w*)\b", s)
    inst = set(re.findall(r'\bmodule\s+(\w+)\s*\(', s))
    mods = set(re.findall(r'(?m)^\s*(\w+)\s*(?:#\s*\((?:[^()]|\([^()]*\))*\))?\s*(\w+)\s*\n?\s*\(\s*\n?\s*\.', s))
    skip = KW | inst | {x for a in mods for x in a}
    for m in names:
        n = m.group(1)
        if n in skip or n in ports: continue
        if re.search(r"\d'?$|'$", s[:m.start()][-2:]): continue
        if n not in decl: bad.append('%s:%d: %s is declared nowhere' % (p, line(m.start()), n)); continue
        if m.start() < decl[n]: bad.append('%s:%d: %s used above its declaration (line %d)' % (p, line(m.start()), n, line(decl[n])))
        used[n] = used.get(n, 0) + 1
    for m in re.finditer(r'\bassign\s+(\{[^}]*\}|\w+)', s): driven |= set(re.findall(r'[A-Za-z_]\w*', m.group(1)))
    procs = set()
    for m in re.finditer(r'(?<![=<>!\w.])([A-Za-z_]\w*)\s*(?:\[[^=;]*?\]\s*)*(<=|=(?!=))', s):
        a = s.rfind(';', 0, m.start()); w = re.split(r'\b(?:begin|end|else|endcase)\b', s[a + 1:m.start()])[-1]
        if re.search(r'\b(wire|reg|logic|assign|parameter|input|output)\b', w) or s[:m.start()].rstrip()[-1:] in '(,&|?': continue
        procs.add(m.group(1))
    driven |= procs
    for n in sorted(procs):
        if kind.get(n) in ('wire', 'input') or n in ports: bad.append('%s: %s is a net, set in an always block' % (p, n))
    return s, decl, kind, used, driven
bad = []
def ports_of(text): return {m.group(2): m.group(1) for m in re.finditer(r'(?m)^\s*(input|output|inout)\s+(?:reg\s+|wire\s+)?(?:signed\s+)?(?:\[[^\]]*\]\s*)?(\w+)', text)}
defs = {'MISTER_DE25', 'MISTER_LW'}
emu = ports_of(re.sub(r'//[^\n]*', '', pp(here('sys/emu_ports.vh'), defs)))
s, decl, kind, used, driven = lint('Astrocade.sv', emu, None)
# outputs of the instances drive what they are connected to, .* by name
MODS = {'hps_io': 'sys/hps_io.sv', 'video_freak': 'sys/video_freak.sv', 'video_mixer': 'sys/video_mixer.sv',
        'pll': 'de25/rtl/pll.sv', 'bally_input': 'rtl/Astrocade_input.sv', 'BALLY': 'rtl/bally.vhd', 'dpram': 'de25/rtl/bram_a5.vhd'}
unconn = []
for mod, f in MODS.items():
    t = here(f)
    if f.endswith('.vhd'):
        t = re.sub(r'--[^\n]*', '', t); t = re.search(r'(?is)entity\s+%s\s+is.*?end' % mod, t).group(0)
        pt = {m.group(1): {'in': 'input', 'out': 'output', 'inout': 'inout'}[m.group(2).lower()] for m in re.finditer(r'(?i)(\w+)\s*:\s*(in|out|inout)\s+std_logic', t)}
        dflt = {m.group(1) for m in re.finditer(r'(?i)(\w+)\s*:\s*in\s+std_logic[^;]*:=', t)}
    else:
        t = pp(t, defs) if mod != 'hps_io' else t
        t = re.sub(r'//[^\n]*', '', t); t = t[re.search(r'\bmodule\s+%s\b' % mod, t).start():]
        t = t[:t.index(');')]; pt = ports_of(t); dflt = set()
        for m in re.finditer(r'(?m)^\s*(input|output|inout)\b([^\n]*,[^\n]*)$', t):     # several names on one line
            for n in re.findall(r'(\w+)\s*(?=,|$)', re.sub(r'\[[^\]]*\]', '', m.group(2))): pt.setdefault(n, m.group(1))
    for m in re.finditer(r'(?m)^\s*%s\b\s*(?:#\s*\((?:[^()]|\([^()]*\))*\))?\s*(\w+)\s*\(' % mod, s):
        d, k = 1, m.end()
        while d: d += {'(': 1, ')': -1}.get(s[k], 0); k += 1
        body = s[m.end():k - 1]; con = {}
        for c in re.finditer(r'\.(\w+)\s*\(((?:[^()]|\((?:[^()]|\([^()]*\))*\))*)\)', body): con[c.group(1)] = c.group(2).strip()
        star = '.*' in body
        for n in con:
            if n not in pt: bad.append('Astrocade.sv: %s has no port %s' % (mod, n))
        for n, dr in pt.items():
            e = con.get(n, n if star else None)
            if star and n not in con and n not in decl and n not in emu: bad.append('Astrocade.sv: %s (.*): no net named %s' % (mod, n)); continue
            if dr != 'input' and e and re.fullmatch(r'\w+', e): driven.add(e)
            elif dr != 'input' and e: bad.append('Astrocade.sv: %s.%s, an output, is connected to %s' % (mod, n, e))
            if e in decl: used[e] = used.get(e, 0) + 1
            if dr == 'input' and not e and n not in dflt and not (mod == 'hps_io'): unconn.append('%s.%s' % (mod, n))
for n in decl:
    if n not in driven: bad.append('Astrocade.sv: nothing drives %s' % n)
for n, d in emu.items():
    if d == 'output' and n not in driven: bad.append('Astrocade.sv: nothing drives the port %s' % n)
check(not bad and len(decl) > 60, 'Astrocade.sv, DE25 text: %d names, each declared above its use and driven' % len(decl), '\n     '.join([''] + bad))
print('note inputs left open: %s' % (' '.join(unconn) or 'none'))
bad = []
_, d2, _, _, dr2 = lint('rtl/Astrocade_input.sv', {}, None)
bad += ['nothing drives ' + n for n in d2 if n not in dr2]
check(not bad and len(d2) > 8, 'rtl/Astrocade_input.sv: %d names, each declared above its use and driven' % len(d2), '\n     '.join([''] + bad))
# 5
def qip(p, d):
    return [(d + '/' if d else '') + x for x in re.findall(r'_FILE\s+(?:\[file join \$::quartus\(qip_path\) )?([\w./]+)', here(p))]
norm = lambda x: re.sub(r'[^/]+/\.\./', '', x)
de10 = [x for f in qip('files.qip', '') for x in (qip(f, 'rtl/T80') if f.endswith('.qip') else [f])]
de25 = [norm(x) for x in qip('de25/files_de25.qip', 'de25')]
REPL = {'rtl/bram.vhd': 'de25/rtl/bram_a5.vhd', 'rtl/T80/T80pa.vhd': None}
REPL.update({k: 'de25/rtl/' + v[0] for k, v in COPIES.items()})
left = [f for f in de10 if REPL.get(f, f) is not None and REPL.get(f, f) not in de25] + [f for f in de25 if f in REPL]
check(len(de10) > 10 and not left, 'files.qip: %d files, each listed or replaced in de25/files_de25.qip' % len(de10), ' '.join(left))
users = [f for f in de10 if f != 'rtl/T80/T80pa.vhd' and 't80pa' in here(f).lower()]
check(not users, 'T80pa.vhd, left out, is used by nothing', ' '.join(users))
print('%s astrocade_src.sh: %d checks, %d failures (base %s)' % ('PASS' if not fails else 'FAIL', checks, fails, BASE))
sys.exit(1 if fails else 0)
PYEOF

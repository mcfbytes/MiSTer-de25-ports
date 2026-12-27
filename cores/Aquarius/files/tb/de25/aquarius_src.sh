#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's own text, read by python3 alone (no simulator). FAIL on any of:
#   1. an edited Verilog file with MISTER_DE25 undefined is not the base's token stream, or is the same with it defined
#   2. a DE10 file outside sys/ changed, but for those four, .gitignore and README.md
#   3. a VHDL copy in de25/rtl/ differs from its DE10 file in any line not named below
#   4. in the core's Verilog as the DE25 build reads it: a net or variable used above its declaration, named in no
#      declaration (an implicit net), a declared net nobody drives, a wire set in an always block, a variable with an
#      initial value inside an always block, or an input of a core instance left open
#   5. a file of the DE10 files.qip that de25/files_de25.qip neither lists nor replaces
#   6. a module that aquarius_core.sh's, _ram.sh's or (outside sys/) _top.sh's files instantiate and none of them defines
# sys/ is not compared: it is the framework's, newer than the base's (de25/NOTES.md, "The DE10-Nano build").
# usage: tb/de25/aquarius_src.sh [BASE]   (default 78a8a44, the upstream commit this port starts from)
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-78a8a44}" <<'PYEOF'
import os, re, subprocess, sys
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
            if d == 'elsif': sys.exit('FAIL aquarius_src.sh does not read `elsif')
            if d == 'ifdef': st.append(n in defs)
            elif d == 'ifndef': st.append(n not in defs)
            elif d == 'else': st[-1] = not st[-1]
            else: st.pop()
            out.append('')   # line numbers stay the file's
        else: out.append(l if all(st) else '')
    if st: sys.exit('FAIL an `ifdef without `endif')
    return '\n'.join(out)

# 1
EDITED = ['Aquarius.sv', 'rtl/tape.v', 'rtl/video.v', 'rtl/ym2149.sv']
for p in EDITED:
    b, h = base(p), here(p)
    off, ref = tokens(pp(h, set())), tokens(pp(b, set()))
    i = next((i for i, (x, y) in enumerate(zip(off, ref)) if x != y), min(len(off), len(ref)))
    check(off == ref, '%s without MISTER_DE25: the base\'s %d tokens' % (p, len(ref)), 'token %d: %s' % (i, ' '.join(off[max(0, i-5):i+5])))
    check(tokens(pp(h, {'MISTER_DE25'})) != ref, '%s differs with MISTER_DE25' % p)
    check('MISTER_' not in b, '%s: the base text tests no macro of the framework' % p)
# 2
ch = subprocess.run(['git', 'diff', '--name-only', '--diff-filter=MDRT', BASE, '--', ':!sys'], capture_output=True, text=True, check=True).stdout.split()
ch = [f for f in ch if f not in EDITED + ['.gitignore', 'README.md']]
check(not ch, 'no other DE10 file changed', ' '.join(ch))
# 3
E = lambda u, n: ('%s : work.%s' % (u, n), '%s : entity work.%s' % (u, n))
COPIES = {
    'rtl/T80/T80.vhd': ('T80_a5.vhd', [E('mcode', 'T80_MCode'), E('alu', 'T80_ALU'), E('Regs', 'T80_Reg'),
        ('(ioq and x"7") xor', '(ioq and "000000111") xor')]),
    'rtl/T80/T80s.vhd': ('T80s_a5.vhd', [E('u0', 'T80')]),
    'rtl/main_rom.vhd': ('main_rom_a5.vhd', [('\tsignal rom_data: rom := (', '\tconstant rom_data: rom := (')]),
    'rtl/char_rom.vhd': ('char_rom_a5.vhd', [('\tsignal rom_data: rom := (', '\tconstant rom_data: rom := (')]),
    'rtl/Pla1.vhd': ('Pla1_a5.vhd', [('entity PLA1 is', 'entity Pla1 is'), ('end PLA1;', 'end Pla1;'), ('RTL of PLA1 is', 'RTL of Pla1 is'),
        ('    CLK            : in  std_logic;\n', '    CLK            : in  std_logic;\n'
         '    CE             : in  std_logic; -- the gated clock of the DE10 as an enable\n'),
        ("\tprocess begin\n\t\twait until (clk = '1');\n", "\tprocess(CLK) begin\n\t\tif rising_edge(CLK) then if CE = '1' then\n"),
        ('\t\tend if;\n\tend process;', '\t\tend if;\n\t\tend if; end if;\n\tend process;')]),
    'rtl/PS2_to_matrix.vhd': ('PS2_to_matrix_a5.vhd', [('proc_scan : process\n', 'proc_scan : process(clk)\n'),
        ("\t\t\twait until (clk = '1');\n", '\t\t\tif rising_edge(clk) then\n'), ('addr(8))  ) );\n', 'addr(8))  ) );\n\t\t\tend if;\n')]
        + [("std_logic_vector(5 downto 0)'range => addr(%d)" % n, '5 downto 0 => addr(%d)' % n) for n in range(8, 16)])}
for src, (dst, subs) in COPIES.items():
    t = base(src); ok = True
    for x, y in subs:
        if '\r\n' in t: x, y = x.replace('\n', '\r\n'), y.replace('\n', '\r\n')
        ok = ok and t.count(x) == 1; t = t.replace(x, y)
    c = here('de25/rtl/' + dst).split('\n', 1)
    check(ok and c[0].startswith('-- DE25 copy of %s:' % src) and c[1] == t, 'de25/rtl/%s: %s but for %d named edit(s)' % (dst, src, len(subs)))
# 4
KW = set('''module endmodule begin end if else for case casex casez endcase default always always_comb assign wire reg logic input output inout parameter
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
    for m in re.finditer(r'\{([\w\s,]+)\}\s*<=', s): procs |= set(re.findall(r'[A-Za-z_]\w*', m.group(1)))
    driven |= procs
    for n in sorted(procs):
        if kind.get(n) in ('wire', 'input') or n in ports: bad.append('%s: %s is a net, set in an always block' % (p, n))
    for m in re.finditer(r'\balways(?:_ff)?\b', s):          # declarations with a value inside an always block (16754)
        d, k = 0, m.end()
        for w in re.finditer(r'\b(begin|case[xz]?|end|endcase)\b|;', s[k:]):
            if w.group(0) == ';': pass
            elif w.group(1).startswith('end'): d -= 1
            else: d += 1
            if d == 0: break
        for v in re.finditer(r'\b(?:reg|integer|logic|int|bit)\b[^;]*?(\w+)\s*=[^;]*;', s[k:k + w.end()]):
            if '<=' not in v.group(0): bad.append('%s:%d: %s has an initial value inside an always block' % (p, line(k + v.start()), v.group(1)))
    return s, decl, kind, used, driven
bad = []
def ports_of(text): return {m.group(2): m.group(1) for m in re.finditer(r'(?m)^\s*(input|output|inout)\s+(?:reg\s+|wire\s+)?(?:signed\s+)?(?:\[[^\]]*\]\s*)?(\w+)', text)}
defs = {'MISTER_DE25', 'MISTER_LW'}
emu = ports_of(re.sub(r'//[^\n]*', '', pp(here('sys/emu_ports.vh'), defs)))
s, decl, kind, used, driven = lint('Aquarius.sv', emu, None)
# outputs of the instances drive what they are connected to, .* by name
MODS = {'hps_io': 'sys/hps_io.sv', 'video_freak': 'sys/video_freak.sv', 'video_mixer': 'sys/video_mixer.sv', 'pll': 'de25/rtl/pll.sv',
        'gen_dpram': 'de25/rtl/gen_dpram_a5.sv', 'video': 'rtl/video.v', 'tape': 'rtl/tape.v', 'pad': 'rtl/pad.v', 'ym2149': 'rtl/ym2149.sv',
        'T80s': 'de25/rtl/T80s_a5.vhd', 'main_rom': 'de25/rtl/main_rom_a5.vhd', 'Pla1': 'de25/rtl/Pla1_a5.vhd', 'PS2_to_matrix': 'de25/rtl/PS2_to_matrix_a5.vhd'}
insts = {}
unconn = []
for mod, f in MODS.items():
    t = here(f)
    if f.endswith('.vhd'):
        t = re.sub(r'--[^\n]*', '', t); t = re.search(r'(?is)entity\s+%s\s+is.*?end' % mod, t).group(0)
        pt = {m.group(1): {'in': 'input', 'out': 'output', 'inout': 'inout'}[m.group(2).lower()] for m in re.finditer(r'(?i)(\w+)\s*:\s*(in|out|inout)\s+std_logic', t)}
    else:
        t = pp(t, defs) if mod != 'hps_io' else t
        t = re.sub(r'//[^\n]*', '', t); t = t[re.search(r'\bmodule\s+%s\b' % mod, t).start():]
        t = t[:t.index(');')]; pt = ports_of(t)
        for m in re.finditer(r'(?m)^\s*(input|output|inout)\b([^\n]*,[^\n]*)$', t):     # several names on one line
            for n in re.findall(r'(\w+)\s*(?=,|$)', re.sub(r'\[[^\]]*\]', '', m.group(2))): pt.setdefault(n, m.group(1))
    for m in re.finditer(r'(?m)^\s*%s\b\s*(?:#\s*\((?:[^()]|\([^()]*\))*\))?\s*(\w+)\s*\(' % mod, s):
        insts[mod] = insts.get(mod, 0) + 1
        d, k = 1, m.end()
        while d: d += {'(': 1, ')': -1}.get(s[k], 0); k += 1
        body = s[m.end():k - 1]; con = {}
        for c in re.finditer(r'\.(\w+)\s*\(((?:[^()]|\((?:[^()]|\([^()]*\))*\))*)\)', body): con[c.group(1)] = c.group(2).strip()
        star = '.*' in body
        for n in con:
            if n not in pt: bad.append('Aquarius.sv: %s has no port %s' % (mod, n))
        for n, dr in pt.items():
            e = con.get(n, n if star else None)
            if star and n not in con and n not in decl and n not in emu: bad.append('Aquarius.sv: %s (.*): no net named %s' % (mod, n)); continue
            if star and n not in con and decl.get(n, 0) > m.start(): bad.append('Aquarius.sv: %s (.*) comes above the declaration of %s' % (mod, n))
            if dr != 'input' and e and re.fullmatch(r'\w+(\[[\w:]+\])?', e): driven.add(e.split('[')[0])
            elif dr != 'input' and e: bad.append('Aquarius.sv: %s.%s, an output, is connected to %s' % (mod, n, e))
            if e in decl: used[e] = used.get(e, 0) + 1
            if dr == 'input' and not e: unconn.append('%s %s.%s' % (mod, m.group(1), n))
for n in decl:
    if n not in driven: bad.append('Aquarius.sv: nothing drives %s' % n)
for n, d in emu.items():
    if d == 'output' and n not in driven: bad.append('Aquarius.sv: nothing drives the port %s' % n)
check(not bad and len(decl) > 60, 'Aquarius.sv, DE25 text: %d names, each declared above its use and driven' % len(decl), '\n     '.join([''] + bad))
want = dict.fromkeys(MODS, 1); want.update(gen_dpram=4, pad=2)
check(insts == want, 'Aquarius.sv: all %d instances read' % sum(want.values()), str(insts))
core = [u for u in unconn if not u.startswith('hps_io ')]
check(not core, 'every input of every core instance is connected', ' '.join(core))
print('note inputs of hps_io left open, as on the DE10: %s' % ' '.join(u.split('.')[1] for u in unconn if u.startswith('hps_io ')))
for p, n in (('rtl/tape.v', 8), ('rtl/video.v', 15), ('rtl/ym2149.sv', 30), ('rtl/pad.v', 6)):
    bad = []
    _, d2, _, _, dr2 = lint(p, {}, None)
    t = pp(here(p), defs)
    if p == 'rtl/video.v': dr2.add('char_data')               # char_rom's output
    bad += ['nothing drives ' + x for x in d2 if x not in dr2 and x not in ('hs', 'vs')]    # hs, vs: never used, upstream's
    check(not bad and len(d2) >= n, '%s: %d names, each declared above its use and driven' % (p, len(d2)), '\n     '.join([''] + bad))
# 5
def qip(p, d):
    return [(d + '/' if d else '') + x for x in re.findall(r'_FILE\s+(?:\[file join \$::quartus\(qip_path\) )?([\w./]+)', here(p))]
norm = lambda x: re.sub(r'[^/]+/\.\./', '', x)
de10 = [x for f in qip('files.qip', '') for x in (qip(f, 'rtl/T80') if f.endswith('.qip') else [f])]
de25 = [norm(x) for x in qip('de25/files_de25.qip', 'de25')]
REPL = {'rtl/gen_dpram.vhd': 'de25/rtl/gen_dpram_a5.sv', 'rtl/T80/T80pa.vhd': None}
REPL.update({k: 'de25/rtl/' + v[0] for k, v in COPIES.items()})
left = [f for f in de10 if REPL.get(f, f) is not None and REPL.get(f, f) not in de25] + [f for f in de25 if f in REPL]
check(len(de10) > 10 and not left, 'files.qip: %d files, each listed or replaced in de25/files_de25.qip' % len(de10), ' '.join(left))
users = [f for f in de10 if f != 'rtl/T80/T80pa.vhd' and 't80pa' in here(f).lower()]
check(not users, 'T80pa.vhd, left out, is used by nothing', ' '.join(users))
# 6
VHD = {'T80s', 'main_rom', 'char_rom', 'Pla1', 'PS2_to_matrix'}        # aquarius_vhdl.sh's core.v
NOT = KW | set("""assert signed unsigned task function return repeat while forever wait generate endgenerate initial genvar automatic static
int bit byte string real event unique priority typedef struct packed enum void disable fork join join_none foreach break continue supply0 supply1 time always_ff not and or""".split())
def modules(t):
    t = re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"', ' ', t, flags=re.S)
    t = re.sub(r'(?m)^\s*`.*$', '', t)                                    # both sides of every condition: more names, never fewer
    par = r'\((?:[^()]|\((?:[^()]|\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\))*\))*\)'
    use = set(re.findall(r'(?:^|[;)]|\bbegin|\bend|\belse|\bendgenerate|\bgenerate|:\s*\w+)\s*(?<!\w)([A-Za-z_]\w*)\b(?:\s*#\s*' + par + r'\s*|\s+)[A-Za-z_]\w*\s*\((?=\s*[.)\w{~])', t))
    return set(re.findall(r'\bmodule\s+(\w+)', t)), use - NOT
def bench(name, texts, known, more=()):
    have, use = set(known), set()
    for t in texts: h, u = modules(t); have |= h; use |= u
    for t in more: have |= modules(t)[0]
    check(use and not use - have, '%s: its files define all %d modules they use' % (name, len(use)), ' '.join(sorted(use - have)))
ram = here('de25/rtl/ram_a5.sv'); tdp = re.search(r'(?ms)^module a5_tdp .*?^endmodule', ram).group(0)
def listed(sh): return [f for f in dict.fromkeys(re.findall(r'(?<![\w/$])((?:[\w]+/)*\w+\.s?v)(?!\w)', re.sub(r'(?m)^\s*#.*$', '', here(sh)))) if os.path.exists(f) and f != 'de25/rtl/ram_a5.sv']
# de25_stubs.sv names the PLL guard's model under a macro that only the framework's own bench sets
bench('aquarius_core.sh', [here(f) for f in listed('tb/de25/aquarius_core.sh')] + [tdp], VHD, [here('tb/de25/pll_guard_model.sv')])
bench('aquarius_ram.sh', [here(f) for f in listed('tb/de25/aquarius_ram.sh')] + [tdp], ())
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
hdl = [x.value for x in qfiles.parse('Aquarius_DE25.qsf') if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
own = [f for f in hdl if not f.startswith(('sys/', 'de25/')) or f.startswith('de25/rtl/')]         # sys/ is the framework's top.sh's
bench('aquarius_top.sh', [here(f) for f in own], VHD, [here(f) for f in hdl + ['tb/de25/de25_stubs.sv', 'tb/de25/aquarius_top.sh']])
print('%s aquarius_src.sh: %d checks, %d failures (base %s)' % ('PASS' if not fails else 'FAIL', checks, fails, BASE))
sys.exit(1 if fails else 0)
PYEOF

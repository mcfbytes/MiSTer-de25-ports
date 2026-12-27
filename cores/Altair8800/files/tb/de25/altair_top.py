#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# altair_top.sh's judge: de25_top in Verilator, emu in slang and yosys. Every finding in the core's own files is a failure
# unless tb/de25/altair_top.allow names it (CODE FILE text # reason); an allowance that matches nothing is a failure too.
import concurrent.futures, os, re, shutil, subprocess, sys

O = os.path.abspath(sys.argv[1])
CORE = re.compile(r'^(Altair8800\.sv|rtl/|de25/rtl/)')
ANY = {'IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'PINNOTFOUND', 'BLKANDNBLK', 'MODDUP'}   # in any file
OWN = {'WIDTHTRUNC', 'WIDTHEXPAND', 'WIDTHXZEXPAND', 'WIDTH', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'PINMISSING',
       'PINCONNECTEMPTY', 'SELRANGE'}                     # in the core's files
FILES = open(O + '/files').read().split()
DEFS = open(O + '/defs').read().split()
# altera_syncram as a black box: yosys has no use for its contents
STUB = '(* blackbox *) module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output locked); endmodule\n'

# name, file, text, its replacement, the finding it must cause
A = 'rtl/core/altair.sv'
END = r'\nendmodule\s*\Z'
FAULTS = [
    ('a net above its declaration', A, END, '\nwire zz_a = zz_b;\nwire zz_b = clk;\nendmodule\n', r"^SLANG rtl/core/altair\.sv .*'zz_b' used before"),
    ('an undeclared net', A, END, '\nassign zz_c = clk;\nendmodule\n', r'^(IMPLICIT|SLANG) rtl/core/altair\.sv .*zz_c'),
    ('a second driver', A, END, '\nassign boot = clk;\nendmodule\n', r'^YOSYS .*conflicting.*boot'),
    ('an undriven net', A, r'\n  assign examine_en = [^;]*;', '\n', r'^(YOSYS|UNDRIVEN) .*examine_en'),
    ('a truncated input', A, END, '\nwire [3:0] zz_d = idata;\nendmodule\n', r'^WIDTHTRUNC rtl/core/altair\.sv'),
    ('an open input', 'Altair8800.sv', r'\.ready_in\(ready_in\)', '.ready_in()', r"^PINCONNECTEMPTY Altair8800\.sv .*'ready_in'"),
    ('a missing input', 'Altair8800.sv', r'\n \.hold_in\(hold_in\),', '\n', r"^PINMISSING Altair8800\.sv .*'hold_in'"),
    ('a net assigned in an always block', 'rtl/display/front_panel.sv', r'logic useSpriteColor;', 'wire useSpriteColor;', r'^(SLANG|PROCASSWIRE) rtl/display/front_panel\.sv'),
    ('a latch', A, END, '\nreg zz_e;\nalways @(*) if (idata[0]) zz_e = clk;\nendmodule\n', r'^LATCH rtl/core/altair\.sv .*zz_e'),
    ('a loop', A, END, '\nwire zz_f, zz_g;\nassign zz_f = ~zz_g & clk;\nassign zz_g = zz_f | idata[1];\nendmodule\n', r'^(YOSYS|UNOPTFLAT) .*(loop|Circular)'),
]


def sh(cmd, log, src):
    with open(log, 'w') as f:
        subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
    t = open(log, errors='replace').read()          # slang prints paths relative to the working directory
    return t.replace(src + '/', '').replace(os.path.relpath(src) + '/', '')


def read(src, out):
    """every finding of the three tools for the copies in src, as 'CODE FILE text'"""
    os.makedirs(out, exist_ok=True)
    files = [f.replace(O + '/src/', src + '/') for f in FILES]
    inc = ['-I' + O, '-I.', '-I' + src + '/rtl', '-Irtl', '-Isys/de25', '-Isys']
    found = []
    t = sh(['verilator', '--lint-only', '--no-timing', '-Wall', '-Wno-fatal', '-Wno-DECLFILENAME', '-Wno-UNUSEDSIGNAL', '-Wno-UNUSEDPARAM']
           + DEFS + inc + ['--top-module', 'de25_top', 'tb/de25/hps_subsys_bfm.sv', O + '/fw_stubs.sv', O + '/pll_core.sv', 'tb/de25/altair_models.sv']
           + files + [O + '/ascal.v'], out + '/lint.log', src)
    lines = t.split('\n')
    if '%Warning' not in t:
        found.append('ERROR - verilator said nothing: ' + t[-300:])
    for i, l in enumerate(lines):
        m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:([^:\s]+):\d+:\d+: )?(.*)', l)
        if not m:
            continue
        kind, code, f, msg = m.group(1), m.group(2) or 'ERROR', m.group(3) or '-', m.group(4)
        if kind == 'Warning' and code not in ANY and not (code in OWN and CORE.match(f)):
            continue
        if code == 'PINMISSING':        # open outputs are harmless: the port's own line says which it is
            port = next((x for x in lines[i + 1:i + 9] if re.match(r'\s*\d+ \|\s*(input|output|inout)\b', x)), '')
            if re.search(r'\|\s*output\b', port):
                continue
        found.append('%s %s %s' % (code, f, msg))
    t = sh(['yosys', '-m', 'slang', '-p', 'read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu ' + ' '.join(
           DEFS + inc + files + ['tb/de25/altair_models.sv', O + '/fw_stubs.sv', O + '/pll_core.sv'])], out + '/slang.log', src)
    if not re.search(r'Build (succeeded|failed)', t):
        found.append('ERROR - slang did not run: ' + t[-300:])
    for m in re.finditer(r'(?m)^(\S+?):\d+:\d*:? ?(?:ERROR|error): (.*)', t):
        if CORE.match(m.group(1)):
            found.append('SLANG %s %s' % m.groups())
    open(out + '/box.sv', 'w').write(STUB)
    t = sh(['yosys', '-m', 'slang', '-p', 'read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --error-limit 0 --keep-hierarchy --blackboxed-module video_freak --top emu '
           + ' '.join(DEFS + inc + files + [O + '/rambox.sv', out + '/box.sv'])
           + '; hierarchy -check -top emu; proc; check; flatten; techmap; check'], out + '/yosys.log', src)
    if t.count('Found and reported') < 2:
        found.append('ERROR - yosys did not finish: ' + ' '.join(re.findall(r'.*ERROR.*', t))[-400:])
    t = t[t.find('Executing PROC pass'):]
    for m in re.finditer(r'(?m)^Warning: (.*(?:\n    .*)*)', t):
        s = re.sub(r'\s+', ' ', m.group(1))
        s = re.sub(r'\[\d+(:\d+)?\]', '[]', s)
        found.append('YOSYS emu ' + s.split(': port ')[0])
    return list(dict.fromkeys(found))


allow = []
for l in open('tb/de25/altair_top.allow'):
    if l.strip() and not l.startswith('#'):
        what, _, why = l.rstrip('\n').partition(' # ')
        code, f, text = what.split(' ', 2)
        if not why:
            sys.exit('altair_top: FAIL, no reason: ' + l)
        allow.append([code, f, text, 0])


def left(found, count=False):
    rest = []
    for x in found:
        code, f, text = x.split(' ', 2)
        hit = [a for a in allow if a[0] == code and a[1] == f and a[2] in text]
        if count:
            for a in hit:
                a[3] += 1
        if not hit:
            rest.append(x)
    return rest


found = read(O + '/src', O + '/base')
rest = left(found, True)
bad = len(rest)
for x in rest:
    print('  ' + x[:400])
for a in allow:
    if not a[3]:
        print('  allowance never used: %s %s %s' % tuple(a[:3]))
        bad += 1
print('%s base: %d findings, %d allowed, %d left' % ('FAIL' if bad else 'ok  ', len(found), len(found) - len(rest), len(rest)))
if len(sys.argv) > 2:
    def plant(k):
        name, f, old, new, want = FAULTS[k]
        d = '%s/f%d' % (O, k)
        shutil.rmtree(d, ignore_errors=True)
        shutil.copytree(O + '/src', d + '/src')
        t = open(d + '/src/' + f, encoding='utf-8').read()
        n = len(re.findall(old, t))
        if n != 1:
            return 'FAIL %s: the text is there %d times' % (name, n)
        open(d + '/src/' + f, 'w', encoding='utf-8').write(re.sub(old, lambda _: new, t))
        hit = [x for x in left(read(d + '/src', d)) if x not in rest and re.search(want, x)]
        return 'ok   %s: %s' % (name, hit[0][:150]) if hit else 'FAIL %s: not named' % name
    with concurrent.futures.ThreadPoolExecutor(4) as ex:
        for r in ex.map(plant, range(len(FAULTS))):
            print(r)
            bad += r.startswith('FAIL')
print('altair_top: ' + ('FAIL' if bad else 'PASS'))
sys.exit(1 if bad else 0)

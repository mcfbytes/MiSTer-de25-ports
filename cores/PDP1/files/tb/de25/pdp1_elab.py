#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# pdp1_elab.sh's judge: de25_top in Verilator, emu in slang and yosys. Every finding in the core's own files is a failure
# unless tb/de25/pdp1_elab.allow names it (CODE FILE text # reason); an allowance that matches nothing is a failure too.
import concurrent.futures, os, re, shutil, subprocess, sys

O = os.path.relpath(sys.argv[1])
CORE = re.compile(r'^(PDP1\.sv|src/|de25/rtl/)')
ANY = {'ERROR', 'IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'PINNOTFOUND', 'MODDUP'}          # in any file
OWN = {'WIDTHTRUNC', 'WIDTHEXPAND', 'WIDTHXZEXPAND', 'WIDTH', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'PINMISSING',
       'PINCONNECTEMPTY', 'SELRANGE', 'USEBEFOREDECL'}                 # in the core's files; BLKANDNBLK: see NOTES.md
FILES = open(O + '/files').read().split()
BENCH = open(O + '/bench').read().split()
DEFS = open(O + '/defs').read().split()
END = r'\nendmodule'

# name, file, text, its replacement, the finding it must cause
FAULTS = [
    ('a net above its declaration', 'src/cpu.v', END, '\nwire zz_a = zz_b;\nwire zz_b = rst;\nendmodule', r"^SLANG src/cpu\.v .*'zz_b' used before"),
    ('an undeclared net', 'src/cpu.v', END, '\nassign zz_c = rst;\nendmodule', r'^(IMPLICIT|SLANG) src/cpu\.v .*zz_c'),
    ('a macro of another file', 'src/cpu.v', r'`include "definitions\.v"', '', r'^SLANG src/cpu\.v .*unknown macro'),
    ('a second driver', 'src/cpu.v', END, '\nassign multiply_result = 34\'(rst);\nendmodule', r'^YOSYS .*conflicting.*multiply_result'),
    ('an undriven net', 'src/cpu.v', r'\nassign denominator [^;]*;', '\n', r'^(YOSYS|UNDRIVEN) .*denom'),
    ('the reader switch undriven', 'src/keyboard.v', r"`reader_button <= 1'b0;", '', r"^UNDRIVEN src/keyboard\.v .*console_switches'\[6\]"),
    ('a truncated value', 'src/cpu.v', END, '\nwire [3:0] zz_d = PC;\nendmodule', r'^WIDTHTRUNC src/cpu\.v .*zz_d'),
    ('a narrow net on an output', 'PDP1.sv', r'wire \[11:0\] PC_out, AB_out;', 'wire [11:0] AB_out; wire [7:0] PC_out;', r"^WIDTH\w+ PDP1\.sv .*PC"),
    ('an open input', 'PDP1.sv', r'\.crt_wait\(`menu_crt_wait\)', '.crt_wait()', r"^PINCONNECTEMPTY PDP1\.sv .*'crt_wait'"),
    ('a missing input', 'PDP1.sv', r'\n\s*\.is_char_available\(ioctl_wait\),', '\n', r"^PINMISSING PDP1\.sv .*'is_char_available'"),
    ('a latch', 'src/cpu.v', END, '\nreg zz_e;\nalways @(*) if (rst) zz_e = DI[0];\nendmodule', r'^LATCH src/cpu\.v .*zz_e'),
    ('a loop', 'src/cpu.v', END, '\nwire zz_f, zz_g;\nassign zz_f = ~zz_g & rst;\nassign zz_g = zz_f | DI[1];\nendmodule', r'^(YOSYS|UNOPTFLAT) .*(loop|Circular)'),
]


def sh(cmd, log, src):
    with open(log, 'w') as f:
        subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
    t = open(log, errors='replace').read()
    for d in {src, os.path.abspath(src)}:
        t = t.replace(d + '/', '')
    return t


def read(src, out):
    """every finding of the three tools as 'CODE FILE text'; a file that also lies in src is taken from there"""
    os.makedirs(out, exist_ok=True)
    files = [src + '/' + f if os.path.exists(src + '/' + f) else f for f in FILES]
    inc = ['-I.', '-Isrc', '-I' + O, '-Isys/de25', '-Isys']
    found = []
    t = sh(['verilator', '--lint-only', '--no-timing', '-Wall', '-Wno-fatal', '-Wno-DECLFILENAME', '-Wno-UNUSEDSIGNAL', '-Wno-UNUSEDPARAM']
           + DEFS + inc + ['--top-module', 'de25_top'] + BENCH + files, out + '/lint.log', src)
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
        if code == 'WIDTHEXPAND' and 'port connection' not in msg:
            continue                    # an operand filled up with zeros, as the language says
        text = next((x for x in (re.match(r'\s*\d+ \| ?(.*)', y) for y in lines[i + 1:i + 6]) if x), None)
        found.append('%s %s %s @ %s' % (code, f, msg, ' '.join(text.group(1).split()) if text else ''))
    t = sh(['yosys', '-m', 'slang', '-p', 'read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu ' + ' '.join(
           DEFS + inc + files + BENCH[:2])], out + '/slang.log', src)
    if not re.search(r'Build (succeeded|failed)', t):
        found.append('ERROR - slang did not run: ' + t[-300:])
    for m in re.finditer(r'(?m)^(\S+?):\d+:\d*:? ?(?:ERROR|error): (.*)', t):
        if CORE.match(m.group(1)):
            found.append('SLANG %s %s' % m.groups())
    # yosys refuses a register written by both = and <=, as cpu.v's are: its copy has = only. The drivers are the same.
    k = next(i for i, f in enumerate(files) if f.endswith('src/cpu.v'))
    c, n = re.subn(r'<=', '=', open(files[k], encoding='utf-8').read())
    if n < 90:
        found.append('ERROR - cpu.v has changed')
    open(out + '/cpu.v', 'w', encoding='utf-8').write(c)
    files[k] = out + '/cpu.v'
    t = sh(['yosys', '-m', 'slang', '-p', 'read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --error-limit 0 --keep-hierarchy '
            '--blackboxed-module video_freak --blackboxed-module altera_syncram --blackboxed-module de25_pll_core --top emu '
            + ' '.join(DEFS + inc + files + BENCH[:2]) + '; hierarchy -check -top emu; proc; check; flatten; techmap; check'], out + '/yosys.log', src)
    if t.count('Found and reported') < 2:
        found.append('ERROR - yosys did not finish: ' + ' '.join(re.findall(r'.*(?:ERROR|error:).*', t))[-600:])
    t = t[t.find('Executing PROC pass'):]
    for m in re.finditer(r'(?m)^Warning: (.*(?:\n    .*)*)', t):
        s = re.sub(r'\s+', ' ', m.group(1))
        s = re.sub(r'\[\d+(:\d+)?\]', '[]', s)
        found.append('YOSYS emu ' + s.split(': port ')[0])
    return list(dict.fromkeys(found))


allow = []
for l in open('tb/de25/pdp1_elab.allow'):
    if l.strip() and not l.startswith('#'):
        what, _, why = l.rstrip('\n').partition(' # ')
        code, f, text = what.split(' ', 2)
        if not why:
            sys.exit('pdp1_elab: FAILED, no reason: ' + l)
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


found = read(O + '/none', O + '/base')
rest = left(found, True)
bad = len(rest)
for x in rest:
    print('  ' + x[:300])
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
        os.makedirs(os.path.dirname(d + '/src/' + f))
        t = open(f, encoding='utf-8').read()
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
print('pdp1_elab: ' + ('FAILED' if bad else 'PASSED'))
sys.exit(1 if bad else 0)

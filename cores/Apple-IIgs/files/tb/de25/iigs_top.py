#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# iigs_top.sh's judge: de25_top in Verilator, emu in slang and yosys. Every finding in the core's own files is a failure
# unless tb/de25/iigs_top.allow names it (CODE FILE text # reason); an allowance that matches nothing is a failure too.
import concurrent.futures, os, re, shutil, subprocess, sys

O = os.path.abspath(sys.argv[1])
CORE = re.compile(r'^(Apple-IIgs\.sv|rtl/|de25/rtl/)')
ANY = {'IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'PINNOTFOUND', 'BLKANDNBLK', 'MODDUP'}   # in any file
OWN = {'WIDTHTRUNC', 'WIDTHEXPAND', 'WIDTHXZEXPAND', 'WIDTH', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'PINMISSING',
       'PINCONNECTEMPTY', 'SELRANGE'}                     # in the core's files
FILES = open(O + '/files').read().split()
DEFS = open(O + '/defs').read().split()
STUB = '(* blackbox *) module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output outclk_3, output locked); endmodule\n'

# name, file, text, its replacement, the finding it must cause, the tool that must say it
I, T = 'rtl/iigs.sv', 'Apple-IIgs.sv'
END = r'\nendmodule'
FAULTS = [
    ('a net above its declaration', I, END, '\nwire zz_a = zz_b;\nwire zz_b = phi2;\nendmodule', r"^SLANG rtl/iigs\.sv .*'zz_b' used before", 'S'),
    ('an undeclared net', I, END, '\nassign zz_c = phi2;\nendmodule', r'^IMPLICIT rtl/iigs\.sv .*zz_c', 'V'),
    ('a second driver', I, END, '\nassign ssc_card_irq = phi2;\nendmodule', r'^YOSYS .*conflicting.*ssc_card_irq', 'Y'),
    ('an undriven net', T, r'\nassign clk_vid = clk_28;', '\n', r'^(YOSYS|UNDRIVEN) .*clk_vid', 'Y'),
    ('a truncated input', I, END, '\nwire [3:0] zz_d = cpu_dout;\nendmodule', r'^WIDTHTRUNC rtl/iigs\.sv', 'V'),
    ('an open input', T, r"\.serial_loopback\(1'b0\)", '.serial_loopback()', r"^PINCONNECTEMPTY Apple-IIgs\.sv .*'serial_loopback'", 'V'),
    ('a missing input', T, r"\n\s*\.serial_loopback\(1'b0\),", '\n', r"^PINMISSING Apple-IIgs\.sv .*'serial_loopback'", 'V'),
    ('a latch', I, END, '\nreg zz_e;\nalways @(*) if (cpu_dout[0]) zz_e = phi2;\nendmodule', r'^LATCH rtl/iigs\.sv .*zz_e', 'V'),
    ('a loop', I, END, '\nwire zz_f, zz_g;\nassign zz_f = ~zz_g & phi2;\nassign zz_g = zz_f | cpu_dout[1];\nendmodule', r'^(YOSYS|UNOPTFLAT) .*(loop|Circular)', 'Y'),
]


# the direction of every port name in the project's files: an open pin is harmless only where the name is always an output
def ports():
    d = {}
    for f in FILES:
        t = re.sub(r'//[^\n]*|/\*.*?\*/', '', open(f, encoding='latin-1').read(), flags=re.S)
        for m in re.finditer(r'\b(input|output|inout)\b(?=([^;)]*))', t):
            for n in re.findall(r'(\w+)\s*(?:=[^,]*)?(?:,|$|\s+$)', re.split(r'\b(?:input|output|inout)\b', m.group(2))[0]):
                d.setdefault(n, set()).add(m.group(1))
    return d


PORTS = ports()


def sh(cmd, log, src):
    with open(log, 'w') as f:
        subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
    t = open(log, errors='replace').read()          # slang prints paths relative to the working directory
    return t.replace(src + '/', '').replace(os.path.relpath(src) + '/', '')


def read(src, out, tools='VSY', deep=True):
    """every finding of the tools (Verilator, slang, yosys) for the copies in src, as 'CODE FILE text'"""
    os.makedirs(out, exist_ok=True)
    files = [f.replace(O + '/src/', src + '/') for f in FILES]
    inc = ['-I' + O, '-I.', '-I' + src + '/rtl', '-Irtl', '-Isys/de25', '-Isys']
    found = []
    t = '%Warning' if 'V' not in tools else sh(['verilator', '--lint-only', '--no-timing', '-Wall', '-Wno-fatal', '-Wno-DECLFILENAME', '-Wno-UNUSEDSIGNAL', '-Wno-UNUSEDPARAM']
           + DEFS + inc + ['--top-module', 'de25_top', 'tb/de25/hps_subsys_bfm.sv', O + '/fw_stubs.sv', O + '/pll_core.sv']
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
        m = re.search(r"empty reference: '(\w+)'", msg)
        if code == 'PINCONNECTEMPTY' and m and PORTS.get(m.group(1)) == {'output'}:
            continue
        found.append('%s %s %s' % (code, f, msg))
    t = 'Build succeeded' if 'S' not in tools else sh(['yosys', '-m', 'slang', '-p', 'read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu ' + ' '.join(
           DEFS + inc + files + [O + '/pll_core.sv'])], out + '/slang.log', src)
    if not re.search(r'Build (succeeded|failed)', t):
        found.append('ERROR - slang did not run: ' + t[-300:])
    for m in re.finditer(r'(?m)^(\S+?):\d+:\d*:? ?(?:ERROR|error): (.*)', t):
        if CORE.match(m.group(1)):
            found.append('SLANG %s %s' % m.groups())
    # yosys-slang refuses the RAM style on the framework's register file, which it reads as a variable: a copy without it
    iir = re.sub(r'\(\*\s*ramstyle[^*]*\*\)', '', open('sys/iir_filter.v').read())
    open(out + '/iir_filter.v', 'w').write(iir)
    files = [out + '/iir_filter.v' if f == 'sys/iir_filter.v' else f for f in files]
    open(out + '/box.sv', 'w').write(STUB)
    if 'Y' not in tools:
        return list(dict.fromkeys(found))
    t = sh(['yosys', '-m', 'slang', '-p', 'read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 200000 --error-limit 0 --keep-hierarchy --blackboxed-module video_freak --top emu '
           + ' '.join(DEFS + inc + files + [out + '/box.sv'])
           + '; hierarchy -check -top emu; proc; check' + ('; flatten; techmap; check' if deep else '')], out + '/yosys.log', src)
    if t.count('Found and reported') < 1 + deep:
        found.append('ERROR - yosys did not finish: ' + ' '.join(re.findall(r'.*ERROR.*', t))[-400:])
    t = t[t.find('Executing PROC pass'):]
    for m in re.finditer(r'(?m)^Warning: (.*(?:\n    .*)*)', t):
        s = re.sub(r'\s+', ' ', m.group(1))
        s = re.sub(r'\[\d+(:\d+)?\]', '[]', s)
        found.append('YOSYS emu ' + s.split(': port ')[0])
    return list(dict.fromkeys(found))


allow = []
for l in open('tb/de25/iigs_top.allow'):
    if l.strip() and not l.startswith('#'):
        what, _, why = l.rstrip('\n').partition(' # ')
        code, f, text = what.split(' ', 2)
        if not why:
            sys.exit('iigs_top: FAIL, no reason: ' + l)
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
        name, f, old, new, want, tool = FAULTS[k]
        d = '%s/f%d' % (O, k)
        shutil.rmtree(d, ignore_errors=True)
        shutil.copytree(O + '/src', d + '/src')
        t = open(d + '/src/' + f, encoding='utf-8').read()
        n = len(re.findall(old, t))
        if n != 1:
            return 'FAIL %s: the text is there %d times' % (name, n)
        open(d + '/src/' + f, 'w', encoding='utf-8').write(re.sub(old, lambda _: new, t))
        hit = [x for x in left(read(d + '/src', d, tool, False)) if x not in rest and re.search(want, x)]
        return 'ok   %s: %s' % (name, hit[0][:150]) if hit else 'FAIL %s: not named' % name
    with concurrent.futures.ThreadPoolExecutor(3) as ex:
        for r in ex.map(plant, range(len(FAULTS))):
            print(r)
            bad += r.startswith('FAIL')
print('iigs_top: ' + ('FAIL' if bad else 'PASS'))
sys.exit(1 if bad else 0)

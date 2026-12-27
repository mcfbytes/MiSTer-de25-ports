#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/atom_elab.sh's text work: `lists` the project's files and macros, `wrap` GHDL's netlists behind the names,
# parameters and port spelling the Verilog uses, `judge` Verilator's log.
import os
import re
import sys
STEP, O = sys.argv[1:3]
FAULTED = {f: O + '/f/' + f for f in [os.environ.get('FILE', '')] if os.environ.get('FAULT')}
CORE = re.compile(r'(AcornAtom\.sv|rtl/|de25/rtl/pll)')
BAD = {'IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND'}
NOTE = {'PINMISSING', 'PINCONNECTEMPTY', 'WIDTHTRUNC', 'WIDTHEXPAND'}
ALWAYS = {'IMPLICIT', 'MULTIDRIVEN', 'PINNOTFOUND', 'MODDUP', 'PROCASSWIRE'}     # in every file


def read(p):
    with open(p, errors='replace') as fh:
        return fh.read()


def write(p, t):
    with open(p, 'w') as fh:
        fh.write(t)


def qip(kind):
    out = []
    for q in ('de25/de25.qip', 'de25/files_de25.qip'):
        for m in re.finditer(r'^set_global_assignment\s+-name\s+(\w+)\s+\[file join \$::quartus\(qip_path\) (\S+)', read(q), re.M):
            if re.fullmatch(kind, m.group(1)):
                out.append(('de25/' + m.group(2)).replace('de25/../', ''))
    return out


def lists():
    vhdl = [f for f in qip('VHDL_FILE') if f.startswith(('rtl/', 'de25/rtl/')) and not f.endswith('/ram_a5.vhd')]
    ver = qip('(SYSTEM)?VERILOG_FILE')
    macros = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', read('AcornAtom_DE25.qsf'), re.M)
    ps = re.search(r'^PIX_TX_PS=(\d+)$', read('de25/ip/make-ip.sh'), re.M).group(1)
    assert len(vhdl) == 50 and 'AcornAtom.sv' in ver and 'sys/de25/sys_top_de25.sv' in ver and macros, 'file lists not read'
    write(O + '/vhdl', '\n'.join(vhdl) + '\n')
    bench = ['tb/de25/de25_stubs.sv', 'tb/de25/hps_subsys_bfm.sv', 'tb/de25/atom_models.sv', O + '/netlists.v', O + '/wrap.sv']
    write(O + '/verilog.f', '\n'.join(['+define+' + m for m in macros] + ['+define+DE25_PIX_TX_PS=' + ps] + bench + ver) + '\n')
    print('atom_elab: %d macros, %d Verilog and %d VHDL files' % (len(macros), len(ver), len(vhdl)))


def wrap():
    params = {'ascal': 'RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", '
                       'FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304',
              'atomfpga_core': ''}
    name = {'atomfpga_core': 'AtomFpga_Core'}
    # the spelling of a port is the instance's: VHDL has no case, Verilog has
    use = {'atomfpga_core': re.search(r'^AtomFpga_Core AcornAtom\s*\((.*?)^\);', read('AcornAtom.sv'), re.M | re.S).group(1)}
    # the core's VHDL instantiates these Verilog modules: GHDL writes their ports in lower case
    inner = {'keyboard': 'rtl/keyboard.sv', 'godil_vga80': 'rtl/godil_vga80.sv', 'sid6581': 'rtl/SID/sid_6581.v'}
    nets, wraps, ours = {}, [], []                          # ours: the modules of the core's VHDL, for judge()
    for e, par in params.items():
        s = read('%s/%s.v' % (O, e))
        if e != 'ascal':                                    # SystemVerilog's keywords, as verilator/tools/ghdl_synth.sh
            s = re.sub(r'\b(do|config|break)\b', r'\1_v', s)
            # GHDL 7 writes an open `inout` as a constant; these two are the AVR's unused ports
            s, n = re.subn(r"\.(port[cf])\(8'bX\)", r'.\1()', s)
            assert n in (0, 2), 'the open ports of the AVR'
        for mod, src in inner.items() if e != 'ascal' else ():
            case = {u.lower(): u for u in re.findall(r'\w+', re.search(r'(?s)\bmodule\s+%s\b(.*?)\);' % mod, read(src)).group(1))}
            s, n = re.subn(r'(?ms)^\s*%s\s+\w+\s*\(.*?\);' % mod,
                           lambda m: re.sub(r'\.(\w+)', lambda q: '.' + case.get(q.group(1), q.group(1)), m.group(0)), s)
            assert n == 1, 'no instance of %s in the netlist' % mod
        s = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', s)    # GHDL 7 writes \a.b , the name yosys makes when it flattens
        s = re.sub(r'(?mi)^module %s\b' % e, 'module %s_nl' % e, s, count=1)
        hdr = re.search(r'(?m)^module %s_nl\s*\((.*?)\);' % e, s, re.S).group(1)
        ports = [(m.group(1), m.group(2) or '', m.group(3))
                 for m in re.finditer(r'(input|output)\s+(?:wire\s+)?(\[[^]]+\])?\s*(\w+)', hdr)]
        assert ports, 'no ports read from the netlist of ' + e
        spell = {u.lower(): u for u in re.findall(r'\.(\w+)', use.get(e, ''))}
        wraps.append('module %s%s (\n%s);\n%s_nl nl(%s);\nendmodule\n' % (
            name.get(e, e), ' #(parameter %s)' % par if par else '',
            ',\n'.join('  %s wire %s %s' % (d, r, spell.get(n.lower(), n)) for d, r, n in ports), e,
            ', '.join('.%s(%s)' % (n, spell.get(n.lower(), n)) for _, _, n in ports)))
        for m in re.finditer(r'^module (\S+).*?^endmodule', s, re.M | re.S):
            assert nets.setdefault(m.group(1), m.group(0)) == m.group(0), 'two texts of ' + m.group(1)
            if e != 'ascal':
                ours.append(m.group(1))
        if e != 'ascal':
            ours.append(name.get(e, e))
    write(O + '/netlists.v', '\n'.join(nets.values()) + '\n')
    write(O + '/wrap.sv', '\n'.join(wraps))
    write(O + '/vhdl_modules', '\n'.join(ours) + '\n')


def module_at(f, n):
    names = re.findall(r'^module (\w+)', '\n'.join(read(f).split('\n')[:n]), re.M)
    return names[-1] if names else ''


def de25_lines(f):
    """the numbers of the lines that only the DE25-Nano's build reads"""
    out, stack = set(), []
    for n, ln in enumerate(read(f).split('\n'), 1):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b\s*(\w*)', ln)
        if m and m.group(1) in ('ifdef', 'ifndef'):
            stack.append(m.group(1) == 'ifdef' if m.group(2) == 'MISTER_DE25' else None)
        elif m and m.group(1) == 'else':
            stack[-1] = None if stack[-1] is None else not stack[-1]
        elif m:
            stack.pop()
        elif True in stack:
            out.add(n)
    return out


def judge():
    ours = set(read(O + '/vhdl_modules').split())
    allow = [ln.split('~') + [0] for ln in read('tb/de25/atom_elab.allow').split('\n') if ln.strip() and ln[0] != '#']
    upstream = 0                                            # widths inside upstream's own expressions
    lines = {}
    found = []                                              # (tag, file, line, text, judged)
    log = read(O + '/lint.log').replace(O + '/f/', '')
    items = re.split(r'(?m)^(?=%(?:Error|Warning))', log)
    for it in items[1:]:
        m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', it)
        if 'Exiting due to' in it:
            continue
        kind, tag, f, n, text = m.groups()
        core = bool(f and CORE.match(f))
        if f in (O + '/netlists.v', O + '/wrap.sv'):
            mod = module_at(f, int(n))
            core = mod in ours
            f = 'vhdl:' + mod if core else f
            if core and tag not in BAD:                     # GHDL's own text: its widths are VHDL's, checked by GHDL
                continue
        if tag in ('PINMISSING', 'PINCONNECTEMPTY') and re.search(r'^\s*:?\s*\.*.*\n(?:.*\n)*?.*\boutput\b', it):
            continue                                        # an open output
        # a width inside an expression means the same in every tool; upstream's lines are held to upstream's text by
        # atom_de10_same.py. A port connection, and any line of the DE25's own, is judged
        if core and tag in ('WIDTHTRUNC', 'WIDTHEXPAND') and re.match(r'(Logical )?[Oo]perator ', text) and not f.startswith('de25/'):
            if f not in lines:
                lines[f] = de25_lines(FAULTED.get(f, f))
            if int(n) not in lines[f]:
                upstream += 1
                continue
        if kind == 'Error' or tag in ALWAYS or (core and (tag in BAD or tag in NOTE)):
            found.append((tag or kind, f, n, text))
    open_nets = set()                                       # GHDL: a signal, or a part of one, that nothing drives
    for err in ['analysis.err', 'atomfpga_core.err'] + sorted(x for x in os.listdir(O) if x.startswith('unit_')):
        for f, n, text in re.findall(r'(?m)^(\S+?):(\d+):\d+:warning: (no assignment for .*|.*never assigned.*|.*(?:latch|loop).*)', read(O + '/' + err).replace(O + '/f/', '')):
            open_nets.add(('GHDL', f, n, text))
    found += sorted(open_nets)
    if len(items) < 20:
        found.append(('Error', '', 0, 'Verilator printed no warnings: did it run?'))
    # a port made by the netlist wrapper has no file of its own
    log = read(O + '/slang.log').replace(O + '/f/', '')
    if not re.search(r'(?m)^Build (succeeded|failed)', log):
        found.append(('slang', '', 0, 'did not run: ' + log[-300:]))
    for f, n, text in re.findall(r'(?m)^(\S+?):(\d+): ERROR: (.*)', log):
        found.append(('slang', f, n, text))
    for top in ('emu', 'keyboard', 'godil_vga80', 'sid6581'):
        log = read(O + ('/yosys.log' if top == 'emu' else '/yosys_%s.log' % top)).replace(O + '/f/', '')
        if not re.search(r'(?m)^Found and reported \d+ problems', log):
            found.append(('yosys', top, 0, 'did not reach its check: ' + ' '.join(re.findall(r'(?m)^.*ERROR.*', log))[-600:]))
        said = {re.sub(r' \[\d+(:\d+)?\]', '', x) for x in re.findall(r'(?m)^Warning: (.*(?:driver|logic loop|conflict).*)', log)}
        found += [('yosys', top, 0, x) for x in sorted(said)]
    fail = passed = 0
    for tag, f, n, text in found:
        hit = [a for a in allow if a[0] == f and a[1] == tag and re.search(a[2], text)]
        if hit:
            hit[0][-1] += 1
            passed += 1
            continue
        fail += 1
        print('FAIL %s %s:%s: %s' % (tag, f, n, text[:230]))
    for a in allow:
        if not a[-1]:
            fail += 1
            print('FAIL stale entry in atom_elab.allow: ' + '~'.join(a[:3]))
    print('%s: atom_elab, %d allowed, %d widths inside upstream\'s expressions, %d failures' % ('FAILED' if fail else 'PASSED', passed, upstream, fail))
    sys.exit(1 if fail else 0)


{'lists': lists, 'wrap': wrap, 'judge': judge}[STEP]()

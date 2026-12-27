#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/zxn_elab.sh's text work: `lists` the project's files and macros, `wrap` GHDL's netlists behind the names,
# parameters and port spelling the Verilog uses, `judge` Verilator's log.
import os
import re
import subprocess
import sys
STEP, O = sys.argv[1:3]
CORE = re.compile(r'(ZXNext\.sv|rtl/|de25/rtl/(?:pll|zxn_mlab_a5|sdram_a5)\.sv)')
BAD = {'IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'PINMISSING', 'PINCONNECTEMPTY',
       'WIDTHTRUNC', 'WIDTHEXPAND'}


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
    vhdl = [f for f in qip('VHDL_FILE') if f.startswith(('rtl/', 'de25/rtl/')) and f != 'de25/rtl/ram_a5.vhd']
    ver = qip('(SYSTEM)?VERILOG_FILE')
    macros = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', read('ZXNext_DE25.qsf'), re.M)
    ps = re.search(r'^PIX_TX_PS=(\d+)$', read('de25/ip/make-ip.sh'), re.M).group(1)
    assert len(vhdl) == 45 and 'ZXNext.sv' in ver and 'sys/de25/sys_top_de25.sv' in ver and macros, 'file lists not read'
    # this core's PLL has four outputs, the framework's stub one
    stubs, n = re.subn(r'(?ms)^module de25_pll_core\b.*?^endmodule\n', '', read('tb/de25/de25_stubs.sv'))
    assert n == 1, 'de25_pll_core not found in de25_stubs.sv'
    stubs += '''
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire outclk_3, output wire locked);
assign {outclk_0, outclk_1, outclk_2, outclk_3} = {4{refclk}};
assign locked = ~rst;
endmodule
'''
    write(O + '/stubs.sv', stubs)
    bench = [O + '/stubs.sv', 'tb/de25/hps_subsys_bfm.sv', 'tb/de25/zxn_syncram.sv', O + '/netlists.v', O + '/wrap.sv']
    if os.environ.get('FAULT'):
        f, _, ed = os.environ['FAULT'].partition(' ')
        new = subprocess.run(['sed', ed, f], capture_output=True, text=True, check=True).stdout
        files = ver if f in ver else vhdl
        assert new != read(f) and f in files, 'the fault changes nothing'
        os.makedirs(os.path.dirname(O + '/fault/' + f), exist_ok=True)
        write(O + '/fault/' + f, new)
        files[files.index(f)] = O + '/fault/' + f
    write(O + '/vhdl', '\n'.join(vhdl) + '\n')
    write(O + '/verilog.f', '\n'.join(['+define+' + m for m in macros] + ['+define+DE25_PIX_TX_PS=' + ps] + bench + ver) + '\n')
    print('zxn_elab: %d macros, %d Verilog and %d VHDL files' % (len(macros), len(ver), len(vhdl)))


def wrap():
    params = {'ascal': 'RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", '
                       'FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304',
              'zxnext_top': '', 'tzxplayer': 'TZX_MS = 0'}
    # the spelling of a port is the instance's: VHDL has no case, Verilog has
    use = {e: re.search(r'^%s\b[^;]*?\(\n(.*?)^\);' % e, read('ZXNext.sv').replace('\r', ''), re.M | re.S).group(1) for e in ('zxnext_top', 'tzxplayer')}
    nets, wraps, ours = {}, [], []                          # ours: the modules of the core's VHDL, for judge()
    for e, par in params.items():
        s = read('%s/%s.v' % (O, e))
        s, n = re.subn(r'(?mi)^module %s\b' % e, 'module %s_nl' % e, s, count=1)
        assert n == 1, 'no module of ' + e
        hdr = re.search(r'(?m)^module %s_nl\s*\((.*?)\);' % e, s, re.S).group(1)
        ports = [(m.group(1), m.group(2) or '', m.group(3))
                 for m in re.finditer(r'(input|output)\s+(?:wire\s+)?(\[[^]]+\])?\s*(\w+)', hdr)]
        assert ports, 'no ports read from the netlist of ' + e
        spell = {u.lower(): u for u in re.findall(r'\.(\w+)', use.get(e, ''))}
        wraps.append('module %s%s (\n%s);\n%s_nl nl(%s);\nendmodule\n' % (
            e, ' #(parameter %s)' % par if par else '',
            ',\n'.join('  %s wire %s %s' % (d, r, spell.get(n.lower(), n)) for d, r, n in ports), e,
            ', '.join('.%s(%s)' % (n, spell.get(n.lower(), n)) for _, _, n in ports)))
        for m in re.finditer(r'^module (\S+).*?^endmodule', s, re.M | re.S):
            assert nets.setdefault(m.group(1), m.group(0)) == m.group(0), 'two texts of ' + m.group(1)
            if e != 'ascal':
                ours.append(m.group(1))
        if e != 'ascal':
            ours.append(e)
    # yosys refuses an escaped name with [ ] or . in it once it is part of a flattened path
    nets = {k: re.sub(r'\\(\S*[\[\].]\S*)(?=\s)', lambda m: re.sub(r'\W', '_', m.group(1)) + '_x', v) for k, v in nets.items()}
    # Verilog-2005: a netlist has names such as `break`. core_nl.v: the core's part alone, for slang and yosys
    for f, mods in (('/netlists.v', nets), ('/core_nl.v', [m for m in nets if m in ours])):
        write(O + f, '`begin_keywords "1364-2005"\n' + '\n'.join(nets[m] for m in mods) + '\n`end_keywords\n')
    write(O + '/core_wrap.sv', '\n'.join(wraps[1:]))
    write(O + '/wrap.sv', '\n'.join(wraps))
    write(O + '/vhdl_modules', '\n'.join(ours) + '\n')


def module_at(f, n):
    names = re.findall(r'^module (\w+)', '\n'.join(read(f).split('\n')[:n]), re.M)
    return names[-1] if names else ''


def harmless(tag, text, more, vhdl):
    """The classes that lose no bit: a value widened with zeros, a vector taken as `not zero`, an open output."""
    if tag == 'WIDTHEXPAND' and 'port connection' not in text:
        return 'widened'
    if tag == 'WIDTHTRUNC' and re.match(r'Logical operator \w+ expects 1 bit', text):
        return 'taken as not zero'
    if tag == 'PINCONNECTEMPTY' and vhdl:                    # `open`: VHDL has it for outputs and for inputs with a default only
        return 'open output'
    if tag in ('PINMISSING', 'PINCONNECTEMPTY') and re.search(r'\|\s*output\b', more):
        return 'open output'
    return ''


def judge():
    ours = set(read(O + '/vhdl_modules').split())
    allow = [ln.split('|') + [0] for ln in read('tb/de25/zxn_elab.allow').split('\n') if ln.strip() and ln[0] != '#']
    fail = passed = 0
    count = {}

    def bad(f, tag, text, where):
        nonlocal fail, passed
        hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
        if hit:
            hit[0][-1] += 1
            passed += 1
        else:
            fail += 1
            print('FAIL %s %s: %s' % (tag, where, text[:220]))

    lines = read(O + '/lint.log').split('\n')
    for i, ln in enumerate(lines):
        m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', ln)
        if not m or 'Exiting due to' in ln:
            continue
        kind, tag, f, n, text = m.groups()
        f = (f or '').replace(O + '/fault/', '').replace(os.path.relpath(O) + '/fault/', '')
        core = CORE.match(f)
        if f in (O + '/netlists.v', O + '/wrap.sv') and tag in BAD:
            mod = module_at(f, int(n))
            if mod in ours:
                f, core = 'vhdl:' + mod, True
        if kind == 'Warning' and tag != 'IMPLICIT' and not (core and tag in BAD):
            continue
        more = []
        for x in lines[i + 1:]:
            if x[:1] == '%':
                break
            more.append(x)
        h = harmless(tag, text, '\n'.join(more), f.startswith('vhdl:'))
        # GHDL sizes its own netlist, and merges a process's bits into vectors that look like loops to Verilator: yosys looks for loops
        if not h and f.startswith('vhdl:') and tag in ('UNOPTFLAT', 'WIDTHEXPAND', 'WIDTHTRUNC'):
            h = 'VHDL netlist'
        if h:
            count[h] = count.get(h, 0) + 1
            continue
        bad(f, tag or kind, text, '%s:%s' % (f, n))
    # its other messages: the RAMs' Verilog modules, which it cannot know, the memories it found, the sound chip's compares
    quiet = re.compile(r'is not bound|in default configuration|note: found|comparing non-numeric')
    for ln in sorted({x for e in ('zxnext_top', 'tzxplayer') for x in read('%s/%s.err' % (O, e)).split('\n')}):
        m = re.match(r'(\S+?):(\d+):\d+:((?:warning|note|error): .*)', ln.replace(os.getcwd() + '/', '').replace(O + '/fault/', '').replace(os.path.relpath(O) + '/fault/', ''))
        if m and not quiet.search(m.group(3)):
            bad(m.group(1), 'GHDL', m.group(3), m.group(1) + ':' + m.group(2))
    for log, tag, done in (('slang', 'SLANG', r'^Build (succeeded|failed)'), ('yosys', 'YOSYS', r'^Found and reported \d+ problems')):
        t = read('%s/%s.log' % (O, log)).replace(O + '/fault/', '').replace(os.path.relpath(O) + '/fault/', '')
        if not re.search(done, t, re.M):
            fail += 1
            print('FAIL %s did not reach its end: %s' % (log, t[-600:]))
        t = re.sub(r' \[\d+\](?=:$| is used)', '', t, flags=re.M)                      # a bus once, not once a bit
        for ln in sorted(set(t.split('\n'))):
            m = (re.match(r'(\S+?):\d+: ERROR: (.*)', ln) if log == 'slang' else
                 re.match(r'(?:Warning: |ERROR: )()(.*(?:conflicting drivers|conflicting with a constant|no driver|logic loop|ERROR).*)', ln))
            if m:
                bad(m.group(1) or 'emu', tag, m.group(2), ':'.join(ln.split(':')[:2]) if m.group(1) else 'emu')
    for a in allow:
        if not a[-1]:
            fail += 1
            print('FAIL stale entry in zxn_elab.allow: ' + '|'.join(a[:3]))
    print('zxn_elab: harmless by their kind: ' + ', '.join('%d %s' % (v, k) for k, v in sorted(count.items())))
    print('%s: zxn_elab, %d allowed, %d failures' % ('FAILED' if fail else 'PASSED', passed, fail))
    sys.exit(1 if fail else 0)


{'lists': lists, 'wrap': wrap, 'judge': judge}[STEP]()

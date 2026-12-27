#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/c64_elab.sh's text work: `lists` the project's files and macros, `wrap` GHDL's netlists behind the names,
# parameters and port spelling the Verilog uses, `judge` Verilator's log, `drivers` slang's and yosys's.
import re
import sys
STEP, O = sys.argv[1:3]
CORE = re.compile(r'(c64\.sv|rtl/|de25/rtl/)')
BAD = {'IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND'}
WIDTH = {'WIDTHTRUNC', 'WIDTHEXPAND'}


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
    macros = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', read('C64_DE25.qsf'), re.M)
    ps = re.search(r'^PIX_TX_PS=(\d+)$', read('de25/ip/make-ip.sh'), re.M).group(1)
    assert len(vhdl) == 14 and 'c64.sv' in ver and 'sys/de25/sys_top_de25.sv' in ver and macros, 'file lists not read'
    write(O + '/vhdl', '\n'.join(vhdl) + '\n')
    # the framework's stand-ins less its one-output core PLL
    stubs, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', read('tb/de25/de25_stubs.sv'), flags=re.M | re.S)
    assert n == 1
    write(O + '/stubs.sv', stubs)
    bench = [O + '/stubs.sv', 'tb/de25/hps_subsys_bfm.sv', 'tb/de25/c64_clk_models.sv', 'tb/de25/c64_elab_stubs.sv', O + '/netlists.v', O + '/wrap.sv']
    write(O + '/verilog.f', '\n'.join(['+define+' + m for m in macros] + ['+define+DE25_PIX_TX_PS=' + ps] + bench + ver) + '\n')
    print('c64_elab: %d macros, %d Verilog and %d VHDL files' % (len(macros), len(ver), len(vhdl)))


def wrap():
    params = {'ascal': 'RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", '
                       'FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304',
              'fpga64_sid_iec': '', 'video_sync': '', 'iecdrv_via6522': '', 't65': ''}
    name = {'t65': 'T65'}
    # the spelling of a port is the instance's: VHDL has no case, Verilog has
    def inst(e, f):
        return re.search(r'^%s \w+\s*\((.*?)^\s*\);' % e, read(f).replace('\r', ''), re.M | re.S).group(1)
    use = {'t65': inst('T65', 'rtl/iec_drive/c1541_logic.sv'), 'iecdrv_via6522': inst('iecdrv_via6522', 'rtl/iec_drive/c1541_logic.sv'),
           'fpga64_sid_iec': inst('fpga64_sid_iec', 'c64.sv'), 'video_sync': inst('video_sync', 'c64.sv')}
    nets, wraps, ours = {}, [], []                          # ours: the modules of the core's VHDL, for judge()
    for e, par in params.items():
        s = read('%s/%s.v' % (O, e))
        # GHDL writes a component's generics in lower case; the framework's RAM cores spell these in capitals
        s = re.sub(r'\.(abits|bytes|bsize)\(', lambda m: m.group(0).upper(), s)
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
        # one unit synthesised in two netlists may differ in names GHDL made up: then the later one gets a name of its own
        for m in list(re.finditer(r'^module (\S+).*?^endmodule', s, re.M | re.S)):
            if nets.get(m.group(1), m.group(0)) != m.group(0):
                s = re.sub(r'\b%s\b' % re.escape(m.group(1)), '%s_in_%s' % (m.group(1), e), s)
        for m in re.finditer(r'^module (\S+).*?^endmodule', s, re.M | re.S):
            assert nets.setdefault(m.group(1), m.group(0)) == m.group(0), 'two texts of ' + m.group(1)
            if e != 'ascal':
                ours.append(m.group(1))
        if e != 'ascal':
            ours.append(name.get(e, e))
    # Verilog-2005: GHDL makes names such as `break`
    write(O + '/netlists.v', '`begin_keywords "1364-2005"\n' + '\n'.join(nets.values()) + '\n`end_keywords\n')
    write(O + '/wrap.sv', '\n'.join(wraps))
    write(O + '/vhdl_modules', '\n'.join(ours) + '\n')


def module_at(f, n):
    names = re.findall(r'^module (\w+)', '\n'.join(read(f).split('\n')[:n]), re.M)
    return names[-1] if names else ''


def ours_at(f, n):
    """is line n of f the DE25 build's own: in a file of de25/, or in a text that only MISTER_DE25 switches on"""
    if not f.startswith(('c64.sv', 'rtl/')):
        return True
    st = []
    for ln in read(f).split('\n')[:n]:
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b\s*(\w*)', ln)
        if m and m.group(1) == 'endif':
            st.pop()
        elif m and m.group(1) == 'else':
            st[-1] = 'else ' + st[-1]
        elif m:
            st.append(m.group(1) + ' ' + m.group(2))
    return 'ifdef MISTER_DE25' in st or 'else ifndef MISTER_DE25' in st


# A width finding fails if the line is the DE25 build's own and bits are lost: WIDTHTRUNC, but for a vector used as a
# condition, or a net narrower than the port that drives it. On upstream's lines the widths are upstream's (c64_decl.py).
def width_bad(tag, f, n, text):
    if tag == 'WIDTHTRUNC':
        return not text.startswith('Logical operator') and ours_at(f, n)
    return 'port connection' in text and ours_at(f, n)


def judge():
    ours = set(read(O + '/vhdl_modules').split())
    allow = [ln.split('|', 2)[:2] + ln.split('|', 2)[2].rsplit('|', 1) + [0] for ln in read('tb/de25/c64_elab.allow').split('\n') if ln.strip() and ln[0] != '#']
    fail = passed = upstream = opened = 0
    log = read(O + '/lint.log').split('\n')
    for i, ln in enumerate(log):
        m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', ln)
        if not m or 'Exiting due to' in ln:
            continue
        kind, tag, f, n, text = m.groups()
        core = f and CORE.match(f)
        if f in (O + '/netlists.v', O + '/wrap.sv') and tag in BAD:
            mod = module_at(f, int(n))
            if mod in ours:
                f, core = 'vhdl:' + mod, True
        # GHDL merges a process's bits into vectors, so a loop in a netlist is listed, not judged
        if core and tag == 'UNOPTFLAT' and f.startswith('vhdl:'):
            print('note %s %s:%s: %s' % (tag, f, n, text[:160]))
            continue
        if core and tag in WIDTH:
            if not width_bad(tag, f, int(n), text):
                upstream += 1
                continue
            bad = True
        elif core and tag == 'PINMISSING':
            j = i + 1
            while j < len(log) and not log[j].startswith('%'):
                j += 1
            bad = not re.search(r'\|\s*output\b', '\n'.join(log[i + 1:j]))      # an open output is no fault
            opened += not bad
        else:
            bad = kind == 'Error' or tag == 'IMPLICIT' or (core and tag in BAD)
        if bad:
            hit = [a for a in allow if a[0] == f and a[1] == tag and re.search(a[2], text)]
            if hit:
                hit[0][-1] += 1
                passed += 1
                continue
            fail += 1
            print('FAIL %s %s:%s: %s' % (tag or kind, f, n, text[:200]))
    for a in allow:
        if not a[-1]:
            fail += 1
            print('FAIL stale entry in c64_elab.allow: ' + '|'.join(a[:3]))
    print('%s: verilator, %d allowed, %d open outputs, %d width findings that lose no bit or stand in an upstream line, %d failures' % (
        'FAILED' if fail else 'PASSED', passed, opened, upstream, fail))
    sys.exit(1 if fail else 0)


# Used before the declaration, by file and name. sys/: framework text the released cores build with. rtl/: a localparam that
# sizes a port and stands below the port list, upstream's text and the form of sys/scandoubler.v's DWIDTH
LATE = {
    'sys/hps_io.sv': 'VD AW DW fp_dout byte_cnt gamma_en vid_int vid_hcnt vid_vcnt vid_htime vid_vtime vid_pix vid_vtime_hdmi '
                     'vid_ccnt vid_pixrep vid_de_h vid_de_v vid_fclks',
    'sys/gamma_corr.sv': 'gamma gamma_index', 'sys/hq2x.sv': 'DWIDTH AWIDTH nextpatt', 'sys/scandoubler.v': 'DWIDTH hbo',
    'sys/video_mixer.sv': 'DWIDTH',
    'rtl/iec_drive/iec_drive.sv': 'N NDR', 'rtl/iec_drive/c1541_multi.sv': 'N NDR', 'rtl/iec_drive/c1581_multi.sv': 'N NDR',
    'rtl/iec_drive/fdc1772.v': 'W', 'rtl/sid/sid_top.sv': 'N'}
LOOPVAR = re.compile(r'conflicting drivers for a5_tdp\$[^ ]*\.\\i \[\d+\]:$')


def late_ok(ln):
    m = re.match(r"(\S+?):\d+: ERROR: identifier '(\w+)' used before its declaration", ln)
    return m and m.group(2) in LATE.get(m.group(1), '').split()


def drivers():
    fail = 0
    sl, yo = read(O + '/slang.log'), read(O + '/yosys.log')
    if not re.search(r'^Build (succeeded|failed)', sl, re.M):
        fail += 1
        print('FAIL slang did not run: ' + sl[-300:])
    if not re.search(r'^Found and reported \d+ problems', yo, re.M):
        fail += 1
        print('FAIL yosys did not reach its check: ' + yo[-300:])
    bad = ['slang ' + ln for ln in sl.split('\n') if ': ERROR: ' in ln and not late_ok(ln)]
    bad += ['yosys ' + ln for ln in yo.split('\n')
            if re.search('ERROR: |conflicting drivers|used but has no driver|logic loop', ln) and not LOOPVAR.search(ln)]
    for ln in sorted(set(bad)):
        print('FAIL ' + ln[:260])
    print('%s: drivers of emu, %d failures' % ('FAILED' if fail or bad else 'PASSED', fail + len(set(bad))))
    sys.exit(1 if fail or bad else 0)


{'lists': lists, 'wrap': wrap, 'judge': judge, 'drivers': drivers}[STEP]()

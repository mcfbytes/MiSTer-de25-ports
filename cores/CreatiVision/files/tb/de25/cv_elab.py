#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/cv_elab.sh's text work: `lists` the project's files and macros, `wrap` GHDL's netlists behind the names,
# parameters and port spelling the Verilog uses, `judge` Verilator's log, `emu` reads the core with slang and yosys,
# `faults` plants mistakes in copies of the core and wants each one reported.
import os
import re
import subprocess
import sys
STEP, O = sys.argv[1:3]
CORE = re.compile(r'(CreatiVision\.sv|rtl/|de25/rtl/pll\.sv)')
BAD = {'IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'CASEINCOMPLETE', 'WIDTHTRUNC'}
EMU = ('used before its declaration', 'conflicting drivers', 'used but has no driver', 'logic loop')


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
    vhdl = [f for f in qip('VHDL_FILE') if f.startswith(('rtl/', 'de25/rtl/')) and not f.endswith('ram_a5.vhd')]
    ver = qip('(SYSTEM)?VERILOG_FILE')
    macros = re.findall(r'^set_global_assignment -name VERILOG_MACRO "(\w+=\w+)"', read('CreatiVision_DE25.qsf'), re.M)
    ps = re.search(r'^PIX_TX_PS=(\d+)$', read('de25/ip/make-ip.sh'), re.M).group(1)
    assert len(vhdl) == 15 and 'CreatiVision.sv' in ver and 'sys/de25/sys_top_de25.sv' in ver and macros, 'file lists not read'
    write(O + '/vhdl', '\n'.join(vhdl) + '\n')
    bench = ['tb/de25/de25_stubs.sv', 'tb/de25/hps_subsys_bfm.sv', 'tb/de25/cv_models.sv', O + '/netlists.v', O + '/wrap.sv']
    write(O + '/verilog.f', '\n'.join(['+define+' + m for m in macros] + ['+define+DE25_PIX_TX_PS=' + ps] + bench + ver) + '\n')
    print('cv_elab: %d macros, %d Verilog and %d VHDL files' % (len(macros), len(ver), len(vhdl)))


def wrap():
    params = {'ascal': 'RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", '
                       'FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304',
              'vdp18_core': 'compat_rgb_g = 0', 't65': ''}
    name = {'t65': 'T65'}
    # the spelling of a port is the instance's: VHDL has no case, Verilog has
    use = {'t65': re.search(r'^T65 m6502\s*\((.*?)^\);', read('rtl/cr_top.sv'), re.M | re.S).group(1)}
    nets, wraps, ours = {}, [], []                          # ours: the modules of the core's VHDL, for judge()
    for e, par in params.items():
        s = read('%s/%s.v' % (O, e))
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
    # a netlist is Verilog-2005, where SystemVerilog words such as `break` are names
    write(O + '/netlists.v', '`begin_keywords "1364-2005"\n' + '\n'.join(nets.values()) + '\n`end_keywords\n')
    write(O + '/bb.sv', '\n'.join(re.sub(r'(?m)^\w+_nl nl\(.*\n', '', '(* blackbox *)\n' + w)
                                  for w in wraps if not w.startswith('module ascal')))
    write(O + '/wrap.sv', '\n'.join(wraps))
    write(O + '/vhdl_modules', '\n'.join(ours) + '\n')


def module_at(f, n):
    names = re.findall(r'^module (\w+)', '\n'.join(read(f).split('\n')[:n]), re.M)
    return names[-1] if names else ''


def allowed(tags):
    """The entries of cv_elab.allow with (or without) a tag of slang and yosys: [file, tag, text, reason, uses]."""
    out = [ln.split('|') + [0] for ln in read('tb/de25/cv_elab.allow').split('\n') if ln.strip() and ln[0] != '#']
    assert all(len(a) == 5 and a[3] for a in out), 'cv_elab.allow: an entry needs file|tag|text|reason'
    return [a for a in out if (a[1] in ('slang', 'yosys')) == tags]


def lint_findings(log):
    """(file, line, tag, text) of what fails in Verilator's log; how many constants and nets it widens; loops in GHDL's netlists."""
    ours = set(read(O + '/vhdl_modules').split())
    found, wider, loops = [], 0, 0
    text_of = re.sub(r'(?m)(?<=: )%s/fault/' % re.escape(O), '', read(log))
    for block in re.split(r'(?m)^(?=%(?:Error|Warning))', text_of):
        m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', block)
        if not m or 'Exiting due to' in m.group(5):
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
            loops += 1
            continue
        bad = kind == 'Error' or tag == 'IMPLICIT' or (core and tag in BAD)
        if core and tag == 'WIDTHEXPAND':       # an output onto a narrower net loses bits, whatever the tag says
            bad = text.startswith('Output port')
            wider += not bad
        if core and tag == 'PINMISSING':        # an open output is harmless
            bad = not re.search(r'(?m)^\s*\d+ \|\s*output\b', block)
        if bad:
            found.append((f, n, tag or kind, text))
    return found, wider, loops


def report(found, allow, what):
    fail = passed = 0
    for f, n, tag, text in found:
        hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
        if hit:
            hit[0][-1] += 1
            passed += 1
        else:
            fail += 1
            print('FAIL %s %s:%s: %s' % (tag, f, n, text[:200]))
    for a in allow:
        if not a[-1]:
            fail += 1
            print('FAIL stale entry in cv_elab.allow: ' + '|'.join(a[:3]))
    print('%s: cv_elab, %s, %d allowed, %d failures' % ('FAILED' if fail else 'PASSED', what, passed, fail))
    return fail


def judge():
    found, wider, loops = lint_findings(O + '/lint.log')
    print('cv_elab: %d values widened without loss, %d loops in GHDL netlists' % (wider, loops))
    sys.exit(1 if report(found, allowed(False), 'de25_top') else 0)


def emu_findings(swap):
    """slang for nets used above their declaration, yosys for each bit's drivers: neither is in Verilator's lint."""
    lines = read(O + '/verilog.f').split()
    defs = ' '.join('-D' + ln[8:] for ln in lines if ln.startswith('+define+'))
    files = [f for f in lines if not re.search(r'^\+|/netlists\.v$|/wrap\.sv$|hps_subsys_bfm', f)] + [O + '/bb.sv']
    # video_freak assigns one register both ways, which is legal and which yosys does not read
    freak = read('sys/video_freak.sv').replace('hinteger  <= mul_res', 'hinteger   = mul_res')
    write(O + '/video_freak_y.sv', freak)
    opt = '--std 1800-2017 --error-limit 0 --unroll-limit 20000 --top emu %s -I. -I%s -Isys/de25 -Isys' % (defs, O)
    found = []
    for tool in ('slang', 'yosys'):
        fl = [swap.get(f, f) for f in files]
        if tool == 'slang':
            cmd = 'read_slang --ast-compilation-only %s %s' % (opt, ' '.join(fl))
        else:
            fl = [O + '/video_freak_y.sv' if f == 'sys/video_freak.sv' else f for f in fl]
            cmd = 'read_slang --keep-hierarchy --allow-use-before-declare %s %s; hierarchy; proc; check' % (opt, ' '.join(fl))
        log = subprocess.run(['yosys', '-m', 'slang', '-p', cmd], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout
        write('%s/%s.log' % (O, tool), log)
        end = r'(?m)^Build (succeeded|failed)' if tool == 'slang' else r'(?m)^Found and reported \d+ problems'
        if not re.search(end, log):
            found.append((tool, 0, tool, 'did not reach its end: ' + log[-300:]))
        for ln in log.split('\n'):
            if ': ERROR: ' not in ln and not ln.startswith('ERROR') and not any(e in ln for e in EMU[1:]):
                continue
            if tool == 'slang' and ln.startswith('ERROR: Design elaboration failed'):
                continue                        # its own lines say why
            m = re.match(r'(\S+?):(\d+): (.*)', ln)
            f, n, text = m.groups() if m else ('emu', 0, ln)
            found.append((f.replace(O + '/fault/', ''), n, tool, text))
    return found


def emu():
    sys.exit(1 if report(emu_findings({}), allowed(True), 'emu') else 0)


def faults():
    """Each fault: what must be reported (tag, text), the file, and the edit."""
    pins = "assign {SDRAM_CLK, SDRAM_CKE, SDRAM_A, SDRAM_BA} = '0;"
    late = 'reg        en216p;\n'
    tests = [
        ('emu', 'yosys', r'conflicting drivers.*SDRAM_CKE', 'CreatiVision.sv', pins, pins + " assign SDRAM_CKE = 1'b1;"),
        ('emu', 'yosys', r'pa_mask.*no driver', 'rtl/cr_top.sv', 'wire [7:0] pa_mask = (pa_ddr & pia_pa) | undriven_mask_a;\nalways', 'wire [7:0] pa_mask;\nalways'),
        ('emu', 'slang', r"'en216p' used before", 'CreatiVision.sv', late, ''),
        ('lint', 'UNDRIVEN', r"'vdp_ram_dout'", 'rtl/cr_top.sv', '.q              (vdp_ram_dout),', '.q              (),'),
        ('lint', 'WIDTHEXPAND', r"^Output port.*'cd_o'", 'rtl/cr_top.sv', '.cd_o           (vdp_dout),', '.cd_o           (vdp_dout[6:0]),'),
        ('lint', 'WIDTHTRUNC', r"'cd_i'", 'rtl/cr_top.sv', '.cd_i           (cpu_dout),', '.cd_i           ({1\'b0, cpu_dout}),'),
        ('lint', 'PINMISSING', r"'NMI_n'", 'rtl/cr_top.sv', '.NMI_n          (~nmi),', ''),
        ('lint', 'IMPLICIT', r"'phi9'", 'rtl/cr_top.sv', '.clk_ena        (phi2),', '.clk_ena        (phi9),'),
    ]
    missed = 0
    for how, tag, want, f, old, new in tests:
        s = read(f)
        assert s.count(old) == 1, 'cannot plant in %s: %s' % (f, old)
        s = s.replace(old, new)
        if new == '' and f == 'CreatiVision.sv':        # the DE10 text's declaration, below the use
            a = '`ifndef MISTER_DE25\nreg en216p;\n`endif'
            assert s.count(a) == 1
            s = s.replace(a, 'reg en216p;')
        copy = '%s/fault/%s' % (O, f)
        os.makedirs(os.path.dirname(copy), exist_ok=True)
        write(copy, s)
        if how == 'emu':
            found = emu_findings({f: copy})
        else:
            write(O + '/fault.f', read(O + '/verilog.f').replace('\n%s\n' % f, '\n%s\n' % copy))
            with open(O + '/fault.log', 'w') as fh:
                subprocess.run(['verilator', '--lint-only', '--no-timing', '-Wall', '-Wno-fatal', '-Wno-DECLFILENAME', '-Wno-PINCONNECTEMPTY',
                                '-I' + O, '-I.', '-Isys/de25', '-Isys', '--top-module', 'de25_top', '-f', O + '/fault.f'],
                               stdout=fh, stderr=subprocess.STDOUT)
            found, _, _ = lint_findings(O + '/fault.log')
        ok = any(t == tag and re.search(want, x) for _, _, t, x in found)
        missed += not ok
        print('%s fault %s: %s' % ('ok  ' if ok else 'FAIL', tag, want))
        for _, _, t, x in [] if ok else [y for y in found if y[2] == tag][:5]:
            print('     found instead: %s: %s' % (t, x[:160]))
    print('%s: cv_elab, planted faults, %d of %d reported' % ('FAILED' if missed else 'PASSED', len(tests) - missed, len(tests)))
    sys.exit(1 if missed else 0)


{'lists': lists, 'wrap': wrap, 'judge': judge, 'emu': emu, 'faults': faults}[STEP]()

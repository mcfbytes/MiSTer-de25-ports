#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/archie_elab.sh's text work: `lists` the project's files and macros, `judge` Verilator's log on de25_top, `emu`
# reads the core with slang and yosys, `faults` plants mistakes in copies of the core and wants each one reported.
import os
import re
import subprocess
import sys
STEP, O = sys.argv[1:3]
CORE = re.compile(r'(Archie\.sv|rtl/|de25/rtl/)')
BAD = {'IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'CASEINCOMPLETE', 'WIDTHTRUNC',
       'SELRANGE', 'WIDTHCONCAT', 'CASEOVERLAP', 'ASCRANGE'}
EMU = ('used before its declaration', 'conflicting drivers', 'used but has no driver', 'logic loop')


def read(p):
    with open(p, errors='replace') as fh:
        return fh.read()


def write(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'w') as fh:
        fh.write(t)


def qip():
    out = []
    for q in ('de25/de25.qip', 'de25/files_de25.qip'):
        for m in re.finditer(r'^set_global_assignment\s+-name\s+\w*VERILOG_FILE\s+\[file join \$::quartus\(qip_path\) (\S+)', read(q), re.M):
            out.append(('de25/' + m.group(1)).replace('de25/../', ''))
    return out


def synth(s):
    """What synthesis reads: lines between translate_off and translate_on are emptied, the line numbers stay."""
    return re.sub(r'(?s)//\s*(?:synthesis|synopsys) translate_off.*?//\s*(?:synthesis|synopsys) translate_on',
                  lambda m: '\n' * m.group(0).count('\n'), s)


def lists():
    ver = qip()
    macros = re.findall(r'^set_global_assignment -name VERILOG_MACRO "([^"]+)"', read('Archie_DE25.qsf'), re.M)
    ps = re.search(r'^PIX_TX_PS=(\d+)$', read('de25/ip/make-ip.sh'), re.M).group(1)
    assert 'Archie.sv' in ver and 'sys/de25/sys_top_de25.sv' in ver and 'MISTER_DE25=1' in macros, 'file lists not read'
    for i, f in enumerate(ver):
        if CORE.match(f) and synth(read(f)) != read(f):
            write('%s/src/%s' % (O, f), synth(read(f)))
            ver[i] = '%s/src/%s' % (O, f)
            print('archie_elab: %s without its translate_off part' % f)
    # ascal's netlist has no parameters: a wrapper takes the instance's
    s = re.sub(r'(?m)^module ascal\b', 'module ascal_nl', read(O + '/ascal.v'), count=1)
    write(O + '/ascal_nl.v', '`begin_keywords "1364-2005"\n' + s + '\n`end_keywords\n')
    hdr = re.search(r'(?m)^module ascal_nl\s*\((.*?)\);', s, re.S).group(1)
    ports = [(m.group(1), m.group(2) or '', m.group(3))
             for m in re.finditer(r'(input|output)\s+(?:wire\s+)?(\[[^]]+\])?\s*(\w+)', hdr)]
    assert ports, 'no ports read from the netlist of ascal'
    write(O + '/ascal_wrap.sv', 'module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", '
          'DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (\n%s);\nascal_nl nl(%s);\nendmodule\n' % (
              ',\n'.join('  %s wire %s %s' % p for p in ports), ', '.join('.%s(%s)' % (p[2], p[2]) for p in ports)))
    # the stubs' one-output de25_pll_core becomes this core's, and the video clock's IP is added
    t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', read('tb/de25/de25_stubs.sv'), flags=re.M | re.S)
    assert n == 1, 'de25_stubs.sv: de25_pll_core'
    for name, k in (('de25_pll_core', 3), ('de25_pll_vid', 2), ('de25_pll_vid_alt', 1), ('de25_pll_vid_alt2', 1)):
        outs = ['outclk_%d' % i for i in range(k)]
        t += 'module %s(input wire refclk, input wire rst, %s, output wire locked);\nassign {%s} = {%d{refclk}};\nassign locked = ~rst;\nendmodule\n' % (
            name, ', '.join('output wire ' + o for o in outs), ', '.join(outs), k)
    t += '''module de25_clkmux4(input wire inclk0x, input wire inclk1x, input wire inclk2x, input wire inclk3x, input wire [1:0] clkselect, input wire ena, output wire outclk);
assign outclk = ena & (clkselect[1] ? (clkselect[0] ? inclk3x : inclk2x) : (clkselect[0] ? inclk1x : inclk0x));
endmodule
'''
    write(O + '/stubs.sv', t)
    bench = [O + '/stubs.sv', 'tb/de25/hps_subsys_bfm.sv', O + '/ascal_nl.v', O + '/ascal_wrap.sv']
    write(O + '/verilog.f', '\n'.join(['+define+' + m for m in macros] + ['+define+DE25_PIX_TX_PS=' + ps] + bench + ver) + '\n')
    print('archie_elab: %d macros, %d Verilog files' % (len(macros), len(ver)))


def allowed(tags):
    """The entries of archie_elab.allow with (or without) a tag of slang and yosys: [file, tag, text, reason, uses]."""
    out = [ln.split('|') + [0] for ln in read('tb/de25/archie_elab.allow').split('\n') if ln.strip() and ln[0] != '#']
    assert all(len(a) == 5 and a[2] and a[3] for a in out), 'archie_elab.allow: an entry needs file|tag|text|reason'
    return [a for a in out if (a[1] in ('slang', 'yosys')) == tags]


def lint(flist, log):
    with open(log, 'w') as fh:
        return subprocess.run(['verilator', '--lint-only', '--no-timing', '-Wall', '-Wno-fatal', '-Wno-DECLFILENAME', '-I' + O, '-I.',
                               '-Isys/de25', '-Isys', '-Irtl/amber', '--top-module', 'de25_top', '-f', flist],
                              stdout=fh, stderr=subprocess.STDOUT).returncode


def lint_findings(log):
    """(file, line, tag, text) of what fails in Verilator's log, and the number of values it only widens."""
    found, wider = [], 0
    text_of = re.sub(r'(?m)%s/(?:src|fault)/' % re.escape(O), '', read(log))
    for block in re.split(r'(?m)^(?=%(?:Error|Warning))', text_of):
        m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', block)
        if not m or 'Exiting due to' in m.group(5):
            continue
        kind, tag, f, n, text = m.groups()
        core = f and CORE.match(f)
        bad = kind == 'Error' or tag == 'IMPLICIT' or (core and tag in BAD)
        if core and tag == 'WIDTHEXPAND':       # an output onto a narrower net loses bits, whatever the tag says
            bad = text.startswith('Output port')
            wider += not bad
        if core and tag in ('PINMISSING', 'PINCONNECTEMPTY'):        # an open output is harmless
            bad = not re.search(r'(?m)^\s*\d+ \|.*\boutput\b', block)
        if tag == 'WIDTHTRUNC' and text.startswith('Logical operator'):
            bad = False                         # a test for "not zero" reads every bit
        if bad:
            code = re.search(r'(?m)^\s*%s \|\s*(.*)' % n, block) if n else None
            found.append((f, n, tag or kind, text + (' @ ' + code.group(1) if code else '')))
    return found, wider


def report(found, allow, what):
    fail = passed = 0
    for f, n, tag, text in found:
        hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
        if hit:
            hit[0][-1] += 1
            passed += 1
        else:
            fail += 1
            print('FAIL %s %s:%s: %s' % (tag, f, n, text[:260]))
    for a in allow:
        if not a[-1]:
            fail += 1
            print('FAIL stale entry in archie_elab.allow: ' + '|'.join(a[:3]))
    print('%s: archie_elab, %s, %d allowed, %d failures' % ('FAILED' if fail else 'PASSED', what, passed, fail))
    return fail


def judge():
    rc = lint(O + '/verilog.f', O + '/lint.log')
    found, wider = lint_findings(O + '/lint.log')
    print('archie_elab: verilator exit %d, %d messages, %d values widened without loss' % (
        rc, len(re.findall(r'(?m)^%(?:Warning|Error)', read(O + '/lint.log'))), wider))
    if rc and not found:
        found = [('verilator', 0, 'exit', str(rc))]
    sys.exit(1 if report(found, allowed(False), 'de25_top') else 0)


def emu_findings(swap):
    """slang for nets used above their declaration, yosys for each bit's drivers: neither is in Verilator's lint."""
    lines = read(O + '/verilog.f').split()
    defs = ' '.join('-D' + ln[8:] for ln in lines if ln.startswith('+define+'))
    files = [f for f in lines if not re.search(r'^\+|/ascal_|hps_subsys_bfm', f)]
    # video_freak assigns one register both ways, which is legal and which yosys does not read
    write(O + '/video_freak_y.sv', read('sys/video_freak.sv').replace('hinteger  <= mul_res', 'hinteger   = mul_res'))
    opt = '--std 1800-2017 --error-limit 0 --unroll-limit 20000 --top emu %s -I. -I%s -Isys/de25 -Isys -Irtl/amber' % (defs, O)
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
            ln = re.sub(r'\S*%s/(?:src|fault)/' % re.escape(O), '', ln)
            if ': ERROR: ' not in ln and not ln.startswith('ERROR') and not any(e in ln for e in EMU[1:]):
                continue
            if tool == 'slang' and ln.startswith('ERROR: Design elaboration failed'):
                continue                        # its own lines say why
            if re.search(r'conflicting drivers for a5_tdp\S*\.\\i \[', ln):
                continue                        # ram_a5.sv: one loop variable in the initial block and both ports, no net
            m = re.match(r'(\S+?):(\d+): (.*)', ln)
            f, n, text = m.groups() if m else ('emu', 0, ln)
            found.append((f, n, tool, text))
    return found


def emu():
    sys.exit(1 if report(emu_findings({}), allowed(True), 'emu') else 0)


def faults():
    """Each fault: what must be reported (tag, text), the file, and the edit."""
    tests = [
        ('emu', 'yosys', r'conflicting drivers.*LED_POWER', 'Archie.sv', 'assign LED_POWER = 0;', "assign LED_POWER = 0; assign LED_POWER = 2'd1;"),
        ('emu', 'yosys', r'ram_we .*no driver', 'Archie.sv', "assign ram_we      = riscos_dl ? 1'b1 : core_we_o;\n", ''),
        ('emu', 'slang', r"'dq_oe' used before", 'rtl/sdram.v', 'reg        dq_oe = 1\'b0;\n', ''),
        ('lint', 'UNDRIVEN', r"'ram_ack'", 'Archie.sv', '.wb_ack\t\t(ram_ack\t\t ),', '.wb_ack\t\t(),'),
        ('lint', 'WIDTHEXPAND', r"^Output port.*'wb_dat_o'", 'Archie.sv', '(core_data_in),', '(core_data_in[30:0]),'),
        ('lint', 'WIDTHTRUNC', r"'wb_sel'", 'Archie.sv', '.wb_sel\t\t(ram_sel\t\t ),', '.wb_sel\t\t({1\'b0,ram_sel}),'),
        ('lint', 'PINMISSING', r"'wb_we'", 'Archie.sv', '.wb_we\t\t(ram_we\t\t ),', ''),
        ('lint', 'IMPLICIT', r"'ram_ackk'", 'Archie.sv', '.wb_ack\t\t(ram_ack\t\t ),', '.wb_ack\t\t(ram_ackk),'),
    ]
    missed = 0
    base = read(O + '/verilog.f')
    for how, tag, want, f, old, new in tests:
        s = read(f)
        assert s.count(old) == 1, 'cannot plant in %s: %s' % (f, old)
        s = s.replace(old, new)
        if 'dq_oe' in old:                      # declared below its use, as upstream's text does with other names
            s = s.rstrip()
            assert s.endswith('endmodule')
            s = s[:-len('endmodule')] + "reg dq_oe = 1'b0;\nendmodule\n"
        copy = '%s/fault/%s' % (O, f)
        write(copy, s)
        assert '\n%s\n' % f in base, f
        if how == 'emu':
            found = emu_findings({f: copy})
        else:
            write(O + '/fault.f', base.replace('\n%s\n' % f, '\n%s\n' % copy))
            lint(O + '/fault.f', O + '/fault.log')
            found, _ = lint_findings(O + '/fault.log')
        ok = any(t == tag and re.search(want, x) for _, _, t, x in found)
        missed += not ok
        print('%s fault %s: %s' % ('ok  ' if ok else 'FAIL', tag, want))
        for _, _, t, x in [] if ok else [y for y in found if y[2] == tag][:5]:
            print('     found instead: %s: %s' % (t, x[:160]))
    print('%s: archie_elab, planted faults, %d of %d reported' % ('FAILED' if missed else 'PASSED', len(tests) - missed, len(tests)))
    sys.exit(1 if missed else 0)


{'lists': lists, 'judge': judge, 'emu': emu, 'faults': faults}[STEP]()

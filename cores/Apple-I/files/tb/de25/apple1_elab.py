#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/apple1_elab.sh's judgement: `judge` reads Verilator's log of de25_top, `emu` runs slang (nets used above
# their declaration) and yosys (each bit's drivers, loops) on emu, `faults` plants mistakes and wants each one named.
import os
import re
import subprocess
import sys
STEP, O = sys.argv[1:3]
CORE = re.compile(r'(boards/MiSTer/|rtl/|de25/rtl/pll\.sv)')
BAD = {'IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'BLKANDNBLK', 'PINNOTFOUND', 'PROCASSWIRE',
       'USEBEFOREDECL', 'SELRANGE', 'CASEINCOMPLETE', 'WIDTHTRUNC'}
EMU = ('conflicting drivers', 'conflicting with a constant', 'used but has no driver', 'logic loop')


def read(p):
    with open(p, errors='replace') as fh:
        return fh.read()


def write(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'w') as fh:
        fh.write(t)


def allowed(tools):
    """The entries for slang and yosys, or the others: [file, tag, text, reason, uses]."""
    out = [ln.split('|') + [0] for ln in read('tb/de25/apple1_elab.allow').split('\n') if ln.strip() and ln[0] != '#']
    assert all(len(a) == 5 and a[3] for a in out), 'apple1_elab.allow: an entry needs file|tag|text|reason'
    return [a for a in out if (a[1] in ('slang', 'yosys')) == tools]


def lint_findings(log):
    found, seen = [], 0
    for block in re.split(r'(?m)^(?=%(?:Error|Warning))', read(log).replace(O + '/fault/', '')):
        m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', block)
        if not m or 'Exiting due to' in m.group(5):
            continue
        seen += 1
        kind, tag, f, n, text = m.groups()
        core = f and CORE.match(f)
        bad = kind == 'Error' or tag == 'IMPLICIT' or (core and tag in BAD)
        if core and tag == 'WIDTHEXPAND':       # an output onto a narrower net loses bits, whatever the tag says
            bad = text.startswith('Output port')
        if core and tag in ('PINMISSING', 'PINCONNECTEMPTY'):   # an open output is harmless
            bad = not re.search(r'(?m)^\s*\d+ \|\s*output\b', block)
        if bad:
            found.append((f, n, tag or kind, text))
    if not seen:
        found.append((log, 0, 'Error', 'no message at all: was the design read?'))
    return found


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
            print('FAIL stale entry in apple1_elab.allow: ' + '|'.join(a[:3]))
    print('%s: apple1_elab, %s, %d allowed, %d failures' % ('FAILED' if fail else 'PASSED', what, passed, fail))
    return fail


def emu_findings(swap):
    lines = read(O + '/elab.f').split('\n')
    defs = ' '.join(ln for ln in lines if ln.startswith('-D'))
    files = [f for f in lines if f and not re.search(r'^-|/ascal_nl\.v$|/wrap\.sv$|hps_subsys_bfm', f)]
    # video_freak assigns one register both ways, which is legal and which yosys does not read
    write(O + '/video_freak_y.sv', read('sys/video_freak.sv').replace('hinteger  <= mul_res', 'hinteger   = mul_res'))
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
            if ': ERROR: ' not in ln and not ln.startswith('ERROR') and not any(e in ln for e in EMU):
                continue
            if tool == 'slang' and ln.startswith('ERROR: Design elaboration failed'):
                continue                        # its own lines say why
            m = re.match(r'(\S+?):(\d+): (.*)', ln.replace(O + '/fault/', ''))
            f, n, text = m.groups() if m else ('emu', 0, ln)
            found.append((f, n, tool, text))
    return found


def faults():
    """Each fault: how it is read, the tag and text that must be reported, the file, and the edit."""
    T, A, S = 'boards/MiSTer/Apple-I.sv', 'rtl/apple1.v', 'rtl/ascii_input.v'
    tests = [
        ('emu', 'yosys', r'conflicting.*LED_USER', T, 'assign LED_USER  = ioctl_download;', 'assign LED_USER  = ioctl_download; assign LED_USER = clk25;'),
        ('emu', 'yosys', r'ps2_dout.*no driver', A, '.dout(ps2_dout)', '.dout()'),
        ('emu', 'slang', r"'locked' used before", T, "wire        locked;\n`endif", '`endif'),
        ('lint', 'UNDRIVEN', r"'ps2_dout'", A, '.dout(ps2_dout)', '.dout()'),
        ('lint', 'WIDTHEXPAND', r"^Output port.*'dout'", A, '.dout(basic_dout)', '.dout(basic_dout[6:0])'),
        ('lint', 'WIDTHTRUNC', r"'textinput_addr'", A, '.textinput_addr(textinput_addr)', ".textinput_addr({1'b0, textinput_addr})"),
        ('lint', 'PINMISSING', r"'uart_rx'", T, "\t.uart_rx(1'b1),\n", ''),
        ('lint', 'PINCONNECTEMPTY', r"'vga_cls'", T, "\t.vga_cls(1'b0),\n", '\t.vga_cls(),\n'),
        ('lint', 'IMPLICIT', r"'ps2_dinx'", A, '.key_din(ps2_din)', '.key_din(ps2_dinx)'),
        ('lint', 'MULTIDRIVEN', r"ascii_rdy'", S, '   assign data_ready=', '   always @(negedge clk25) ascii_rdy <= 0;\n   assign data_ready='),
    ]
    missed = 0
    for how, tag, want, f, old, new in tests:
        s = read(f)
        assert s.count(old) == 1, 'cannot plant in %s: %s' % (f, old)
        s = s.replace(old, new)
        if "'locked'" in want:                  # the DE10 text's declaration, below the first use
            a = 'wire r,g,b;\n'
            assert s.count(a) == 1
            s = s.replace(a, a + 'wire locked;\n').replace('wire reset = RESET', 'wire early = locked;\nwire reset = RESET')
        copy = '%s/fault/%s' % (O, f)
        write(copy, s)
        if how == 'emu':
            found = emu_findings({f: copy})
        else:
            write(O + '/fault.f', read(O + '/elab.f').replace('\n%s\n' % f, '\n%s\n' % copy))
            with open(O + '/fault.log', 'w') as fh:
                subprocess.run(['verilator', '--lint-only', '--no-timing', '-Wall', '-Wno-fatal', '-Wno-DECLFILENAME', '-I.', '-I' + O,
                                '-Isys/de25', '-Isys', '--top-module', 'de25_top', '-f', O + '/fault.f'], stdout=fh, stderr=subprocess.STDOUT)
            found = lint_findings(O + '/fault.log')
        ok = any(t == tag and re.search(want, x) for _, _, t, x in found)
        missed += not ok
        print('%s fault %s: %s' % ('ok  ' if ok else 'FAIL', tag, want))
        for _, _, t, x in [] if ok else [y for y in found if y[2] == tag][:5]:
            print('     found instead: %s: %s' % (t, x[:160]))
    print('%s: apple1_elab, planted faults, %d of %d reported' % ('FAILED' if missed else 'PASSED', len(tests) - missed, len(tests)))
    return missed


if STEP == 'judge':
    r = report(lint_findings(O + '/lint.log'), allowed(False), 'de25_top')
elif STEP == 'emu':
    r = report(emu_findings({}), allowed(True), 'emu')
else:
    r = faults()
sys.exit(1 if r else 0)

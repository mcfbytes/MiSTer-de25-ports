#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Reads the logs of tb/de25/pet_bench.sh top: `judge` Verilator's lint of de25_top, `emu` the core with slang (names used
# above their declaration) and yosys (the drivers of every bit), `faults` plants mistakes and wants each one reported.
# What may pass stands in tb/de25/pet_elab.allow.   usage: python3 -I tb/de25/pet_elab.py judge|emu|faults OUT
import os
import re
import subprocess
import sys
STEP, O = sys.argv[1:3]
BAD = {'IMPLICIT', 'MULTIDRIVEN', 'UNDRIVEN', 'LATCH', 'BLKANDNBLK', 'PINNOTFOUND', 'CASEINCOMPLETE', 'WIDTHTRUNC', 'PROCASSWIRE',
       'MODMISSING', 'MODDUP', 'SELRANGE', 'UNOPTFLAT', 'ASCRANGE', 'CASEOVERLAP', 'COMBDLY', 'BLKSEQ', 'WIDTHCONCAT'}
EMU = ('conflicting drivers', 'Drivers conflicting', 'has no driver', 'logic loop', 'used before its declaration')


def read(p):
    with open(p, errors='replace') as fh:
        return fh.read()


def write(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'w') as fh:
        fh.write(t)


def short(f):
    """OUT/src/X and a planted copy OUT/fault/src/X are both src/X."""
    m = re.search(r'(?:^|/)(src/[^/]+|t65\.v)$', f)
    return m.group(1) if m else re.sub(r'^.*?/(?=(?:sys|de25|tb)/)', '', f)


def allowed(tags):
    out = [ln.split('|') + [0] for ln in read('tb/de25/pet_elab.allow').split('\n') if ln.strip() and ln[0] != '#']
    assert all(len(a) == 5 and a[3] for a in out), 'pet_elab.allow: an entry needs file|tag|text|reason'
    return [a for a in out if (a[1] in ('slang', 'yosys')) == tags]


def lint_findings(log):
    found, wider = [], 0
    for block in re.split(r'(?m)^(?=%(?:Error|Warning))', read(log)):
        m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):(?:\d+:)? )?(.*)', block)
        if not m or 'Exiting due to' in m.group(5):
            continue
        kind, tag, f, n, text = m.groups()
        f = short(f or '')
        core = f.startswith('src/') or f == 't65.v' or f.startswith('de25/rtl/')
        bad = kind == 'Error' or tag in ('IMPLICIT', 'MODMISSING', 'PINNOTFOUND') or (core and tag in BAD)
        if core and tag == 'WIDTHEXPAND':       # an output onto a narrower net loses bits, whatever the tag says
            bad = text.startswith('Output port')
            wider += not bad
        if core and tag == 'PINMISSING':        # an open output is harmless: the direction stands before the port's name
            d = re.search(r'Location of port declaration\n\s*\d+ \|(.*)\n\s*\|( *)\^', block)
            d = re.findall(r'\b(input|output|inout)\b', d.group(1)[:len(d.group(2))]) if d else []
            bad = not d or d[-1] != 'output'
        if core and tag == 'PINCONNECTEMPTY':   # here Verilator does not say which way the port goes
            bad = True
        if bad:
            found.append((f, n, tag or kind, text))
    return found, wider


def report(found, allow, what):
    fail = passed = 0
    seen = {}
    for f, n, tag, text in found:
        hit = [a for a in allow if a[0] == f and a[1] == tag and a[2] in text]
        if hit:
            hit[0][-1] += 1
            passed += 1
        else:
            fail += 1
            k = re.sub(r'\[\d+\]', '[]', '%s %s: %s' % (tag, f, text[:230]))
            seen.setdefault(k, []).append(n)
    for k, n in seen.items():
        print('WRONG %s  (line %s%s)' % (k, n[0], ', %d times' % len(n) if len(n) > 1 else ''))
    for a in allow:
        if not a[-1]:
            fail += 1
            print('WRONG: stale entry in pet_elab.allow: ' + '|'.join(a[:3]))
    print('%s: pet_elab, %s, %d allowed, %d failures' % ('FAILED' if fail else 'PASSED', what, passed, fail))
    return fail


def lint(files, log):
    with open(log, 'w') as fh:
        subprocess.run(['verilator', '--lint-only', '--no-timing', '-Wall', '-Wno-fatal', '-Wno-DECLFILENAME'] + read(O + '/defs').split() +
                       ['-I' + O, '-I.', '-Ide25', '-Isys/de25', '-Isys', '--top-module', 'de25_top', 'tb/de25/hps_subsys_bfm.sv',
                        'tb/de25/de25_stubs.sv', O + '/syncram.sv'] + files + [O + '/t65.v', O + '/ascal_wrap.sv', O + '/ascal_nl.v'],
                       stdout=fh, stderr=subprocess.STDOUT)


def judge(files, log, what):
    lint(files, log)
    found, wider = lint_findings(log)
    n = read(log).count('%Warning')
    if not n:
        found.append(('', 0, 'verilator', 'said nothing: ' + read(log)[-300:]))
    print('pet_elab: %d warnings of Verilator, %d values of the core widened without loss' % (n, wider))
    return report(found, allowed(False), what)


def emu_findings(files, tools=('slang', 'yosys')):
    # video_freak assigns one register both ways, which is legal and which yosys does not read
    write(O + '/y/video_freak.sv', read('sys/video_freak.sv').replace('hinteger  <= mul_res', 'hinteger   = mul_res'))
    opt = '--std 1800-2017 --error-limit 0 --unroll-limit 200000 --top emu %s -I. -I%s -Isys/de25 -Isys' % (' '.join(read(O + '/defs').split()), O)
    found = []
    for tool in tools:
        fl = files + ['tb/de25/de25_stubs.sv', O + '/syncram.sv', O + '/t65.v']
        if tool == 'slang':
            cmd = 'read_slang --ast-compilation-only %s %s' % (opt, ' '.join(fl))
        else:
            fl = [O + '/y/video_freak.sv' if f.endswith('sys/video_freak.sv') else f for f in fl]
            cmd = 'read_slang --keep-hierarchy --allow-use-before-declare %s %s; hierarchy -top emu; proc; check; flatten; techmap; check' % (opt, ' '.join(fl))
        log = subprocess.run(['yosys', '-m', 'slang', '-p', cmd], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout
        write('%s/%s.log' % (O, tool), log)
        end = r'(?m)^Build (succeeded|failed)' if tool == 'slang' else r'(?m)^Found and reported \d+ problems'
        if len(re.findall(end, log)) != (1 if tool == 'slang' else 2):
            found.append((tool, 0, tool, 'did not reach its end: ' + log[-600:]))
        for ln in log.split('\n'):
            if not re.search(r'(?i)\berror: ', ln) and not any(e in ln for e in EMU):
                continue
            if tool == 'slang' and ln.startswith('ERROR: Design elaboration failed'):
                continue                        # its own lines say why
            m = re.match(r'(\S+?):(\d+):(?:\d+:)? (.*)', ln)
            f, n, text = m.groups() if m else ('emu', 0, ln)
            found.append((short(f), n, tool, text))
    return found


def faults(files):
    """Each fault: who reports it (tag, text), the file and the edit. The file keeps its name."""
    tests = [
        ('emu', 'yosys', r'(?i)conflicting.*(SDRAM_CKE|constant)', 'PET2001.sv', 'assign CLK_VIDEO = clk_sys;', 'assign CLK_VIDEO = clk_sys; assign AUDIO_S = pix;'),
        ('emu', 'yosys', r'drv_ready.*no driver|no driver.*drv_ready', 'ieeedrv_drv.sv', '.byte_n(drv_ready),', '.byte_n(),'),
        ('emu', 'slang', r"'drive_led'.*used before", 'PET2001.sv', 'wire  [1:0] drive_led;', ''),
        ('lint', 'UNDRIVEN', r"'drv_ready'", 'ieeedrv_drv.sv', '.byte_n(drv_ready),', '.byte_n(),'),
        ('lint', 'WIDTHEXPAND', r"^Output port.*'ltrack'", 'ieeedrv_drv.sv', '.ltrack(ltrack),', '.ltrack(ltrack[6:0]),'),
        ('lint', 'WIDTHTRUNC', r"'data_in'", 'PET2001.sv', '.data_in(cpu_data_out),', ".data_in({1'b0, cpu_data_out}),"),
        ('lint', 'PINMISSING', r"'IRQ_n'", 'PET2001.sv', '.IRQ_n(~irq),', ''),
        ('lint', 'IMPLICIT', r"'drv_relset'", 'ieeedrv_drv.sv', '.halt(halt_ctl),\n`ifdef', '.halt(drv_relset),\n`ifdef'),
    ]
    missed = 0
    for how, tag, want, name, old, new in tests:
        f = O + '/src/' + name
        s = read(f)
        assert s.count(old) == 1, 'cannot plant in %s, %d times: %s' % (name, s.count(old), old)
        s = s.replace(old, new)
        if tag == 'slang':                      # the DE10 text's declaration, below the use
            a = '`ifndef MISTER_DE25\nwire [1:0] drive_led;\n`endif'
            assert s.count(a) == 1, 'cannot plant ' + a
            s = s.replace(a, 'wire [1:0] drive_led;')
        copy = O + '/fault/src/' + name
        write(copy, s)
        fl = [copy if x == f else x for x in files]
        assert copy in fl
        if how == 'emu':
            found = emu_findings(fl, (tag,))
        else:
            lint(fl, O + '/fault.log')
            found, _ = lint_findings(O + '/fault.log')
        allow = allowed(how == 'emu')
        found = [x for x in found if not any(a[0] == x[0] and a[1] == x[2] and a[2] in x[3] for a in allow)]
        ok = any(t == tag and re.search(want, x) for _, _, t, x in found)
        missed += not ok
        print('%s fault %s: %s' % ('ok   ' if ok else 'WRONG', tag, want))
        for _, _, t, x in [] if ok else found[:6]:
            print('     found instead: %s: %s' % (t, x[:160]))
    print('%s: pet_elab, planted faults, %d of %d reported' % ('FAILED' if missed else 'PASSED', len(tests) - missed, len(tests)))
    return missed


FILES = read(O + '/files').split()
bad = judge(FILES, O + '/top.log', 'de25_top') if STEP == 'judge' else \
    report(emu_findings(FILES), allowed(True), 'emu') if STEP == 'emu' else faults(FILES)
sys.exit(1 if bad else 0)

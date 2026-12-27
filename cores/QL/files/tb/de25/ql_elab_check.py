#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges the logs of tb/de25/ql_elab.sh.  usage: ql_elab_check.py LOGDIR ALLOWFILE
An allowance is `tool|file|code|names|reason`: one file (one module for check and loops), one code, names one by one. One that
nothing needs any more is a failure too."""
import re
import sys

CORE = re.compile(r'(QL\.sv|rtl/|de25/rtl/)')
STYLE = {'PROCASSINIT', 'SIMILARNAME', 'VARHIDDEN', 'IMPORTSTAR', 'BLKSEQ', 'GENUNNAMED', 'EOFNEWLINE', 'UNOPTFLAT'}  # loops: yosys
ANYWHERE = {'IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'BLKANDNBLK', 'MODDUP', 'PINNOTFOUND'}
log = lambda n: open('%s/%s.log' % (sys.argv[1], n), encoding='utf-8', errors='replace').read()
allow, said, bad = {}, set(), []
for l in open(sys.argv[2]):
    if l.strip() and not l.startswith('#'):
        t, f, c, n, _ = l.rstrip('\n').split('|')
        for one in n.split():
            allow[t, f, c, one] = 0


def judge(tool, f, code, name, text):
    if (tool, f, code, name) in allow:
        allow[tool, f, code, name] += 1
    elif (tool, f, code, name) not in said:
        said.add((tool, f, code, name))         # one line for all bits of a net
        bad.append('%s %s %s %s: %s' % (tool, f, code, name, text[:200]))


# ---- verilator
v = log('verilator')
warn = list(re.finditer(r'^%(Warning|Error)(?:-(\w+))?: (?:([^\s:]+):(\d+):\d+: )?(.*)$', v, re.M))
if len(warn) < 50:
    bad.append('verilator did not elaborate: ' + v[-300:])
n = 0
for m in warn:
    kind, code, f, no, text = m[1], m[2] or 'ERROR', m[3] or '', m[4] or '', m[5]
    core = bool(CORE.match(f))
    n += core
    if not (kind == 'Error' or code in ANYWHERE or core) or code in STYLE or text.startswith('Exiting due to'):
        continue
    names = re.findall(r"'([\w.]+)'", text)
    if code == 'CASEINCOMPLETE':
        case = re.search(r'\bcase\w*\s*\(\s*(\w+)', v[m.end():])
        names = [case[1]]
    name = names[-1 if code.startswith('WIDTH') and 'port connection' not in text else 0].split('.')[-1] if names else 'line' + no
    if code == 'PINMISSING':                    # an open output is no fault: its port line follows the message
        end = v.find('\n%', m.end())
        if re.search(r'\boutput\b[^;)]*\b%s\b' % name, v[m.end():end if end > 0 else len(v)]):
            continue
    if code == 'WIDTHEXPAND' and 'Output port connection' not in text:
        continue                                # zeros above; a net narrower than the output that drives it is judged
    if code == 'WIDTHTRUNC' and re.match(r'Logical operator (LOGNOT|LOGAND|LOGOR|COND|IF|GENIF) expects 1 bit', text):
        continue                                # a vector tested for not being zero
    judge('verilator', f, code, name, 'line %s: %s' % (no, text))
print('verilator: %d messages, %d in the core\'s files' % (len(warn), n))

# ---- slang
s = log('slang')
if 'Top level design units' not in s:
    bad.append('slang did not elaborate')
for f, text in re.findall(r'^(?:([^\s:]+):\d+: )?ERROR: (.*)$', s, re.M):
    if not text.startswith('Design elaboration failed'):
        m = re.match(r"identifier '(\w+)' used before its declaration", text)
        judge('slang', f, 'early' if m else 'error', m.group(1) if m else '-', text)

# ---- yosys, by module, then flattened and bit by bit
for tool in ('check', 'loops'):
    c = log(tool)
    if not re.search(r'Found and reported \d+ problems', c):
        bad.append('%s did not run: %s' % (tool, (re.findall(r'^.*ERROR.*$', c, re.M) or ['no error line'])[0]))
    for text in re.findall(r'^Warning: (.*(?:\n    .*){0,4})', c, re.M):
        m = re.match(r'(?:multiple conflicting drivers for |Drivers conflicting with a constant .*? driver:|Wire )(\S+?)\.\\?(\S+)', text)
        code = 'two' if re.match('multiple|Drivers', text) else 'none' if 'no driver' in text else 'loop' if 'loop' in text else 'other'
        mod, name = m.groups() if m else ('-', '-')
        if code == 'loop':                      # named by its first cell's place in the source
            m = re.search(r'in module (\w+)', text), re.search(r'source: [^|\s]*?([\w.]+:\d+)', text)
            mod, name = [x[1] if x else '-' for x in m]
        name = re.sub(r'\W+$', '', name)
        if tool == 'loops':
            name = name.split('.')[-1]
        judge(tool, re.sub(r'^\\|\$.*', '', mod), code, name, text.replace('\n', ' '))
    print('%s: %s' % (tool, (re.findall(r'Found and reported \d+ problems', c) or ['no verdict'])[-1]))

bad += ['allowance not needed: ' + '|'.join(k) for k, c in allow.items() if not c]
seen = list(dict.fromkeys(bad))
for b in seen[:80]:
    print('FAIL ' + b)
print('%s: ql_elab, %d findings, %d names allowed' % ('FAILED' if bad else 'PASSED', len(seen), len(allow)))
sys.exit(1 if bad else 0)

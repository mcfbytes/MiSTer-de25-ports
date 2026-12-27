#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes de25/rtl/sm510_flat.sv: rtl/sm510.sv with rtl/cpu/instructions.sv, its interface of tasks, folded in as inst_*.
"""usage: flat_sm510.py [--check]   --check: write nothing, exit 1 if the committed file is not what this would write"""
import os
import re
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
OUT = 'de25/rtl/sm510_flat.sv'
CODE = re.compile(r'//[^\n]*|/\*.*?\*/|"[^"\n]*"', re.S)


def die(msg):
    sys.exit('flat_sm510: ' + msg)


def code_sub(pattern, repl, text):
    """re.sub on the code only: comments and strings pass through unchanged"""
    out, pos = [], 0
    for m in CODE.finditer(text):
        out += [re.sub(pattern, repl, text[pos:m.start()]), m.group(0)]
        pos = m.end()
    return ''.join(out + [re.sub(pattern, repl, text[pos:])])


def blank(text):
    return CODE.sub(' ', text)


def once(pattern, repl, text, what):
    new, n = re.subn(pattern, lambda m: repl, text, flags=re.S)
    if n != 1:
        die('%s: %d matches, expected 1' % (what, n))
    return new


def build():
    cpu = open(os.path.join(ROOT, 'rtl/sm510.sv')).read()
    itf = open(os.path.join(ROOT, 'rtl/cpu/instructions.sv')).read()

    m = re.match(r'\s*interface instructions \((.*?)\n\);\n(.*)\nendinterface\s*$', itf, re.S)
    if not m:
        die('rtl/cpu/instructions.sv is not one interface')
    ports, body = blank(m.group(1)), m.group(2)
    inputs = re.findall(r'(\w+)\s*(?:,|$)', ports.strip())
    if len(inputs) != len(re.findall(r'\binput\b', ports)) or 'output' in ports or 'inout' in ports:
        die('a port of the interface is not a plain input')

    inst = re.search(r'\n  instructions inst \((.*?)\n  \);\n', cpu, re.S)
    if not inst:
        die('no instance of the interface in rtl/sm510.sv')
    conn = re.findall(r'\.(\w+)\s*\(\s*(\w+)\s*\)', blank(inst.group(1)))
    if [a for a, b in conn] != inputs or any(a != b for a, b in conn):
        die('the instance does not connect each port to the net of its own name')

    # what the interface declares outside its tasks, and the tasks: these get the prefix, a task's locals do not
    top = re.sub(r'\b(task|function)\b.*?\bend\1\b', lambda t: ' ', blank(body), flags=re.S)
    names = re.findall(r'^\s*(?:reg|wire|localparam)\b\s*(?:\[[^\]]*\]\s*)?(\w+)', top, re.M)
    names += re.findall(r'\btask\s+(?:automatic\s+)?(\w+)\s*\(', blank(body))
    names += re.findall(r'\bfunction\s+(?:\[[^\]]*\]\s*)?(\w+)\s*\(', blank(body))
    if len(set(names)) != len(names):
        die('a name is declared twice in the interface')
    for t in re.findall(r'\b(?:task|function)\b(.*?)\bend(?:task|function)\b', blank(body), re.S):
        for n in re.findall(r'\b(?:reg|int|integer)\s*(?:\[[^\]]*\]\s*)?(\w+)', t):
            if n in names or n in inputs:
                die('a task-local name hides an interface name: ' + n)
    if re.search(r'\binst_', blank(cpu) + blank(body)):
        die('the prefix inst_ is already in use')

    used = set(re.findall(r'\binst\.(\w+)', blank(cpu)))
    if used - set(names):
        die('not declared in the interface: ' + ' '.join(sorted(used - set(names))))

    body = code_sub(r'(?<![\w.\'])(%s)\b' % '|'.join(sorted(names, key=len, reverse=True)), r'inst_\1', body)
    # always_comb drives it: an initial value would be a second driver
    body = once(r'reg \[3:0\] inst_melody_tone_cycles = 0;', 'reg [3:0] inst_melody_tone_cycles;', body, 'melody_tone_cycles')
    cpu = cpu[:inst.start()] + '\n' + body.rstrip() + '\n' + cpu[inst.end():]
    cpu = code_sub(r'\binst\.(\w+)', r'inst_\1', cpu)
    if re.search(r'\binst\b', blank(cpu)):
        die('a use of the instance is left')
    # the SM5a's digit count is a task argument that is always 9, and the bound of two loops: a constant of the module here
    if len(re.findall(r'\bw_length\s*=(?!=)', blank(cpu))) != 1:
        die('w_length is set in more than one place')
    cpu = once(r'\n    w_length  = 4\'h9;', '', cpu, 'the value of w_length')
    cpu = once(r'\n    reg \[3:0\] w_length;', '', cpu, 'the variable w_length')
    for what, pattern, repl, want in (('arguments', r'\(reg \[3:0\] w_length(?:, )?', '(', 3),
                                      ('calls', r'(?<=[a-z])\(w_length(?:, )?', '(', 5)):
        if len(re.findall(pattern, blank(cpu))) != want:
            die('w_length: %d %s, expected %d' % (len(re.findall(pattern, blank(cpu))), what, want))
        cpu = code_sub(pattern, repl, cpu)
    cpu = once(r'\n  task inst_ptw\(', "\n  localparam [3:0] w_length = 4'd9;\n\n  task inst_ptw(", cpu, 'inst_ptw')
    cpu = '\n'.join(line.rstrip() for line in cpu.split('\n'))
    return ('// Written by de25/tools/flat_sm510.py from rtl/sm510.sv and rtl/cpu/instructions.sv: do not edit.\n'
            '// The interface\'s registers, wires and tasks are the module\'s own here, as inst_* (de25/NOTES.md, "sm510").\n'
            + cpu)


text = build()
path = os.path.join(ROOT, OUT)
if sys.argv[1:] == ['--check']:
    same = os.path.exists(path) and open(path).read() == text
    print('%s: flat_sm510 --check' % ('PASSED' if same else 'FAILED'))
    sys.exit(0 if same else 1)
if sys.argv[1:]:
    sys.exit(__doc__)
open(path, 'w').write(text)
print('wrote %s, %d lines' % (OUT, text.count('\n')))

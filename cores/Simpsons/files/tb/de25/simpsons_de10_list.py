#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes Simpsons_list.qsf, or with --check says whether it is up to date: the macros and constraint files of the DE10
build in the form port-check.py reads, which rtl/features/simpsons_platform.qip's computed file names are not."""
import os, re, sys
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
KEEP = re.compile(r'^\s*set_global_assignment\s+-name\s+(VERILOG_MACRO|SDC_FILE)\s')
out, seen = [], set()


def visit(path):
    path = os.path.normpath(path)
    if path in seen or path == 'sys/sys.qip':
        return
    seen.add(path)
    for line in open(os.path.join(ROOT, path)):
        line = line.strip()
        m = re.match(r'(?:set_global_assignment\s+-name\s+(?:QIP_FILE|SOURCE_TCL_SCRIPT_FILE)|source)\s+"?([^"\s\[]+)"?\s*$', line)
        if m:
            visit(m.group(1))
        elif KEEP.match(line) and '$simpsons_sys_path' not in line:
            out.append(re.sub(r'\s+', ' ', line))


visit('Simpsons.qsf')
text = '''# SPDX-License-Identifier: GPL-3.0-or-later
# Written by tb/de25/simpsons_de10_list.py from Simpsons.qsf, for de25/tools/port-check.py. Not a project that builds
''' + '\n'.join(out) + '\n'
name = os.path.join(ROOT, 'Simpsons_list.qsf')
if sys.argv[1:] == ['--check']:
    ok = os.path.exists(name) and open(name).read() == text
    print('simpsons_de10_list: %d lines of %d files, %s' % (len(out), len(seen), 'up to date' if ok else 'FAIL: Simpsons_list.qsf is stale'))
    sys.exit(not ok)
open(name, 'w').write(text)

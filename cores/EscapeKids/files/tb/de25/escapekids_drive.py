#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Nets of emu that are read and driven by nothing, or by two, over the build's own files and macros. Such a net stops a DE25 build
(Quartus 16788) and its value is each build's free choice. yosys (slang reader) lists them over the whole of emu but not one whose reader is
not read itself, as the debug indexes that stopped the Simpsons' build; Verilator lists those. Three controls must be seen.
usage: escapekids_drive.py <scratch folder>   needs yosys with slang, verilator"""
import os, re, subprocess, sys
PRJ = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.chdir(PRJ)
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = os.path.abspath(sys.argv[1])
os.makedirs(O, exist_ok=True)
# inputs left open on an instance: Quartus ties them to 0. The LF buffer, dump slots 1 to 5, the second slot and the RAM's second
# address are unused options. zoom is a function's argument, which this reader makes one register for its two calls
ALLOW = re.compile(r'''u_frame\.\\ln_(hs|vs|lvbl|dout|pxl|v)$|u_dump\.din[1-5]$|u_bank[03]\.u_2slots\.slot1_addr$|u_sound\.u_cpu\.u_ram\.addr1a$|
    Hq2x\.mono$|rd_pzoffset\.zoom$''', re.X)
e = qfiles.parse('EscapeKids_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
inc = [O, '.', 'sys/de25', 'sys', 'de25', 'rtl', 'rtl/vendor/jtcores/modules/jtframe/hdl/inc', 'rtl/vendor/jtcores/modules/jtkcpu/hdl']
esc = lambda x: re.sub(r'''([\\"'\s])''', r'\\\1', x)
open(O + '/build_id.v', 'w').write('`define BUILD_DATE "000000"\n')
open(O + '/stub.sv', 'w').write('module de25_pll_core(input refclk, rst, output outclk_0, outclk_1, outclk_2, outclk_3, locked);\n'
                                'assign {outclk_0,outclk_1,outclk_2,outclk_3} = {4{refclk}}; assign locked = ~rst; endmodule\n')


def nets(files):
    open(O + '/d.f', 'w').write('\n'.join([esc('-D' + m) for m in mac] + ['-I' + i for i in inc] + [esc(f) for f in files] + [O + '/stub.sv']) + '\n')
    t = subprocess.run(['yosys', '-m', 'slang', '-p', 'read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 100000 '
                        '--blackboxed-module video_freak --blackboxed-module video_freezer --error-limit 0 --top emu -DDE25_PIX_TX_PS=5555 '
                        '-f %s/d.f; proc; check' % O], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout
    if 'End of script' not in t:
        sys.exit('FAIL escapekids_drive: yosys did not finish\n' + t[-2000:])
    n = set(re.findall(r'^Warning: (?:Wire |multiple conflicting drivers for )(\S+)', t, re.M))
    n = {x.rstrip(':') for x in n} | set(re.findall(r'^Warning: (found logic loop.*)', t, re.M))
    return {x for x in n if not ALLOW.search(x)}, len(n)


def undriven(files):
    """Verilator's list, of the core's own files; the LF buffer's outputs have no reader"""
    open(O + '/v.f', 'w').write('\n'.join(['"-D%s"' % m.replace('"', '\\"') for m in mac] + ['-I' + i for i in inc] + files + [O + '/stub.sv']) + '\n')
    t = subprocess.run(['verilator', '--lint-only', '--timing', '-Wall', '-Wno-fatal', '--bbox-unsup', '-UVERILATOR', '-DDE25_PIX_TX_PS=5555',
                        '--top-module', 'emu', '-f', O + '/v.f'], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout
    if '%Error' in t or '%Warning' not in t:
        sys.exit('FAIL escapekids_drive: verilator did not finish\n' + t[-2000:])
    n = [x for x in re.findall(r'^%Warning-(?:UNDRIVEN|MULTIDRIVEN|LATCH|IMPLICIT): (.*)', t, re.M) if not x.startswith('sys/')]
    return {x for x in n if not re.search(r"'ln_(hs|vs|lvbl|dout|pxl|v)'", x)}, len(n)


def control(name, end, a, b, by=None):
    f = next(x for x in hdl if x.endswith(end))
    t = open(f).read()
    assert t.count(a) == 1, (name, t.count(a))
    g = O + '/' + os.path.basename(f)
    open(g, 'w').write(t.replace(a, b))
    return (by or nets)([g if x == f else x for x in hdl])[0]


bad, n = nets(hdl)
print('%s emu: %d nets listed, %d of them not allowed' % ('BAD ' if bad else 'ok  ', n, len(bad)), *sorted(bad), sep='\n  ')
v, n = undriven(hdl)
print('%s the core\'s files, Verilator: %d listed, %d of them not allowed' % ('BAD ' if v else 'ok  ', n, len(v)), *sorted(v), sep='\n  ')
bad |= v
G = '/jtsimson_game.v'
drv = 'assign ram_din    = cpu_dout;'
c1 = control('no driver', G, drv, '')
c2 = control('two drivers', G, drv, drv + '\nassign ram_din = debug_bus;')
c3 = control('no driver', G, "assign dbg_hist_index = 4'd0;", '', undriven)
ok = any("'dbg_hist_index'" in x for x in c3)
bad = bad or not ok
print('%s control, without the debug index\'s driver: %s' % ('ok  ' if ok else 'BAD ', 'seen' if ok else 'NOT seen'))
for c, w in ((c1, "without the driver of the game's ram_din"), (c2, 'with a second one')):
    ok = any(x.endswith('u_game.ram_din') for x in c)
    bad = bad or not ok
    print('%s control, %s: %s' % ('ok  ' if ok else 'BAD ', w, 'seen' if ok else 'NOT seen'))
print('escapekids_drive: ' + ('FAIL' if bad else 'PASS'))
sys.exit(bool(bad))

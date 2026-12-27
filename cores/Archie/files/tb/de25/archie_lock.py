#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/archie_lock.sh's text work. OUT: writes both file lists, upstream's text from git (or ARCHIE_BASEDIR);
# OUT cover LOG: demands that the program reached every part; OUT faults: plants the faults and prints their names.
import os
import re
import subprocess
import sys
O, BASE = sys.argv[1], 'f12623a'
# at least this much in 20 million clocks, and in proportion in a shorter run
LOW = {'reads': 100000, 'writes': 20000, 'irqs': 100, 'frames': 20, 'pixels': 10000, 'video': 10000, 'cursor': 100, 'sound': 1000,
       'audio': 100, 'ide': 5, 'keys': 5}
FAULTS = {
    'iocsel': ('rtl/ioc.v', 't_sel[2]          ? t_out[2] :', 't_sel[2]          ? t_out[1] :'),
    'iocirq': ('rtl/ioc.v', '{t_reload[2:0], por', '{t_reload[2], t_reload[0], t_reload[1], por'),
    'page': ('rtl/memc_translator.v', 'hit[2*c] ? num[2*c] : num[2*c+1]', 'hit[2*c+1] ? num[2*c+1] : num[2*c]'),
    'sounddma': ('rtl/memc.v', '\t\tif (dma_request_r) begin', '\t\tif (dma_request_r & ~flybk) begin'),
    'ide': ('rtl/ide.v', 'io_readdata <= error;', 'io_readdata <= ~error;'),
}


def read(p):
    with open(p, encoding='latin1', newline='') as fh:
        return fh.read().replace('\r', '')


def write(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'w', encoding='latin1') as fh:
        fh.write(t)


def base(f):
    if os.environ.get('ARCHIE_BASEDIR'):
        return read(os.environ['ARCHIE_BASEDIR'] + '/' + f)
    return subprocess.run(['git', 'show', '%s:%s' % (BASE, f)], stdout=subprocess.PIPE, check=True).stdout.decode('latin1').replace('\r', '')


def synth(s):
    s = re.sub(r'(?s)//\s*(?:synthesis|synopsys) translate_off.*?//\s*(?:synthesis|synopsys) translate_on', lambda m: '\n' * m.group(0).count('\n'), s)
    return re.sub(r'\$display\s*\([^;]*;', ';', s)       # MEMC and its page table print every write


if len(sys.argv) == 2:
    files = re.findall(r'^set_global_assignment -name \w*VERILOG_FILE \[file join \$::quartus\(qip_path\) (\S+) \]', read('de25/files_de25.qip'), re.M)
    files = [('de25/' + f).replace('de25/../', '') for f in files]
    skip = ('rtl/sdram.v', 'rtl/hps_ext.v', 'rtl/EEPROM_24C0x.sv')
    files = [f for f in files if f.startswith(('rtl/', 'de25/rtl/')) and f not in skip and not f.endswith(('pll.sv', 'video_clk.sv'))]
    files.sort(key=lambda f: 'rtl/amber/' not in f)      # the first file's directory goes on the include path
    assert len(files) > 25 and files[0].startswith('rtl/amber/'), 'files_de25.qip not read'
    inc = ['rtl/amber/' + n for n in os.listdir('rtl/amber') if n.endswith('.v')]    # the include files among them
    assert inc, 'no include files'
    for f in inc:
        write(O + '/a5/' + f, read(f))
        write(O + '/up/' + f, base(f))
    a5, up = [], []
    for f in files:
        write(O + '/a5/' + f, synth(read(f)))
        a5.append(O + '/a5/' + f)
        if f.startswith('rtl/'):
            t = synth(base(f))
            if f == 'rtl/fdc/fdc1772.sv':                # without a sensitivity list the block would never yield in a simulator
                assert len(re.findall(r'(?m)^always begin$', t)) == 1
                t = re.sub(r'(?m)^always begin$', 'always @(*) begin', t)
            write(O + '/up/' + f, t)
            up.append(O + '/up/' + f)
    for f in ('rtl/amber/sram_line_en.v', 'rtl/amber/sram_byte_en.v'):
        write(O + '/up/' + f, base(f))
        up.append(O + '/up/' + f)
    write(O + '/up.f', '\n'.join(up + ['tb/de25/archie_lock_up.sv']) + '\n')
    write(O + '/a5.f', '\n'.join(a5) + '\n')
elif sys.argv[2] == 'cover':
    t = read(sys.argv[3])
    part = min(1, 65536 * len(re.findall(r'^H ', t, re.M)) / 20000000)
    got = {k: int(v) for k, v in re.findall(r'(\w+) (\d+)', (re.findall(r'^N (.*)', t, re.M) or [''])[0])}
    low = ['%s %d' % (k, got.get(k, 0)) for k, v in LOW.items() if got.get(k, 0) < max(1, v * part)]
    if low:
        print('FAIL the program reached too little: ' + ', '.join(low))
        sys.exit(1)
else:
    lst = read(O + '/a5.f')
    for name, (f, old, new) in FAULTS.items():
        s = read(O + '/a5/' + f)
        assert old in s, 'cannot plant ' + name
        # the ARM's files stay first in the list, for the include path
        write('%s/%s/%s' % (O, name, f), s.replace(old, new))
        write('%s/%s.f' % (O, name), lst.replace('%s/a5/%s\n' % (O, f), '%s/%s/%s\n' % (O, name, f)))
        print(name)

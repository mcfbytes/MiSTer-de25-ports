#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The files under de25/rtl/ that follow from upstream's: init/*.hex (upstream's .mif files, for $readmemh) and
# mctrl_a5.vhd (rtl/mctrl.vhd with the edit below; VHDL has no preprocessor). Also: every dpram and dprom instance fits
# what sharpmz_ram_a5.vhd assumes (one clock, one width, a known init file of the RAM's size). No simulator.
# usage: python3 -I tb/de25/sharpmz_copies.py [--write]   (check, or write the files again after an upstream change)
import glob
import hashlib
import os
import re
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
WRITE = '--write' in sys.argv
fails = 0


def fail(msg):
    global fails
    fails += 1
    print('FAIL ' + msg)


def same(dst, text):
    if WRITE:
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        open(dst, 'w', newline='').write(text)
    if not os.path.exists(dst) or open(dst, newline='').read() != text:
        fail('%s is not what its original gives (--write writes it)' % dst)


# ---- the contents
def mif(path):
    """the bytes of a .mif as Quartus reads it, None where it says nothing"""
    t = re.sub(r'--[^\n]*', '', open(path).read())
    head, body = re.split(r'CONTENT\s+BEGIN', t, flags=re.I)
    val = {k.upper(): v.upper() for k, v in re.findall(r'(\w+)\s*=\s*(\w+)\s*;', head)}
    if (val['WIDTH'], val['ADDRESS_RADIX'], val['DATA_RADIX']) != ('8', 'HEX', 'HEX'):
        fail('%s: width or radix is not what this script reads' % path)
    mem = [None] * int(val['DEPTH'])
    for st in re.split(r'END\s*;', body, flags=re.I)[0].split(';'):
        if ':' not in st:
            continue
        a, v = st.split(':')
        v = [int(x, 16) for x in v.split()]
        r = re.findall(r'[0-9A-Fa-f]+', a)
        lo = int(r[0], 16)
        for i in range(int(r[1], 16) - lo + 1 if '..' in a else len(v)):
            mem[lo + i] = v[i % len(v)]
    return mem


sv, vh = open('de25/rtl/sharpmz_ram_a5.sv').read(), open('de25/rtl/sharpmz_ram_a5.vhd').read()
number = {m[0]: int(m[1]) for m in re.findall(r'init_file = "([^"]*)" then\s+return (\d+);', vh)}
number.pop('')
arm = {int(n): (int(aw), f) for n, aw, f in re.findall(r'CONTENTS == (\d+) && AW == (\d+)\) begin[^\n]*\n\s*initial \$readmemh\("([^"]+)"', sv)}
if len(number) != 5 or sorted(number.values()) != sorted(arm):
    fail('the numbers of sharpmz_ram_a5.vhd and .sv do not match')
for name, n in number.items():
    aw, dst = arm[n]
    src = 'rtl/' + name[2:]
    if os.path.basename(src)[:-4] != os.path.basename(dst)[:-4]:
        fail('%s: number %d is %s in the .sv' % (name, n, dst))
    m = mif(src)
    gaps = m.count(None)
    print('%-28s %6d bytes, %d not given, %d words in the RAM' % (os.path.basename(src), len(m), gaps, 1 << aw))
    if len(m) > 1 << aw:
        fail('%s does not fit in %d words' % (src, 1 << aw))
    m += [None] * ((1 << aw) - len(m))
    same(dst, ''.join('%02x\n' % (b or 0) for b in m))
if sorted(glob.glob('de25/rtl/init/*')) != sorted(f for _, f in arm.values()):
    fail('de25/rtl/init holds other files')

# ---- the reset one-shot, on the clock (de25/NOTES.md, "The machine reset")
OLD = """    process (CLKBUS(CKMASTER), COLD_RESET, WARM_RESET, RESET_MACHINE)
    begin
        if COLD_RESET = '1' or WARM_RESET = '1' or RESET_MACHINE = '1' then
            if COLD_RESET = '1' then
                delay <= 15;
            elsif WARM_RESET = '1' then
                delay <= 31;
            else
                delay <= 31;
            end if;

        elsif CLKBUS(CKMASTER)'event and CLKBUS(CKMASTER) = '1' then
            if delay = 63 then
                delay <= 0;
            elsif delay /= 0 then
                delay <= delay + 1;
            end if;
        end if;
    end process;
    SYSTEM_RESET <= '1' when delay > 0
                    else '0';
"""
NEW = """    process (CLKBUS(CKMASTER))
    begin
        if CLKBUS(CKMASTER)'event and CLKBUS(CKMASTER) = '1' then
            if COLD_RESET = '1' then
                delay   <= 15;
                SYS_RST <= '1';
            elsif WARM_RESET = '1' or RESET_MACHINE = '1' then
                delay   <= 31;
                SYS_RST <= '1';
            elsif delay = 63 then
                delay   <= 0;
                SYS_RST <= '0';
            elsif delay /= 0 then
                delay   <= delay + 1;
            end if;
        end if;
    end process;
    SYSTEM_RESET <= SYS_RST;
"""
SIG = 'signal delay                 : integer range 0 to 63;\n'
SHA = '18c0b043'
raw = open('rtl/mctrl.vhd', newline='').read()
if hashlib.sha256(raw.encode()).hexdigest()[:8] != SHA:
    fail('rtl/mctrl.vhd is not the text the edit was read against (sha256 %s): read it again' % hashlib.sha256(raw.encode()).hexdigest()[:8])
t = raw
for a, b in ((OLD, NEW), (SIG, SIG.replace(';', ' := 15;') + "signal SYS_RST               : std_logic                        := '1';\n")):
    if t.count(a) != 1:
        fail('rtl/mctrl.vhd: %d of %r, wanted 1' % (t.count(a), a[:60]))
    t = t.replace(a, b)
same('de25/rtl/mctrl_a5.vhd', '-- rtl/mctrl.vhd for the DE25-Nano: tb/de25/sharpmz_copies.py holds the edit and checks this copy\n' + t)

# ---- the RAMs
count = 0
CLOCKS = {'CLKBUS(CKMASTER)', 'MZ_IOCTL_CLK', 'IOCTL_CLK', 'SYS_CLK', 'clkA', 'clkB'}     # all clk_sys (de25/NOTES.md, "Block RAM")
for f in sorted(glob.glob('rtl/**/*.vhd', recursive=True)):
    t = re.sub(r'--[^\n]*', '', open(f, encoding='latin-1').read())
    if re.match(r'rtl/(dpram|dprom)\.vhd$', f):
        continue
    for m in re.finditer(r'(\w+)\s*:\s*(?:entity\s+work\.)?(dpram|dprom)\s+generic\s+map\s*\((.*?)\)\s*port\s+map\s*\((.*?)\)\s*;', t, re.S | re.I):
        label, ent = m.group(1), m.group(2).lower()
        g = dict((k.lower(), v.strip()) for k, v in re.findall(r'(\w+)\s*=>\s*([^,\n]+)', m.group(3)))
        p = dict((k.lower(), v.strip()) for k, v in re.findall(r'(\w+)\s*=>\s*((?:\([^()]*\)|[^,()]|\((?:[^()]|\([^()]*\))*\))+)', m.group(4)))
        count += 1
        at = '%s %s' % (f, label)
        if any('REGISTERED' in v and 'UNREGISTERED' not in v for k, v in g.items() if k.startswith('outdata')):
            fail('%s: a registered output' % at)
        for k in ('widthad', 'width'):
            if g.get(k + '_b', g.get(k + '_a')) != g.get(k + '_a') and (k + '_b') in g:
                fail('%s: %s differs between the ports' % (at, k))
        init = g.get('init_file', '""').strip('"')
        if init and init not in number:
            fail('%s: init file %s is not known' % (at, init))
        if init in number and g['widthad_a'] != str(arm[number[init]][0]):
            fail('%s: %s has %s address bits, %d wanted' % (at, init, g['widthad_a'], arm[number[init]][0]))
        clk = {p.get('clock_a'), p.get('clock_b')}
        if not clk <= CLOCKS:
            fail('%s: clocks %s' % (at, clk))
        if '-v' in sys.argv:
            print(at, ent, g, {k: p[k] for k in p if k.startswith(('clock', 'wren'))})
print('%d dpram and dprom instances' % count)
if count != 12:
    fail('12 instances were read when the port was made')
qip = open('de25/files_de25.qip').read()
for no, yes in (('rtl/mctrl.vhd', 'rtl/mctrl_a5.vhd'), ('rtl/dpram.vhd', 'rtl/sharpmz_ram_a5.vhd'), ('rtl/dprom.vhd', 'rtl/sharpmz_ram_a5.sv'),
                ('rtl/wd1793_mem.v', 'rtl/ram_a5.sv'), ('rtl/tape_ddr.sv', 'rtl/tape_ddr_a5.sv')):
    if '../%s ' % no in qip or ' %s ' % yes not in qip:
        fail('de25/files_de25.qip: %s belongs there, %s does not' % (yes, no))
print('%s: sharpmz_copies, %d failures' % ('FAILED' if fails else 'PASSED', fails))
sys.exit(1 if fails else 0)

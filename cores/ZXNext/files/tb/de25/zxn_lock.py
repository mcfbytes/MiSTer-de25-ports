#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/zxn_lock.sh's text work.
#   text OUT [FAULTFILE FROM TO]   both texts of the core's VHDL, made legal for GHDL and with the ports the bench needs
#   prog OUT SEED                  2 MB of SDRAM: an engine of our own in every ROM and random Z80N code that uses the whole machine
# The boot ROM is replaced by the same engine in both texts, so nothing of the machine's firmware is in the run.
import os
import random
import re
import sys

A5 = 'de25/rtl/'


def read(p):
    with open(p, encoding='latin1', newline='') as fh:
        return fh.read().replace('\r\n', '\n')


def write(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'w', encoding='latin1') as fh:
        fh.write(t)


def sub(t, a, b, n=1):
    assert t.count(a) == n, '%d, not %d, of %r' % (t.count(a), n, a)
    return t.replace(a, b)


# ---------------------------------------------------------------- the texts
def text(out, fault):
    files = [('de25/' + f).replace('de25/../', '') for f in
             re.findall(r'VHDL_FILE \[file join \$::quartus\(qip_path\) (\S+)', read('de25/files_de25.qip'))]
    files = [f for f in files if not f.endswith('tzxplayer.vhd')]
    assert len(files) == 44, len(files)
    orig = {os.path.basename(f)[:-4]: f for f in re.findall(r'VHDL_FILE\s+(rtl/\S+)', read('files.qip'))}
    orig.update({os.path.basename(f)[:-4]: f for f in ('rtl/mister/ps2_keyb.vhd', 'rtl/mister/bram.vhd', 'rtl/mister/zxnext_top.vhd')})
    rom = 'constant ROM : ROM_ARRAY := (\n' + ',\n'.join(','.join('x"%02X"' % b for b in engine()[i:i + 16]) for i in range(0, 8192, 16)) + ');\n'
    new_l, up_l = [], []
    used = 0
    for f in files:
        base = os.path.basename(f)[:-4]
        t = read(f)
        if fault and f == fault[0]:
            t = sub(t, fault[1], fault[2])
            used = 1
        if base == 'bootrom':
            t = re.sub(r'(?s)constant ROM : ROM_ARRAY := \(.*?\);\n', lambda m: rom, t)
        if base == 'zxnext_top_a5':
            t = sub(t, '\t\tesp_reset_o       : out std_logic\n', '\t\tesp_reset_o       : out std_logic; tb_ce_r, tb_ce_f : out std_logic\n')
            t = sub(t, '   ce_cpu_r <= cpu_n and not cpu;\n', '   ce_cpu_r <= cpu_n and not cpu; tb_ce_r <= ce_cpu_r; tb_ce_f <= ce_cpu_f;\n')
        write('%s/new/%s.vhd' % (out, base), t)
        new_l.append('new/%s.vhd' % base)
        b = base[:-3] if base.endswith('_a5') else base
        if b in ('fifop', 't80n_pack'):          # GHDL refuses upstream's: to_unsigned(-1), and a signal in a package
            t = read(f)
            if b == 't80n_pack':
                t = read(orig[b]).replace('   signal Z80N_seq_s    : Z80N_seq;', '')
        elif b != 'bootrom':
            t = read(orig[b])
        if b == 't80n':                          # 9 bits and 4: Quartus 17 pairs them from the right, GHDL refuses
            t = sub(t, 'ioq := (ioq and x"7") xor', 'ioq := ("000000" & ioq(2 downto 0)) xor')
        if b == 'zxnext_top':
            t = sub(t, "\t\treturn (others => '0');\n\tend function;", '\t\treturn X"00";\n\tend function;')
            t = sub(t, '\t\t\twhen "11" =>\n\t\t\t\tif off <= X"F8"', '\t\t\twhen others =>\n\t\t\t\tif off <= X"F8"')
            # the CPU's clock comes from the bench, which gives every edge at one time, as met hold times do on the board;
            # upstream's own generator stays and runs beside it: the bench compares its level after every edge
            t = sub(t, '   CLK_CPU <= CLK_i0 when', '   CLK_CPU <= tb_cpu;\n   tb_gen <= CLK_i0 when')
            t = sub(t, '\t\tesp_reset_o       : out std_logic\n', '\t\tesp_reset_o       : out std_logic; tb_cpu : in std_logic; tb_gen : out std_logic;\n'
                    '\t\ttb_speed : in std_logic_vector(1 downto 0); tb_speed_o : out std_logic_vector(1 downto 0)\n')
            # q0 samples the speed on CLK_i0's edge, before the CPU's registers see theirs: the bench gives it the value of before
            t = sub(t, 'not (zxn_cpu_speed(1) and zxn_cpu_speed(0)) and q0_enable', 'not (tb_speed(1) and tb_speed(0)) and q0_enable')
            t = sub(t, '   tb_gen <= ', '   tb_speed_o <= zxn_cpu_speed;\n   tb_gen <= ')
        if b == 'bram':
            t = re.sub(r'(\bram\s*:\s*)work\.', r'\1entity work.', t)
            i = re.search(r'(?i)library ieee;\s*use ieee\.std_logic_1164\.all;\s*library altera_mf;', t).start()
            t = t[i:] + '\n' + t[:i]              # dpram and mlab before their users
            t = sub(t, '\tWEA    : in  std_logic;', '\tWEA    : in  std_logic_vector(0 downto 0);')
            t = sub(t, 'wren_a\t\t=> WEA,', 'wren_a\t\t=> WEA(0),')
        write('%s/up/%s.vhd' % (out, b), t)
        up_l.append('up/%s.vhd' % b)
    assert used or not fault, 'the fault is in none of the files'
    write(out + '/new.f', '\n'.join(new_l) + '\n')
    write(out + '/up.f', '\n'.join(up_l) + '\n')
    comp = []
    v = read('tb/de25/zxn_lock_ram.sv')
    for m in ('altsyncram', 'altdpram'):
        b = re.search(r'module %s #\(parameter (.*?)\)\n\t\((.*?)\);\n' % m, v, re.S)
        gen = ['%s : %s := %s' % (g.split('=')[0].strip(), 'string' if '"' in g else 'integer', g.split('=')[1].strip()) for g in b.group(1).split(',')]
        ports, d, r = [], '', ''
        for p in b.group(2).split(','):
            x = re.match(r'\s*(?:(input|output) (?:wire|reg)\s*(\[\w+-1:0\])?\s*)?(\w+)', p)
            if x.group(1):
                d, r = ('in' if x.group(1) == 'input' else 'out'), x.group(2) or ''
            ports.append('%s : %s %s' % (x.group(3), d, 'std_logic_vector(%s downto 0)' % r[1:-3] if r else 'std_logic'))
        comp.append('component %s\ngeneric (%s);\nport (%s);\nend component;\n' % (m, ';\n'.join(gen), ';\n'.join(ports)))
    write(out + '/altera_mf.vhd', 'library ieee; use ieee.std_logic_1164.all;\npackage altera_mf_components is\n' + ''.join(comp) + 'end package;\n')
    mif = re.search(r'CONTENT BEGIN(.*)END;', read('rtl/mister/keyjoy_sdpram_64_6.mif'), re.S).group(1)
    write(out + '/keyjoy.bin', '\n'.join(re.findall(r'\b[01]{6}\b', mif)) + '\n')


# ---------------------------------------------------------------- the program
def w(n):
    return [n & 255, n >> 8 & 255]


def nr(r, v):
    return [0xED, 0x91, r, v & 255]


CODE0, CODE1, STACK = 0x40, 0xE0, 0x3E           # pages of 8 KB: random code, and the page of the stack
VARS = 0xFE00                                    # the engine's variables, in the stack's page


def engine():
    """8 KB at 0, and in every ROM: it pages random code in at C000 and calls it, for ever"""
    m = [0] * 8192

    def put(a, b):
        m[a:a + len(b)] = b
    put(0, [0xF3, 0xC3] + w(0x100))
    put(0x38, [0xC3] + w(0x1D1D))
    put(0x66, [0xED, 0x45])
    # the interrupt: counts in RAM, reads the ULA's port, RETI
    put(0x1D1D, [0xF5, 0xE5, 0x2A] + w(VARS + 2) + [0x23, 0x22] + w(VARS + 2) + [0xDB, 0xFE, 0x32] + w(VARS + 4) + [0xE1, 0xF1, 0xFB, 0xED, 0x4D])
    put(0x1E00, [0x1D] * 257)                    # IM 2's table
    p = [0xF3] + nr(0x57, STACK) + [0x31] + w(0xFDF0)
    # the machine: type and timing from the image, then out of the configuration mode
    p += [0x3A] + w(VARS + 6) + [0xED, 0x92, 0x05, 0x3A] + w(VARS + 5) + [0xED, 0x92, 0x03]
    p += nr(0x0A, 0x11) + nr(0x08, 0x1E) + nr(0x82, 0xFF) + [0x3E, 0x1E, 0xED, 0x47, 0xED, 0x5E]
    put(0x100, p + [0xC3] + w(0x200))
    # the loop
    q = [0xF3, 0xAF, 0x01] + w(0x123B) + [0xED, 0x79]                                 # Layer 2 not mapped
    q += [0xED, 0x5F, 0xE6, 0x1F, 0x01] + w(0x7FFD) + [0xED, 0x79]                    # port 7FFD: a bank, a ROM, the screen
    q += [0xED, 0x5F, 0xE6, 0x1E, 0x01] + w(0x1FFD) + [0xED, 0x79]
    q += nr(0x50, 0xFF) + nr(0x51, 0xFF) + nr(0x57, STACK) + [0x31] + w(0xFDF0)
    q += [0x3A] + w(VARS) + [0x3C, 0xFE, CODE1, 0x20, 0x02, 0x3E, CODE0, 0x32] + w(VARS) + [0xED, 0x92, 0x56]
    q += nr(0x62, 0) + nr(0xC5, 0)                                                    # the last page's copper and CTC interrupts end
    q += [0xFB, 0xCD] + w(0xC000) + [0xC3] + w(0x200)
    put(0x200, q)
    return m


def reg_value(r, R):
    """a register the program and the copper may write, with a value that leaves the engine its memory"""
    v = R.randrange(256)
    if r in (0x12, 0x13):
        v = R.randrange(0x15)
    elif 0x52 <= r <= 0x55:
        v = R.choice([0x0A, 0x0B, 0x0E, R.randrange(0x3C)])
    elif r == 0x07:
        v = R.choice([0, 1, 2, 3, 3, 3])
    elif r == 0x08:
        v = v & 0x3F | (0x40 if R.random() < 0.1 else 0)
    elif r == 0x15:
        v |= 1
    elif r == 0x68:
        v = v & 0x7F if R.random() < 0.8 else v
    elif r == 0x69:
        v = v & 0x3F | R.choice([0x80, 0x80, 0xC0, 0x40])
    elif r == 0x6B:
        v = v | 0x80 if R.random() < 0.7 else v
    elif r in (0x6E, 0x6F):
        v &= 0xBF
    elif r in (0x18, 0x19, 0x1A, 0x1B):
        v = R.choice([0, 255, 255, v])
    elif r == 0x05:
        v = v & 0xF8 | R.choice([0, 0, 4]) & MODE_MASK | 0
    return v


MODE_MASK = 0                                    # 50 or 60 Hz stays as the image sets it
COPPER_REGS = [0x07, 0x12, 0x14, 0x15, 0x16, 0x17, 0x18, 0x1A, 0x1C, 0x26, 0x27, 0x2F, 0x30, 0x31, 0x32, 0x33, 0x40, 0x41, 0x43, 0x44, 0x4A,
               0x4B, 0x4C, 0x64, 0x68, 0x6A, 0x6B, 0x6C, 0x6E, 0x6F, 0x70, 0x71, 0x75, 0x76, 0x77, 0x78, 0x79]
REGS = COPPER_REGS + [0x06, 0x08, 0x09, 0x0B, 0x13, 0x19, 0x1B, 0x20, 0x22, 0x23, 0x2D, 0x2E, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x42, 0x52, 0x53,
                      0x54, 0x55, 0x52, 0x53, 0x54, 0x55, 0x69, 0x69, 0x7F, 0x8C, 0x90, 0x93, 0x98, 0x9B, 0xA0, 0xA2, 0xA8, 0xA9, 0xB8, 0xB9, 0xBA, 0xBB,
                      0xC0, 0xC4, 0xC5, 0xC6, 0xC8, 0xC9, 0xCA, 0xCC, 0xCD, 0xCE]
READ_REGS = [0, 1, 2, 3, 5, 6, 7, 8, 9, 0x0B, 0x0E, 0x12, 0x14, 0x15, 0x18, 0x1E, 0x1F, 0x22, 0x23, 0x28, 0x34, 0x41, 0x44, 0x50, 0x52, 0x68, 0x69,
             0x8C, 0xC0, 0xC4, 0xC8, 0xC9, 0xCA, 0xB0, 0xB1, 0xB2]
DACS = [0x0F, 0x1F, 0x3F, 0x4F, 0x5F, 0xB3, 0xDF, 0xF1, 0xF3, 0xF9, 0xFB]


def page(R):
    """7.9 KB of random code for C000; every address it writes lies in 4000-BFFF, where the data pages are"""
    c = []

    def ram(n=64, lo=0x4000):
        return R.randrange(lo, 0xBFFF - n)

    def out(port, v):
        return [0x01] + w(port) + [0x3E, v & 255, 0xED, 0x79]
    for r in (0x52, 0x53, 0x54, 0x55):
        c += nr(r, reg_value(r, R))
    c += nr(0x07, reg_value(0x07, R)) + nr(0x69, reg_value(0x69, R)) + nr(0x43, R.randrange(256))
    c += nr(0x15, reg_value(0x15, R)) + nr(0x70, R.choice([0, 0x10, 0x20]) | R.randrange(16)) + nr(0x12, R.randrange(0x15))
    kinds = ['alu'] * 14 + ['mem'] * 10 + ['nreg'] * 12 + ['rreg'] * 5 + ['block'] * 6 + ['ports'] * 6 + ['ay'] * 6 + ['dac'] * 3 + ['spr'] * 4 + \
        ['pal'] * 3 + ['dma'] * 3 + ['uart'] * 3 + ['ctc'] * 2 + ['spi'] * 3 + ['i2c'] * 1 + ['ulap'] * 2 + ['cop'] * 1 + ['stack'] * 4 + ['n'] * 7 + ['l2map'] * 1 + ['ix'] * 4 + ['ei'] * 1
    n = 0
    while len(c) < 7600:
        n += 1
        k = R.choice(kinds)
        if k == 'alu':
            for _ in range(R.randrange(2, 9)):
                x = R.randrange(3)
                if x == 0:
                    y = R.randrange(0x40, 0xC0)
                    c += [y if y & 7 != 6 and not 0x70 <= y <= 0x77 else 0x80]
                elif x == 1:
                    c += [0xCB, R.choice([y for y in range(256) if y & 7 != 6])]
                else:
                    c += R.choice([[0x3E, R.randrange(256)], [0xC6, R.randrange(256)], [0x27], [0x2F], [0x37], [0x3F], [0x07], [0x17], [0x08], [0xD9], [0xEB],
                                   [0x03], [0x1B], [0x24], [0x0D], [0x09], [0x29], [0x19], [0xED, 0x44], [0xED, 0x5F], [0xED, 0x52], [0xED, 0x6A], [0x10, 0x00], [0x28, 0x00], [0x38, 0x00]])
        elif k == 'mem':
            a = w(ram())
            c += R.choice([[0x32] + a, [0x3A] + a, [0x22] + a, [0x2A] + a, [0xED, 0x43] + a, [0xED, 0x5B] + a, [0xED, 0x53] + a, [0x21] + a + [R.choice([0x34, 0x35, 0x77, 0x70, 0x7E, 0x86, 0xAE, 0xB6, 0xBE])],
                           [0x21] + a + [0xCB, R.choice(range(6, 256, 8))], [0x21] + a + [0xED, R.choice([0x67, 0x6F])], [0x21] + a + [0x36, R.randrange(256), 0x23, 0x36, R.randrange(256)],
                           [0x11] + a + [0x12, 0x1A]])
        elif k == 'nreg':
            r = R.choice(REGS)
            v = reg_value(r, R)
            c += R.choice([nr(r, v), [0x3E, v, 0xED, 0x92, r], out(0x243B, r) + out(0x253B, v)])
        elif k == 'rreg':
            c += out(0x243B, R.choice(READ_REGS)) + [0x04, 0xED, 0x78, 0x32] + w(ram())
        elif k == 'block':
            op = R.choice([0xB0, 0xB0, 0xB8, 0xA0, 0xA8, 0xB1, 0xA4, 0xAC, 0xB4, 0xBC, 0xA5, 0xB7])
            c += [0x21] + w(ram(300, 0x4200)) + [0x11] + w(ram(300, 0x4200)) + [0x01] + w(R.randrange(1, 120)) + [0xED, op]
        elif k == 'ports':
            x = R.randrange(4)
            if x == 0:
                c += [0x3E, R.randrange(256), 0xD3, 0xFE]
            elif x == 1:
                c += [0x3E, R.choice([0, 1, 2, 6, 0x3E, R.randrange(64)]), 0xD3, 0xFF]
            elif x == 2:
                c += [0x3E, R.randrange(256), 0xDB, R.choice([0xFE, 0xFF, 0x1F, 0x37, 0xDF]), 0x32] + w(ram())
            else:
                c += [0x01] + w(R.choice([0xFADF, 0xFBDF, 0xFFDF, 0xFFFD, 0x303B, 0x123B, 0x143B, 0x0FFD, 0x183B, 0x103B, 0x113B])) + [0xED, 0x78, 0x32] + w(ram())
        elif k == 'ay':
            r = R.randrange(16)
            c += out(0xFFFD, r if R.random() < 0.9 else R.choice([0xFF, 0xFE, 0xFD]) & R.choice([0xFF, 0xDF, 0xBF])) + out(0xBFFD, R.randrange(16) if r in (1, 3, 5, 13) else R.randrange(256))
        elif k == 'dac':
            c += [0x3E, R.randrange(256), 0xD3, R.choice(DACS)]
        elif k == 'spr':
            c += out(0x303B, R.randrange(256)) + [0x21] + w(ram(300)) + [0x01] + (w(0x5B | R.choice([0, 0x4000])) if R.random() < 0.4 else w(0x57 | R.randrange(4, 60) << 8)) + [0xED, 0xB3]
            if R.random() < 0.5:                 # a sprite that is seen
                c += out(0x303B, R.randrange(128)) + [0x01] + w(0x57)
                for v in (R.randrange(256), R.randrange(32, 224), R.randrange(256) & 0xFE, 0xC0 | R.randrange(64), R.randrange(256)):
                    c += [0x3E, v, 0xED, 0x79]
        elif k == 'pal':
            c += nr(0x43, R.randrange(256)) + nr(0x40, R.randrange(256)) + [0x01] + w(0x253B)
            c += sum((nr(R.choice([0x41, 0x44]), R.randrange(256)) for _ in range(R.randrange(1, 6))), [])
        elif k == 'dma':
            n_ = R.randrange(1, 300)
            io = R.random() < 0.35
            seq = [0x83, 0xC3, 0x7D] + w(ram(320, 0x4200)) + w(n_)
            seq += R.choice([[0x14], [0x54, R.choice([0, 1, 2])], [0x04], [0x24]])
            seq += [0x28] if io else R.choice([[0x10], [0x50, R.choice([0, 1, 2])], [0x00], [0x50, 0x22, R.randrange(1, 4)]])
            seq += [R.choice([0xAD, 0xAD, 0xCD])] + w(R.choice([0x005B, 0x0057, 0x00DF]) if io else ram(320, 0x4200)) + [R.choice([0x82, 0x92]) & 0xDF, 0xCF, 0x87]
            c += [0x0E, 0x6B if R.random() < 0.8 else 0x0B]
            for v in seq:
                c += [0x3E, v, 0xED, 0x79]
            if R.random() < 0.5:
                c += [0x3E, 0xBF, 0xED, 0x79, 0xED, 0x78, 0x32] + w(ram())
        elif k == 'uart':
            c += out(R.choice([0x133B, 0x133B, 0x133B, 0x143B, 0x153B, 0x163B]), R.randrange(256)) if R.random() < 0.7 else out(0x143B, R.choice([5, 0x85, 0x10]))
        elif k == 'ctc':
            c += out(0x183B + R.randrange(8) * 256, 0x05 | R.choice([0, 0x80]) | R.choice([0, 0x20, 0x40, 0x10]))
            c += [0x3E, R.randrange(0x50, 256), 0xED, 0x79]
        elif k == 'spi':
            c += [0x3E, R.choice([0xFE, 0xFD, 0xFB, 0xFF, 0x7F]), 0xD3, 0xE7, 0x3E, R.randrange(256), 0xD3, 0xEB, 0xDB, 0xEB, 0x32] + w(ram())
            if R.random() < 0.3:
                c += [0x21] + w(ram(40)) + [0x01, 0xEB, R.randrange(2, 20), 0xED, R.choice([0xB2, 0xB3])]
        elif k == 'i2c':
            c += out(0x103B, R.randrange(2)) + out(0x113B, R.randrange(2))
        elif k == 'ulap':
            c += out(0xBF3B, R.choice([R.randrange(64), 0x40])) + out(0xFF3B, R.randrange(256)) + [0xED, 0x78, 0x32] + w(ram())
        elif k == 'cop':
            c += nr(0x62, 0) + nr(0x61, 0)
            for _ in range(R.randrange(4, 60)):
                if R.random() < 0.3:             # wait for a line
                    x = 0x8000 | R.randrange(56) << 9 | R.randrange(312)
                else:
                    r = R.choice(COPPER_REGS)
                    x = r << 8 | reg_value(r, R)
                c += nr(0x63, x >> 8) + nr(0x63, x)
            c += nr(0x62, R.choice([0x40, 0x80, 0xC0]))
        elif k == 'stack':
            p, q = R.choice([(0xF5, 0xF1), (0xC5, 0xE1), (0xE5, 0xD1), (0xD5, 0xC1)])
            c += [p, q] if R.random() < 0.6 else [0xED, 0x8A, R.randrange(256), R.randrange(256), q]
        elif k == 'n':
            c += R.choice([[0xED, x] for x in (0x23, 0x24, 0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x30, 0x31, 0x32, 0x33, 0x93, 0x94, 0x95)] + [[0xED, 0x27, R.randrange(256)]] +
                          [[0xED, x, R.randrange(256), R.randrange(256)] for x in (0x34, 0x35, 0x36)] + [[0x21] + w(ram()) + [0x01, 0xFE, R.randrange(256), 0xED, 0x90]])
        elif k == 'l2map':                       # writes only: a mapped read would take the engine away
            c += out(0x123B, R.choice([0x01, 0x03, 0x41, 0x81, 0xC1, 0x02, 0x10 | R.randrange(4), 0]))
        elif k == 'ix':
            y = R.choice([0xDD, 0xFD])
            d = R.randrange(256)
            c += [y, 0x21] + w(ram(300, 0x4100)) + R.choice([[y, 0x7E, d], [y, 0x36, d, R.randrange(256)], [y, 0x34, d], [y, 0xCB, d, R.choice(range(6, 256, 8))], [y, 0x86, d], [y, 0x23, y, 0x74, d], [y, 0x44, y, 0x85]])
        elif k == 'ei':
            c += [R.choice([0xF3, 0xFB, 0xFB])]
    return (c + [0xC9] + [0xC9] * 8192)[:8192], n


def prog(out, seed):
    R = random.Random(seed)
    img = bytearray(2 * 1024 * 1024)
    e = bytes(engine())
    for s in range(0x20):                        # every ROM and divMMC's RAM
        img[s * 8192:(s + 1) * 8192] = e
    for p in range(0xE0):
        a = (p + 0x20) * 8192
        if a + 8192 > len(img):
            break
        img[a:a + 8192] = bytes(page(R)[0]) if CODE0 <= p < CODE1 else bytes(R.randrange(256) for _ in range(8192))
    a = (STACK + 0x20) * 8192 + (VARS & 0x1FFF)
    typ = seed % 4 + 1
    img[a] = CODE0 + R.randrange(CODE1 - CODE0) - 1
    img[a + 2] = img[a + 3] = 0
    img[a + 5] = 0x80 | typ << 4 | typ           # +2: count, +4: port FE, +5: NR 03, +6: NR 05
    img[a + 6] = 0x40 | (4 if seed // 4 % 2 else 0)
    with open(out, 'wb') as fh:
        fh.write(img)


if __name__ == '__main__':
    if sys.argv[1] == 'text':
        text(sys.argv[2], [x.encode().decode('unicode_escape') for x in sys.argv[3:]])
    else:
        prog(sys.argv[2], int(sys.argv[3]))

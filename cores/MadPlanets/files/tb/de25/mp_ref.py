#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Upstream's whole core for a simulator, beside this board's: every module gets the prefix up_, and each register that is
clocked by another register sees its clock 1 ns after that register and its data TD ns after (de25/NOTES.md, "One clock").
usage: mp_ref.py OUTDIR [BASE]   writes OUTDIR/up.v, OUTDIR/up_votrax/*.vhd's list is mp_vhdl.sh's   (BASE: master)"""
import re
import subprocess
import sys

out, base = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else 'master'


def git(f):
    return subprocess.run(['git', 'show', '%s:%s' % (base, f)], capture_output=True, check=True).stdout.decode('latin-1').replace('\r', '')


def sub(t, a, b, n=1):
    if t.count(a) != n:
        sys.exit('FAIL mp_ref: %d matches, not %d, of: %s' % (t.count(a), n, a))
    return t.replace(a, b)


def inst(t, name, a, b):
    m = re.search(r'^\w+ +(#\([^\n]*\) *)?%s ?\(.*?^\);' % name, t, re.M | re.S)
    if not m:
        sys.exit('FAIL mp_ref: no instance ' + name)
    return t[:m.start()] + sub(m.group(0), a, b) + t[m.end():]


D = 'assign #`TD '
F = {}
for f in ['Arcade-QBert.sv', 'rtl/mylstar_board.v', 'rtl/ma216_board.v', 'rtl/riot.v', 'rtl/dpram.v', 'rtl/ram.v', 'rtl/hiscore.v',
          'rtl/6502/cpu6502.v', 'rtl/6502/ALU.v', 'rtl/8088/eu_rom.v', 'rtl/8088/biu_min.v', 'rtl/8088/mcl86_eu_core.v', 'rtl/8088/i8088.v'] + \
         ['rtl/7400/x%s.v' % x for x in '74138 74139 74157 74161 74166 74189 74244 74245 74283 74298 74367 74374 74379 7474'.split()] + \
         ['rtl/controls/%s.sv' % x for x in 'snk_aim_quant4 aim_quant16 rotary_target_servo madplanets_aim_servo madplanets_pause_grant'.split()] + \
         ['sys/' + x for x in 'arcade_video.v video_mixer.sv video_freezer.sv scandoubler.v hq2x.sv gamma_corr.sv'.split()]:
    F[f] = git(f)
F['sync_fix'] = re.search(r'^module sync_fix\b.*?^endmodule', git('sys/sys_top.v'), re.M | re.S).group(0)

# what a simulator refuses and Quartus 17 takes
t = F['Arcade-QBert.sv']
t = sub(t, '`include "sys/emu_ports.vh"', git('sys/emu_ports.vh'))
for w in ('IP1710', 'IP4740', 'IPA1J2'):
    t = sub(t, 'wire [7:0] %s;' % w, 'reg [7:0] %s;' % w)
t = sub(t, '~status[6],    // test 2\n      };', '~status[6]\n      };')
t = sub(t, '''        joystick_0[8], // test 1
        ~status[6],    // test 2''', '''        joystick_0[8], // test 1
        ~status[6]''') if 'joystick_0[8], // test 1\n        ~status[6],' in t else t
F['Arcade-QBert.sv'] = t
F['sys/hq2x.sv'] = sub(F['sys/hq2x.sv'], 'output [23:0] Result', 'output reg [23:0] Result')
t = F['sys/video_mixer.sv']           # Quartus 17 sees names declared inside an unnamed generate block from outside
t, n = re.subn(r'wire \[\w+:0\] ([RGB]_in)\b', r'assign \1', t)
if n != 6:
    sys.exit('FAIL mp_ref: video_mixer')
t = sub(t, 'reg frz;', 'reg frz;\nwire [DWIDTH_SD:0] R_in, G_in, B_in;')
F['sys/video_mixer.sv'] = t
F['rtl/ma216_board.v'] = sub(F['rtl/ma216_board.v'], '    .audio_out_u(),\n', '')

# the clocks: a register's own output is the clock's source, data leave it TD later
c = F['rtl/7400/x74161.v']
F['rtl/7400/x74161.v'] = sub(sub(c, 'output reg [3:0] Q,', 'output [3:0] Q,\n  output reg [3:0] Qr = 0,'), 'wire [3:0] nq = Q', D + 'Q = Qr;\nwire [3:0] nq = Q')
for a in ('Q <= 4', 'Q <= P', 'Q <= nq'):
    F['rtl/7400/x74161.v'] = sub(F['rtl/7400/x74161.v'], a, a.replace('Q ', 'Qr '))
F['rtl/7400/x74166.v'] = sub(F['rtl/7400/x74166.v'], 'assign Q', D + 'Q')
F['rtl/7400/x74189.v'] = sub(F['rtl/7400/x74189.v'], 'assign Q', D + 'Q')
F['rtl/7400/x74374.v'] = sub(F['rtl/7400/x74374.v'], 'assign Q', D + 'Q')
F['rtl/ram.v'] = sub(F['rtl/ram.v'], 'assign Q', D + 'Q')
F['rtl/dpram.v'] = sub(F['rtl/dpram.v'], 'assign dout', D + 'dout')
for n in ('74298', '74379'):
    c = F['rtl/7400/x%s.v' % n]
    v = 'Y' if n == '74298' else 'Q'
    c = sub(c, 'output reg [3:0] ' + v, 'output [3:0] ' + v)
    c = re.sub(r'\n(  %s <= |  %s  <= )' % (v, v), '\n  %sr <= ' % v, c)
    F['rtl/7400/x%s.v' % n] = sub(c, '\nalways @', '\nreg [3:0] %sr = 0;\n%s%s = %sr;\nalways @' % (v, D, v, v))
c = F['rtl/7400/x7474.v']
for k in '12':
    c = sub(c, 'output reg Q' + k, 'output reg Qr%s = 0,\n  output Q%s' % (k, k))
    c = c.replace('Q%s <=' % k, 'Qr%s <=' % k)
    c = sub(c, 'assign nQ' + k, '%sQ%s = Qr%s;\nassign nQ%s' % (D, k, k, k))
F['rtl/7400/x7474.v'] = c

b = F['rtl/mylstar_board.v']
raws = [('CLK', 'CLK'), ('nCLK', '~CLK'), ('CLK5', 'CLK5'), ('nCLK5', '~CLK5'), ('HBL', 'K17.Qr[0]'), ('G175', 'G17_r[5]'), ('G161', 'G16_r[1]'),
        ('HH0', '~G16_r[3]'), ('J161', 'J16.Qr[1]'), ('J78', '~G6.Qr[3]'), ('J911', '~CLK & ~G8.Qr2'),
        ('J74', 'J16.Qr[0] & ~J16.Qr[1] & ~J16.Qr[2] & ~CLK5'), ('NWR', 'WR_nr'), ('CPU', 'CPU_CLK')]
b = b.replace('E11_12_Q|E13_Q', 'E11_12_Q')
b = b.replace('always @(posedge CLK) ', 'always @(posedge c_CLK) ').replace('always @(posedge CLK5)', 'always @(posedge c_CLK5)')
b = b.replace('always @(posedge nWR)', 'always @(posedge c_NWR)').replace('always @(posedge CPU_CLK)', 'always @(posedge c_CPU)')
b = sub(b, 'always @(posedge G17_Q[5])', 'always @(posedge c_G175)')
for i, a, k in [('D11', 'G16_Q[1]', 'G161'), ('G11', '~HH[0]', 'HH0'), ('D17', 'HBLANK', 'HBL'), ('F16', 'HBLANK', 'HBL'), ('G6', 'CLK5', 'CLK5'),
                ('J16', 'CLK5', 'CLK5'), ('J17', 'CLK5', 'CLK5'), ('K17', 'CLK5', 'CLK5'), ('H5', 'J9_11', 'J911'), ('H6', 'J9_11', 'J911'),
                ('L12', '~CLK', 'nCLK'), ('H12', '~CLK5', 'nCLK5'), ('K1', 'J7_4', 'J74'), ('K2', 'J7_4', 'J74'), ('K3', 'J7_4', 'J74'),
                ('L4_5', 'CLK', 'CLK'), ('L5_6', 'CLK', 'CLK'), ('L6_7', 'CLK', 'CLK'), ('L7_8', 'CLK', 'CLK'), ('G13', 'CLK', 'CLK'),
                ('G14', 'CLK', 'CLK'), ('G15', 'CLK', 'CLK'), ('J10', 'CLK', 'CLK'), ('J11', 'CLK', 'CLK')]:
    b = inst(b, i, '.clk(%s)' % a, '.clk(c_%s)' % k)
b = inst(b, 'G8', '.clk1(J7_8)', '.clk1(c_J78)')
b = inst(b, 'G8', '.clk2(CLK)', '.clk2(c_CLK)')
b = inst(b, 'J13', '.clk1(J16_Q[1])', '.clk1(c_J161)')
b = inst(b, 'J13', '.clk2(H[1])', '.clk2(c_J161)')
b = inst(b, 'L10', '.clk1(G16_Q[1])', '.clk1(c_G161)')
b = inst(b, 'B1', '.WR_n(WR_n)', '.WR_n(WR_nr)')
for a, r in (('addr', 'addr_r'), ('dout', 'cpu_dout_r'), ('IOM', 'IOM_r'), ('RD_n', 'RD_nr')):      # the CPU's own registers, clock CPU_CORE_CLK
    b = inst(b, 'B1', '.%s(%s)' % (a, r.replace('_r', '') if a != 'RD_n' else a), '.%s(%s)' % (a, r))
# gates that take a clock as data (d_CLK5 too) must see it as it was, or no sprite would ever be written: TK, never 0
b = sub(b, 'wire K13_8 = CLK5 | CLK;', 'wire #`TK K13_8 = CLK5 | CLK;')
b = sub(b, 'wire K13_11 = K12_6 | CLK;', 'wire #`TK K13_11 = K12_6 | CLK;')
b = sub(b, 'wire J8_3 = CLK5 |', 'wire J8_3 = d_CLK5 |')
b = b.replace('& ~CLK5);', '& ~d_CLK5);')
b = sub(b, 'reg [5:0] G16_Q, G17_Q;\nreg [7:0] A8, E16, A9, A10;', '''reg [5:0] G16_r = 0, G17_r = 0;
wire [5:0] G16_Q, G17_Q;
wire [7:0] E16;
reg [7:0] E16_r = 0;
reg [7:0] A8, A9, A10;
%sG16_Q = G16_r;
%sG17_Q = G17_r;
%sE16 = E16_r;
wire WR_nr, RD_nr, IOM_r;
wire [19:0] addr_r;
wire [7:0] cpu_dout_r;
%saddr = addr_r;
%scpu_dout = cpu_dout_r;
%sIOM = IOM_r;
%sRD_n = RD_nr;
wire #`TK d_CLK5 = CLK5;
assign #`TK WR_n = WR_nr;
''' % ((D,) * 7) + ''.join('wire #1 c_%s = %s;\n' % r for r in raws))
b = sub(b, '  G16_Q <=', '  G16_r <=')
b = sub(b, '  G17_Q <=', '  G17_r <=')
b = sub(b, '  E16 <=', '  E16_r <=')
for r in ('H5_P', 'H6_P', 'K1_D', 'K2_D', 'K3_D', 'J10_addr', 'J11_addr'):
    b, n = re.subn(r'\b%s <= ' % r, '%s_r <= ' % r, b)
    b, m = re.subn(r'^reg (\[\d:0\]) %s;' % r, r'reg \1 %s_r = 0;\nwire \1 %s;\n%s%s = %s_r;' % (r, r, D, r, r), b, flags=re.M)
    if (n, m) != (1, 1):
        sys.exit('FAIL mp_ref: %s %d %d' % (r, n, m))
left = re.findall(r'posedge (?!clk_sys|c_|CPU_CORE_CLK)\w+|\.clk[12]?\((?!clk_sys|c_)[^)]*\)', b)
if left:
    sys.exit('FAIL mp_ref: clocks left: %s' % left)
F['rtl/mylstar_board.v'] = b
m = F['rtl/ma216_board.v']
m = sub(m, 'wire U10B;', 'wire U10B;\nwire #1 c_clk = clk;')
m = m.replace('posedge clk)', 'posedge c_clk)')
m = sub(m, '.clk(clk),', '.clk(c_clk),')
F['rtl/ma216_board.v'] = sub(m, '.PHI2(clk),', '.PHI2(c_clk),')

t = '\n'.join(F.values()) + '\n'
mods = sorted(set(re.findall(r'^\s*module\s+(\w+)', t, re.M)), key=len, reverse=True) + ['pll', 'hps_io', 'VotraxSound']
for n in mods:
    t = re.sub(r'^(\s*module\s+)%s\b' % n, r'\1up_' + n, t, flags=re.M)
    t = re.sub(r'^(\s*)%s(\s*#\s*\(|\s+\w+\s*(?:\(|$))' % n, r'\1up_%s\2' % n, t, flags=re.M)
open(out + '/up.v', 'w', encoding='latin-1').write('`timescale 1ns/1ps\n' + t)
print('mp_ref: %d modules of %s' % (len(mods), base))

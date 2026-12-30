#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Upstream's whole core for a simulator, beside this board's: its text from git with the prefix up_ on every module, and these edits.
  1  Made clocks have no delay, so a register behind one would see data that change at the same edge. The D input of each such
     register is DLY ns late: it sees what was there before the edge (de25/NOTES.md, "One edge").
  2  The gate in front of the hit registers' clocks (HLP) is 4 ns later than the clock in it.
  3  The two dividers start with this board's (`RUN48, `RUN32).
  4  What a simulator refuses and Quartus 17 takes.
usage: frontline_ref.py OUTDIR [BASE]   writes OUTDIR/up.v   (BASE: master)   env: DLY (default 3; 0 gives the data after the edge)"""
import os
import re
import subprocess
import sys

out, base = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else 'master'
DLY = os.environ.get('DLY', '3')


def git(f):
    return subprocess.run(['git', 'show', '%s:%s' % (base, f)], capture_output=True, check=True).stdout.decode('latin-1').replace('\r', '')


def sub(t, a, b, n=1):
    if t.count(a) != n:
        sys.exit('FAIL frontline_ref: %d matches, not %d, of: %s' % (t.count(a), n, a))
    return t.replace(a, b)


def late(t, head, sigs, end='\n'):
    """in the block from head to end: each signal of sigs (name: bits) by its late copy, declared before the block"""
    i = t.index(head)
    if t.count(head) != 1:
        sys.exit('FAIL frontline_ref: not one: ' + head)
    j = t.index(end, i) + len(end)
    b, pre = t[i:j], ''
    h, body = b[:b.index(')') + 1], b[b.index(')') + 1:]
    for s, w in sigs.items():
        body, n = re.subn(r'\b%s\b' % s, 'l_%s' % s, body)
        if not n:
            sys.exit('FAIL frontline_ref: no %s in %s' % (s, head))
        if 'l_%s;' % s not in t:
            pre += 'wire [%d:0] l_%s;\nassign #%s l_%s = %s;\n' % (w - 1, s, DLY, s, s) if DLY != '0' else 'wire [%d:0] l_%s;\nassign l_%s = %s;\n' % (w - 1, s, s, s)
    return t[:i] + pre + h + body + t[j:]


F = {}
for f in ['Arcade-TaitoSJ.sv'] + ['rtl/' + x for x in '''TaitoSJCore.v Mc68705p3.v mcu_glue.v TaitoSJ_ram.v TaitoSJ_game_sound.v TaitoSJ_sync_bus.v
        TaitoSJ_objbus.v TaitoSJ_hit_bus.v rom_loader.sv ttl_chips.v hiscore.v pause.v jtframe_dcrm.v jtframe_fir.v jtframe_jt49_filters.v'''.split()] + \
         ['rtl/controls/%s.sv' % x for x in 'stick_controls snk_aim_quant4 analog_move8'.split()] + \
         ['modules/sound-jt49/hdl/%s.v' % x for x in 'jt49_eg jt49_noise jt49_exp jt49_div jt49_cen jt49_bus jt49'.split()] + \
         ['sys/' + x for x in 'arcade_video.v video_mixer.sv video_freezer.sv scandoubler.v hq2x.sv gamma_corr.sv'.split()]:
    F[f] = git(f)
F['sync_fix'] = re.search(r'^module sync_fix\b.*?^endmodule', git('sys/sys_top.v'), re.M | re.S).group(0)

BUS = {'Z80A_databus_out': 8}
c = F['rtl/TaitoSJCore.v']
c = sub(c, 'always @(posedge clkm_48MHZ) begin\n\tcencnt', 'always @(posedge clkm_48MHZ) if (`RUN48) begin\n\tcencnt')
c = sub(c, 'always @(posedge clkm_48MHZ) begin\n\tclkm_24MHZ', 'always @(posedge clkm_48MHZ) if (`RUN48) begin\n\tclkm_24MHZ')
c = sub(c, 'always @(posedge clkm_32MHZ) begin\n\tmcpucnt', 'always @(posedge clkm_32MHZ) if (`RUN32) begin\n\tmcpucnt')
c = sub(c, 'always @(posedge clkm_32MHZ) begin\n\tclkm_16MHZ', 'always @(posedge clkm_32MHZ) if (`RUN32) begin\n\tclkm_16MHZ')
c = sub(c, 'always @(clkm_48MHZ) begin', 'always @(*) begin')       # Quartus reads a multiplexer
for p in ('45', '67', '01'):
    c = late(c, 'always @(posedge PH%s) begin' % p, {'CRDH': 8, 'CGDH': 8, 'CBDH': 8}, 'end\n')
c = late(c, 'always @(posedge COIN_SET)', BUS, 'end\n')
for p in ('SMD12', 'SMD3', 'PRY', 'SPH3', 'SPH2', 'SPH1', 'SPV3', 'SPV2', 'SPV1', 'EXROM1', 'EXROM2'):
    c = late(c, 'always @(posedge %s)' % p, BUS)
c = late(c, 'always @(posedge EXPORT)', BUS, 'endcase\n')
c = late(c, 'always @(posedge clkm_4MHZ)', {'Z80A_BUSAK_OUT': 1})
c = late(c, 'always @(posedge sbclk_n)', {'SCD': 8, 'CD_out': 8, 'VERTBITS': 8}, 'end\n')
c = late(c, 'always @(posedge clkm_6MHZ) MA', {'next_ma': 6})
c = late(c, 'always @(posedge clkm_6MHZ) begin            \n', {'wr_stb': 1, 'Z80A_databus_out': 8}, 'end\n')
c = late(c, 'always @(posedge clkm_6MHZ or negedge U68B)', {'RGB': 16}, 'end\t\n')
c = sub(c, '\t.OB(OB),\n\n);', '\t.OB(OB)\n);')
c = sub(c, '//.q_b(mcu_ram_rdata)\n);', '.q_b()\n);')
F['rtl/TaitoSJCore.v'] = c
c = F['rtl/TaitoSJ_sync_bus.v']
for p in '123':
    c = late(c, 'always @(posedge SPH%s)' % p, {'Z80A_DATABUS': 8})
F['rtl/TaitoSJ_sync_bus.v'] = sub(c, 'assign U26_Q = ', 'assign #4 U26_Q = ')
c = F['rtl/TaitoSJ_objbus.v']
c = late(c, 'always @(posedge SOFF)', BUS)
c = late(c, 'always @(posedge clkm_6MHZ)  begin', {'LNCL1': 1, 'LNCL2': 1, 'LNLD1': 1, 'LNLD2': 1, 'OD': 8}, 'end\n')
c = late(c, 'always @(posedge clkb_6MHZ or negedge OBJOFF)', {'LBUF1_DATA_OUT': 4, 'LBUF2_DATA_OUT': 4}, 'end\n')
c = late(c, 'always @(posedge clkm_6MHZ) OB', {'LNSL2': 1, 'QX_bus': 8})
F['rtl/TaitoSJ_objbus.v'] = sub(c, ', .instance_name("OBJ_RAM")', '')
c = F['rtl/TaitoSJ_hit_bus.v']
c = late(c, 'always @(posedge clkm_6MHZ) begin', {'HITOB': 1}, 'end\n')
c = late(c, 'always @(posedge clkb_6MHZ or posedge HITCLEAR)', {'SCN1': 1, 'SCN2': 1, 'SCN3': 1, 'OBJ': 1})
for p in '012':
    c = late(c, 'always @(posedge HLP%s or posedge HITCLEAR)' % p, {'HD': 8})
F['rtl/TaitoSJ_hit_bus.v'] = c
c = F['rtl/TaitoSJ_game_sound.v']
for h, e in (('always @(posedge EPORT1 or negedge WR5000)', 'end\n'), ('always @(posedge EPORT1) DATA5000[6:0]', '\n'), ('always @(posedge EPORT2 or negedge SB2RST)', 'end\n')):
    c = late(c, h, {'CPU_DIN': 8}, e)
F['rtl/TaitoSJ_game_sound.v'] = c
c = F['rtl/ttl_chips.v']           # the only one of its cells that the core uses
i = c.index('module ls166x3 (', c.index('endmodule*/\nmodule ls166x3'))
c = c[i:c.index('module ls166x3_ce')]
F['rtl/ttl_chips.v'] = late(c, 'always @(posedge clk) begin', {'pinA': 8, 'pinB': 8, 'pinC': 8, 'PE': 1, 'clr': 1}, '  end\n\n')

t = F['Arcade-TaitoSJ.sv']         # its HPS_BUS is not used: the bench's up_hps_io gives what this board's hps_io gives
t = sub(t, 'wire        ioctl_wait = 0;', 'wire        ioctl_wait = 0;\nwire [7:0] unused_din;')
F['Arcade-TaitoSJ.sv'] = t
F['sys/hq2x.sv'] = sub(F['sys/hq2x.sv'], 'output [23:0] Result', 'output reg [23:0] Result')
t = F['sys/video_mixer.sv']        # Quartus 17 sees names declared inside an unnamed generate block from outside
t, n = re.subn(r'wire \[\w+:0\] ([RGB]_in)\b', r'assign \1', t)
if n != 6:
    sys.exit('FAIL frontline_ref: video_mixer')
F['sys/video_mixer.sv'] = sub(t, 'reg frz;', 'reg frz;\nwire [DWIDTH_SD:0] R_in, G_in, B_in;')
# rtl/dpram_dc.vhd's altsyncram: two ports, each reads its own write; the other port's write shows one clock later
F['dpram_dc'] = '''module dpram_dc #(parameter widthad_a = 8, parameter width_a = 8) (
input clock_a, input clock_b, input [widthad_a-1:0] address_a, input [widthad_a-1:0] address_b, input [width_a-1:0] data_a, input [width_a-1:0] data_b,
input wren_a, input wren_b, output reg [width_a-1:0] q_a, output reg [width_a-1:0] q_b);
reg [width_a-1:0] m [0:(1<<widthad_a)-1];
always @(posedge clock_a) begin if (wren_a) m[address_a] <= data_a; q_a <= wren_a ? data_a : m[address_a]; end
always @(posedge clock_b) begin if (wren_b) m[address_b] <= data_b; q_b <= wren_b ? data_b : m[address_b]; end
endmodule'''

t = '\n'.join(F.values()) + '\n'
mods = sorted(set(re.findall(r'^\s*module\s+(\w+)', t, re.M)), key=len, reverse=True) + ['pll', 'hps_io', 'T80pa']
for n in mods:
    t = re.sub(r'^(\s*module\s+)%s\b' % n, r'\1up_' + n, t, flags=re.M)
    t = re.sub(r'^(\s*)%s(\s*#\s*\(|\s+\w+\s*(?:\(|$))' % n, r'\1up_%s\2' % n, t, flags=re.M)
open(out + '/up.v', 'w', encoding='latin-1').write('`timescale 1ns/1ps\n' + t)
print('frontline_ref: %d modules of %s, data %s ns after a made clock' % (len(mods), base, DLY))

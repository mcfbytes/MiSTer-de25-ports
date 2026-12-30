#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Makes the copies de25/rtl/*_a5.vhd from upstream's files, or (no argument) checks that they are exactly that. VHDL has no
# `ifdef: each edit below is all that differs. The RAMs become de25/rtl/robotron_ram_a5.vhd's forms, and every expression in a
# port map gets a signal (VHDL-93 allows none). usage: python3 -I tb/de25/robotron_copies.py [--write|--control]
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))

class File:
    def __init__(s, name):
        s.name, s.decl, s.stmt = name, [], []
        raw = open('rtl/%s.vhd' % name, newline='', encoding='latin-1').read()
        s.crlf = '\r\n' in raw
        s.t = raw.replace('\r\n', '\n')

    def sub(s, old, new, n=1):
        assert s.t.count(old) == n, '%s: found %d of %d: %r' % (s.name, s.t.count(old), n, old)
        s.t = s.t.replace(old, new)

    # `formal => expr,` becomes `formal => sig,` and sig <= expr
    def port(s, old, expr, sig, typ='std_logic', n=1, decl=True):
        assert expr in old
        s.sub(old, old.replace(expr, sig), n)
        if decl:
            s.decl.append('signal %s : %s;' % (sig, typ))
            s.stmt.append('%s <= %s;' % (sig, expr))

    def rom(s, label, aw, dw, wclk, we, waddr, d, rclk, raddr, q):
        pat = re.compile(r'^([ \t]*)%s[ \t]*:[ \t]*entity work\.dpram\b.*?\n[ \t]*\);[ \t]*\n' % label, re.M | re.S)
        assert len(pat.findall(s.t)) == 1, label
        body = ('%s : entity work.robotron_sdp_a5\ngeneric map( dWidth => %d, aWidth => %d)\nport map(\n'
                '\twclk  => %s,\n\twe    => %s,\n\twaddr => %s,\n\td     => %s,\n\trclk  => %s,\n\traddr => %s,\n\tq     => %s\n);\n'
                % (label, dw, aw, wclk, we, waddr, d, rclk, raddr, q))
        s.t = pat.sub(lambda m: ''.join(m.group(1) + l + '\n' for l in body.split('\n')[:-1]), s.t)

    def signal(s, sig, expr, typ='std_logic'):
        s.decl.append('signal %s : %s;' % (sig, typ))
        s.stmt.append('%s <= %s;' % (sig, expr))
        return sig

    def done(s):
        # declarations before the architecture's `begin`, the assignments after it
        if not s.decl:
            t = s.t
        else:
            m = re.compile(r'^architecture\b.*?^begin[ \t]*\n', re.M | re.S | re.I).search(s.t)
            assert m, s.name
            head = m.group(0)
            i = head.rindex('begin')
            new = head[:i] + ''.join(x + '\n' for x in s.decl) + head[i:] + ''.join(x + '\n' for x in s.stmt)
            t = s.t[:m.start()] + new + s.t[m.end():]
        t = '-- rtl/%s.vhd as the DE25-Nano builds it; made by tb/de25/robotron_copies.py, do not edit (de25/NOTES.md).\n' % s.name + t
        return t.replace('\n', '\r\n') if s.crlf else t

def vec(n):
    return 'std_logic_vector(%d downto 0)' % (n - 1)

def soc():
    f = File('williams_soc')
    # the Verilog CPU's port is DOut: the component spells it the same, so that no tool has to match names by case
    f.sub('\tDout     : out std_logic_vector( 7 downto 0);\n\tADDR', '\tDOut     : out std_logic_vector( 7 downto 0);\n\tADDR')
    f.sub('\tDout             => cpu_dout,\n\tD ', '\tDOut             => cpu_dout,\n\tD ')
    f.port('clk              => not clock,', 'not clock', 'clock_n')
    f.port('nHALT            => cpu_halt_n and (not dl_upload) and (not pause),', 'cpu_halt_n and (not dl_upload) and (not pause)', 'cpu_halt_in_n')
    f.port('BLASTER_FIRE     => not BLASTER_BTN(0),', 'not BLASTER_BTN(0)', 'blaster_fire_n')
    f.rom('snd_rom', 12, 8, 'dl_clock', 'snd_rom_we', 'dl_addr(11 downto 0)', 'dl_data', 'clock', 'snd_addr(11 downto 0)', 'snd_do')
    f.signal('spch_waddr', '(dl_addr(13 downto 12) - "10") & dl_addr(11 downto 0)', vec(14))
    f.rom('spch_rom', 14, 8, 'dl_clock', 'spch_rom_we', 'spch_waddr', 'dl_data', 'clock', 'snd_addr', 'spch_do')
    f.port('reset         => not cpu_reset_n,\n', 'not cpu_reset_n', 'snd_reset')
    f.rom('snd_rom_r', 12, 8, 'dl_clock', 'snd_rom_we', 'dl_addr(11 downto 0)', 'dl_data', 'clock', 'snd_addr_r(11 downto 0)', 'snd_do_r')
    f.port('reset         => not cpu_reset_n or not blaster_stereo,', 'not cpu_reset_n or not blaster_stereo', 'snd_reset_r')
    return f

def cpu():
    f = File('williams_cpu')
    f.signal('clock_n', 'not clock')
    f.signal('romd4_we', 'dl_wr and romd4_cs')
    f.signal('romd6_we', 'dl_wr and romd6_cs')
    f.rom('cpu_video_addr_decoder', 9, 8, 'dl_clock', 'romd4_we', 'dl_addr(8 downto 0)', 'dl_data', 'clock_n', 'decoder_4_in', 'pseudo_address')
    f.rom('video_scan_addr_decoder', 9, 8, 'dl_clock', 'romd6_we', 'dl_addr(8 downto 0)', 'dl_data', 'clock_n', 'decoder_6_in', 'video_prom_address')
    f.port('win_en => blt_win_en and (sinistar or blaster),', 'blt_win_en and (sinistar or blaster)', 'blt_window')
    f.port('rw => not rom_pia_write,', 'not rom_pia_write', 'rom_pia_rw')
    f.port('rw => not widget_pia_write,', 'not widget_pia_write', 'widget_pia_rw')
    return f

def sc1():
    f = File('sc1')
    for label, hi, q in (('remap_upper', '7 downto 4', 'remap_byte(7 downto 4)'), ('remap_lower', '3 downto 0', 'remap_byte(3 downto 0)')):
        a = f.signal(label + '_addr', 'remap_sel & remap_data(%s)' % hi, vec(11))
        f.rom(label, 11, 4, 'dl_clock', 'dl_wr', 'dl_addr', 'dl_data', 'clk', a, q)
    return f

def ram():
    f = File('williams_ram')
    f.port('we   => ENL and WE,', 'ENL and WE', 'we_low')
    f.port('we   => ENH and WE,', 'ENH and WE', 'we_high')
    f.sub('cmos_ram : entity work.dpram\n', 'cmos_ram : entity work.robotron_cmos_a5\n')
    f.port('we_a    => dn_wr and dl_cs,', 'dn_wr and dl_cs', 'cmos_dn_we')
    f.port('we_b    => cmos_cs and WE,', 'cmos_cs and WE', 'cmos_cpu_we')
    return f

def rom():
    f = File('williams_rom')
    f.signal('clock_n', 'not clock')
    f.rom('low_rom', 17, 8, 'dl_clock', 'low_we', 'dl_addr(16 downto 0)', 'dl_data', 'clock_n', 'low_addr', 'low_data')
    a = f.signal('high_addr', 'bank(1 downto 0) & address(13 downto 0)', vec(16))
    f.rom('high_rom', 16, 8, 'dl_clock', 'high_we', 'dl_addr(15 downto 0)', 'dl_data', 'clock_n', a, 'high_data')
    a = f.signal('fixed_raddr', 'std_logic_vector(unsigned(fixed_addr(14 downto 0)) - 16#4000#)', vec(15))
    w = f.signal('fixed_waddr', 'std_logic_vector(unsigned(dl_addr(14 downto 0)) - 16#4000#)', vec(15))
    f.rom('fixed_rom', 15, 8, 'dl_clock', 'fixed_we', w, 'dl_data', 'clock_n', a, 'fixed_data')
    return f

def sound():
    f = File('williams_sound_board')
    f.port('RST_N   => not reset,', 'not reset', 'ce_rst_n')
    f.port('hold     => not ce_089, ', 'not ce_089', 'cpu_hold')
    return f

def cvsd():
    # a type conversion cannot be sliced: the converted value goes into a variable first
    f = File('hc55564')
    old = ('      v_out_lower := unsigned(std_logic_vector(\n                        resize(v_intfilter xor to_signed(16#200#, 10), 10)\n'
           '                      ))(9 downto 4);\n')
    f.sub(old, '      v_out_bits := std_logic_vector(resize(v_intfilter xor to_signed(16#200#, 10), 10));\n'
               '      v_out_lower := unsigned(v_out_bits(9 downto 4));\n', 2)
    f.sub('  variable v_out_int     : signed(9 downto 0);\n', '  variable v_out_int     : signed(9 downto 0);\n'
          '  variable v_out_bits    : std_logic_vector(9 downto 0);\n')
    return f

bad = 0
if '--ghdl-upstream' in sys.argv:          # for tb/de25/robotron_vhdl.sh: GHDL refuses the slice in upstream's text too
    open(sys.argv[-1], 'w', newline='', encoding='latin-1').write(cvsd().done())
    sys.exit(0)
files = [f() for f in (soc, cpu, sc1, ram, rom, sound, cvsd)]
for f in files:
    dst, t = 'de25/rtl/%s_a5.vhd' % f.name, f.done()
    if '--write' in sys.argv:
        open(dst, 'w', newline='', encoding='latin-1').write(t)
    else:
        cur = open(dst, newline='', encoding='latin-1').read()
        if '--control' in sys.argv: cur = cur.replace('clock', 'clocc', 1)
        if cur != t: print('FAIL %s is not rtl/%s.vhd with the listed edits' % (dst, f.name)); bad += 1
if '--write' not in sys.argv:
    print('%s: robotron_copies, %d files' % ('FAILED' if bad else 'PASSED', len(files)))
sys.exit(1 if bad else 0)

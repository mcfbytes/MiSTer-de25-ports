#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Makes de25/rtl/{defender_a5,williams_sound_board_a5}.vhd from upstream's files, or (no argument) checks that they are exactly that.
# VHDL has no `ifdef: each edit below is all that differs. usage: python3 -I tb/de25/defender_copies.py [--write|--control]
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))

def sub(t, old, new, n=1):
    assert t.count(old) == n, 'found %d of %d: %r' % (t.count(old), n, old)
    return t.replace(old, new)

def defender(t):
    # the ROMs: one writer, one reader
    for label, aw, we, waddr, raddr, q in (
            ('cpu_prog_rom', 15, 'romp_we', 'dn_addr(14 downto 0)', 'roms_addr(14 downto 0)', 'roms_do'),
            ('cpu_video_addr_decoder', 9, 'romd1_we', 'dn_addr(8 downto 0)', 'cpu_to_video_addr', 'cpu_to_video_do'),
            ('video_scan_addr_decoder', 9, 'romd2_we', 'dn_addr(8 downto 0)', 'video_scan_addr', 'video_scan_do'),
            ('snd_rom', 12, 'roms_we', 'dn_addr(11 downto 0)', 'snd_addr', 'snd_do')):
        pat = re.compile(r'^%s : (entity )?work\.dpram.*?\n\);\n' % label, re.M | re.S)
        assert len(pat.findall(t)) == 1, label
        t = pat.sub(lambda m: '%s : entity work.defender_sdp_a5\ngeneric map( dWidth => 8, aWidth => %d)\nport map(\n'
                    '\twclk  => dn_clk,\n\twe    => %s,\n\twaddr => %s,\n\td     => dn_data,\n\trclk  => clock_6,\n'
                    '\traddr => %s,\n\tq     => %s\n);\n' % (label, aw, we, waddr, raddr, q), t)
    t = sub(t, 'cmos_ram : entity work.dpram\n', 'cmos_ram : entity work.defender_cmos_a5\n')
    # VHDL-93 allows no expression in a port map
    t = sub(t, 'we_a   => (dn_wr or dn_nvram_wr) and cmos_cs,', 'we_a   => cmos_dn_we,')
    t = sub(t, '\tsignal roms_cs  : std_logic;\n', '\tsignal roms_cs  : std_logic;\n'
            '\tsignal romp_we, romd1_we, romd2_we, roms_we, cmos_dn_we : std_logic;\n')
    t = sub(t, '-- cpu program rom\n-- 4k D000', 'romp_we    <= dn_wr and romp_cs;\nromd1_we   <= dn_wr and romd1_cs;\n'
            'romd2_we   <= dn_wr and romd2_cs;\nroms_we    <= dn_wr and roms_cs;\ncmos_dn_we <= (dn_wr or dn_nvram_wr) and cmos_cs;\n\n'
            '-- cpu program rom\n-- 4k D000')
    # 6 bits against -13: never equal, and no tool has to take a negative number here (composite sync, which nothing reads)
    t = sub(t, 'elsif hcnt = hcnt_base+64-3-128 then', 'elsif false then')
    # upstream drives only dn_din(3 downto 0); the other bits are 0 here
    t = sub(t, 'vid_flip    <= screen_ctrl xor flip;\n', 'dn_din(7 downto 4) <= "0000";\n\nvid_flip    <= screen_ctrl xor flip;\n')
    return t

def sound(t):
    t = sub(t, 'clk089 : work.CEGen\n', 'clk089 : entity work.CEGen\n')
    t = sub(t, 'hold     => not ce_089, ', 'hold     => cpu_hold, ')
    t = sub(t, ' signal ce_089    : std_logic;\n', ' signal ce_089    : std_logic;\n signal cpu_hold  : std_logic;\n')
    t = sub(t, '-- pia cs\n', 'cpu_hold <= not ce_089;\n\n-- pia cs\n')
    return t

FILES = (('rtl/defender.vhd', 'de25/rtl/defender_a5.vhd', defender),
         ('rtl/williams_sound_board.vhd', 'de25/rtl/williams_sound_board_a5.vhd', sound))
bad = 0
for src, dst, f in FILES:
    raw = open(src, newline='', encoding='latin-1').read()
    crlf = '\r\n' in raw
    t = f(raw.replace('\r\n', '\n'))
    head = '-- %s as the DE25-Nano builds it; made by tb/de25/defender_copies.py, do not edit (de25/NOTES.md).\n' % src
    t = head + t
    if crlf: t = t.replace('\n', '\r\n')
    if '--write' in sys.argv:
        open(dst, 'w', newline='', encoding='latin-1').write(t)
    else:
        cur = open(dst, newline='', encoding='latin-1').read()
        if '--control' in sys.argv: cur = cur.replace('pia', 'pib', 1)
        if cur != t: print('FAIL %s is not %s with the listed edits' % (dst, src)); bad += 1
if '--write' not in sys.argv:
    print('%s: defender_copies, %d files' % ('FAILED' if bad else 'PASSED', len(FILES)))
sys.exit(1 if bad else 0)

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes de25/rtl/*_a5.vhd from upstream's VHDL (VHDL has no `ifdef), or with --check compares them with what it would make.
usage: python3 -I tb/de25/mcr_copies.py [--check]"""
import os
import re
import sys

HEAD = '-- DE25-Nano copy of %s, made by tb/de25/mcr_copies.py: do not edit (de25/NOTES.md, "Copies").\n'
RAM = '''
 component mcr_ram_a5 generic(aw : integer; dw : integer; late_b : integer);
 port(
  clk_a  : in  std_logic;
  we_a   : in  std_logic := '0';
  addr_a : in  std_logic_vector(aw-1 downto 0);
  d_a    : in  std_logic_vector(dw-1 downto 0) := (others => '0');
  q_a    : out std_logic_vector(dw-1 downto 0);
  clk_b  : in  std_logic;
  we_b   : in  std_logic := '0';
  addr_b : in  std_logic_vector(aw-1 downto 0);
  d_b    : in  std_logic_vector(dw-1 downto 0) := (others => '0');
  q_b    : out std_logic_vector(dw-1 downto 0)
 );
 end component;
'''


def once(t, old, new, what):
    n = t.count(old)
    if n != 1:
        sys.exit('FAIL mcr_copies: %s: %r found %d times' % (what, old, n))
    return t.replace(old, new)


def signals(t, what, decl, stmts):
    """Declarations in front of the architecture's begin, statements behind it."""
    t, n = re.subn(r'\nbegin\s*?\n', lambda m: '\n' + decl + m.group(0) + stmts, t, count=1)
    if n != 1:
        sys.exit('FAIL mcr_copies: %s: no begin' % what)
    return t


def top(t, what):
    """mcr3*.vhd: the RAMs are on one clock, port maps and cases take signals."""
    dec = ' signal ctc_ce_n     : std_logic;\n signal wram_we_b    : std_logic;\n signal pal_d_a      : std_logic_vector(8 downto 0);\n'
    st = 'ctc_ce_n   <= not ctc_ce;\nwram_we_b  <= (dl_wr or dl_nvram_wr) and dl_nvram;\npal_d_a    <= cpu_addr(0) & cpu_do;\n'
    t = once(t, 'd_a    => cpu_addr(0) & cpu_do,', 'd_a    => pal_d_a,', what)
    t = once(t, 'ce_n      => not ctc_ce,', 'ce_n      => ctc_ce_n,', what)
    t = once(t, 'we_b   => (dl_wr or dl_nvram_wr) and dl_nvram,', 'we_b   => wram_we_b,', what)
    for i, x in ((1, 'hflip(2 downto 1) xor (bg_attr(2) & bg_attr(2))'), (2, 'hflip(2 downto 1) xor (bg_attr(1) & bg_attr(1))'),
                 (3, '(hshift(2 downto 1) xor mirr(2 downto 1))')):
        if 'case %s is' % x in t:
            t = once(t, 'case %s is' % x, 'case bg_sel%d is' % i, what)
            dec += ' signal bg_sel%d      : std_logic_vector(1 downto 0);\n' % i
            st += 'bg_sel%d    <= %s;\n' % (i, x)
    # the Verilog top says video_vblank: Quartus Prime Pro may look for the port letter by letter
    t = t.replace('video_Vblank', 'video_vblank')
    rams = 4
    if 'mcr3scroll' in what:
        rams = 5
        # 13630: a case over std_logic_vector wants an `others`
        t = once(t, 'when "11" => ch_color <=', 'when others => ch_color <=', what)
        t = once(t, 'when "11" => bg_color <=', 'when others => bg_color <=', what)
        t = once(t, ' signal lamp_text: texte := (', ' constant lamp_text: texte := (', what)
        t = once(t, 'trg2      => mod_crater and ctc_counter_2_trg,', 'trg2      => ctc_trg2,', what)
        t = once(t, 'enable      => not mod_turbo,', 'enable      => ssio_ena,', what)
        t = once(t, 'reset => reset or mod_crater,', 'reset => csd_reset,', what)
        dec += ' signal ctc_trg2, ssio_ena, csd_reset : std_logic;\n'
        st += 'ctc_trg2   <= mod_crater and ctc_counter_2_trg;\nssio_ena   <= not mod_turbo;\ncsd_reset  <= reset or mod_crater;\n'
    n = 0

    def ram(m):
        nonlocal n
        n += 1
        g = dict(re.findall(r'(\w)Width => (\d+)', m.group(2)))
        return '%s : mcr_ram_a5\ngeneric map( aw => %s, dw => %s, late_b => %d )' % (m.group(1), g['a'], g['d'], m.group(1) == 'wram')
    t = re.sub(r'(\w+) : entity work\.dpram\s*\ngeneric map\(([^)]*)\)', ram, t)
    if n != rams or 'work.dpram' in re.sub(r'--[^\n]*', '', t):
        sys.exit('FAIL mcr_copies: %s: %d RAMs replaced' % (what, n))
    return tie_open(signals(t, what, dec + RAM, st), what)


def tie_open(t, what):
    """The write inputs upstream leaves to dpram.vhd's defaults are written out: a Verilog module has none."""
    def tie(m):
        body = m.group(2)
        add = ''
        for p, v in (('we_a', "'0'"), ('d_a', "(others => '0')"), ('we_b', "'0'"), ('d_b', "(others => '0')")):
            if not re.search(r'\b%s\s*=>' % p, body):
                add += ' %s => %s,\n' % (p, v)
        return m.group(1) + add + body + m.group(3)
    return re.sub(r'(: mcr_ram_a5\ngeneric map\([^\n]*\)\nport map\s*\(\n)(.*?)(\n\);)', tie, t, flags=re.S)


def t80(t, what):
    """13825 (9 bits and 4) and direct instantiations without `entity`: Quartus Prime Pro takes neither."""
    for unit in ('T80_MCode', 'T80_ALU', 'T80_Reg'):
        t = once(t, ': work.%s\n' % unit, ': entity work.%s\n' % unit, what)
    return once(t, 'ioq := (ioq and x"7") xor (\'0\'&BusA);', 'ioq := ("000000" & ioq(2 downto 0)) xor (\'0\'&BusA);', what)


def t80s(t, what):
    return once(t, ': work.T80\n', ': entity work.T80\n', what)


def fx68k_component(t, what):
    """A package and a Verilog module of one name in one library are a risk: the component is declared here instead."""
    c = open('rtl/FX68K/fx68k.vhd', encoding='latin-1').read()
    c = re.search(r'COMPONENT fx68k.*?END COMPONENT;\n', c.replace('\r\n', '\n'), re.S).group(0)
    t = once(t, 'use work.fx68k.all;\n', '', what)
    t, n = re.subn(r'(\narchitecture \w+ of \w+ is\n)', lambda m: m.group(1) + '\n' + c, t)
    if n != 1:
        sys.exit('FAIL mcr_copies: %s: no architecture' % what)
    return t


def sound68k(t, what):
    """sounds_good.vhd, cheap_squeak_deluxe.vhd: port maps take signals."""
    t = fx68k_component(t, what)
    t = once(t, 'we   => ram_we and not cpu_uds_n,', 'we   => ram_we_u,', what)
    t = once(t, 'we   => ram_we and not cpu_lds_n,', 'we   => ram_we_l,', what)
    t = once(t, '=> cpu_addr(1)&cpu_addr(2),', '=> pia_addr,', what)
    return signals(t, what, 'signal ram_we_u, ram_we_l : std_logic;\nsignal pia_addr     : std_logic_vector(1 downto 0);\n',
                   'ram_we_u <= ram_we and not cpu_uds_n;\nram_we_l <= ram_we and not cpu_lds_n;\npia_addr <= cpu_addr(1) & cpu_addr(2);\n')


def squeak(t, what):
    t = once(t, 'addr => cpu_addr(0)&cpu_addr(1),', 'addr => pia_addr,', what)
    return signals(t, what, 'signal pia_addr     : std_logic_vector(1 downto 0);\n', 'pia_addr <= cpu_addr(0) & cpu_addr(1);\n')


def pia(t, what):
    """The edge selects leave the clocked processes, whose reset branch assigned them for nothing."""
    st = ''
    for p, c, s, lo in (('ca1', 'porta', 1, 'CA1'), ('ca2', 'porta', 4, 'CA2'), ('cb1', 'portb', 1, 'CB1'), ('cb2', 'portb', 4, 'CB2')):
        t, n = re.subn(r"\n[ \t]*%s_edge\s*<= '0';" % p, '', t)
        t, m = re.subn(r"\n[ \t]*if %s_ctrl\(%d\) = '0' then\s*%s_edge <= %s_fall;\s*else\s*%s_edge <= %s_rise;\s*end if;" % (c, s, p, p, p, p), '', t)
        if (n, m) != (1, 1):
            sys.exit('FAIL mcr_copies: %s: %s_edge %d %d' % (what, p, n, m))
        st += "%s_edge <= %s_fall when %s_ctrl(%d) = '0' else %s_rise;\n" % (p, p, c, s, p)
    return signals(t, what, '', '\n' + st)


def steering(t, what):
    """gas_reverse from Verilog would arrive as 'X' (a std_logic generic): an entity of its own with the value as its default."""
    t = once(t, "gas_reverse    : std_logic := '0'", "gas_reverse    : std_logic := '1'", what)
    if t.count('steering_control') != 3:
        sys.exit('FAIL mcr_copies: %s: the name' % what)
    return t.replace('steering_control', 'steering_control_rev')


FILES = [(s, d, f) for s, d, f in (
    ('rtl/T80/T80.vhd', 'T80_a5', t80), ('rtl/T80/T80s.vhd', 'T80s_a5', t80s), ('rtl/pia6821.vhd', 'pia6821_a5', pia),
    ('rtl/sounds_good.vhd', 'sounds_good_a5', sound68k), ('rtl/turbo_cheap_squeak.vhd', 'turbo_cheap_squeak_a5', squeak),
    ('rtl/cheap_squeak_deluxe.vhd', 'cheap_squeak_deluxe_a5', sound68k), ('rtl/mcr3.vhd', 'mcr3_a5', top),
    ('rtl/mcr3mono.vhd', 'mcr3mono_a5', top), ('rtl/mcr3scroll.vhd', 'mcr3scroll_a5', top)) if os.path.exists(s)]
if os.path.exists('rtl/mcr3mono.vhd'):
    FILES.append(('rtl/steering_control.vhd', 'steering_control_rev_a5', steering))
FILES = [(s, 'de25/rtl/%s.vhd' % d, f) for s, d, f in FILES]
bad = 0
for src, dst, f in FILES:
    t = open(src, encoding='latin-1', newline='').read()
    crlf = '\r\n' in t
    t = f(t.replace('\r\n', '\n'), src)
    t = HEAD % src + t
    if crlf:
        t = t.replace('\n', '\r\n')
    if '--check' in sys.argv:
        ok = open(dst, encoding='latin-1', newline='').read() == t
        print('%s %s' % ('ok  ' if ok else 'FAIL', dst))
        bad += not ok
    else:
        open(dst, 'w', encoding='latin-1', newline='').write(t)
if '--check' in sys.argv:
    print('%s: mcr_copies, %d copies' % ('FAILED' if bad else 'PASSED', len(FILES)))
    sys.exit(1 if bad else 0)

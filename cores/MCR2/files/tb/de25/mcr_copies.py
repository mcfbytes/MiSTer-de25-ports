#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes de25/rtl/*_a5.vhd from upstream's VHDL (VHDL has no `ifdef), or with --check compares them with what it would make.
usage: python3 -I tb/de25/mcr_copies.py [--check]"""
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


def top(t, what):
    """mcr2.vhd: the RAMs are on one clock, port maps take signals."""
    t = once(t, '\nbegin\n\nclock_vid  <= clock_40;',
             ' signal ctc_ce_n     : std_logic;\n signal wram_we_b    : std_logic;\n'
             ' signal spr_addr_b   : std_logic_vector(14 downto 0);\n signal pal_d_a      : std_logic_vector(8 downto 0);\n'
             ' signal bg_sel       : std_logic_vector(1 downto 0);\n' + RAM + '\nbegin\n\nclock_vid  <= clock_40;', what)
    t = once(t, "reset_n    <= not reset;\n",
             "reset_n    <= not reset;\nctc_ce_n   <= not ctc_ce;\nwram_we_b  <= (dl_wr or dl_nvram_wr) and dl_nvram;\n"
             "spr_addr_b <= not dl_addr(14) & dl_addr(13 downto 0);\npal_d_a    <= cpu_addr(0) & cpu_do;\n"
             "bg_sel     <= hcnt(2 downto 1) xor (bg_attr(1) & bg_attr(1));\n", what)
    t = once(t, 'addr_b => not dl_addr(14) & dl_addr(13 downto 0),', 'addr_b => spr_addr_b,', what)
    t = once(t, 'd_a    => cpu_addr(0) & cpu_do,', 'd_a    => pal_d_a,', what)
    t = once(t, 'case hcnt(2 downto 1) xor (bg_attr(1) & bg_attr(1)) is', 'case bg_sel is', what)
    t = once(t, 'ce_n      => not ctc_ce,', 'ce_n      => ctc_ce_n,', what)
    t = once(t, 'we_b   => (dl_wr or dl_nvram_wr) and dl_nvram,', 'we_b   => wram_we_b,', what)
    n = 0

    def ram(m):
        nonlocal n
        n += 1
        late = 1 if m.group(1) == 'wram' else 0
        return '%s : mcr_ram_a5\ngeneric map( aw => %s, dw => %s, late_b => %d )' % (m.group(1), m.group(3), m.group(2), late)
    t = re.sub(r'(\w+) : entity work\.dpram\ngeneric map\( dWidth => (\d+), aWidth => (\d+)\)', ram, t)
    if n != 5 or 'work.dpram' in re.sub(r'--[^\n]*', '', t):
        sys.exit('FAIL mcr_copies: %s: %d RAMs replaced' % (what, n))
    return tie_open(t, what)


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


FILES = [('rtl/T80/T80.vhd', 'de25/rtl/T80_a5.vhd', t80), ('rtl/T80/T80s.vhd', 'de25/rtl/T80s_a5.vhd', t80s), ('rtl/mcr2.vhd', 'de25/rtl/mcr2_a5.vhd', top)]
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

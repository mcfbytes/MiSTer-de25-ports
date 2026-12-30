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


def enable_edges(t, clk, count, what):
    """`if enable = '1'` inside each `if rising_edge(clk)`, its end before that if's own."""
    tok = re.compile(r'--[^\n]*|\bend\s+if\b|\belsif\b|\bif\b')
    marks = [m.end() for m in re.finditer(r'if\s+rising_edge\(%s\)\s+then' % clk, t)]
    if len(marks) != count:
        sys.exit('FAIL mcr_copies: %s: %d clocked blocks, %d wanted' % (what, len(marks), count))
    for at in reversed(marks):
        depth = 1
        for m in tok.finditer(t, at):
            if m.group(0) == 'if':
                depth += 1
            elif m.group(0).startswith('end'):
                depth -= 1
                if depth == 0:
                    t = t[:at] + " if enable = '1' then" + t[at:m.start()] + 'end if; ' + t[m.start():]
                    break
        else:
            sys.exit('FAIL mcr_copies: %s: an if without its end' % what)
    return t


def sound(t, what):
    t = once(t, ' signal wram_we     : std_logic;\n', ' signal wram_we     : std_logic;\n signal wram_we_en  : std_logic;\n', what)
    t = enable_edges(t, 'clock_snd', 5, what)
    t = once(t, ' we   => wram_we,\n', ' we   => wram_we_en,\n', what)
    return once(t, '-- working RAM   0x8000-0x83FF\n', "-- working RAM   0x8000-0x83FF\nwram_we_en <= wram_we and enable;\n", what)


def top(t, what):
    """mcr1.vhd: the gated sound clock is an enable, the RAMs are on one clock, port maps take signals."""
    t = once(t, '\nbegin\n\nclock_vid  <= clock_40;',
             ' signal wait_n       : std_logic;\n signal ctc_ce_n     : std_logic;\n'
             ' signal wram_we_b    : std_logic;\n signal pause_s      : std_logic_vector(1 downto 0) := "00";\n'
             ' signal snd_ce       : std_logic;\n' + RAM + '\nbegin\n\nclock_vid  <= clock_40;', what)
    t = once(t, "reset_n    <= not reset;\n",
             "reset_n    <= not reset;\n"
             "wait_n     <= not pause;\nctc_ce_n   <= not ctc_ce;\nwram_we_b  <= (dl_wr or dl_nvram_wr) and dl_nvram;\n\n"
             "-- upstream gates the sound board's clock with pause; here it is an enable, taken into this clock first\n"
             "process (clock_vid)\nbegin\n\tif rising_edge(clock_vid) then\n\t\tpause_s <= pause_s(0) & pause;\n\tend if;\nend process;\n"
             "snd_ce <= '1' when pause_s(1) = '0' or reset = '1' else '0';\n", what)
    t = once(t, 'WAIT_n  => not pause,', 'WAIT_n  => wait_n,', what)
    t = once(t, 'ce_n      => not ctc_ce,', 'ce_n      => ctc_ce_n,', what)
    t = once(t, 'we_b   => (dl_wr or dl_nvram_wr) and dl_nvram,', 'we_b   => wram_we_b,', what)
    t = once(t, ' clock_40    => clock_40 and (not pause),\n', ' clock_40    => clock_40,\n enable      => snd_ce,\n', what)
    n = 0

    def ram(m):
        nonlocal n
        n += 1
        late = 1 if m.group(1) == 'wram' else 0
        return '%s : mcr_ram_a5\ngeneric map( aw => %s, dw => %s, late_b => %d )' % (m.group(1), m.group(3), m.group(2), late)
    t = re.sub(r'(\w+) : entity work\.dpram\ngeneric map\( dWidth => (\d+), aWidth => (\d+)\)', ram, t)
    if n != 10 or 'work.dpram' in re.sub(r'--[^\n]*', '', t):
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


FILES = [('rtl/T80/T80.vhd', 'de25/rtl/T80_a5.vhd', t80), ('rtl/T80/T80s.vhd', 'de25/rtl/T80s_a5.vhd', t80s), ('rtl/mcr_sound_board.vhd', 'de25/rtl/mcr_sound_board_a5.vhd', sound), ('rtl/mcr1.vhd', 'de25/rtl/mcr1_a5.vhd', top)]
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

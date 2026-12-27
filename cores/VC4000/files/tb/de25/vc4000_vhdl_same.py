#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25 copies of two VHDL files (de25/rtl/*_a5.vhd) are upstream's text with the edits below and nothing else:
# VHDL has no `ifdef, so the DE10 file stays as it is and files_de25.qip lists the copy (de25/NOTES.md, "VHDL").
# usage: python3 -I tb/de25/vc4000_vhdl_same.py [--write]   compare the copies (exit 1 on a difference), or write them
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

HEAD = '''-- SPDX-License-Identifier: GPL-3.0-or-later
-- DE25-Nano copy of %s, edited only as tb/de25/vc4000_vhdl_same.py lists (de25/NOTES.md, "VHDL").

'''


def sub(old, new):
    # one place: OLD must be there exactly once
    def f(t):
        if t.count(old) != 1:
            sys.exit('FAIL vc4000_vhdl_same: %d times in upstream\'s text, not once: %r' % (t.count(old), old))
        return t.replace(old, new)
    return f


def cut(first, last, new=''):
    # a region from the one FIRST to the end of the next LAST
    def f(t):
        if t.count(first) != 1 or last not in t[t.index(first):]:
            sys.exit('FAIL vc4000_vhdl_same: no single region from %r to %r' % (first, last))
        i = t.index(first)
        return t[:i] + new + t[t.index(last, i) + len(last):]
    return f


CART = '''  -- MISTER_DE25: the framework's one-clock dual-port M20K; port A is the CPU, port B the download
  cart_aa<=std_logic_vector(ad_rom(13 DOWNTO 0));
  cart_da<=std_logic_vector(dw);
  cart_ab<='0' & std_logic_vector(w_a);
  cart_db<=std_logic_vector(w_d);
  icart:ENTITY work.dpram
    GENERIC MAP (
      widthad_a => 14,
      width_a   => 8)
    PORT MAP (
      clock_a   => clk,
      address_a => cart_aa,
      data_a    => cart_da,
      wren_a    => wcart,
      q_a       => cart_qa,
      clock_b   => clk,
      address_b => cart_ab,
      data_b    => cart_db,
      wren_b    => w_wr,
      q_b       => OPEN);
  dr_rom<=unsigned(cart_qa);
'''

FILES = [
    ('rtl/s2650/sgs2650.vhd', 'de25/rtl/sgs2650_a5.vhd', [
        # simulation only: the trace file, the trace process with its cycle counter, the traced signals
        sub('  FILE fil : text OPEN write_mode IS "trace.log";\n', ''),
        cut('--pragma synthesis_off\n      r0<=x"00";\n', '--pragma synthesis_on\n'),
        cut('  --pragma synthesis_off\n  --####', '--pragma synthesis_on\n'),
        cut('  SIGNAL xxx_rs_v : uv8;\n', '  SIGNAL ccnt : natural;\n'),
        sub('    xxx_rs_v<=rs_v;\n', ''),
        cut('  xxx_ph<="CODE"', 'WHEN rising_edge(clk);\n'),
    ]),
    ('rtl/s2650/vc4000_core.vhd', 'de25/rtl/vc4000_core_a5.vhd', [
        # simulation only: the trace file and process
        sub('  FILE fil : text OPEN write_mode IS "trace_mem.log";\n', ''),
        cut('--pragma synthesis_off\n  Dump:PROCESS IS\n', '--pragma synthesis_on\n'),
        # the power-up value is the reset value: at 0 the generator never moves again
        sub('  SIGNAL lfsr : uv15;\n', '  SIGNAL lfsr : uv15 :=to_unsigned(1,15);\n'),
        # second drivers of vga_de and vga_argb: sgs2636 drives both
        sub('  SIGNAL vga_dei  : std_logic;\n', ''),
        sub('  vga_de<=vga_dei  WHEN rising_edge(clk);\n', ''),
        sub('  vga_argb<=vga_argb  WHEN rising_edge(clk);\n', ''),
        # the 16K cartridge and RAM: a shared variable written by two processes becomes a dpram
        cut('  TYPE arr_cart IS', 'ramstyle OF cart : VARIABLE IS "no_rw_check";\n',
            '  SIGNAL cart_aa,cart_ab : std_logic_vector(13 DOWNTO 0);\n'
            '  SIGNAL cart_da,cart_db,cart_qa : std_logic_vector(7 DOWNTO 0);\n'),
        cut('  icart:PROCESS(clk) IS\n', '  END PROCESS icart2;\n', CART),
    ]),
]


def main():
    write = sys.argv[1:] == ['--write']
    if sys.argv[1:] and not write:
        sys.exit('usage: vc4000_vhdl_same.py [--write]')
    bad = 0
    for src, dst, edits in FILES:
        with open(os.path.join(ROOT, src), encoding='utf-8', newline='') as fh:
            t = fh.read()
        for e in edits:
            t = e(t)
        for left in ('synthesis_off', 'FILE fil', 'xxx_', 'ccnt', 'vga_dei', 'SHARED VARIABLE'):
            if left in t:
                sys.exit('FAIL vc4000_vhdl_same: %s still has %s' % (dst, left))
        t = HEAD % src + t
        p = os.path.join(ROOT, dst)
        if write:
            with open(p, 'w', encoding='utf-8', newline='') as fh:
                fh.write(t)
            print('wrote ' + dst)
            continue
        with open(p, encoding='utf-8', newline='') as fh:
            same = fh.read() == t
        bad += not same
        print('%s %s: %s with its %d listed edits' % ('ok  ' if same else 'FAIL', dst, src, len(edits)))
    sys.exit(1 if bad else 0)


main()

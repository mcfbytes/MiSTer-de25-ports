#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copy of an upstream VHDL file, as edits: de25/rtl/hdd_a5.vhd must be rtl/hdd.vhd with exactly the
# replacements below (de25/NOTES.md, "Block RAM"). VHDL has no preprocessor, so the DE10 build keeps the original.
# usage: tb/de25/apple2_vhdl.py [--write]   (check, or write the copy again after an upstream change)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))

SLV = [(1, re.compile(r'(?m)^(    %s +: (?:in|out)) unsigned' % n), r'\1 std_logic_vector')
       for n in ('A', 'D_IN', 'D_OUT', 'sector', 'ram_addr', 'ram_di', 'ram_do')]
EDITS = {
 # The sector RAM was one array written by two processes, which Agilex 5 does not infer: it is a5_tdp now, and D_OUT takes
 # the RAM's output register after a read of C0F8. Plain vectors at the Verilog boundary.
 ('rtl/hdd.vhd', 'hdd_a5.vhd'): SLV + [
  (1, '''  -- Sector buffer
  type sector_ram is array(0 to 511) of unsigned(7 downto 0);
  -- Double-ported RAM for holding a sector
  signal sector_buf : sector_ram;
''', '''  -- Sector buffer: de25/rtl/ram_a5.sv; port A is the 6502's, port B the host's
  component a5_tdp is
    generic (ABITS : integer; BYTES : integer; BSIZE : integer);
    port (
      clock     : in std_logic;
      address_a : in std_logic_vector(8 downto 0);
      data_a    : in std_logic_vector(7 downto 0);
      wren_a    : in std_logic;
      byteena_a : in std_logic_vector(0 downto 0);
      q_a       : out std_logic_vector(7 downto 0);
      address_b : in std_logic_vector(8 downto 0);
      data_b    : in std_logic_vector(7 downto 0);
      wren_b    : in std_logic;
      byteena_b : in std_logic_vector(0 downto 0);
      q_b       : out std_logic_vector(7 downto 0)
      );
  end component;
  signal buf_addr : std_logic_vector(8 downto 0);
  signal buf_q    : std_logic_vector(7 downto 0);
  signal buf_we   : std_logic;
  signal buf_sel  : std_logic := '0';   -- the last clock read C0F8
  signal d_out_r  : unsigned(7 downto 0);
  signal rom_addr : unsigned(7 downto 0);
'''),
  (1, '  sector <= reg_block_h & reg_block_l;\n', '''  sector <= std_logic_vector(reg_block_h & reg_block_l);

  rom_addr <= unsigned(A(7 downto 0));
  buf_addr <= std_logic_vector(sec_addr);
  buf_we   <= '1' when reset = '0' and DEVICE_SELECT = '1' and RD = '0' and A(3 downto 0) = X"8" else '0';
  D_OUT    <= buf_q when buf_sel = '1' else std_logic_vector(d_out_r);
'''),
  (1, "      D_OUT <= X\"FF\";\n", "      d_out_r <= X\"FF\";\n      buf_sel <= '0';\n"),
  (1, "                D_OUT <= sector_buf(to_integer(sec_addr));\n", "                buf_sel <= '1';\n"),
  (1, "                sector_buf(to_integer(sec_addr)) <= D_IN;\n", ''),
  (15, re.compile(r'(?m)^( +(?:when X"\d" => )?)D_OUT <= (?!buf_q)'), r'\1d_out_r <= '),
  (6, re.compile(r'(?m)(reg_\w+ <= )D_IN;'), r'\1unsigned(D_IN);'),
  (1, '''  sec_storage : process (CLK_14M)
  begin
    if rising_edge(CLK_14M) then
      if ram_we = '1' then
        sector_buf(to_integer(ram_addr)) <= ram_di;
      end if;
      ram_do <= sector_buf(to_integer(ram_addr));
    end if;
  end process;
''', '''  sec_storage : a5_tdp
    generic map (ABITS => 9, BYTES => 1, BSIZE => 8)
    port map (
      clock     => CLK_14M,
      address_a => buf_addr,
      data_a    => D_IN,
      wren_a    => buf_we,
      byteena_a => "1",
      q_a       => buf_q,
      address_b => ram_addr,
      data_b    => ram_di,
      wren_b    => ram_we,
      byteena_b => "1",
      q_b       => ram_do
      );
'''),
  (1, 'addr => A(7 downto 0),', 'addr => rom_addr,'),
  # the choices of a case must be locally static: constants with bounds
  (6, re.compile(r'(?m)^(  constant PRODOS_[A-Z_]+ *: unsigned) :='), r'\1(7 downto 0) :='),
 ],
}

write, bad = '--write' in sys.argv[1:], 0
for (src, dst), edits in EDITS.items():
    text = open(src, newline='').read().replace('\r\n', '\n')
    for n, old, new in edits:
        if isinstance(old, str):
            got, text = text.count(old), text.replace(old, new)
        else:
            text, got = old.subn(new, text)
        if got != n:
            sys.exit('apple2_vhdl: %s: %d matches, not %d: %r' % (src, got, n, old))
    text = '-- Made from %s by tb/de25/apple2_vhdl.py --write: edit that list, not this file.\n' % src + text
    dst = 'de25/rtl/' + dst
    if write:
        open(dst, 'w').write(text)
    same = os.path.exists(dst) and open(dst).read() == text
    bad += not same
    print(('ok   ' if same else 'FAIL ') + '%s is %s with %d edits' % (dst, src, len(edits)))
print('FAILED: apple2_vhdl' if bad else 'PASSED: apple2_vhdl')
sys.exit(1 if bad else 0)

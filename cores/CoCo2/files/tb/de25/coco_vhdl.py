#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The files of the DE25-Nano port that are made from upstream's (de25/NOTES.md, "The VHDL copies"), checked or written:
#   de25/rtl/*_a5.vhd copies   the original with exactly the replacements in EDITS (VHDL has no preprocessor)
#   de25/rtl/coco_ram_a5.vhd   dpram_1r1w and sprom; sprom's contents are rtl/mc6847_ntsc.hex (Intel HEX)
#   de25/rtl/coco_*.hex        the overlay's $readmemh files at their full 2048 bytes, zeros after upstream's last one
# usage: tb/de25/coco_vhdl.py [--write]   (check, or write them again after an upstream change)
import os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
WRITE = '--write' in sys.argv
EDITS = {
 # the last arm of two conditional assignments has no condition: binary inputs always took it, and no latch can appear
 ('rtl/mc6883.vhd', 'mc6883_a5.vhd'): [
  (1, re.compile(r"\"000\" when(\t-- \$0000-\$7FFF \(32K\) RW_N=0   -> map to RAM select\n)\s*addr\(15\) = '0' and rw_n = '0';\n"), r'"000";\1'),
  (1, re.compile(r"\"000\" when(\t-- \$0000-\$FEFF \(32K\) RW_N=0   -> map to RAM select\n)\s*rw_n = '0';\n"), r'"000";\1')],
 # a slice whose bounds move becomes five single bits; MOD 32 only bounds the index (hcpt < COLS*8 = 256 there)
 ('rtl/OVO.vhd', 'OVO_a5.vhd'): [
  (1, '          char_v:=vin_v((hcpt/8)*5 TO (hcpt/8)*5+4);\n',
      '          FOR i IN 0 TO 4 LOOP\n'
      '            char_v(4-i):=vin_v(((hcpt/8) MOD 32)*5+i);\n'
      '          END LOOP;\n')],
}
bad = 0
def fail(m):
    global bad
    bad = 1; print('FAIL ' + m)
def put(p, t, what):
    if WRITE: open(p, 'w', newline='', encoding='latin-1').write(t)
    ok = os.path.exists(p) and open(p, encoding='latin-1', newline='').read() == t
    print('ok   %s = %s' % (p, what)) if ok else fail('%s is not %s' % (p, what))
for (src, dst), edits in EDITS.items():
    t = open(src, encoding='latin-1', newline='').read().replace('\r\n', '\n')
    for n, a, b in edits:
        if isinstance(a, str): got, t = t.count(a), t.replace(a, b)
        else: t, got = a.subn(b, t)
        if got != n: fail('%s: %d of %r, wanted %d' % (src, got, a if isinstance(a, str) else a.pattern, n))
    put('de25/rtl/' + dst, '-- %s for the DE25-Nano: tb/de25/coco_vhdl.py holds the edits and checks this copy\n' % src + t, src + ' + its edits')

# ---- the VDG's character ROM
rom, eof = {}, False
for n, l in enumerate(open('rtl/mc6847_ntsc.hex').read().split(), 1):
    b = bytes.fromhex(l[1:])
    if l[0] != ':' or sum(b) & 255 or b[0] != len(b) - 5: fail('rtl/mc6847_ntsc.hex:%d: not an Intel HEX record' % n)
    if b[3] == 1: eof = True
    elif b[3] != 0 or eof: fail('rtl/mc6847_ntsc.hex:%d: record type %d' % (n, b[3]))
    else: rom.update({(b[1] << 8) + b[2] + i: v for i, v in enumerate(b[4:-1])})
if sorted(rom) != list(range(1024)) or not eof: fail('rtl/mc6847_ntsc.hex: not 1024 bytes from 0')
v = open('rtl/mc6847pace.vhd', encoding='latin-1').read()
if not re.search(r'CHAR_ROM_FILE\s*: string := "mc6847_ntsc.hex";', v) or len(re.findall(r'(?i)entity work\.sprom', v)) != 1:
    fail('rtl/mc6847pace.vhd: its ROM file or its sprom changed')
if re.search(r'CHAR_ROM_FILE', open('rtl/dragoncoco.sv').read()): fail('rtl/dragoncoco.sv sets CHAR_ROM_FILE')
table = ',\n'.join('    ' + ', '.join('x"%02X"' % rom.get(a + i, 0) for i in range(16)) for a in range(0, 1024, 16))
put('de25/rtl/coco_ram_a5.vhd', '''-- SPDX-License-Identifier: GPL-3.0-or-later
-- rtl/dpram_1r1w.vhd and rtl/sprom.vhd for the DE25-Nano: the same entities and ports, inferred (altsyncram is a
-- Cyclone V function). Written by tb/de25/coco_vhdl.py, which also checks this file.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- One write port, one read port, data one clock after the address. A read of the byte being written is undefined, as
-- in the original (DONT_CARE); a write past the last word is dropped.
entity dpram_1r1w is
  generic
  (
    numwords_a  : natural;
    widthad_a   : natural;
    width_a     : natural := 8
  );
  port
  (
    data        : in std_logic_vector(width_a-1 downto 0);
    rdaddress   : in std_logic_vector(widthad_a-1 downto 0);
    rdclock     : in std_logic;
    rdclocken   : in std_logic := '1';
    wraddress   : in std_logic_vector(widthad_a-1 downto 0);
    wrclock     : in std_logic;
    wrclocken   : in std_logic := '1';
    wren        : in std_logic := '1';
    q           : out std_logic_vector(width_a-1 downto 0)
  );
end dpram_1r1w;

architecture a5 of dpram_1r1w is
  type mem_t is array (0 to numwords_a-1) of std_logic_vector(width_a-1 downto 0);
  signal mem : mem_t := (others => (others => '0'));
  attribute ramstyle : string;
  attribute ramstyle of mem : signal is "M20K, no_rw_check";
begin
  process (wrclock)
  begin
    if rising_edge(wrclock) then
      if wrclocken = '1' and wren = '1' and unsigned(wraddress) < numwords_a then
        mem(to_integer(unsigned(wraddress))) <= data;
      end if;
    end if;
  end process;

  process (rdclock)
  begin
    if rising_edge(rdclock) then
      if rdclocken = '1' then
        q <= mem(to_integer(unsigned(rdaddress)));
      end if;
    end if;
  end process;
end a5;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- The VDG's character ROM, this core's only sprom. The contents are here, from rtl/mc6847_ntsc.hex, so that no file
-- can go missing without an error; init_file is not read. The upper half is empty, as in the original.
entity sprom is
  generic
  (
    init_file   : string := "";
    widthad_a   : natural;
    width_a     : natural := 8
  );
  port
  (
    address     : in std_logic_vector(widthad_a-1 downto 0);
    clock       : in std_logic;
    q           : out std_logic_vector(width_a-1 downto 0)
  );
end sprom;

architecture a5 of sprom is
  type rom_t is array (0 to 2047) of std_logic_vector(7 downto 0);
  constant rom : rom_t := (
''' + table + ''',
    others => x"00");
begin
  process (clock)
  begin
    if rising_edge(clock) then
      q <= rom(to_integer(unsigned(address)));
    end if;
  end process;
end a5;
''', 'its text here + rtl/mc6847_ntsc.hex')

# ---- the cassette overlay's font and picture
for src, dst, n in (('rtl/cassetteoverlay/font.hex', 'coco_font.hex', 1536), ('rtl/cassetteoverlay/background.hex', 'coco_cassette.hex', 807)):
    b = open(src).read().split()
    if len(b) != n or not all(re.fullmatch('[0-9a-fA-F]{2}', x) for x in b): fail('%s: not %d bytes' % (src, n))
    b = [x.lower() for x in b] + ['00'] * (2048 - len(b))
    put('de25/rtl/' + dst, ''.join(' '.join(b[i:i + 16]) + '\n' for i in range(0, 2048, 16)), src + ' + zeros to 2048 bytes')
o = open('rtl/cassetteoverlay/overlay.v').read()
for d in ('coco_font.hex', 'coco_cassette.hex'):
    if o.count('"de25/rtl/%s"' % d) != 1: fail('rtl/cassetteoverlay/overlay.v does not name de25/rtl/' + d)

# ---- the build lists every copy, and none of the originals
q = open('de25/files_de25.qip').read()
for src, dst in list(EDITS) + [('rtl/dpram_1r1w.vhd', 'coco_ram_a5.vhd'), ('rtl/sprom.vhd', 'coco_ram_a5.vhd'), ('dpram.vhd', 'coco_ram_a5.sv'), ('rtl/cassetteoverlay/bram.sv', 'coco_ram_a5.sv')]:
    if '../' + src + ' ' in q or ' rtl/' + dst + ' ' not in q: fail('de25/files_de25.qip: %s should be there, %s not' % (dst, src))
print('FAILED: coco_vhdl' if bad else 'PASSED: coco_vhdl')
sys.exit(bad)

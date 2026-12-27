#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as Verilog, by GHDL's synthesis, for coco_lint.sh and coco_lock.sh: one file with every entity under
# its own name, ports and generics. `a5` takes the DE25-Nano's files (de25/files_de25.qip); `up` takes upstream's, with a
# plain ROM and RAM in place of rtl/sprom.vhd and rtl/dpram_1r1w.vhd, whose altsyncram GHDL does not know.
# usage: tb/de25/coco_nl.py a5|up OUT.v WORKDIR [FILE.vhd=REPLACEMENT.vhd]    ghdl on PATH
import os, re, subprocess, sys
kind, out, work = sys.argv[1:4]
swap = dict(a.split('=') for a in sys.argv[4:])
os.makedirs(work, exist_ok=True)
if kind == 'a5':
    src = {'mc6883': 'de25/rtl/mc6883_a5.vhd', 'ovo': 'de25/rtl/OVO_a5.vhd', 'ram': 'de25/rtl/coco_ram_a5.vhd'}
    q = open('de25/files_de25.qip').read()
    for f in src.values(): assert f.replace('de25/', '', 1) + ' ]' in q, f
else:
    src = {'mc6883': 'rtl/mc6883.vhd', 'ovo': 'rtl/OVO.vhd', 'ram': work + '/ram_up.vhd'}
    rom = {}
    for l in open('rtl/mc6847_ntsc.hex').read().split():
        b = bytes.fromhex(l[1:])
        if b[3] == 0: rom.update({(b[1] << 8) + b[2] + i: v for i, v in enumerate(b[4:-1])})
    assert len(rom) == 1024
    open(src['ram'], 'w').write('''library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity sprom is generic (init_file : string := ""; widthad_a : natural; width_a : natural := 8);
port (address : in std_logic_vector(widthad_a-1 downto 0); clock : in std_logic; q : out std_logic_vector(width_a-1 downto 0)); end sprom;
architecture m of sprom is type t is array (0 to 2047) of std_logic_vector(7 downto 0);
constant r : t := (%s, others => x"00");
begin process (clock) begin if rising_edge(clock) then q <= r(to_integer(unsigned(address))); end if; end process; end m;
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity dpram_1r1w is generic (numwords_a : natural; widthad_a : natural; width_a : natural := 8);
port (data : in std_logic_vector(width_a-1 downto 0); rdaddress : in std_logic_vector(widthad_a-1 downto 0); rdclock : in std_logic;
rdclocken : in std_logic := '1'; wraddress : in std_logic_vector(widthad_a-1 downto 0); wrclock : in std_logic;
wrclocken : in std_logic := '1'; wren : in std_logic := '1'; q : out std_logic_vector(width_a-1 downto 0)); end dpram_1r1w;
architecture m of dpram_1r1w is type t is array (0 to 2**widthad_a-1) of std_logic_vector(width_a-1 downto 0); signal m : t := (others => (others => '0'));
begin process (wrclock) begin if rising_edge(wrclock) then if wrclocken = '1' and wren = '1' then m(to_integer(unsigned(wraddress))) <= data; end if; end if; end process;
process (rdclock) begin if rising_edge(rdclock) then if rdclocken = '1' then q <= m(to_integer(unsigned(rdaddress))); end if; end if; end process; end m;
''' % ', '.join('%d => x"%02x"' % x for x in sorted(rom.items())))
    # GHDL refuses a slice with moving bounds: here the same slice, chosen among fixed ones
    t = open(src['ovo'], encoding='latin-1').read(); a = 'char_v:=vin_v((hcpt/8)*5 TO (hcpt/8)*5+4);'; assert t.count(a) == 1
    src['ovo'] = work + '/ovo_up.vhd'
    open(src['ovo'], 'w', encoding='latin-1').write(t.replace(a, 'FOR k IN 0 TO COLS-1 LOOP IF hcpt/8=k THEN char_v:=vin_v(k*5 TO k*5+4); END IF; END LOOP;'))
src.update(vdg='rtl/mc6847pace.vhd', ls138='rtl/ttl_74LS138.vhd')
src = {k: swap.get(v, v) for k, v in src.items()}
# --latches: upstream's mc6883.vhd has conditional assignments without a last `else` (the port's copy has one)
# 93c: two files have plain shared variables, which VHDL-2008 refuses
F = ['--std=93c', '-fsynopsys', '-fexplicit', '-frelaxed', '--workdir=' + work]
for k in ('ram', 'mc6883', 'vdg', 'ls138', 'ovo'): subprocess.run(['ghdl', '-a'] + F + [src[k]], check=True)
units = [('mc6883', 'mc6883', [{}]), ('vdg', 'mc6847pace', [{}]), ('ls138', 'ttl_74ls138_p', [{}]),
         ('ovo', 'ovo', [dict(COLS=32, LINES=2), dict(COLS=32, LINES=32)])]
if kind == 'a5':
    units.append(('ram', 'dpram_1r1w', [dict(numwords_a=n, widthad_a=w) for n, w in ((16384, 14), (24576, 15), (32768, 15), (65536, 16))]))
text, wrap = [], []
for key, ent, sets in units:
    t = re.sub(r'--[^\n]*', '', open(src[key], encoding='latin-1').read())
    e = re.search(r'(?is)\bentity\s+%s\s+is(.*?)\bend\b' % ent, t).group(1)
    names = {n: n for n in re.findall(r'(?i)(\w+)\s*:\s*(?:in|out|buffer)\b', e)}
    arms, ports = [], None
    for n, g in enumerate(sets):
        r = subprocess.run(['ghdl', '--synth'] + F + ['--latches'] * (kind == 'up') + ['--out=verilog'] + ['-g%s=%s' % x for x in g.items()] + [ent],
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True)
        if r.returncode: sys.exit('coco_nl: %s\n%s' % (ent, r.stderr[-2000:]))
        v = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', r.stdout)
        # GHDL writes a latch as `always @(enable) q <= d;` and forgets its enable
        v, k = re.subn(r'always @\((\w+)\)\s*\n\s*(\w+) <= (\w+);', r'always @* if (\1) \2 = \3;', v)
        assert k == (2 if (kind, key) == ('up', 'mc6883') else 0), (key, k)
        for m in set(re.findall(r'(?m)^module\s+(\w+)', v)): v = re.sub(r'(?m)^(module\s+|  )%s\b(?=\s*(\w+\s*)?\()' % m, r'\g<1>nl_%s_%d_%s' % (key, n, m), v)
        h = re.search(r'^module nl_%s_%d_%s\s*\((.*?)\);' % (key, n, ent), v, re.M | re.S).group(1)
        p = re.findall(r'(input|output)\s+(?:reg\s+|wire\s+)?(\[[^]]+\])?\s*(\w+)', h)
        assert sorted(x[2] for x in p) == sorted(names), (ent, p, names)
        text.append(v)
        if ent == 'dpram_1r1w': p = [(d, '[%s-1:0]' % ('widthad_a' if 'address' in x else 'width_a') if w else '', x) for d, w, x in p]
        elif ports is not None: assert p == ports
        ports = p
        cond = ' && '.join('%s == %d' % x for x in g.items()) or '1'
        arms.append('if (%s) nl_%s_%d_%s u(%s);' % (cond, key, n, ent, ', '.join('.%s(%s)' % (x, names[x]) for _, _, x in p)))
    gen = {'ovo': '#(parameter COLS = 32, LINES = 2, RGB = 24\'hffffff) ', 'dpram_1r1w': '#(parameter numwords_a = 1, widthad_a = 1, width_a = 8) '}.get(ent, '')
    wrap.append('module %s %s(%s);\ngenerate %s\nelse coco_nl_has_no_such_generics u(); endgenerate\nendmodule\n' % (
        ent, gen, ', '.join('%s wire %s %s' % (d, w, names[x]) for d, w, x in ports), '\nelse '.join(arms)) if len(arms) > 1 else
        'module %s (%s);\n%s\nendmodule\n' % (ent, ', '.join('%s wire %s %s' % (d, w, names[x]) for d, w, x in ports), arms[0].split(') ', 1)[1]))
open(out, 'w').write('`begin_keywords "1364-2005"\n' + '\n'.join(text) + '\n`end_keywords\n' + '\n'.join(wrap))
print('coco_nl: %s, %d entities, %d lines' % (kind, len(units), sum(t.count('\n') for t in text)))

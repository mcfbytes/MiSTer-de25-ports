#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of the core's VHDL against upstream's text, in lockstep (arcadia_core_tb.vhd, GHDL).
# Library up: rtl/, with the three edits a simulator needs too (the second drivers of vga_de and vga_argb, the unequal
# OR), without its trace text, and with to_unsigned of a negative integer taken as Quartus 17 builds it (two's
# complement), which a simulator refuses. Library a5: de25/files_de25.qip's files, with a behavioural dpram for ram_a5.*.
# In both, a signal without an initial value starts at 0, as the board's registers do. The noise register starts at 1 in
# both, for the bench only: at 0, as in the build, its path would never be exercised.
# usage: tb/de25/arcadia_core.sh [-gGAMES=n] [-gCLOCKS=n]
#        tb/de25/arcadia_core.sh F [name]   planted faults in library a5, each of which the bench must report
# env:   DE25_TB_OUT (default tb/out/de25); FAULT, one planted fault (the F arm sets it)
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/arcadia_core_faults; mkdir -p "$L"; bad=0
	DE25_TB_OUT=$L/none sh tb/de25/arcadia_core.sh -gGAMES=2 > "$L/none.log" 2>&1 && echo "ok   no fault: passes" ||
		{ echo "FAIL no fault: the bench fails at this length"; bad=1; }
	for f in ${2:-keypanel_p2 dl_lost cpu_write_lost cart_addr picture_sign vram_write_lost vram_read_late de_late}; do
		if FAULT=$f DE25_TB_OUT=$L/$f sh tb/de25/arcadia_core.sh -gGAMES=2 > "$L/$f.log" 2>&1; then
			echo "FAIL $f: not found"; bad=1
		elif grep -q 'FAIL, 1000 clocks differ\|, [1-9][0-9]* differences' "$L/$f.log"; then echo "ok   $f: found"
		else echo "FAIL $f: the bench did not run"; tail -3 "$L/$f.log"; bad=1; fi
	done
	[ $bad = 0 ] && echo "arcadia_core faults: PASS" || { echo "arcadia_core faults: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/arcadia_core
rm -rf "$O"; mkdir -p "$O/up" "$O/a5"; O=$(cd "$O" && pwd)
python3 -I - "$O" <<'PYEOF'
import os, re, sys
O = sys.argv[1]
SGN = '  SIGNAL ram_wr : std_logic;\n'
FAULTS = {   # name: (file, text, replacement); the text must be there once, or as often as the fourth field says
    'keypanel_p2':     ('arcadia_core', '("00000" & p2_joy(6)', '("00000" & p1_joy(6)'),
    'dl_lost':         ('arcadia_core', "w_wr<=ioctl_download AND ioctl_wr;", "w_wr<=ioctl_download AND ioctl_wr AND NOT ioctl_addr(12);"),
    'cpu_write_lost':  ('arcadia_core', 'wren_a    => wcart', "wren_a    => '0'"),
    'cart_addr':       ('arcadia_core', "cart_ab<='0' &", "cart_ab<=w_a(12) &"),
    'picture_sign':    ('sgs2637', 'unsigned(to_signed(', 'unsigned(nosign(', 3),
    'vram_write_lost': ('sgs2637', 'ram_wr<=wreq AND reset_na;', 'ram_wr<=wreq AND reset_na AND NOT adi(9);'),
    'vram_read_late':  ('sgs2637', 'ram_dr<=unsigned(ram_qb);', 'ram_dr<=unsigned(ram_qb) WHEN rising_edge(clk);'),
    'de_late':         ('arcadia_core', 'vid_de    => vga_de,', 'vid_de    => vga_dei,'),
}
fault = os.environ.get('FAULT', '')
if fault and fault not in FAULTS: sys.exit('arcadia_core.sh: no such fault: ' + fault)
def plant(n, t):
    if not fault or FAULTS[fault][0] != n: return t
    a, b = FAULTS[fault][1:3]
    if t.count(a) != (FAULTS[fault] + (1,))[3]: sys.exit('arcadia_core.sh: the fault does not fit: ' + fault)
    t = t.replace(a, b)
    if fault == 'picture_sign':   # the magnitude in place of the ten bits
        t = one(t, SGN, SGN + '  FUNCTION nosign(i : integer; n : natural) RETURN signed IS BEGIN RETURN to_signed(abs i, n); END FUNCTION;\n')
    if fault == 'de_late':        # upstream's second driver as the only one, fed by the chip
        t = one(t, '  SIGNAL wcart : std_logic;\n', '  SIGNAL wcart, vga_dei : std_logic;\n')
        t = one(t, '  clk_video<=clk;\n', '  clk_video<=clk;\n  vga_de<=vga_dei WHEN rising_edge(clk);\n')
    return t
def one(t, a, b):
    if t.count(a) != 1: sys.exit('arcadia_core.sh: not once in the source: ' + a)
    return t.replace(a, b)
def prep(t):
    t = re.sub(r'--pragma synthesis_off.*?--pragma synthesis_on', '', t, flags=re.S)
    t = re.sub(r'^(\s*SIGNAL\s+lfsr\s*:\s*uv32)[^;]*;', r'\1 :=x"00000001";', t, flags=re.M)
    t = re.sub(r'^(\s*SIGNAL\s[^:;]+:\s*(?:uv\d+|(?:unsigned|std_logic_vector)\([^)]*\))\s*);', r"\1:=(OTHERS =>'0');", t, flags=re.M)
    t = re.sub(r'^(\s*SIGNAL\s[^:;]+:\s*arr_uv\d+\([^)]*\)\s*);', r"\1:=(OTHERS =>(OTHERS =>'0'));", t, flags=re.M)
    return re.sub(r'^(\s*SIGNAL\s[^:;]+:\s*std_logic\s*);', r"\1:='0';", t, flags=re.M)
for f in ('rtl/base/base_pack.vhd', 'rtl/s2650/sgs2650_pack.vhd'):
    t = prep(open(f).read())
    for d in ('up', 'a5'): open('%s/%s/%s_%s' % (O, d, d, f.split('/')[-1]), 'w').write(t)
for n in ('sgs2650', 'sgs2637', 'arcadia_core'):
    t = open('rtl/s2650/%s.vhd' % n).read()
    if n == 'arcadia_core':
        t = one(t, '  vga_de<=vga_dei  WHEN rising_edge(clk);\n', '')
        t = one(t, '  vga_argb<=vga_argb  WHEN rising_edge(clk);\n', '')
        t = one(t, '(p1_joy(6) & p1_joy(5) & p1_joy(4)) OR', '(p1_joy(6) & p1_joy(5) & p1_joy(4)) OR "00000" &')
    if n == 'sgs2637':
        t = t.replace('to_unsigned(', 'wrap_u(')
        t = one(t, 'ARCHITECTURE rtl OF sgs2637 IS\n', '''ARCHITECTURE rtl OF sgs2637 IS
  FUNCTION wrap_u(i : integer; n : natural) RETURN unsigned IS
  BEGIN
    RETURN unsigned(to_signed(i, n));
  END FUNCTION;
''')
    open('%s/up/up_%s.vhd' % (O, n), 'w').write(prep(t))
    open('%s/a5/a5_%s.vhd' % (O, n), 'w').write(prep(plant(n, open('de25/rtl/%s_a5.vhd' % n).read())))
# the entity dpram of ram_a5.vhd with a5_tdp's behaviour: a port reads its own new data, and the other port's old
v = open('de25/rtl/ram_a5.vhd').read()
e = re.search(r'ENTITY dpram IS.*?END dpram;', v, re.S).group(0)
open(O + '/a5/a5_dpram.vhd', 'w').write('''LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;
''' + e + '''
ARCHITECTURE bench OF dpram IS
  TYPE arr IS ARRAY(natural RANGE <>) OF std_logic_vector(width_a-1 DOWNTO 0);
BEGIN
  PROCESS (clock_a)
    VARIABLE m : arr(0 TO 2**widthad_a-1) := (OTHERS => (OTHERS => '0'));
  BEGIN
    IF rising_edge(clock_a) THEN
      q_a <= m(to_integer(unsigned(address_a)));
      q_b <= m(to_integer(unsigned(address_b)));
      IF wren_a = '1' THEN m(to_integer(unsigned(address_a))) := data_a; q_a <= data_a; END IF;
      IF wren_b = '1' THEN m(to_integer(unsigned(address_b))) := data_b; q_b <= data_b; END IF;
    END IF;
  END PROCESS;
END ARCHITECTURE;
''')
PYEOF
cp tb/de25/arcadia_core_tb.vhd "$O/"
cd "$O"
# the file names carry the library's: GHDL names an object after the file alone
for l in up a5; do
	ram=; [ $l = up ] || ram=a5/a5_dpram.vhd
	ghdl -a --std=93c --work=$l --workdir=. -Wno-hide $l/${l}_base_pack.vhd $l/${l}_sgs2650_pack.vhd $ram \
		$l/${l}_sgs2650.vhd $l/${l}_sgs2637.vhd $l/${l}_arcadia_core.vhd
done
ghdl -a --std=93c --workdir=. -P. arcadia_core_tb.vhd
ghdl -e --std=93c --workdir=. -P. arcadia_core_tb
ghdl -r --std=93c --workdir=. -P. arcadia_core_tb --ieee-asserts=disable "$@" 2>&1 | tee run.log
grep -q 'arcadia_core_tb: PASS' run.log || { echo "arcadia_core: FAIL"; exit 1; }

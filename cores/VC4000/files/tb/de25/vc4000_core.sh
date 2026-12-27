#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25 copies of the core's VHDL against upstream's text, in GHDL (de25/NOTES.md, "VHDL").
#   1  the copies are upstream's text with the listed edits (vc4000_vhdl_same.py)
#   2  lockstep: both cores run the same pseudo-random program, every output compared on every clock, SEEDS seeds
#      and six planted faults that the lockstep must catch. Ours reads an inverted byte wherever a RAM is read and
#      written at one address on one clock, so an equal result shows that nobody uses such a read
#      and a program that writes the 2636's background byte while the picture reads it
#   3  the noise moves on a start without a reset_na pulse; the control, our core with the generator at 0, is silent
# Both texts get 0 on every signal without an initial value (the FPGA's power-up). Upstream's also loses what
# synthesis skips, its trace files and the two second drivers; its generator starts at 1, as on the DE10.
# usage: tb/de25/vc4000_core.sh   (GHDL 4 or later)   env: DE25_TB_OUT (default tb/out/de25), SEEDS (default "1 2 3"), FAULTS (default all six),
#      HOLD (f6: clocks a colliding read stays wrong, default 8, one dot: the least that shows)
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null || { echo "vc4000_core.sh: needs ghdl" >&2; exit 2; }
python3 -I tb/de25/vc4000_vhdl_same.py
O=${DE25_TB_OUT:-tb/out/de25}/vc4000_core
rm -rf "$O"; mkdir -p "$O/up" "$O/a5" "$O/z0" "$O/f1" "$O/f2" "$O/f3" "$O/f4" "$O/f5" "$O/f6"; O=$(cd "$O" && pwd)
python3 -I - "$O" <<'PYEOF'
import os, re, sys
O = sys.argv[1]
def zero(t):
    t = re.sub(r'(?m)^(\s*SIGNAL [^:;]+: *(?:uv\d+|unsigned\([^)]*\))) *;', r"\1 :=(OTHERS =>'0');", t)
    t = re.sub(r'(?m)^(\s*SIGNAL [^:;]+: *std_logic) *;', r"\1 :='0';", t)
    t = t.replace("SIGNAL reset_na : std_logic :='0';", "SIGNAL reset_na : std_logic :='1';")   # else a reset pulse at time 0
    return re.sub(r'(?m)^(\s*SIGNAL ras : arr_uv15\(0 TO 7\)) *;', r"\1 :=(OTHERS =>(OTHERS =>'0'));", t)
def once(t, a, b):
    if t.count(a) != 1: sys.exit('FAIL vc4000_core: not once in the text: ' + a)
    return t.replace(a, b)
def rd(p): return open(p, encoding='utf-8').read()
PORTS = """    ioctl_wait        : OUT std_logic;
    dbg               : OUT std_logic_vector(33 DOWNTO 0)
    );
END vc4000_core;"""
def bus(t):   # the CPU's bus as a port, the same in both texts
    t = re.sub(r'(?m)^    ioctl_wait +: OUT +std_logic\n    \);\nEND vc4000_core;', PORTS, t)
    return once(t, '\nBEGIN\n\n  -----', "\nBEGIN\n  dbg<=std_logic_vector(ad) & std_logic_vector(dw) & req & ack & wr & std_logic_vector(dr);\n  -----")
def wr(d, n, t):
    if n == 'vc4000_core':
        t = bus(t)
        if t.count('dbg') != 2: sys.exit('FAIL vc4000_core: no bus port in ' + d)
    wr1(d, n, t)
def wr1(d, n, t): open('%s/%s/%s.vhd' % (O, d, n), 'w', encoding='utf-8').write(zero(t))
def synth(t):
    t = re.sub(r'(?ms)^ *--pragma synthesis_off\n.*?^ *--pragma synthesis_on\n', '', t)
    return re.sub(r'(?m)^ *FILE fil : .*\n', '', t)
def poison(t, hold):   # the 2636's RAM is no_rw_check: a colliding read is wrong, for hold clocks (1 = as the FPGA)
    t = once(t, '  SIGNAL mad,mdr : uv8;\n', '  SIGNAL mad,mdr,hit_a : uv8;\n  SIGNAL hit_n : natural :=0;\n')
    t = once(t, '        mem(to_integer(ad(7 DOWNTO 0)))<=dw;\n      END IF;\n', '''        mem(to_integer(ad(7 DOWNTO 0)))<=dw;
        dr_mem<=NOT mem(to_integer(ad(7 DOWNTO 0)));
        hit_a<=ad(7 DOWNTO 0);
        hit_n<=%d;
      ELSIF hit_n>0 THEN
        hit_n<=hit_n-1;
      END IF;
''' % (hold - 1))
    return once(t, '      mdr<=mem(to_integer(mad));\n', '''      mdr<=mem(to_integer(mad));
      IF (wreq='1' AND mad=ad(7 DOWNTO 0)) OR (hit_n>0 AND mad=hit_a) THEN
        mdr<=NOT mem(to_integer(mad));
      END IF;
''')
pvi = rd('rtl/s2650/sgs2636.vhd')
wr('up', 'sgs2636', pvi)
for d in ('a5', 'z0', 'f1', 'f2', 'f3', 'f4', 'f5', 'f6'):
    wr(d, 'sgs2636', poison(pvi, {'f6': int(os.environ.get('HOLD', 8))}.get(d, 1)))
cpu = synth(rd('rtl/s2650/sgs2650.vhd'))
wr('up', 'sgs2650', cpu)
t = synth(rd('rtl/s2650/vc4000_core.vhd'))
t = once(t, '  vga_de<=vga_dei  WHEN rising_edge(clk);\n', '')
t = once(t, '  vga_argb<=vga_argb  WHEN rising_edge(clk);\n', '')
wr('up', 'vc4000_core', once(t, 'SIGNAL lfsr : uv15;', 'SIGNAL lfsr : uv15 :=to_unsigned(1,15);'))
FAULT = {
    'f1': [('vid_de    => vga_de,', 'vid_de    => vga_dex,'),    # the picture window a clock late
           ('  SIGNAL vga_ce   : std_logic;', '  SIGNAL vga_ce,vga_dex : std_logic;'),
           ('  vga_hs<=vga_hsyn WHEN', "  vga_de<='0' WHEN rising_edge(clk) AND vga_dex/='1' ELSE '1' WHEN rising_edge(clk);\n  vga_hs<=vga_hsyn WHEN")],
    'f2': [('wren_a    => wcart,', "wren_a    => '0',")],         # the CPU's writes to the cartridge RAM are lost
    'f3': [('unsigned(ioctl_addr(12 DOWNTO 0))', 'unsigned(ioctl_addr(12 DOWNTO 0)) AND "1011111111111"')],   # a download address bit
    'f4': [('uv15 :=to_unsigned(1,15);', 'uv15 :=to_unsigned(2,15);')],    # another start value of the noise
    'f5': [('std_logic_vector(ad_rom(13 DOWNTO 0))', "'0' & std_logic_vector(ad_rom(12 DOWNTO 0))")],   # half the RAM
    'f6': []}                                                    # (mode 2) the 2636's colliding read wrong until its next use
for d in FAULT:
    wr(d, 'sgs2650', rd('de25/rtl/sgs2650_a5.vhd'))
    t = rd('de25/rtl/vc4000_core_a5.vhd')
    for a, b in FAULT[d]: t = once(t, a, b)
    wr(d, 'vc4000_core', t)
for d in ('a5', 'z0'):
    wr(d, 'sgs2650', rd('de25/rtl/sgs2650_a5.vhd'))
    t = rd('de25/rtl/vc4000_core_a5.vhd')
    wr(d, 'vc4000_core', once(t, 'uv15 :=to_unsigned(1,15);', 'uv15;') if d == 'z0' else t)
PYEOF
G="--std=93c -frelaxed --mb-comments -Wno-hide"
bench() {   # work directory, the library that is bound as a5
	mkdir -p "$O/$1/up" "$O/$1/a5" "$O/$1/w"
	for l in up a5; do
		d=$l; [ $l = up ] || d=$2
		m=; [ $l = up ] || m=tb/de25/vc4000_dpram.vhd
		# shellcheck disable=SC2086
		ghdl -a $G --work=$l --workdir="$O/$1/$l" $m rtl/base/base_pack.vhd rtl/s2650/sgs2650_pack.vhd \
			"$O/$d/sgs2650.vhd" "$O/$d/sgs2636.vhd" "$O/$d/vc4000_core.vhd"
	done
	# shellcheck disable=SC2086
	ghdl -a $G --workdir="$O/$1/w" -P"$O/$1/up" -P"$O/$1/a5" tb/de25/vc4000_core_tb.vhd
}
run() {   # work directory, bench generics
	d=$1; shift
	# shellcheck disable=SC2086
	ghdl --elab-run $G --workdir="$O/$d/w" -P"$O/$d/up" -P"$O/$d/a5" -o "$O/$d/tb" vc4000_core_tb \
		--ieee-asserts=disable "$@" 2>&1
}
fail=0
bench b1 a5
for s in ${SEEDS-1 2 3}; do
	r=$(run b1 -gmode=0 -gseed="$s" | grep -E "vc4000_core_tb:|rror" | head -1) || :
	echo "$r"; case $r in *"PASS vc4000_core_tb: same"*) ;; *) fail=1;; esac
done
r=$(run b1 -gmode=1 | grep -E "vc4000_core_tb:|rror" | head -1) || :
echo "$r"; case $r in *"PASS vc4000_core_tb: the noise moved"*) ;; *) fail=1;; esac
r=$(run b1 -gmode=2 | grep -E "vc4000_core_tb:|rror" | head -1) || :
echo "$r"; case $r in *"PASS vc4000_core_tb: same"*) ;; *) fail=1;; esac
bench b0 z0
r=$(run b0 -gmode=1 | grep -E "vc4000_core_tb:|rror" | head -1) || :
case $r in *"the noise is silent"*) echo "ok   the control: silent with the generator at 0";; *) echo "$r"; echo "FAIL the control"; fail=1;; esac
for f in ${FAULTS:-f1 f2 f3 f4 f5 f6}; do
	bench b$f $f
	m=0; [ $f != f6 ] || m=2
	r=$(run b$f -gmode=$m -gseed=1 | grep -E "vc4000_core_tb:|rror" | head -1) || :
	case $r in *"FAIL vc4000_core_tb: "*" differs at clock"*) echo "ok   planted fault $f caught: ${r#*FAIL vc4000_core_tb: }";; *) echo "$r"; echo "FAIL planted fault $f not caught"; fail=1;; esac
done
[ $fail = 0 ] && echo "vc4000_core: PASS" || { echo "vc4000_core: FAIL"; exit 1; }

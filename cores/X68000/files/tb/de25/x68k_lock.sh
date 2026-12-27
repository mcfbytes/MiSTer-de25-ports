#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's VHDL and the port's copies side by side, as GHDL's netlists, on one stream of requests: every output must be
# the same at every edge that somebody samples. Then planted faults in the copies, each of which must show a difference.
#   cache  the whole memcont (cachecont_a5, cacheext_a5, SDRAMC_a5, x68k_tdp_half) on one SDRAM model: x68k_cache_tb.sv
#   regs   grpal_a5 and sprregs_a5: x68k_regs_tb.sv
# Upstream's text here has two changes: the start-up wait of the port, and "not rclk" where cacheext samples the 40 MHz
# clock as data: at an edge the chip still sees the level before it.
# usage: tb/de25/x68k_lock.sh cache|regs [CLOCKS] [SEEDS] [nofaults]   needs GHDL, iverilog; env: DE25_TB_OUT, X68K_BASEDIR
set -eu
cd "$(dirname "$0")/../.."
T=${1:?cache or regs}; N=${2:-200000}; SEEDS=${3:-1}; F=${4:-}
O=${DE25_TB_OUT:-tb/out/de25}/x68k_lock_$T; mkdir -p "$O"
for t in ghdl iverilog; do command -v $t >/dev/null || { echo "x68k_lock.sh: needs $t" >&2; exit 2; }; done
C="rtl/memory/cachesel.vhd rtl/memory/vrcack.vhd"
# netlist NAME PREFIX TOP GENERICS FILES...: every module gets the prefix
netlist() {
	n=$1 p=$2 top=$3 g=$4; shift 4
	W=$O/w_$n; mkdir -p "$W"
	G="--std=08 -frelaxed -fsynopsys --workdir=$W"
	# shellcheck disable=SC2086
	ghdl -a $G "$@" 2> "$O/$n.gerr" || { grep -A2 error "$O/$n.gerr"; return 1; }
	# shellcheck disable=SC2086
	ghdl --synth $G --latches --out=verilog $g $top > "$O/$n.raw" 2>> "$O/$n.gerr" || { grep -A2 error "$O/$n.gerr"; return 1; }
	python3 -I - "$O/$n.raw" "$O/$n.v" "$p" "$top" <<'PYEOF'
import re, sys
raw, out, p, top = sys.argv[1:]
s = open(raw).read()
for m in sorted(set(re.findall(r'^module (\w+)', s, re.M)), key=len, reverse=True):
    s = re.sub(r'(?m)^(\s*(?:module )?)%s(?=\s|$)' % m, lambda k: k.group(1) + p + (top.lower() if m.lower() == top.lower() else m), s)
# the RAM entities, which have no body here, by their upstream spelling
for b in ('CACHEMEMN', 'CACHEMEMWN'):
    s = re.sub(r'(?mi)^(\s*)%s(?=\s)' % b, r'\1' + b, s)
# registers power up as 0, as in both chips: cachecont's copy request has no reset, and an X in it would never leave
# (GHDL also writes "initial x = 1'bX" for a variable whose copy, always @*, does not run until the register changes)
s = re.sub(r"(?m)^  initial\n\s+(?:\\\S+ |\w+) = \d+'bX+;\n", '', s)
s = re.sub(r'(?m)^(\s*reg (?:\[[^]]*\] )?(?:\\\S+ |\w+));', r'\1 = 0;', s)
open(out, 'w').write('`begin_keywords "1364-2005"\n' + s + '`end_keywords\n')
PYEOF
}
gp() { sed -n '/^-- clock_a is the 80 MHz/,/^end a5;/p' de25/rtl/x68k_ram_a5.vhd; }   # the port's CACHEMEMN
sed -n '1,/^end x68k_ram_a5_pkg;/p' de25/rtl/x68k_ram_a5.vhd > "$O/pkg.vhd"; { cat "$O/pkg.vhd"; gp; } > "$O/ram.vhd"
M="-gAWIDTH=24 -gCAWIDTH=9 -gBRSIZE=7 -gBRBLOCKS=16 -gCLKMHZ=80 -gREFINT=10 -gREFCNT=64"
port() {   # NAME DIR: the port's netlists from the copies in DIR
	if [ $T = cache ]; then
		netlist "$1" p_ memcont "$M" "$O/ram.vhd" $C "$2/cacheext_a5.vhd" "$2/SDRAMC_a5.vhd" "$2/cachecont_a5.vhd" rtl/memory/memcont.vhd
	else
		netlist "$1g" p_ grpal "" "$2/grpal_a5.vhd" && netlist "$1s" p_ sprregs "" rtl/SPRITE/ramreg.vhd "$2/sprregs_a5.vhd" && cat "$O/$1g.v" "$O/$1s.v" > "$O/$1.v"
	fi
}
sed 's/srclk<=rclk;/srclk<=not rclk;/' rtl/memory/cacheext.vhd > "$O/up_cacheext.vhd"
sed 's/INITTIMERCNT : integer :=1000;/INITTIMERCNT : integer :=16000;/' rtl/memory/SDRAMC.vhd > "$O/up_SDRAMC.vhd"
sed 's/awidth-3downto/awidth-3 downto/' rtl/memory/cachecont.vhd > "$O/up_cachecont.vhd"
! cmp -s "$O/up_cacheext.vhd" rtl/memory/cacheext.vhd; ! cmp -s "$O/up_SDRAMC.vhd" rtl/memory/SDRAMC.vhd
if [ $T = cache ]; then
	netlist up u_ memcont "$M" $C "$O/up_cacheext.vhd" "$O/up_SDRAMC.vhd" "$O/up_cachecont.vhd" rtl/memory/memcont.vhd
else
	netlist upg u_ grpal "" rtl/GPALETTE/grpal.vhd; netlist ups u_ sprregs "" rtl/SPRITE/ramreg.vhd rtl/SPRITE/sprregs.vhd; cat "$O/upg.v" "$O/ups.v" > "$O/up.v"
fi
sim() {   # NAME PORT SEED CLOCKS
	iverilog -g2012 -Px68k_lock_tb.SEED="$3" -Px68k_lock_tb.N="$4" -s x68k_lock_tb -o "$O/$1.vvp" tb/de25/x68k_${T}_tb.sv \
		tb/de25/x68k_lock_ram.sv "$O/up.v" "$O/$2.v" ${A5:-de25/rtl/x68k_ram_a5.sv} > "$O/$1.err" 2>&1 ||
		{ head -20 "$O/$1.err"; echo "FAIL x68k_lock: $1 does not compile"; exit 1; }
	timeout 9000 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
}
fail=0
port port de25/rtl
for s in $(seq "$SEEDS"); do sim "s$s" port "$s" "$N" & done; wait
for s in $(seq "$SEEDS"); do grep -v 'finish called' "$O/s$s.log" | tail -30; grep -q '^PASS' "$O/s$s.log" || fail=1; done
fault() {   # NAME FILE WHAT SED
	d=$O/f_$1; mkdir -p "$d"; cp de25/rtl/*_a5.vhd "$d/"
	sed -e "$4" "de25/rtl/$2" > "$d/$2"
	cmp -s "de25/rtl/$2" "$d/$2" && { echo "FAIL fault $1: changes nothing"; return 1; }
	if [ "$2" = x68k_ram_a5.sv ]; then A5=$d/$2; b=port; else port "f_$1" "$d"; b=f_$1; fi
	sim "f_$1" $b 1 "$N"
	if grep -q '^DIFF' "$O/f_$1.log"; then echo "ok   fault $1 ($3): $(grep -m1 '^DIFF' "$O/f_$1.log")"
	else echo "FAIL fault $1 ($3) was not seen: $(grep -v 'finish called' "$O/f_$1.log" | tail -1)"; return 1; fi
}
if [ -z "$F" ]; then
	: > "$O/bad"
	if [ $T = cache ]; then
		fault tick  cacheext_a5.vhd  "no 40 MHz tick" "s/elsif(tick='1')then/elsif(false)then/" || echo x >> "$O/bad" &
		fault block cachecont_a5.vhd "a read from the block being filled" 's/br_addrh<=\(.*\)(bcreadno,4)/br_addrh<=\1(brcache_sel,4)/' || echo x >> "$O/bad" &
		fault state cachecont_a5.vhd "every read of the SDRAM fills the cache" "s/br_wef<=ramde when .*/br_wef<=ramde;/" || echo x >> "$O/bad" &
		fault lane  cachecont_a5.vhd "a write to both bytes" 's/br_weh(0)<=tmp(0)/br_weh(0)<=(tmp(0) or tmp(1))/' || echo x >> "$O/bad" &
		wait
		fault phase x68k_ram_a5.sv   "the phase flag inverted" 's/x68k_ph_tg ^ x68k_ph_q;/~(x68k_ph_tg ^ x68k_ph_q);/' || echo x >> "$O/bad" &
		fault dqm   SDRAMC_a5.vhd    "a word written after the burst's end" 's/(12 downto 11)<=not we;/(12 downto 11)<="00";/' || echo x >> "$O/bad" &
		wait
	else
		fault gwe   grpal_a5.vhd     "two palette bytes exchanged" 's/a5_we<=(wr3 and sys_ce) & (wr2 and sys_ce)/a5_we<=(wr2 and sys_ce) \& (wr3 and sys_ce)/' || echo x >> "$O/bad"
		fault gport grpal_a5.vhd     "the second pixel's address" 's/raddr=>palnol2(7 downto 1)/raddr=>palnol(7 downto 1)/' || echo x >> "$O/bad"
		fault sreg  sprregs_a5.vhd   "two sprite registers exchanged" 's/reg3dat<=a5_vd(63 downto 48); reg2dat<=a5_vd(47 downto 32)/reg2dat<=a5_vd(63 downto 48); reg3dat<=a5_vd(47 downto 32)/' || echo x >> "$O/bad"
		fault srd   sprregs_a5.vhd   "the CPU reads another register" 's/reg1rd<=a5_rd(31 downto 16)/reg1rd<=a5_rd(15 downto 0)/' || echo x >> "$O/bad"
	fi
	[ -s "$O/bad" ] && fail=1
fi
[ $fail = 0 ] && echo "PASSED: x68k_lock $T" || { echo "FAILED: x68k_lock $T"; exit 1; }

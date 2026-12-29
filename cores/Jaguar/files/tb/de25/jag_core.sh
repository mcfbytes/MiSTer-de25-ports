#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole console twice, with the same program from reset on (jag_core_tb.sv, jag_prog.py): upstream's text built for
# two SDRAM modules, and the DE25 build's text (its macros, RAM and ROM forms, controller) on one chip. Passes when both
# do the same on every clock (DRAM commands, addresses and data, cartridge requests, pixels, samples), leave the same
# DRAM, the DE25 chip sees no violation, and every write of the console is in it three clocks later, from the request that
# the DE25 controller really takes. Then the same with planted faults, which must differ.
# usage: tb/de25/jag_core.sh [CLOCKS [SEED [MEMCON1 ...]]]   (default 6000000 1 and five DRAM and ROM speeds)
# JAG_CDCMD=1 adds the CD unit's commands to the program (step cd; 6000000 clocks).
# needs Verilator 5; env: DE25_TB_OUT (default tb/out/de25), JAG_BASE (upstream's commit, or a directory with its files), JAG_STEPS (default "main faults load cd"; on a
# busy machine run them one by one: faults needs the run that main leaves). SEED 11 with MEMCON1 0x1865 0x1805 0x187D and
# 5000000 clocks has writes that end while the bus's RW line is already back at read; fault old_rw is planted only there.
set -eu
cd "$(dirname "$0")/../.."
N=${1:-6000000}; S=${2:-1}; STEPS=" ${JAG_STEPS:-main faults load cd} "
step() { case "$STEPS" in *" $1 "*) ;; *) return 1;; esac; }
[ $# -gt 2 ] && shift 2 || set -- 0x1865 0x1825 0x1845 0x1805 0x187D
O=${DE25_TB_OUT:-tb/out/de25}/jag_core; mkdir -p "$O"; O=$(cd "$O" && pwd)
python3 -I tb/de25/jag_prog.py "$O" "$S" "$@"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
rm -rf "$O/base"; mkdir -p "$O/base"
B=${JAG_BASE:-f6c847f}
if [ -d "$B" ]; then cp -r "$B/Jaguar.sv" "$B/rtl" "$B/sys" "$O/base/"; else git archive "$B" Jaguar.sv rtl sys | tar -x -C "$O/base"; fi
# the framework's video files in both (upstream's hq2x.sv needs Quartus's leniency)
VID="video_freak.sv video_mixer.sv video_freezer.sv gamma_corr.sv scandoubler.v hq2x.sv math.sv"
VL="verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-UNOPTFLAT -Wno-TIMESCALEMOD -Wno-BLKANDNBLK
	-Wno-INITIALDLY -Wno-PROCASSWIRE --x-assign 0 --x-initial 0 -CFLAGS -O1 -j 1 --top-module jag_core_tb"

# upstream's text in the form Verilator takes: SDRAM_DQ's register split into data and enable, a wire of size 0, the four array resets
# inside a for loop blocking, the block RAM wrappers and altsyncram from jag_core_ref.sv
ref() {
	cd "$O/base"
	python3 -I - <<'PYEOF'
import re
p = 'rtl/mem/sdram_dual.sv'; s = open(p).read()
s, n = re.subn(r'inout  reg \[15:0\] SDRAM_DQ,', 'inout wire [15:0] SDRAM_DQ,', s); assert n == 1
s, n = re.subn(r"SDRAM_DQ <= 16'bZ;", 'dq_e <= 0;', s); assert n == 1
s, n = re.subn(r'SDRAM_DQ <= ([^;]*);', r'begin dq_o <= \1; dq_e <= 1; end', s); assert n == 8, n
s, n = re.subn(r'\nreg \[15:0\] dq_reg;', "\nreg [15:0] dq_reg, dq_o; reg dq_e;\nassign SDRAM_DQ = dq_e ? dq_o : 16'bZ;", s); assert n == 1
open(p, 'w').write(s)
p = 'rtl/Butch/butch.v'; s = open(p).read()
s, n = re.subn(r'(\tdsa_sess_(?:first_track|last_track|leadout|valid)\[dsa_sess_i\]) <=', r'\1 =', s); assert n == 8, n
open(p, 'w').write(s)
p = 'rtl/Tom/abus.v'; s = open(p).read()
s, n = re.subn(r'wire fcl\[0\];', 'wire [0:0] fcl;', s); assert n == 1
open(p, 'w').write(s)
PYEOF
	cd - > /dev/null
}
ref
# the file lists: the DE25 build's own; upstream's is the same list with its own RAM, ROM and SDRAM files
python3 -B -I - "$O" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Jaguar_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
rtl = [f for f in hdl if f.startswith('rtl/')]
open(O + '/de25.f', 'w').write('\n'.join(['de25/rtl/pll.sv', 'de25/rtl/jag_sdram.sv', 'de25/rtl/jag_ram_a5.sv', 'de25/rtl/jag_roms_a5.sv',
    'sys/de25/de25_sdram_clk.sv', 'sys/lw_blk_mux.sv', 'Jaguar.sv'] + rtl))
own = ['Tom/ab8016a', 'Tom/ab8616a', 'Tom/ra8008a', 'Tom/ra8008b', 'Tom/ra8008c', 'jaguar_common/aba032a', 'jaguar_common/rd64x32',
       'jaguar_common/ra6032a', 'Jerry/raa016a']
open(O + '/ref.f', 'w').write('\n'.join(['Jaguar.sv'] + rtl + ['rtl/%s.v' % f for f in own]))
open(O + '/defs', 'w').write(' '.join('-D' + x.value for x in e if x.kind == 'VERILOG_MACRO'))
PYEOF
# build NAME DIR LIST DEFINES...
build() {
	n=$1 d=$2 l=$3; shift 3
	(cd "$d" && $VL "$@" -I"$O" -I. -Irtl -Isys --Mdir "$O/vl_$n" -o core "$OLDPWD/tb/de25/jag_core_tb.sv" "$OLDPWD/tb/de25/jag_sdram_model.sv" \
		"$OLDPWD/tb/de25/jag_stubs.sv" $(for v in $VID; do echo "$OLDPWD/sys/$v"; done) $(cat "$l")) > "$O/build_$n.log" 2>&1 ||
		{ grep -m20 'Error\|error' "$O/build_$n.log"; echo "jag_core: FAIL (build $n)"; broken=1; }
}
run() {   # run BUILD TAG: in a directory of its own, where the ROMs' files are found
	b=$1; set -- "$1$2"
	mkdir -p "$O/run_$1"; for x in "$O"/*.hex rtl; do ln -sfn "$(realpath "$x")" "$O/run_$1/"; done
	cp rtl/nuked-68k/*.txt "$O/run_$1/"
	(cd "$O/run_$1" && "$O/vl_$b/core" +n="$N" ${X:-}) > "$O/run_$1.log" 2>&1 || true
	grep -q '^END' "$O/run_$1.log" || { tail -5 "$O/run_$1.log"; echo "jag_core: FAIL (run $1)"; exit 1; }
}
# the phrase at address 0 aside: upstream's controller measures its module there at start-up, before the console runs
same() { cmp -s "$O/run_$1/trace.txt" "$O/run_$2/trace.txt" && [ "$(diff "$O/run_$1/mem.txt" "$O/run_$2/mem.txt" | grep -c '^[0-9]')" -le 1 ] &&
	! diff "$O/run_$1/mem.txt" "$O/run_$2/mem.txt" | grep '^[0-9]' | grep -v '^1c1$'; }
writes() { grep -q "^writes: early request unlike upstream's 0, not in the chip 0, of [1-9]" "$O/run_$1.log"; }
D=$(cat "$O/defs"); broken=0
{ step main || step cd; } && build ref "$O/base" "$O/ref.f" -DJAG_REF -DMISTER_DUAL_SDRAM -DFAST_CLOCK "$PWD/tb/de25/jag_core_ref.sv"
{ step main || step load || step cd; } && build de25 . "$O/de25.f" $D
[ $broken = 0 ] || exit 1
fail=0
if step main; then
run ref ""; grep '^clocks\|^reset' "$O/run_ref.log" | sed 's/^/two modules: /'
run de25 ""; grep -v '^- ' "$O/run_de25.log" | sed 's/^/DE25: /'
if same ref de25; then echo "ok   $(wc -l < "$O/run_ref/trace.txt") trace lines and 2 MB of DRAM are the same"
else echo "FAIL the runs differ, first at:"; diff "$O/run_ref/trace.txt" "$O/run_de25/trace.txt" | head -4; fail=1; fi
grep -q '^violations 0' "$O/run_de25.log" || { echo "FAIL violations"; fail=1; }
writes de25 || { echo "FAIL a DRAM write is lost or wrong"; fail=1; }
grep -q '^held 0' "$O/run_de25.log" || { echo "FAIL a console command waited in the controller"; fail=1; }
grep -q '^host: 0 words' "$O/run_de25.log" || { echo "FAIL the files are not in the SDRAM"; fail=1; }
grep -q 'program done at 0$' "$O/run_de25.log" && { echo "FAIL the program did not finish"; fail=1; }
fi
# a disc image in slot 1: upstream by sd_*, the DE25 build by sd_* and by the sector ring's side of lw_blk_mux
cd_run() {
	X="+cd=1"; [ "$1" = 1 ] || run ref _cd; X="+cd=1 +lane=$1"; run de25 _cd; X=""
	n=$(grep -c ' D ' "$O/run_ref_cd/trace.txt" || true)
	if same ref_cd de25_cd && [ "$n" -gt 40 ] && grep -q '^moved 0, disc mounts 2' "$O/run_de25_cd.log" && grep -q '^violations 0' "$O/run_de25_cd.log" && grep -q '^late data 0 of [1-9]' "$O/run_de25_cd.log" && writes de25_cd; then
		echo "ok   with a disc, mounted twice ($2): the same, $n sectors, $(grep -c ' T ' "$O/run_ref_cd/trace.txt") TOC words"
	else echo "FAIL with a disc ($2), $n sectors"; grep "^moved\|^violations\|^writes" "$O/run_de25_cd.log"; diff "$O/run_ref_cd/trace.txt" "$O/run_de25_cd/trace.txt" | head -4; fail=1; fi
}
fault() {  # NAME FILE SED-EXPRESSION: the build with one fault in FILE must not pass
	sed "$3" "$2" > "$O/fault_$1.sv"
	cmp -s "$O/fault_$1.sv" "$2" && { echo "FAIL fault $1 changes nothing"; fail=1; return; }
	sed "s|^$2\$|$O/fault_$1.sv|" "$O/de25.f" > "$O/fault.f"
	build "$1" . "$O/fault.f" $D; [ $broken = 0 ] || exit 1; run "$1" ""
	if same ref "$1" && grep -q '^violations 0' "$O/run_$1.log" && writes "$1"; then echo "FAIL fault $1 not seen"; fail=1
	else echo "ok   fault $1: seen; $(grep '^writes' "$O/run_$1.log"); trace and DRAM $(same ref "$1" && echo equal || echo differ)"; fi
	rm -rf "$O/vl_$1" "$O/run_$1"
}
if step faults; then
	fault no_forward de25/rtl/jag_sdram.sv 's/rd1\[0\] ? dq_reg : dout_r\[47:32\]/dout_r[47:32]/'
	fault short_ref de25/rtl/jag_sdram.sv 's/S_RF8 = 24/S_RF8 = 19/'
	fault drop_write de25/rtl/jag_sdram.sv "s/q_wr  | ch1_reqw;/q_wr  | (ch1_reqw \&\& ch1_caddr[7:0] != 8'h2d);/"
	[ "$S" != 11 ] || fault old_rw rtl/jaguar.v 's/tlw && startwe && !dram_ras_n/tlw \&\& !xrw_in \&\& !dram_ras_n/'
fi
if step load; then
X="+pace=0"; M=$N; N=1000; run de25 _fast; N=$M; X=""
grep -q '^host: 0 words' "$O/run_de25_fast.log" && echo "ok   files at 6 clocks a word: $(grep '^host: files' "$O/run_de25_fast.log")" ||
	{ echo "FAIL files at 6 clocks a word"; fail=1; }
fi
step cd && { cd_run 0 "serial link"; cd_run 1 "sector ring"; }
[ $fail = 0 ] && echo "jag_core: PASS ($(echo $STEPS))" || { echo "jag_core: FAIL"; exit 1; }

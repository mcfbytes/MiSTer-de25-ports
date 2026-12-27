#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine (`emu`) of upstream and of the port in lockstep: Verilator builds both, svi_lock.cpp runs them on one
# clock with one host and compares CPU bus, memories, picture, sound, sector slots and tape after every clock.
# The programs, tapes and disks are made by svi_lock_rom.py; no vendor ROM is needed. Upstream's text is this tree's without
# MISTER_DE25 (svi_same.py proves it is upstream's), the port's with it; the VHDL is GHDL's netlist of each. Both have the
# same stand-in for the SDRAM controller (svi_sdram.sh tests the real one) and a tape leader of 10 bytes in place of 400.
# Every M20K of the port that is DONT_CARE gives a wrong word during a write.
# usage: tb/de25/svi_lock.sh run SEED MCLOCKS [adc]   with `adc`, the stand-in for the ADC gives a signal and the menu turns to it
#        tb/de25/svi_lock.sh runs MCLOCKS SEED...     several seeds at once
#        tb/de25/svi_lock.sh fault NAME               one planted fault in the port's text (list below); it must be seen
#        tb/de25/svi_lock.sh faults                   all of them, JOBS (4) at a time
# env DE25_TB_OUT; verilator 5, ghdl, a C++ compiler on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in verilator ghdl; do command -v $t >/dev/null || { echo "svi_lock.sh: needs $t" >&2; exit 2; }; done
mode=${1:-run}; var=; mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
case $mode in
faults)
	l=$(sed -n 's/^	\([a-z0-9_]*\)) *ed a5 .*/\1/p' tb/de25/svi_lock.sh); n=$(echo "$l" | wc -l); [ "$n" -ge 12 ]
	# shellcheck disable=SC2016
	echo "$l" | xargs -P "${JOBS:-4}" -I{} sh -c 'sh tb/de25/svi_lock.sh fault {} 2>&1 | grep -m1 -E "^(DIFF|PASS$|FAIL)" | sed "s/^/   {}: /"; :' | cut -c1-150 | sort
	p=0; for f in $l; do ! grep -q '^DIFF ' "${DE25_TB_OUT:-tb/out/de25}/svi_lock_fault_$f/log" 2>/dev/null || p=$((p + 1)); done
	echo "$p of $n planted faults seen"; [ "$p" = "$n" ] && echo "PASSED: svi_lock faults" || { echo "FAILED: svi_lock faults"; exit 1; }; exit 0;;
runs) N=$2; shift 2
	for s in "$@"; do sh tb/de25/svi_lock.sh run "$s" "$N" > "${DE25_TB_OUT:-tb/out/de25}/svi_lock_runs.$s" 2>&1 & done; wait; f=0
	for s in "$@"; do grep '^seed\|^DIFF\|^FAIL\|^PASSED' "${DE25_TB_OUT:-tb/out/de25}/svi_lock_runs.$s" | cut -c1-200; grep -q '^PASSED: svi_lock' "${DE25_TB_OUT:-tb/out/de25}/svi_lock_runs.$s" || f=1; done
	[ $f = 0 ] && echo "PASSED: svi_lock runs, $# seeds of $N million clocks" || { echo "FAILED: svi_lock runs"; exit 1; }; exit 0;;
run) S=${2:-1}; N=${3:-60}; var=${4:-}; name=run_$S.$var;;
fault) F=$2; S=${3:-1}; N=60; name=fault_$F
	case $F in lba_hold|pending) N=100;; esac;;   # rare cases
*) echo "usage: see the head of svi_lock.sh" >&2; exit 2;;
esac
O=${DE25_TB_OUT:-tb/out/de25}/svi_lock_$name; rm -rf "$O"; mkdir -p "$O/up" "$O/a5" "$O/rom" "$O/vup" "$O/va5" "$O/g"; O=$(cd "$O" && pwd)
printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
ed() { # DIR FILE SED: an edit in a copy; the copy must differ
	d=$O/$1/${2##*/}; case $2 in *.vhd) d=$O/v$1/${2##*/};; esac
	[ -f "$d" ] || cp "$2" "$d"
	sed "$3" "$d" > "$d.new"; if cmp -s "$d" "$d.new"; then echo "FAILED: svi_lock, an edit of $2 changes nothing: $3"; exit 1; fi
	mv "$d.new" "$d"
}
# the Verilog of the list, without the PLL and the SDRAM controller; upstream's side without the port's RAMs too
all=$(sed -n 's/^set_global_assignment.*VERILOG_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip | sed 's#^de25/\.\./##' | grep -v 'rtl/pll.sv\|sdram_a5.sv\|sys/ltc2308')
for f in $all; do
	case $f in de25/*) cp "$f" "$O/a5/";; *) cp "$f" "$O/up/"; cp "$f" "$O/a5/";; esac
done
# the VHDL: the port's files, and upstream's in place of the copies with what GHDL needs
python3 -I - "$O" <<'EOP'
import os, re, sys
O = sys.argv[1]
new = ['de25/' + m for m in re.findall(r'VHDL_FILE \[file join \$::quartus\(qip_path\) (\S+)', open('de25/files_de25.qip').read())]
org = {b: a for a, b in re.findall(r"\('(rtl/[^']*)', '([^']*_a5\.vhd)'\): \[", open('tb/de25/svi_vhdl.py').read())}
assert len(org) == 5, org
def put(d, f, t): open('%s/%s/%s' % (O, d, os.path.basename(f)), 'w').write(''.join(c for c in t if c in '\t\n' or ' ' <= c <= '~'))
n = 0
for f in new:
    put('va5', f, open(f, encoding='latin-1').read())
    o = org.get(os.path.basename(f)); n += o is not None
    t = open(o or f, encoding='latin-1').read().replace('\r', '')
    if o:
        t = re.sub(r'(?ms)^ *-- pragma translate_off\n.*?^ *-- pragma translate_on\n', '', t) if 'cv_por' not in o else t
        t = re.sub(r'(?m)^(\s*\w+\s*: )work\.(\w+)[ \t]*$', r'\1entity work.\2', t)
    put('vup', o or f, t)
assert n == 5
put('vup', 'ls74.vhd', open('rtl/74ls74.vhd').read())
EOP
for side in up a5; do ed $side rtl/cassette.v 's/parameter LEAD_BYTES = 400 /parameter LEAD_BYTES = 10 /'; done
# the framework's video mixer reads nets of an unnamed generate block without the macro: its other arm, for both
ed up sys/video_mixer.sv 's/^`ifdef MISTER_DE25/`ifndef MISTER_DE25/'
if [ $mode = fault ]; then case $F in
	spram_bypass) ed a5 de25/rtl/svi_ram_a5.sv 's/assign q = wr_q ? data_q : q0;/assign q = q0;/';;
	m806_ram)    ed a5 rtl/sv806/sv806.sv 's/^    vram_q <= vram_a\[crtc_ma\[10:0\]\];/    vram_q <= vram_wr ? cpu_din : vram_a[crtc_ma[10:0]];/';;
	m806_second) ed a5 rtl/sv806/sv806.sv 's/^    if (vram_wr) vram_b/    if (vram_wr \&\& cpu_addr[3:0] != 5) vram_b/';;
	sector_port) ed a5 de25/rtl/wd1793_dpram_a5.sv "s/\.wren_b(wren_b)/.wren_b(1'b0)/";;
	lba_hold)    ed a5 rtl/sv801/wd1793.sv 's/^always @(posedge clk_sys) if (!(sd_rd | sd_wr | sd_ack)) lba_h/always @(posedge clk_sys) if (!sd_ack) lba_h/';;
	m1_wait)     ed a5 de25/rtl/cv_console_a5.vhd "s/if wait_n_s = '0' or m1_wait_q = '0' then/if wait_n_s = '0' then/";;
	ay_bdir)     ed a5 de25/rtl/cv_console_a5.vhd 's/ay_bdir_s  <= not ay_addr_we_n_s or not ay_data_we_n_s;/ay_bdir_s  <= not ay_data_we_n_s;/';;
	joy_order)   ed a5 de25/rtl/cv_console_a5.vhd 's/joy_fire_s <= joy1_i(4) & joy0_i(4);/joy_fire_s <= joy0_i(4) \& joy1_i(4);/';;
	line_counter) ed a5 de25/rtl/vdp18_hor_vert_a5.vhd "s/cnt_vert_q <= cnt_vert_q + 1;/cnt_vert_q <= cnt_vert_q + 2;/";;
	line_reset)  ed a5 de25/rtl/vdp18_hor_vert_a5.vhd 's/^      if reset_i then$/      if false then/';;
	pending)     ed a5 Svi328.sv 's/^assign pending = {status\[24:20\], status\[6\]}/assign pending = {status[24:20], cfg[6]}/';;
	adc_bit)     ed a5 Svi328.sv "s/^assign status = {hps_status\[127:16\], 1'b0,/assign status = {hps_status[127:16], 1'b1,/";;
	overlay)     ed a5 rtl/tape_overlay.sv 's/fast      = shown\[39\]/fast      = ~shown[39]/';;
	*) echo "svi_lock.sh: no fault $F" >&2; exit 2;;
esac; fi
for side in up a5; do
	DE25_TB_OUT=$O/g SVI_VHDL_DIR=$O/v$side sh tb/de25/svi_ghdl.sh netlist "$O/$side/core_nl.v" > "$O/nl_$side.log" 2>&1 || { tail -5 "$O/nl_$side.log"; echo "FAILED: svi_lock, the netlist of $side"; exit 1; }
done
rst=$(grep -l '^module de25_rst_sync' sys/de25/*.sv)
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\([^"]*\)".*/-D\1/p' SVI328_DE25.qsf | tr '\n' ' ')
# adc_bit is in the text without the ADC, which the project no longer builds: that one is built without the macro
[ "${F:-}" != adc_bit ] || D=$(echo "$D" | sed 's/-DSVI_TAPE_ADC=1//')
V="verilator --cc -O3 --no-assert --no-timing --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-PROCASSWIRE --top-module svi_side -I$O -I. -Irtl -Isys/de25 -Isys"
# shellcheck disable=SC2086
{ $V -DUP --prefix Vup --Mdir "$O/oup" tb/de25/svi_lock_side.sv $rst "$O"/up/*.sv "$O"/up/*.v sys/math.sv &&
  $V $D --prefix Va5 --Mdir "$O/oa5" tb/de25/svi_lock_side.sv $rst "$O"/a5/*.sv "$O"/a5/*.v sys/math.sv; } > "$O/verilate.log" 2>&1 ||
	{ grep -A6 '^%Error' "$O/verilate.log" | head -60; echo "FAILED: svi_lock, verilator"; exit 1; }
VR=$(verilator --getenv VERILATOR_ROOT)
{ make -s -j4 -C "$O/oup" -f Vup.mk OPT_FAST=-O2 Vup__ALL.a libverilated.a && make -s -j4 -C "$O/oa5" -f Va5.mk OPT_FAST=-O2 Va5__ALL.a &&
  ${CXX:-g++} -std=gnu++17 -O2 -I"$O/oup" -I"$O/oa5" -I"$VR/include" -I"$VR/include/vltstd" tb/de25/svi_lock.cpp "$O/oup/Vup__ALL.a" "$O/oa5/Va5__ALL.a" \
	"$O/oup/libverilated.a" -lpthread -latomic -o "$O/lock"; } > "$O/make.log" 2>&1 || { grep -m20 -i 'error' "$O/make.log"; tail -3 "$O/make.log"; echo "FAILED: svi_lock, the build"; exit 1; }
python3 -B -I tb/de25/svi_lock_rom.py "$S" "$O/rom"
r=0; "$O/lock" "$O/rom" "$S" "$N" $var > "$O/log" 2>&1 || r=$?
tail -40 "$O/log" | cut -c1-2400
if [ $mode = run ]; then
	grep -q '^PASS$' "$O/log" && [ $r = 0 ] && echo "PASSED: svi_lock $name, $N million clocks" || { echo "FAILED: svi_lock $name"; exit 1; }
else   # a coverage failure alone does not count: a difference must have been printed
	grep -q '^DIFF ' "$O/log" && echo "PASSED: svi_lock, fault $F seen" || { echo "FAILED: svi_lock, fault $F not seen"; exit 1; }
fi

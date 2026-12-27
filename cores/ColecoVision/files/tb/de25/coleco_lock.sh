#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The VHDL copies of de25/rtl against upstream's originals: both `cv_console`s, as GHDL's netlists, run in lockstep in
# Verilator (tb/de25/coleco_lock.cpp) on the BIOS and random programs; every output is compared on every clock.
# Upstream's text gets what GHDL needs (`entity`, no simulation-only regions, T80's mask at its full width) and one repair,
# sn76489_audio's idle state setting ready_x: `raw` runs without it and must show why (upstream's CPU hangs).
# Planted faults in the copies must each be seen.
# usage: tb/de25/coleco_lock.sh [SEGMENTS]   env: DE25_TB_OUT; ghdl, verilator, python3 and a C++ compiler on PATH
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl verilator python3 make c++; do command -v $t >/dev/null || { echo "coleco_lock.sh: needs $t" >&2; exit 2; }; done
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/coleco_lock.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
F="--std=08 -fsynopsys -fexplicit -frelaxed"
python3 -I - "$out" <<'EOP'
import os, re, sys
out = sys.argv[1]
new = [('de25/' + m).replace('de25/../', '') for m in re.findall(r'VHDL_FILE \[file join \$::quartus\(qip_path\) (\S+)', open('de25/files_de25.qip').read())]
new = [f for f in new if 'ram_a5' not in f]
org = {re.sub(r'.*/', '', b): a for a, b in re.findall(r"\('(rtl/[^']*)', '([^']*_a5\.vhd)'\): \[", open('tb/de25/coleco_vhdl.py').read())}
assert len(org) == 10, org
def put(d, f, t):
    os.makedirs(out + '/' + d, exist_ok=True)
    open(out + '/' + d + '/' + os.path.basename(f), 'w').write(''.join(c for c in t if c in '\t\n' or ' ' <= c <= '~'))
for f in new:
    put('a5', f, open(f, encoding='latin-1').read())
    o = org.get(os.path.basename(f), f)
    t = open(o, encoding='latin-1').read()
    t = re.sub(r'(?ms)^ *-- pragma translate_off\n.*?^ *-- pragma translate_on\n', '', t)
    t = re.sub(r'(?m)^(\s*\w+\s*: )work\.(\w+)[ \t]*$', r'\1entity work.\2', t)
    t = t.replace('ioq := (ioq and x"7") xor', 'ioq := (ioq and "000000111") xor')
    put('raw', o, t)
    if o == 'rtl/sn76489_audio.vhd':
        n = t.replace("      when IO_IDLE =>\n", "      when IO_IDLE =>\n         ready_x <= '1';\n", 1); assert n != t; t = n
    put('up', o, t)
b = {}
for l in open('rtl/bios.mif'):
    l = l.split('--')[0]
    m = re.match(r'\s*\[?([0-9A-Fa-f]+)(?:\.\.([0-9A-Fa-f]+)\])?\s*:\s*([0-9A-Fa-f ]+);', l)
    if not m: continue
    a, v = int(m[1], 16), m[3].split()
    if m[2]: v = v * (int(m[2], 16) - a + 1)
    for i, x in enumerate(v): b[a + i] = int(x, 16)
assert sorted(b) == list(range(8192)), len(b)
open(out + '/bios.bin', 'wb').write(bytes(b[i] for i in range(8192)))
EOP
netlist() { # SOURCES NAME
	mkdir "$out/w_$2"; todo=$(ls "$out/$1"/*.vhd)
	while [ -n "$todo" ]; do
		left=
		for f in $todo; do ghdl -a $F --workdir="$out/w_$2" "$f" > "$out/a.log" 2>&1 || { left="$left $f"; cp "$out/a.log" "$out/left.log"; }; done
		[ "$left" != "$todo" ] || { grep error "$out/left.log" | head -5; return 1; }
		todo=$left
	done
	ghdl --synth $F --workdir="$out/w_$2" --out=verilog cv_console > "$out/$2.v" 2> "$out/n.log" || { head "$out/n.log"; return 1; }
	verilator --cc --build -j 1 -O3 -MAKEFLAGS OPT_FAST=-O2 -Wno-fatal -Wno-lint -Wno-style --language 1364-2005 --prefix "V$2" --Mdir "$out/o_$2" \
		--top-module cv_console "$out/$2.v" > "$out/v.log" 2>&1 || { grep -i error "$out/v.log" | head -5; return 1; }
}
run() { # NAME ARGUMENTS
	n=$1; shift
	sed "s/Va5/V$n/g;s/Vup/V$up/g" tb/de25/coleco_lock.cpp > "$out/lock_$n.cpp"
	V=$(verilator --getenv VERILATOR_ROOT)
	c++ -O2 -std=c++17 -I"$V/include" -I"$V/include/vltstd" -I"$out/o_$up" -I"$out/o_$n" "$out/lock_$n.cpp" "$out/o_$up/libV$up.a" "$out/o_$n/libV$n.a" \
		"$out/o_up/libverilated.a" -lpthread -latomic -o "$out/lock_$n" > "$out/c.log" 2>&1 || { grep -m3 error "$out/c.log"; return 1; }
	"$out/lock_$n" "$out/bios.bin" "$@"
}
netlist up up && netlist a5 a5 || { echo "FAILED: coleco_lock, a netlist"; exit 1; }
fail=0
# upstream untouched against the copy: a reset in the middle of a sound write leaves its CPU waiting for ever
netlist raw raw || { echo "FAILED: coleco_lock, a netlist"; exit 1; }
up=raw; if run a5 "${1:-24}" raw > "$out/f.log"; then echo "ok   control: $(tail -1 "$out/f.log")"
else echo "FAIL control: upstream's text did not hang as expected"; tail -3 "$out/f.log"; fail=1; fi; up=up
run a5 "${1:-24}" || fail=1
k=0
while IFS='|' read -r name file expr; do
	k=$((k + 1)); cp -r "$out/a5" "$out/m$k"; sed "$expr" "$out/a5/$file" > "$out/m$k/$file"
	if cmp -s "$out/a5/$file" "$out/m$k/$file"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	netlist "m$k" "m$k" || { echo "FAIL fault $name: no netlist"; fail=1; continue; }
	if run "m$k" "${1:-24}" > "$out/f.log"; then echo "FAIL fault $name: not seen"; fail=1
	elif grep -q '^FAIL.* [1-9][0-9]* differences' "$out/f.log"; then echo "ok   fault $name: $(head -1 "$out/f.log")"; else echo "FAIL fault $name: no difference, or it did not run"; fail=1; fi
	rm -rf "$out/m$k" "$out/o_m$k" "$out/w_m$k"
done <<'F'
t80_mask|T80_a5.vhd|s/ioq and "000000111"/ioq and "000001111"/
t80pa_enable|T80pa_a5.vhd|s/CEN_cpu <= CEN_p and not CEN_pol/CEN_cpu <= CEN_p/
sn_dac|sn76489_audio_a5.vhd|s/x"289"/x"288"/
sn_ready|sn76489_audio_a5.vhd|s/^ *ready_x <= '1';$/ready_x <= '0';/
ay_dac|ym2149_audio_a5.vhd|s/x"FFF"/x"FFE"/
ay_bdir|cv_console_a5.vhd|s/ay_bc_s   <= not ay_addr_we_n_s or/ay_bc_s   <=/
ctrl_spinner|cv_ctrl_a5.vhd|s/rctimer(idx) - 1/rctimer(idx) - 2/
hor_vert_reset|vdp18_hor_vert_a5.vhd|s/cnt_vert_q <= hv_first_line_ntsc_c/cnt_vert_q <= hv_first_line_pal_c/
wz_as_upstream|cv_console_a5.vhd|s/ss_cpu_q(28) & ss_cpu_q(27)/ss_cpu_q(27) \& ss_cpu_q(28)/
F
[ $fail = 0 ] && echo "PASSED: coleco_lock, $k planted faults seen" || { echo "FAILED: coleco_lock"; exit 1; }

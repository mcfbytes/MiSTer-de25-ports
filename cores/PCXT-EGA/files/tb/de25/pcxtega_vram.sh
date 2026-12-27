#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The EGA/VGA card on the DE25's memories (one 100 MHz clock, de25/rtl/vram_read_cross.sv) in lockstep with upstream's
# text (BASE, the same modules renamed *_ref): five EGA and text modes, mode 13h, unchained 256 and planar 16 colours, at
# both video rates and several phases, under random CPU traffic, and with the video clock
# changing its rate all the time; then the CPU's port under random register settings. Six planted faults must fail. Needs verilator 5 and git.
# usage: tb/de25/pcxtega_vram.sh [ARM...] (default all)   env: DE25_TB_OUT (default tb/out/de25), BASE (default c6b4dc8),
# DE25_TB_BASEDIR (a directory with upstream's text, in place of git)
set -eu
cd "$(dirname "$0")/../.."
BASE=${BASE:-c6b4dc8}
O=${DE25_TB_OUT:-tb/out/de25}/pcxtega_vram; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
command -v verilator >/dev/null || { echo "pcxtega_vram.sh: needs verilator" >&2; exit 2; }
python3 -I - "$O" "$BASE" <<'PYEOF'
import os, re, subprocess, sys
O, BASE = sys.argv[1:]
D = os.environ.get('DE25_TB_BASEDIR')
git = lambda *a: subprocess.run(('git',) + a, check=True, stdout=subprocess.PIPE).stdout.decode(errors='replace')
show = lambda p: open(D + '/' + p, errors='replace').read() if D else git('show', BASE + ':' + p)
files = [f for f in (sorted('rtl/video/' + x for x in os.listdir(D + '/rtl/video')) if D else git('ls-tree', '--name-only', BASE, 'rtl/video/').split()) if f.endswith(('.v', '.sv')) and '_converter' not in f and 'clock_mux' not in f]
files.append('rtl/KFPC-XT/HDL/ega_vram_bram_frontend.sv')
text = {f: show(f) for f in files}
tb = open('tb/de25/pcxtega_vram_tb.sv').read()
card = tb[tb.index('module card'):tb.index('endmodule') + 9]
text['card.v'] = '`timescale 1ps/1ps\n`define CARD_REF\n' + card + '\n`undef CARD_REF\n'
names = sorted({m for t in text.values() for m in re.findall(r'^\s*module\s+(\w+)', t, re.M)}, key=len, reverse=True)
pat = re.compile(r'(?<![\w.`])(%s)\b(?=\s*(?:#\s*\(|\(|;|\w+\s*(?:\(|\n\s*\()|\n))' % '|'.join(names))
with open(O + '/ref.sv', 'w') as f:
    for t in text.values():
        f.write(pat.sub(r'\1_ref', t) + '\n')
b = show('rtl/video/TESTBENCH/ega_raster_baseline_tb.v')
b = b[b.index('    task io_write('):b.index('endtask', b.index('task program_mode')) + 7] + '\n'
for old, new in (('bus_aen<=1\'b0;', ''), ('    integer i, m;\n', ''), ('monitor_profile <=', 'profile <='),
                 ('cpu_mem_select <= 1\'b1; cpu_mem_write <= 1\'b1;', 'mem_evt <= 1;'), ('cpu_mem_select <= 1\'b0; cpu_mem_write <= 1\'b0;', 'mem_evt <= 0;')):
    assert b.count(old) == 1, old
    b = b.replace(old, new)
open(O + '/modes.vh', 'w').write(b)
new = [f for f in files if f.startswith('rtl/')]
open(O + '/files.f', 'w').write('\n'.join(['de25/rtl/ram_a5.sv', 'de25/rtl/vram_read_cross.sv'] + new) + '\n')
PYEOF
rc=0; done=0; F="$O/files.f"; only=" $* "
run() { # NAME WANT -G...
	n=$1; want=$2; shift 2
	case "$only" in '  '|*" $n "*) ;; *) return 0;; esac
	done=$((done+1))
	verilator --binary --timing -O3 --public-flat-rw -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -DMISTER_DE25 -I"$O" \
		--bbox-unsup --Mdir "$O/$n" -o tb --top-module pcxtega_vram_tb "$@" -f "$F" "$O/ref.sv" tb/de25/pcxtega_vram_tb.sv > "$O/$n.log" 2>&1 ||
		{ echo "FAILED $n: does not build, $O/$n.log"; rc=1; return; }
	(cd rtl/video && "$O/$n/tb") > "$O/$n.out" 2>&1 || true
	grep -E 'FAIL|lit,|storm|PASS' "$O/$n.out" | sed "s/^/  $n: /"
	if grep -q "tb: $want" "$O/$n.out"; then echo "ok   $n"; else echo "FAILED $n: no $want, $O/$n.out"; rc=1; fi
	rm -rf "${O:?}/$n"
}
for ph in 1234.0 6100.0 9900.0; do
	run "p${ph%.*}_28" PASS -GPH=$ph -GTV=34920.6 -GNATIVE=0
	run "p${ph%.*}_25" PASS -GPH=$ph -GTV=39682.5 -GNATIVE=1
done
run switch_28 PASS -GSWITCH=1 -GNATIVE=0
run switch_25 PASS -GSWITCH=1 -GNATIVE=1
fault() { # NAME MESSAGE FILE SED: the unchanged text passes this very run (arm f_base)
	case "$only" in '  '|*" $1 "*) ;; *) return 0;; esac
	mkdir -p "$O/$1.d"; c="$O/$1.d/$(basename "$3")"; sed "$4" "$3" > "$c"
	if cmp -s "$3" "$c"; then echo "FAILED $1: the fault did not apply"; rc=1; return; fi
	F="$O/$1.f"; sed "s#^$3\$#$c#" "$O/files.f" > "$F"; grep -qxF "$c" "$F" || { echo "FAILED $1: not in the list"; rc=1; return; }
	run "$1" FAIL -GFRAMES=1; F="$O/files.f"
	if grep -q "$2" "$O/$1.out"; then echo "ok   $1: named by '$2'"; else echo "FAILED $1: without '$2'"; rc=1; fi
}
run f_base PASS -GFRAMES=1
run fault FAIL -GEARLY=1 -GFRAMES=1
fault f_ahead 'FAIL raster' rtl/video/vga_mode13_timing.v "s/h_count + 11'd2/h_count + 11'd1/"
fault f_plane_write 'FAIL CPU' rtl/video/ega_vram.v 's/write_plane3_commit, write_plane2_commit, write_plane1_commit, write_plane0_commit};/write_plane3_commit, write_plane2_commit, write_plane0_commit, write_plane0_commit};/'
fault f_fb_write 'FAIL CPU' rtl/video/vga_framebuffer.v 's/pa_we   <= cpu_write;/pa_we   <= cpu_write \& (cpu_addr[2:0] != 3'"'d5"');/'
fault f_split 'FAIL raster' rtl/video/vga_unchained256_renderer.v 's/wire shown_below_split = split_active \&\& (pixel_y >= split_start_y)/wire shown_below_split = split_active \&\& (pixel_y > split_start_y)/'
fault f_slots 'FAIL raster' de25/rtl/vram_read_cross.sv 's/if (hit) ram_addr <= turn_s\[1\] ? slot1 : slot0;/if (hit) ram_addr <= turn_s[1] ? slot0 : slot1;/'
[ $done -gt 0 ] || { echo "FAILED: no such arm"; rc=1; }
[ $rc = 0 ] && echo "PASSED: pcxtega_vram, $done arms" || echo "FAILED: pcxtega_vram"
exit $rc

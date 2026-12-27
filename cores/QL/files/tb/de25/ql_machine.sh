#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core (`emu`: 68000, 8049, SDRAM controller, ROMs, video, microdrive, SD card, mouse) twice: as the DE25 build reads it
# and as the DE10's does, each with the same programs of our own (ql_machine.py; no ROM of the machine is used) and the same
# inputs. ql_machine_tb.sv sums every bus, picture, sound, SDRAM command and disk block on every clock: both sums must agree.
# Not compared: sys/ (one text on both sides; sd_card has the framework's shared.sh S) and the 8049's VHDL (one GHDL netlist;
# ql_vhdl_same.py compares its text). The program checks for itself that a disk block it wrote reads back.
# usage: tb/de25/ql_machine.sh MODE SEED CLOCKS [F]   MODE 0..3: RAM setting; the CPU speed is SEED mod 4 (3: Full)
#        F: the planted faults instead, each on the MODE, SEED and CLOCKS given; each must change a sum
# Needs Verilator 5 and GHDL. env: DE25_TB_OUT (default tb/out/de25). It needs the framework's sd_card fix C21.
set -eu
cd "$(dirname "$0")/../.."
M=${1:-0} S=${2:-1} N=${3:-1000000}
O=${DE25_TB_OUT:-tb/out/de25}/ql_machine_$M$S${4:-}; mkdir -p "$O"; O=$(cd "$O" && pwd)
python3 -B -I tb/de25/ql_machine.py "$O" "$M" "$S"
sh tb/de25/ql_ghdl.sh "$O/t8049.v" > "$O/ghdl.log" || { cat "$O/ghdl.log"; exit 1; }
{ echo '`begin_keywords "1364-2005"'; sed 's/^module t8049_notri$/module t8049_notri #(parameter gate_port_input_g = 1)/' "$O/t8049.v" |
	perl -pe 's/\\(\w+)\.(\w+)(?=\s)/$1__$2/g'; echo '`end_keywords'; } > "$O/t8049_nl.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
echo '`define MISTER_DE25' > "$O/on.sv"; echo '`undef MISTER_DE25' > "$O/off.sv"
mkdir -p "$O/t"; python3 -B -I tb/de25/ql_text.py "$O/t"
python3 -B -I - "$O" <<'PYEOF'
import re, sys
O = sys.argv[1]
def once(t, pat, to, n=1):
    t, k = re.subn(pat, to, t)
    if k != n: sys.exit('FAIL ql_machine: %d matches, not %d, for %s' % (k, n, pat))
    return t
# the DE10's controller with its pins' enable as a bit of its own, for a simulator of two states
t = open(O + '/t/sdram_up.sv').read()
t = once(t, r'\bmodule sdram_up\b', 'module sdram')
t = once(t, r"assign SDRAM_DQ = dq_r;", "reg dq_d = 0;\nassign SDRAM_DQ = dq_d ? dq_r : 16'hzzzz;")
t = once(t, r"dq_r <= 16'bZ;", 'dq_d <= 0;')
t = once(t, r'dq_r <= din;', 'begin dq_r <= din; dq_d <= 1; end')
open(O + '/sdram_u.sv', 'w').write(t)
t = open('rtl/fx68k/fx68k.sv', newline='').read()
a = t.rindex('typedef struct {', 0, t.index('} s_nanod;'))      # packed: verilator refuses two kinds of assignment otherwise
t = t[:a] + 'typedef struct packed {' + t[a+16:]
t = once(t, r'"(micro|nano)rom\.mem"', r'"rtl/fx68k/\1rom.mem"', 2)
open(O + '/fx68k.sv', 'w', newline='').write(t)
PYEOF
SYS="sys/math.sv sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/sd_card.sv"
BOTH="rtl/fx68k/fx68kAlu.sv rtl/fx68k/uaddrPla.sv de25/rtl/ram_a5.sv rtl/qlromext.v rtl/qimi.v rtl/keyboard.v rtl/ipc.v rtl/mdv.v rtl/zx8301.v rtl/zx8302.v rtl/ql_timing.sv QL.sv"
build() { # NAME SDRAM-AND-ARM FILES: builds $O/NAME/sim
	n=$1; shift
	verilator --binary --timing --no-assert -j 2 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-UNOPTFLAT \
		--top-module ql_machine_tb -I"$O" -I. -Isys --Mdir "$O/$n" -o sim "$O/on.sv" $SYS "$@" tb/de25/ql_machine_tb.sv "$O/t8049_nl.v" \
		> "$O/$n.build" 2>&1 || { grep -A4 '%Error' "$O/$n.build" | head -30; tail -5 "$O/$n.build"; echo "FAILED: ql_machine, $n did not build"; exit 1; }
}
opt=$(printf %x $(( (S % 4) << 7 | M << 4 )))
run() { # NAME: the bench's own lines
	mkdir -p "$O/$1.run"; cp "$O/os.hex" "$O/ipc.hex" "$O/$1.run"; ln -sfn "$PWD/rtl" "$O/$1.run/rtl"
	(cd "$O/$1.run" && ../"$1"/sim +n="$N" +opt="$opt") > "$O/$1.all" 2>&1 || :
	grep -E '^(H|SD|DID|END) ' "$O/$1.all" > "$O/$1.out" || :
	grep -q '^END' "$O/$1.out" || { tail -5 "$O/$1.all"; echo "FAILED: ql_machine, $1 did not finish"; exit 1; }
}
sums() { grep -E '^(H|SD|DID) ' "$O/$1.out"; }
D="$O/fx68k.sv rtl/sdram.sv de25/rtl/dpram_a5.sv de25/rtl/mgc_rom_a5.sv de25/rtl/pll.sv $BOTH"
build a5 $D & p=$!
build up "$O/off.sv" "$O/fx68k.sv" "$O/sdram_u.sv" rtl/dpram.v rtl/mgc_rom/mgc_rom.v $BOTH
wait $p
run a5 & p=$!; run up; wait $p
sums a5 > "$O/a5.sum"; sums up > "$O/up.sum"
fail=0
grep -v '^H' "$O/a5.out"
if ! cmp -s "$O/a5.sum" "$O/up.sum"; then echo "FAIL the two texts part:"; diff "$O/up.sum" "$O/a5.sum" | head -6; fail=1; fi
[ "$(grep -c '^H' "$O/a5.sum")" -ge $((N / 65536)) ] || { echo "FAIL too few sums"; fail=1; }
grep -q ' 0 writes of an undriven bus' "$O/a5.out" || { echo "FAIL a write of an undriven bus"; fail=1; }
awk -v n="$N" '/^END/{t=$(NF-5); if (t < n/640 - 2 || t > n/640 + 2) {print "FAIL " t " ticks of the clock"; exit 1}}' "$O/a5.out" || fail=1
if [ -z "${4:-}" ]; then # did the program do its work?
	awk -v m="$M" '/^SD/{if ($2 < 2 || $5 < 1 || $NF != 2) {print "FAIL the disk part"; e=1}}
		/^DID/{for (i=2; i<=NF; i+=2) if ($i+0 < 3 && !($(i+1) ~ /frames/ && $i > 0) && !($(i+1) == "shadow" && m != 3)) {print "FAIL not exercised: " $(i+1); e=1}} END{exit e}' "$O/a5.out" || fail=1
	[ $fail = 0 ] && echo "PASSED: ql_machine mode $M seed $S, $N clocks" || { echo "FAILED: ql_machine mode $M seed $S"; exit 1; }
	exit 0
fi
[ $fail = 0 ] || { echo "FAILED: ql_machine, the texts without a fault"; exit 1; }
f=0
while IFS='~' read -r name file expr; do
	f=$((f + 1)); d=$O/m/$name; mkdir -p "$d"; sed "$expr" "$file" > "$d/$(basename "$file")"
	if cmp -s "$file" "$d/$(basename "$file")"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	build "$name" $(echo "$D" | sed "s#\(^\| \)$file\( \|\$\)#\1$d/$(basename "$file")\2#")
	run "$name"; sums "$name" > "$O/$name.sum"
	if cmp -s "$O/$name.sum" "$O/up.sum"; then echo "FAIL fault $name: not seen"; fail=1
	else echo "ok   fault $name: $(diff "$O/up.sum" "$O/$name.sum" | grep -m1 '^>')"; fi
done <<'EOL'
byte_lanes~de25/rtl/dpram_a5.sv~s/wren & byteena_a\[n\]/wren/
rom_one_clock~de25/rtl/mgc_rom_a5.sv~s/^always @(posedge clock) q <= rom_q;/always @* q = rom_q;/
cache_kept~rtl/sdram.sv~s/^					cache_addr <= 24'hFFFFFF;.*//
shadow_open~QL.sv~s/^assign rom_shadow_write = .*/assign rom_shadow_write = cpu_as \&\& !cpu_rw \&\& cpu_os_rom;/
card_select~QL.sv~s/^assign sd_phys_cs = vsd_sel? sd_cs2: sd_cs1;/assign sd_phys_cs = vsd_sel? sd_cs1: sd_cs2;/
irq_order~rtl/zx8302.v~s/^assign irq_pending = {1'b0, (mdv_sel == 0), rtc\[0\], xint_irq, vsync_irq,/assign irq_pending = {1'b0, (mdv_sel == 0), rtc[0], vsync_irq, xint_irq,/
comdata~rtl/zx8302.v~s/^assign zx8302_comdata_in = .*/assign zx8302_comdata_in = ipc_comdata_in;/
mdv_present~rtl/mdv.v~s/^assign mdv_present = .*/assign mdv_present = (mdv_end != 0);/
EOL
[ $fail = 0 ] && echo "PASSED: ql_machine faults, $f seen" || { echo "FAILED: ql_machine faults"; exit 1; }

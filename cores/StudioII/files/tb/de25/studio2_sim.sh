#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's own regression (tools/rtl-regression.sh), a CHIP-8 run and random 1802 programs on every machine at the real
# pixel enable (--ce4), on three texts, and the random programs on a planted fault:
#   de10  the DE10 text                      de25  MISTER_DE25 with de25/rtl/dpram_a5.sv in place of rtl/dpram.sv
#   rdw   de25, and a RAM's output is wrong in every clock that writes it (de25/NOTES.md, "Memories")
#   late  de25, and the output stays wrong for 40 clocks after a write
# PASS: de25 and rdw print de10's results, traces and pictures, no test of de10 fails, and late differs.
# The firmware is not in the repository. A file missing from rom/ is replaced by a synthetic one (a jump to $0402, then
# random bytes), which is enough for upstream's loader and memory tests, but runs no built-in game.
# usage: tb/de25/studio2_sim.sh   (needs verilator, a C++ compiler, zlib)
# env: DE25_TB_OUT (default tb/out/de25), SEEDS (random programs for each machine, at least 4, default 16)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "studio2_sim.sh: needs verilator" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/studio2_sim; SEEDS=${SEEDS:-16}
rm -rf "$O"; mkdir -p "$O/fw" "$O/rnd"; O=$(cd "$O" && pwd)
# a CHIP-8 program: clear, draw the digit 0 at 5,5, stop
printf '\000\340\140\005\141\005\360\051\320\025\022\012' > "$O/dot.ch8"
head -c 2048 /dev/zero > "$O/none.rom"
python3 -I - "$O" "$SEEDS" <<'PYEOF'
import os, random, sys
O, seeds = sys.argv[1], int(sys.argv[2])
for i, n in enumerate(('studio2.rom', 'studio3_pal.bin', 'studio3_ntsc.bin', 'visicom.rom')):
    if os.path.exists('rom/' + n): continue
    r = random.Random(1000 + i)
    open(O + '/fw/' + n, 'wb').write(bytes([0xC0, 4, 2]) + bytes(r.randrange(256) for _ in range(2045)))
    print('studio2_sim: rom/%s is synthetic' % n)
for s in range(seeds):
    r = random.Random(s)
    p = [0xE2]
    for n in range(1, 16):         # R1 to R15 point into the main RAM and its mirrors, or anywhere
        hi = r.choice((8, 8, 9, 0xC, 0x18, 0xA, 0xB, r.randrange(256)))
        p += [0xF8, hi, 0xB0 | n, 0xF8, r.randrange(256), 0xA0 | n]
    if s & 1: p += [0x69]          # the display on: DMA and interrupts
    while len(p) < 2048:           # no IDL; more of the opcodes that write and read back
        b = r.randrange(1, 256)
        if r.random() < .25: b = r.choice((0x50 | r.randrange(16), 0x73, 0x78, 0x79, 0x40 | r.randrange(16), 0x72, 0xF0, r.randrange(0x69, 0x70)))
        p.append(b)
    open('%s/rnd/%d.rom' % (O, s), 'wb').write(bytes(p[:2048]))
    if not s & 2: continue
    # seeds 2, 3 of 4 run from the RAM (r08 at $0800, r10 at $1000 for the Visicom): a fetch follows each write at once
    body = [b if b & 0xF0 != 0xC0 else 0x50 | b & 15 for b in p[120:120 + 253]]
    for hi in (0x08, 0x10):
        q = [0xF8, 0, 0xB3, 0xF8, 7, 0xA3, 0xD3]
        for n in range(16):        # R3 is the program counter, R0 the display's DMA pointer
            if n != 3: q += [0xF8, hi | (n & 1), 0xB0 | n, 0xF8, r.randrange(256) if n not in (2, 4) else 0, 0xA0 | n]
        q += [0xF8, 1, 0xB4, 0xF8, hi, 0xB2]
        loop = len(q)              # copy page 1 of the ROM to the RAM's first page
        q += [0x44, 0x52, 0x12, 0x82, 0x3A, loop, 0xE2]
        q += ([0x69] if s & 1 else []) + [0xC0, hi, 0]
        q += [0xC4] * (256 - len(q)) + body + [0xC0, hi, 0]
        open('%s/rnd/%d.r%02x' % (O, s, hi), 'wb').write(bytes(q + [0] * (2048 - len(q))))
PYEOF
fail=0
run_arm() { # one arm; its results go to $O/$arm.*
	arm=$1; T=$O/$arm; mkdir -p "$T"
	cp -R Studio-II.sv rtl sys rom tools verilator "$T/"
	cp "$O"/fw/* "$T/rom/" 2>/dev/null || true
	if [ $arm != de10 ]; then
		cp de25/rtl/dpram_a5.sv "$T/rtl/dpram.sv"
		sed -i 's/^V = verilator$/V = verilator +define+MISTER_DE25=1/' "$T/verilator/Makefile"
		grep -q 'define+MISTER_DE25' "$T/verilator/Makefile" || { echo "FAIL studio2_sim: the Makefile edit"; exit 1; }
		# the harness prints signals of the FujiNet cartridge, which this build leaves out: drop only those prints
		sed -i '/^#define FN(sig)/,/(int)FN(bank)/d' "$T/verilator/sim_headless.cpp"
		! grep -q 'FN(\|fujinet_cart' "$T/verilator/sim_headless.cpp" || { echo "FAIL studio2_sim: the harness edit"; exit 1; }
	fi
	case $arm in
	rdw) sed -i 's/q_a <= mem\[address_a\];/q_a <= wren_a ? ~mem[address_a] : mem[address_a];/' "$T/rtl/dpram.sv";;
	late) sed -i -e 's/q_a <= mem\[address_a\];/q_a <= (wren_a || dly != 0) ? ~mem[address_a] : mem[address_a]; dly <= wren_a ? 6'"'d40"' : dly - 6'"'"'(dly != 0);/' \
		-e 's/^assign q_b = .*/&\nreg [5:0] dly = 0;/' "$T/rtl/dpram.sv";;
	esac
	case $arm in rdw|late) ! cmp -s de25/rtl/dpram_a5.sv "$T/rtl/dpram.sv" || { echo "FAIL studio2_sim: the RAM edit"; exit 1; };; esac
	S=$T/verilator/obj_dir_headless/Vtop; : > "$O/$arm.res"
	case $arm in
	de10|de25|rdw)
		(cd "$T" && HEADLESS_TIMEOUT=1200 bash tools/rtl-regression.sh) > "$O/$arm.log" 2>&1 || true
		grep -E '^PASS |^FAIL |: PASS( |$)|: FAIL( |$)' "$O/$arm.log" | sed 's/ (exit.*//' > "$O/$arm.res" || true;;
	*) make --no-print-directory -C "$T/verilator" -B headless > "$O/$arm.log" 2>&1 || true;;
	esac
	[ -x "$S" ] || { tail -20 "$O/$arm.log"; echo "FAIL studio2_sim: $arm did not build"; exit 1; }
	for m in studio2 mpt02 studio3ntsc visicom; do
		# the Visicom has no CHIP-8
		[ $m = visicom ] || {
			"$S" --machine $m --bios "$O/none.rom" --ch8 "$O/dot.ch8" --ce4 --frames 60 \
				--shot 59 --ppm --outdir "$T/out" --prefix $m --trace-cpu 20000 > "$O/$arm.$m.trace" 2>&1 || echo "exit $?" >> "$O/$arm.res"
			cat "$T"/out/$m*.ppm > "$O/$arm.$m.ppm"; }
		( : > "$O/$arm.x-$m"; s=0; while [ $s -lt "$SEEDS" ]; do
			b=$O/rnd/$s.rom; [ $m = visicom ] && h=r10 || h=r08
			if [ -f "$O/rnd/$s.$h" ]; then b=$O/rnd/$s.$h; set --; else set -- --cart "$O/rnd/$(((s + 1) % SEEDS)).rom"; fi
			"$S" --machine $m --bios "$b" "$@" --ce4 --frames 8 \
				--dump 7 --vram --trace-cpu 5000 --press a5@4 --quiet --max-cycles 8000000 > "$O/$arm.rnd-$m-$s.trace" 2>&1 || echo "exit $? $m $s" >> "$O/$arm.x-$m"
			s=$((s + 1)); done ) &
	done
	wait
	cat "$O/$arm".x-* >> "$O/$arm.res"
	# the state dump prints the RAM's raw output, which is undefined, by design, in a machine cycle that writes: only that field goes
	sed -i -e "s,$T,,g" -e 's/^\(  bus  .* q=\)..\( d=.. rd=0 wr=1\)/\1--\2/' "$O/$arm".*.trace
	rm -rf "$T"
	echo "studio2_sim $arm: $(grep -c PASS "$O/$arm.res" || true) passed, $(grep -c 'FAIL\|^exit' "$O/$arm.res" || true) failed"
}
for a in de10 de25 rdw late; do (run_arm $a) > "$O/$a.out" 2>&1 || echo "FAIL studio2_sim: arm $a stopped" >> "$O/$a.out" & done; wait
cat "$O"/*.out; ! grep -q '^FAIL' "$O"/*.out || fail=1
grep 'FAIL\|^exit' "$O/de10.res" && { fail=1; tail -15 "$O/de10.log"; }
[ "$(grep -c PASS "$O/de10.res")" -ge 12 ] || { echo "FAIL studio2_sim: fewer than 12 upstream tests ran"; fail=1; }
for arm in de25 rdw; do
	for f in "$O"/de10.*; do
		case $f in *.log|*.out) continue;; esac
		cmp -s "$f" "$O/$arm.${f#"$O"/de10.}" || { echo "FAIL studio2_sim: $arm.${f#"$O"/de10.} differs from de10's"; fail=1; }
	done
done
n=0; for f in "$O"/de10.rnd-*; do l=$O/late.${f#"$O"/de10.}
	grep -v '^  bus ' "$f" > "$O/a"; grep -v '^  bus ' "$l" > "$O/b"; cmp -s "$O/a" "$O/b" || n=$((n + 1)); done
echo "studio2_sim: fault late changes the machine in $n of $(ls "$O"/de10.rnd-* | wc -l) random programs"
[ $n -gt 0 ] || { echo "FAIL studio2_sim: fault late not caught"; fail=1; }
# what the programs of de10 executed
cat "$O"/de10.*trace | python3 -I -c "
import re, sys
c = {}
ram = 0; was = False
for l in sys.stdin:
    m = re.search(r'PC=(....)  op=(..) ', l)
    if not m: continue
    pc, op = int(m.group(1), 16), m.group(2)
    c[op] = c.get(op, 0) + 1
    ram += was and 0x800 <= pc < 0x1200
    was = op[0] == '5' or op == '73'
w = sum(n for o, n in c.items() if o[0] == '5' or o in ('73', '78', '79') or o > '68' and o < '70')
print('studio2_sim: %d instructions, %d of 256 opcodes, %d memory writes, %d of them before a fetch at \$0800 to \$11FF' % (sum(c.values()), len(c), w, ram))"
[ $fail = 0 ] && echo "studio2_sim: PASSED" || { echo "studio2_sim: FAILED"; exit 1; }

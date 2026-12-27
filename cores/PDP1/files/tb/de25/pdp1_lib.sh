# SPDX-License-Identifier: GPL-3.0-or-later
# Sourced by the pdp1_*.sh benches: from the repository root, O = this bench's output directory, with the three .mif files
# as hex, memory.v without its tri0/tri1 lines, and build ARM DIR TOP ARGS... (Verilator 5; registers start at 0).
cd "$(dirname "$0")/../.."
B=$(basename "$0" .sh)
command -v verilator >/dev/null || { echo "$B: needs verilator 5" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/$B; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -I - "$O" <<'PYEOF'
import re, sys
for f in ('spacewar.mif', 'console_bg.mif', 'fiodec_charset.mif'):
    t = open(f).read()
    n, w = (int(re.search(k + r'\s*=\s*(\d+)', t).group(1)) for k in ('DEPTH', 'WIDTH'))
    mem = {int(a, 16): int(d, 2) for a, d in re.findall(r'^([0-9A-Fa-f]+)\s*:\s*([01]+);', t, re.M)}
    assert sorted(mem) == list(range(n)) and max(mem.values()) < 2**w, f
    open('%s/%s.hex' % (sys.argv[1], f), 'w').write(''.join('%x\n' % mem[a] for a in range(n)))
m = re.sub(r'(?m)^\s*tri[01]\s+\w+;\n', '', open('src/memory.v').read())
open(sys.argv[1] + '/memory.v', 'w').write(m)
open(sys.argv[1] + '/memory_m10.v', 'w').write(re.sub(r'(?m)^module (\w+)', r'module m10_\1', m))
PYEOF
fail=0
bad() { echo "FAIL $B: $*"; fail=1; }
build() {
	arm=$1; top=$2; shift 2
	verilator --binary --timing -j 1 -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-BLKANDNBLK \
		-Wno-PROCASSWIRE "-DPDP1_HEX=\"$O\"" -I"$O" -I. -Isrc -Isys --Mdir "$O/$arm.obj" --top-module "$top" -o tb "$@" \
		> "$O/$arm.build" 2>&1 || { grep -m 10 '%Error' "$O/$arm.build" || tail -5 "$O/$arm.build"; echo "$B: FAILED, $arm does not build"; exit 1; }
}
finish() { [ $fail = 0 ] && echo "$B: PASSED" || { echo "$B: FAILED"; exit 1; }; }

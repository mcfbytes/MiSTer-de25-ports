#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole BK, twice: upstream's text and this branch's DE25 text, each booting rtl/bios.mif on a simple SDRAM with the reset
# released on the same clock. The CPU's bus must be the same on every clock: microcode matrix, contention latch, ROM, SDRAM.
# usage: tb/de25/bk_machine.sh [CLOCKS]   (default 6000000: 62 ms of machine time; 12000000 or more with SEEDS)   env: DE25_TB_OUT, BASE (default dbb4ffd)
# DE25_TB_BASEDIR: a directory with upstream's text, instead of the git history
# SEEDS="1 2 ...": random programs of our own (bk_prog.py) as the ROM, in place of rtl/bios.mif. JOBS: runs at a time (default 1).
# RESET=1: only the start of the DE25 text, with its own reset (BK0011M.sv, sys_ready); its faults are nocold, always, never.
# FAULT=plm, plmN (the care bit dropped is in term N), latch or word plants a fault in the DE25 side: the bench must then print FAILED. Needs verilator 5 (--timing), git
set -eu
cd "$(dirname "$0")/../.."
N=${1:-6000000}
O=${DE25_TB_OUT:-tb/out/de25}/bk_machine; rm -rf "$O"; mkdir -p "$O/ref" "$O/dut"; O=$(cd "$O" && pwd)
python3 -I - "$O" "${BASE:-dbb4ffd}" "${FAULT:-}" <<'PY'
import os, re, subprocess, sys
O, BASE, FAULT = sys.argv[1:]
UP = os.environ.get('DE25_TB_BASEDIR')
def git(p):
    if UP: return here(UP + '/' + p)
    return subprocess.run(['git', 'show', BASE + ':' + p], stdout=subprocess.PIPE, check=True).stdout.decode('latin-1').replace('\r', '')
def here(p): return open(p, encoding='latin-1', newline='').read().replace('\r', '')
CORE = ['rtl/VM1/vm1_qbus_se.sv', 'rtl/VM1/vm1_se.v', 'rtl/VM1/vm1_tve.v', 'rtl/VM1/vm1_vic.v', 'rtl/ym2149.sv', 'rtl/video.sv', 'rtl/translate.v',
        'rtl/memory.sv', 'rtl/keyboard.sv', 'rtl/disk.sv', 'rtl/fdd/vp1_128.sv', 'rtl/fdd/fdd4.v', 'rtl/ide/smk_ide.sv', 'BK0011M.sv']
def rep(s, a, b, n=1):
    assert s.count(a) == n, a
    return s.replace(a, b)
for side, get, more in (('ref', git, ['rtl/VM1/vm1_plm.v', 'rtl/sdram.sv']), ('dut', here, ['de25/rtl/vm1_plm_a5.v', 'de25/rtl/sdram_a5.sv', 'de25/rtl/bios_a5.sv', 'de25/rtl/ram_a5.sv'])):
    names = []
    for p in CORE + more:
        s = get(p)
        if os.environ.get('RESET'):      # the start of the DE25 text itself: 2 s, 5 ms, 70 ms and the 0.8 s of a cold start are cut to a thousandth
            if p.endswith('vm1_se.v'): s = rep(rep(s, 'DCLO_WIDTH = 260000;', 'DCLO_WIDTH = 260;'), 'ACLO_WIDTH = 3520000;', 'ACLO_WIDTH = 3520;')
            if p == 'BK0011M.sv' and side == 'dut':
                s = rep(s, "28'd192_000_000", "28'd192_000")
                s = rep(s, '10000000', '10000', 2)
                if FAULT == 'nocold': s = rep(s, "{sys_ready, early, cold_req} <= 3'b001;", "{sys_ready, early, cold_req} <= 3'b000;")
                if FAULT == 'always': s = rep(s, 'if(early & status[0]) {', 'if(status[0]) {')
                if FAULT == 'never': s = rep(s, "else if(~sys_ready) {sys_ready, early} <= 2'b11;", '')
        elif p.endswith('vm1_se.v'):     # the bench has its own reset (bk_machine_tb.sv)
            s = rep(s, 'module vm1_reset\n', 'module vm1_reset_unused\n')
        if p == 'rtl/sdram.sv':          # the same register for the pins, with its enable written out
            s = rep(s, 'inout  reg [15:0] SDRAM_DQ', 'inout  wire [15:0] SDRAM_DQ')
            s = rep(s, "	SDRAM_DQ <= 16'bZ;\n", '	dq_oe <= 0;\n')
            s = rep(s, '				SDRAM_DQ <= new_wtbt', '				dq_oe <= 1; dq_o <= new_wtbt')
            s = rep(s, 'typedef enum\n', "reg [15:0] dq_o; reg dq_oe = 0;\nassign SDRAM_DQ = dq_oe ? dq_o : 16'hZZZZ;\ntypedef enum\n")
        if p == 'BK0011M.sv':            # pins the bench does not look at, and a start value a two-state simulator has no word for
            s = re.sub(r"(?m)^assign (?:ADC_BUS|\{SD_SCK, SD_MOSI, SD_CS\}) += 'Z;\n", '', s).replace("1'bZ;", "1'b0;")
        if side == 'ref' and p == 'rtl/memory.sv':   # Quartus 17 takes these nets in always blocks: variables, as under the macro
            for d in ('[24:0] smk512_page[4]', '[24:0] smk512_7', '       smk512_0ro', '[24:0] smk512_base', '[24:0] a16m_page[4]', '       a16m_0ro',
                      '       a16m_7en', '       a16m_7wr', '[24:0] a16m_empty'):
                s = rep(s, '\nwire ' + d + ';', '\nlogic ' + d + ';')
        if side == 'ref' and p.endswith('vm1_plm.v'):  # x bits do not pass a function's argument in a two-state simulator: ==? with the
            s, n = re.subn(r"cmp\(\{ir, mr\}, \{16'b([01x]{16}), 15'b([01x]{15})\}\)", r"({ir, mr} ==? 31'b\1\2)", s); assert n == 497    # same literal (bk_plm.sh)
        if side == 'dut' and FAULT.startswith('plm') and p.endswith('plm_a5.v'):
            i = [m.end() for m in re.finditer(r"cmp\(\{ir, mr\}, 31'b", s)][int(FAULT[3:] or 45)]; s = s[:i] + s[i:i + 31].replace('1', '0', 1) + s[i + 31:]   # one care bit dropped
        if side == 'dut' and FAULT == 'latch' and p.endswith('memory.sv'):
            s = rep(s, 'assign TRPLY = RASEL | (dio & trply_q);', 'assign TRPLY = RASEL | trply_q;')
        if side == 'dut' and FAULT == 'word' and p.endswith('sdram_a5.sv'):
            s = rep(s, 'if((EARLY != 0) ? data_ready_delay[0] : fresh) data <= dq_i;', 'if(data_ready_delay[0]) data <= dq_i;')   # a clock too early
        n = side + '/' + p.split('/')[-1]
        open(O + '/' + n, 'w').write(s); names.append(O + '/' + n)
    open(O + '/' + side + '/files', 'w').write('\n'.join(names) + '\n')
if not os.environ.get('SEEDS') and not os.environ.get('RESET'):
    mif = here('rtl/bios.mif').upper(); words = {}
    for a, b, v in re.findall(r'(?m)^\s*\[?([0-9A-F]+)(?:\.\.([0-9A-F]+)\])?\s*:\s*([0-9A-F \t]+);', mif):
        v = v.split(); a = int(a, 16)
        for i in range(int(b, 16) - a + 1 if b else len(v)): words[a + i] = v[i % len(v)]
    assert sorted(words) == list(range(65536)), '%d words' % len(words)
    open(O + '/bios.hex', 'w').write('\n'.join(words[i] for i in range(65536)) + '\n')
open(O + '/build_id.v', 'w').write('`define BUILD_DATE "000000"\n')
PY
for s in ${RESET:+dut} ${RESET:-ref dut}; do
	[ $s = 1 ] && continue
	[ $s = dut ] && D="-DMISTER_DE25=1 ${RESET:+-DBK_RESET}" || D=
	# shellcheck disable=SC2046,SC2086
	verilator --binary --timing -j 1 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK $D \
		--default-language 1800-2017 --timescale 1ps/1ps -I"$O" -I. --top-module bk_machine_tb --Mdir "$O/obj_$s" \
		tb/de25/bk_machine_tb.sv $(cat "$O/$s/files") > "$O/$s.log" 2>&1 || { tail -30 "$O/$s.log"; echo "FAILED: bk_machine, $s does not build"; exit 1; }
done
if [ -n "${RESET:-}" ]; then
	python3 -I tb/de25/bk_prog.py 1 11 "$O/r.hex"
	"$O/obj_dut/Vbk_machine_tb" +HEX="$O/r.hex" > "$O/r.log" 2>&1 || :
	grep -v '^- ' "$O/r.log"
	grep -q '^PASS' "$O/r.log" && echo "PASSED: bk_machine, the start" || { echo "FAILED: bk_machine, the start"; exit 1; }
	exit 0
fi
fail=0 part=0
# status bits: 1 turbo, 5 BK0010, 18-20 the disk controller (0 standard, 1 A16M, 2 SMK512, 3 Samara, 4 none)
ST="100000 100002 100020 100022 000000 000002 040000 040020 080000 080020 0c0000"
if [ -n "${SEEDS:-}" ]; then
	for sd in $SEEDS; do for m in 10 11; do python3 -I tb/de25/bk_prog.py $sd $m "$O/$sd.$m.hex"; done; done
fi
list() { # the runs: status and ROM
	for st in ${STATUS:-$ST}; do
		if [ -z "${SEEDS:-}" ]; then echo "$st bios"
		else case $st in *2?) m=10;; *) m=11;; esac; for sd in $SEEDS; do echo "$st $sd.$m"; done; fi
	done
}
export O N
list | xargs -P "${JOBS:-1}" -L 1 sh -c 'for s in ref dut; do "$O/obj_$s/Vbk_machine_tb" +N="$N" +STATUS=$0 +HEX="$O/$1.hex" > "$O/$s.$0.$1" 2>&1 || :; done'
list > "$O/list"
f() { grep '^END' "$1" | sed "s/.* $2 \([0-9]*\) .*/\1/"; }
while read -r st rom; do
	r="$O/ref.$st.$rom" d="$O/dut.$st.$rom"
	if ! grep -q '^END' "$r" || ! grep -q '^END' "$d"; then echo "FAIL status $st $rom: a run did not end"; tail -3 "$d"; fail=1
	elif [ "$(f "$r" strobes)" -lt 10000 ]; then echo "FAIL status $st $rom: the CPU hardly ran: $(grep '^END' "$r")"; fail=1
	elif grep -v '^- ' "$r" > "$O/a"; grep -v '^- ' "$d" > "$O/b"; ! cmp -s "$O/a" "$O/b"; then
		echo "FAIL status $st $rom, first difference:"; diff "$O/a" "$O/b" | head -4; fail=1
	elif [ $rom != bios ] && { [ "$(f "$r" loops)" -lt 2 ] || [ "$(f "$r" loops)" -gt 9999 ] || [ "$(f "$r" opcodes)" -lt 500 ]; }; then
		echo "part status $st $rom: equal, but the program left its code: $(grep '^END' "$r")"; part=$((part + 1))
	else echo "ok   status $st $rom: $(grep '^END' "$d")"; fi
done < "$O/list"
total=$(wc -l < "$O/list")
[ $((part * 4)) -le "$total" ] || { echo "FAIL: too many programs left their code"; fail=1; }
[ $fail = 0 ] && echo "PASSED: bk_machine, $total runs of $N clocks, $part of them in part" || { echo "FAILED: bk_machine"; exit 1; }

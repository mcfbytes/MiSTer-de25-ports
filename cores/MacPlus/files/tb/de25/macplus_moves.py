# SPDX-License-Identifier: GPL-3.0-or-later
"""macplus_moves.sh's work: macplus_moves.py OUT [MODULE]"""
import concurrent.futures, os, re, subprocess, sys
sys.path[:0] = ['tb/de25', 'de25/tools']
import macplus_boxes, qfiles
from macplus_same import evaluate
O, ONLY = sys.argv[1], sys.argv[2]
PURPOSE = {'rtc', 'scsi_dpram', 'se30_flp_encoder', 'fdhd_cell_drive', 'cd_sdp'}    # fdhd_cell_drive: one pin more to the encoder; cd_sdp: the RAM's attribute
files = [x.value for x in qfiles.parse('MacPlus_DE25.qsf') if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
files = [f for f in files if f.startswith('rtl/')]
text = {}
for side in ('gold', 'gate'):
    for f in files:
        t = evaluate(open(f, 'rb').read(), side == 'gate').decode('latin1')
        if side == 'gate' and os.environ.get('FAULT') and os.environ['FAULT'].split('|')[0] == f:
            _, a, b = os.environ['FAULT'].split('|')
            if t.count(a) < 1: sys.exit('FAIL macplus_moves: the fault changes nothing')
            t = t.replace(a, b, 1)
        # this front end's own limits, the same on both sides
        t = re.sub(r"(regs68[LH]\[i\]) <= '0;", r"\1 = '0;", t)
        t = t.replace("resetDelay <= 20'hFFFFF;", "resetDelay = 20'hFFFFF;", 1)
        t = t.replace("\t\tdataOutLo = 8'hEF;", "\t\tdataOutLo <= 8'hEF;")
        t = t.replace('("microrom.mem"', '("rtl/fx68k/microrom.mem"').replace('("nanorom.mem"', '("rtl/fx68k/nanorom.mem"')
        # registers declared inside a block get a name yosys can pair: the blocks have the same order in both texts
        k = iter(range(10 ** 6))
        t = re.sub(r'(\balways\b[^\n;]*\bbegin)(?=[ \t]*(?://[^\n]*)?\r?\n(?:\s*//[^\n]*\n)*\s*(?:reg|integer|logic)\b)', lambda m: '%s : named_%d' % (m[1], next(k)), t)
        p = '%s/%s/%s' % (O, side, f)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, 'w', encoding='latin1', newline='').write(t)
        text[side, f] = t
def strip(t): return re.sub(r'//[^\n]*|/\*.*?\*/', '', t, flags=re.S)
mods = {}
for f in files:
    for side in ('gold', 'gate'):
        for m in re.finditer(r'^\s*module\s+(\w+)(.*?)^\s*endmodule', strip(text[side, f]), re.S | re.M):
            mods.setdefault(m[1], {})[side] = re.sub(r'\s+', ' ', m[2])
changed = sorted(m for m, s in mods.items() if s.get('gold') != s.get('gate') and m not in PURPOSE)
if ONLY: changed = [m for m in changed if m == ONLY]
print('macplus_moves: %d modules, %d with another text under the macro: %s' % (len(mods), len(changed), ' '.join(changed)))
NAMES = sorted(mods) + ['via6522', 'TG68KdotC_Kernel']
PARAM = {'ncr5380': '-G DEVS=3 -G CD_DEV=2', 'dataController_top': '-G SCSI_DEVS=3 -G SCSI_CD_DEV=2'}    # as MacPlus.sv sets them
def prove(m):
    box = ' '.join('--blackboxed-module ' + n for n in NAMES if n != m) + ' --blackboxed-module flp_cellbuf --blackboxed-module a5_tdp --blackboxed-module a5_spram_sz'
    evert = ' '.join('t:%s t:%s$*' % (n, n) for n in NAMES + ['flp_cellbuf', 'a5_tdp'] if n != m)
    rd = lambda s: ('read_slang --std 1800-2017 --allow-use-before-declare --ignore-assertions --unroll-limit 200000 --error-limit 0 '
        '--top %s %s %s -Irtl %s %s; proc -norom; delete t:$print; memory -nomap; memory_map; async2sync; expose -evert %s; opt_clean; rename -top %s; design -stash %s; ' %
        (m, box, PARAM.get(m, ''), ' '.join('%s/%s/%s' % (O, s, f) for f in files) + (' de25/rtl/flp_cellbuf.sv de25/rtl/ram_a5.sv' if s == 'gate' else ''), O + '/boxes.sv', evert, s, s))
    sc = rd('gold') + rd('gate') + ('design -copy-from gold gold; design -copy-from gate gate; equiv_make gold gate eq; hierarchy -top eq; '
        'opt_clean; equiv_struct; equiv_simple -undef; equiv_induct -undef; equiv_status -assert eq')
    r = subprocess.run(['yosys', '-m', 'slang', '-p', sc], capture_output=True, text=True)
    open('%s/%s.log' % (O, m), 'w').write(r.stdout + r.stderr)
    return m, r.returncode, r.stdout + r.stderr
open(O + '/boxes.sv', 'w').write(macplus_boxes.boxes(True))
bad = 0
with concurrent.futures.ThreadPoolExecutor(8) as ex:
    for m, rc, log in ex.map(prove, changed):
        bad += rc != 0
        print('%s %s%s' % ('ok  ' if rc == 0 else 'FAIL', m, '' if rc == 0 else ': ' + ' | '.join(re.findall(r'.*(?:ERROR|Unproven).*', log)[-4:])))
print('macplus_moves: ' + ('FAIL' if bad or not changed else 'PASS'))
sys.exit(bool(bad or not changed))

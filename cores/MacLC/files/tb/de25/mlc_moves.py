# SPDX-License-Identifier: GPL-3.0-or-later
"""mlc_moves.sh's work: mlc_moves.py OUT [MODULE]"""
import concurrent.futures, os, re, subprocess, sys
sys.path[:0] = ['tb/de25', 'de25/tools']
import mlc_boxes, qfiles
from mlc_boxes import NBA, evaluate
O, ONLY = sys.argv[1], sys.argv[2]
# their texts differ on purpose, or only in a RAM's attribute (cd_sdp, vram_bram)
PURPOSE = {'egret_wrapper', 'scsi_dpram', 'cd_sdp', 'vram_bram'}
qsf = qfiles.parse('MacLC_DE25.qsf')
# the project's macros on both sides: without USE_ASC_AUDIO the sound chip is a stub, and a stub proves nothing
DEFS = ' '.join('-D' + x.value for x in qsf if x.kind == 'VERILOG_MACRO' and x.value != 'MISTER_DE25=1')
files = [x.value for x in qsf if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
files = [f for f in files if f.startswith('rtl/') and f != 'rtl/sdram.v']    # upstream's `inout reg` stops this front end
BCD = re.search(r'function \[7:0\] bin2bcd;.*?endfunction', evaluate(open('rtl/cd_audio.sv', 'rb').read(), True).decode('latin1'), re.S)[0].replace('\\', '\\\\')
text = {}
for side in ('gold', 'gate'):
    for f in files:
        t = evaluate(open(f, 'rb').read(), side == 'gate').decode('latin1')
        if side == 'gate' and os.environ.get('FAULT') and os.environ['FAULT'].split('|')[0] == f:
            _, a, b = os.environ['FAULT'].split('|')
            if t.count(a) < 1: sys.exit('FAIL mlc_moves: the fault changes nothing')
            t = t.replace(a, b, 1)
        # the same edits on both sides: this front end takes neither a non-blocking assignment in an initial block nor both kinds
        # in one always block (swim.v), and upstream's bin2bcd is wrong (cd_audio.sv; mlc_bcd.sh)
        t = t.replace(NBA[0], NBA[1]).replace('dataOutLo <= ', 'dataOutLo = ')
        if f == 'rtl/cd_audio.sv': t = re.sub(r'function \[7:0\] bin2bcd;.*?endfunction', BCD, t, count=1, flags=re.S)
        # `reset` is a term of reset_a and reset_b (scc.v); addrController_top's new output is proven by itself, below
        for c in 'ab': t = t.replace('posedge reset or posedge reset_' + c, 'posedge reset_' + c).replace('if (reset || reset_%s) begin' % c, 'if (reset_%s) begin' % c)
        if f == 'rtl/addrController_top.v' and side == 'gate':
            ctl = t
            t = re.sub(r'\toutput \[22:0\] flpAddr,[^\n]*\n|\tassign flpAddr = [^\n]*\n', '', t)
            if 'flpAddr' in re.sub(r'//[^\n]*', '', t): sys.exit('FAIL mlc_moves: flpAddr is used elsewhere')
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
print('mlc_moves: %d modules, %d with another text under the macro: %s' % (len(mods), len(changed), ' '.join(changed)))
NAMES = sorted(mods) + ['TG68KdotC_Kernel']
# scsi is built with three sets of parameters (ncr5380.sv)
PARAM = {'scsi': ('-G ID=0 -G TOOLBOX_ENABLE=1 -G TB_ADDRW=12', '-G ID=1', '-G ID=3 -G CDROM=1 -G CDCHANGER_ENABLE=1 -G TB_ADDRW=11 -G RING_LOG=3'),
         'fetch_cache': ('-G LOG2_WORDS=9',)}
def prove(job):
    m, par = job
    box = ' '.join('--blackboxed-module ' + n for n in NAMES if n != m) + ' --blackboxed-module a5_tdp --blackboxed-module a5_spram_sz'
    evert = ' '.join('t:%s t:%s$*' % (n, n) for n in NAMES + ['a5_tdp'] if n != m)
    rd = lambda s: ('read_slang ' + DEFS + ' --std 1800-2017 --allow-use-before-declare --ignore-assertions --unroll-limit 200000 --error-limit 0 '
        '--top %s %s %s -Irtl %s %s; proc -norom; delete t:$print; memory -nomap; memory_map; async2sync; expose -evert %s; opt_clean; rename -top %s; design -stash %s; ' %
        (m, box, par, ' '.join('%s/%s/%s' % (O, s, f) for f in files) + (' de25/rtl/ram_a5.sv' if s == 'gate' else ''), O + '/boxes.sv', evert, s, s))
    sc = rd('gold') + rd('gate') + ('design -copy-from gold gold; design -copy-from gate gate; equiv_make gold gate eq; hierarchy -top eq; '
        'opt_clean; equiv_struct -icells; equiv_simple -undef; equiv_induct -undef; equiv_status -assert eq')
    try: r = subprocess.run(['yosys', '-m', 'slang', '-l', '%s/%s.run' % (O, m), '-p', sc], capture_output=True, text=True, timeout=1500)
    except subprocess.TimeoutExpired: return m, 1, 'ERROR: 1500 s were not enough'
    open('%s/%s%s.log' % (O, m, re.sub(r'\W+', '_', par)), 'w').write(r.stdout + r.stderr)
    return (m + ' ' + par).strip(), r.returncode, r.stdout + r.stderr
open(O + '/boxes.sv', 'w').write(mlc_boxes.boxes(True))
bad = 0
with concurrent.futures.ThreadPoolExecutor(8) as ex:
    for m, rc, log in ex.map(prove, [(m, p) for m in changed for p in PARAM.get(m, ('',))]):
        bad += rc != 0
        print('%s %s%s' % ('ok  ' if rc == 0 else 'FAIL', m, '' if rc == 0 else ': ' + ' | '.join(re.findall(r'.*(?:ERROR|Unproven).*', log)[-4:])))
if not ONLY or ONLY == 'flpAddr':               # in a floppy window flpAddr is memoryAddr, whatever the CPU does
    if os.environ.get('FAULT', '').startswith('flpAddr|'): ctl = ctl.replace(*os.environ['FAULT'].split('|')[1:])
    k = ctl.rindex('endmodule')
    open(O + '/ctl.v', 'w', encoding='latin1').write(ctl[:k] + '(* keep *) wire [22:0] differ = (dskReadAckInt || dskReadAckExt) ? flpAddr ^ memoryAddr : 23\'d0;\n' + ctl[k:])
    r = subprocess.run(['yosys', '-m', 'slang', '-p', 'read_slang ' + DEFS + ' --std 1800-2017 --allow-use-before-declare --top addrController_top %s/ctl.v rtl/addrDecoder.v -Irtl; '
        'proc; flatten; opt_clean; async2sync; sat -verify -tempinduct -prove differ 0' % O], capture_output=True, text=True)
    won = r.returncode == 0 and 'Induction step proven: SUCCESS!' in r.stdout
    bad += not won
    print('ok   flpAddr' if won else 'FAIL flpAddr: ' + ' | '.join(re.findall(r'.*(?:ERROR|model found|Induction).*', r.stdout + r.stderr)[:4]))
print('mlc_moves: ' + ('FAIL' if bad or not (changed or ONLY) else 'PASS'))
sys.exit(bool(bad or not (changed or ONLY)))

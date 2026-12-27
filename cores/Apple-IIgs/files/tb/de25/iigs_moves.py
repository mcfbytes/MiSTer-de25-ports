# SPDX-License-Identifier: GPL-3.0-or-later
"""iigs_moves.sh's work: iigs_moves.py OUT [MODULE]"""
import concurrent.futures, os, re, subprocess, sys
sys.path[:0] = ['tb/de25', 'de25/tools']
import qfiles
O, ONLY = sys.argv[1], sys.argv[2]
PURPOSE = {'mcode', 'sdram_cache', 'sdram_burst', 'uthernet2', 'emu'}
BOTH = {'woz_floppy_controller': ('-G IS_35_INCH=1', '-G IS_35_INCH=0')}
files = [x.value for x in qfiles.parse('Apple-IIgs_DE25.qsf') if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
files = [f for f in files if f.startswith('rtl/') or f == 'Apple-IIgs.sv']


def evaluate(text, de25, macros=('MISTER_DE25',)):
    out, stack = [], []
    for line in text.splitlines(keepends=True):
        m = re.match(r'\s*`(ifdef|ifndef|else|endif)\b[ \t]*(\w*)', line)
        ours = False
        if m:
            k, name = m.groups()
            if k in ('ifdef', 'ifndef'):
                ours = name in macros
                stack.append([de25 == (k == 'ifdef')] if ours else None)
            else:
                ours = stack[-1] is not None
                if ours and k == 'else': stack[-1][0] = not stack[-1][0]
                if k == 'endif': stack.pop()
        if not ours and all(s is None or s[0] for s in stack): out.append(line)
    return ''.join(out)


def one(t, a, b):
    if t.count(a) != 1: sys.exit('FAIL iigs_moves: %d times: %s' % (t.count(a), a))
    return t.replace(a, b)


EN = "\n.enable_a(1'b1), .enable_b(1'b1),"
text = {}
for side in ('gold', 'gate'):
    for f in files:
        t = evaluate(open(f, encoding='latin1', newline='').read().replace('\r', ''), side == 'gate')
        if side == 'gate' and os.environ.get('FAULT') and os.environ['FAULT'].split('~')[0] == f:
            t = one(t, *os.environ['FAULT'].split('~')[1:])
        if side == 'gold':       # what differs on purpose at bram's pins (iigs_bench.sh slowram): the VHDL's defaults, one clock
            if f == 'rtl/adb.v': t = one(t, ') adb_ram (', ') adb_ram (' + EN)
            if f == 'rtl/woz_floppy_controller.sv':
                for n in ('meta_ram', 'track_ram_side0', 'track_ram_side1'): t = one(t, ') %s (' % n, ') %s (' % n + EN)
            if f == 'rtl/iigs.sv': t = one(one(t, '.clock_b(clk_vid)', '.clock_b(CLK_14M)'), '.enable_b(ce_pix)', ".enable_b(1'b1)")
        if f == 'rtl/rom.v': t = one(one(t, 'rom8x16K.hex', 'rtl/roms/hdd.hex'), 'AW = 16', 'AW = 8')
        # a static function called from two processes has one set of arguments here: the same change on both sides
        t = re.sub(r'\bfunction (?!automatic)', 'function automatic ', t)
        # registers declared inside a block get a name yosys can pair: the blocks have the same order in both texts
        k = iter(range(10 ** 6))
        t = re.sub(r'(\balways\b[^\n;]*\bbegin)(?=[ \t]*(?://[^\n]*)?\n(?:\s*//[^\n]*\n)*\s*(?:reg|integer|logic)\b)', lambda m: '%s : named_%d' % (m[1], next(k)), t)
        p = '%s/%s/%s' % (O, side, f)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, 'w', encoding='latin1', newline='').write(t)
        text[side, f] = t


def commas(t):       # split at the commas outside every bracket
    out, d = [''], 0
    for c in t:
        d += (c in '([{') - (c in ')]}')
        if c == ',' and not d: out.append('')
        else: out[-1] += c
    return out


def strip(t): return re.sub(r'//[^\n]*|/\*.*?\*/', '', t, flags=re.S)


mods = {}
for f in files:
    for side in ('gold', 'gate'):
        for m in re.finditer(r'^\s*module\s+(\w+)(.*?)^\s*endmodule', strip(text[side, f]), re.S | re.M):
            mods.setdefault(m[1], {})[side] = re.sub(r'\s+', ' ', m[2])
# a RAM's or ROM's attribute is no logic: where nothing else differs, the text is the proof
def plain(t): return re.sub(r'\(\*\s*ram_init_file[^*]*\*\)\s*', '', t).replace('"M20K', '"M10K')


style = sorted(m for m, s in mods.items() if s.get('gold') != s.get('gate') and plain(s.get('gold', '')) == plain(s.get('gate', '')))
changed = sorted(m for m, s in mods.items() if s.get('gold') != s.get('gate') and m not in PURPOSE and m not in style)
if ONLY: changed, style = [m for m in changed if m == ONLY], [m for m in style if m == ONLY]
print('iigs_moves: %d modules, %d with another text under the macro: %s' % (len(mods), len(changed), ' '.join(changed)))
print('ok   the same text but for a RAM style or init attribute: ' + (' '.join(style) or 'none'))
NAMES = sorted(mods) + ['bram']


def prove(job):
    m, k, par = job
    box = ' '.join('--blackboxed-module ' + n for n in NAMES if n != m)
    evert = ' '.join('t:%s t:%s$*' % (n, n) for n in NAMES if n != m)
    rd = lambda s: ('read_slang --std 1800-2017 --allow-use-before-declare --ignore-assertions --unroll-limit 200000 --error-limit 0 '
        '--top %s %s %s -I. -Irtl %s de25/rtl/ram_a5.sv de25/rtl/bram_a5.sv sys/iir_filter.v; hierarchy -top %s; proc -norom; delete t:$print; memory -nomap; memory_map; async2sync; '
        'expose -evert %s; opt_clean; rename -top %s; design -stash %s; ' %
        (m, box + ' --blackboxed-module IIR_filter', par, ' '.join('%s/%s/%s' % (O, s, f) for f in files if f != 'Apple-IIgs.sv'), m, evert + ' t:IIR_filter t:IIR_filter$*', s, s))
    sc = rd('gold') + rd('gate') + ('design -copy-from gold gold; design -copy-from gate gate; equiv_make gold gate eq; hierarchy -top eq; '
        'opt_clean; equiv_struct; equiv_simple -undef; equiv_induct -undef; equiv_status -assert eq')
    try: r = subprocess.run(['yosys', '-m', 'slang', '-p', sc], capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=int(os.environ.get('LIMIT', '3000')))
    except subprocess.TimeoutExpired as x: return m + ' ' + par, 1, 'ERROR: no answer in time; reached: ' + ' '.join(re.findall(r'Executing (\S+)', (x.stdout or b'').decode())[-3:]), []
    log = r.stdout + r.stderr
    open('%s/%s%d.log' % (O, m, k), 'w').write(log)
    n = re.findall(r'Found (\d+) \$equiv cells', log)
    return m + ' ' + par, r.returncode or not n or n[-1] == '0', log, n


bad = 0
jobs = [(m, k, p) for m in changed for k, p in enumerate(BOTH.get(m, ('',)))]
with concurrent.futures.ThreadPoolExecutor(8) as ex:
    for m, rc, log, n in ex.map(prove, jobs):
        bad += bool(rc)
        print('%s %s: %s' % ('FAIL' if rc else 'ok  ', m, ' | '.join(x[-300:] for x in re.findall(r'.*(?:ERROR|error:|Unproven).*', log)[-4:]) if rc else '%s bits proven' % n[-1]), flush=True)
# emu: each declaration has the same words (kind, width, start value) in both texts, and each `wire x = y;` became `assign x = y;`
if ONLY in ('', 'emu'):
    def split(t):
        t = strip(t)
        d, a = {}, {}
        for m in re.finditer(r'(?:^|(?<=;))\s*(wire|reg|logic)\b\s*(signed\b)?\s*((?:\[[^\]]*\]\s*)*)([^;]*);', t, re.M):
            for p in commas(m[4]):
                x = re.match(r'\s*(\w+)\s*((?:\[[^\]]*\]\s*)*)(?:=(.*))?$', p, re.S)
                if not x: sys.exit('FAIL iigs_moves emu: cannot read ' + p)
                v = re.sub(r'\s+', '', x[3] or '')
                if x[1] in d: sys.exit('FAIL iigs_moves emu: %s declared twice' % x[1])
                d[x[1]] = (m[1], m[2], re.sub(r'\s', '', m[3]), re.sub(r'\s', '', x[2]), v if m[1] == 'reg' else '')
                if v and m[1] != 'reg': a[x[1]] = v
        for m in re.finditer(r'(?:^|(?<=;))\s*assign\s+(\w+)\s*=([^;]*);', t, re.M): a[m[1]] = re.sub(r'\s+', '', m[2])
        return d, a
    ON = ('IIGS_DE25_ADC',)                                                                                  # what Apple-IIgs_DE25.qsf sets
    OFF = [m for m in set(re.findall(r'`ifn?def\s+(\w+)', text['gold', 'Apple-IIgs.sv'] + text['gate', 'Apple-IIgs.sv'])) if m not in ON]     # no build sets one of these
    (d0, a0), (d1, a1) = [split(evaluate(evaluate(text[k, 'Apple-IIgs.sv'], True, ON), False, OFF)) for k in ('gold', 'gate')]
    WANT = set('''sd_rd sd_wr reset cold_reset uth_opt snac_mode locked'''.split())           # changed on purpose (NOTES.md)
    NEW = set('''sdram_ready sdram_ready_s sdram_wait pll_locked pll_unlocked clk_sdram_pin mt32_user_out mt32_midi_rx
        mt32_available hps_uart_mode hps_uart_speed'''.split())      # on this board only, or driven here
    n, used = 0, set()
    for what, x, y in (('declaration', d0, d1), ('assignment', a0, a1)):
        for k in sorted(set(x) | set(y)):
            n += 1
            if x.get(k) != y.get(k): used.add(k)
            if x.get(k) != y.get(k) and k not in WANT | NEW:
                bad += 1; print('FAIL emu: %s of %s differ: %s, with MISTER_DE25 %s' % (what, k, x.get(k), y.get(k)))
    for k in sorted((WANT | NEW) - used): bad += 1; print('FAIL emu: %s is allowed to differ and does not' % k)
    for k in sorted(used): print('     emu %s: %s | %s' % (k, a0.get(k, d0.get(k)), a1.get(k, d1.get(k))))
    lost = set(d0) - set(d1)
    if lost or n < 500: bad += 1; print('FAIL emu: lost %s, %d names' % (lost, n))
    else: print('ok   emu: %d declarations and assignments compared' % n)
elif not changed and not style: bad = 1
print('iigs_moves: ' + ('FAIL' if bad else 'PASS'))
sys.exit(bool(bad))

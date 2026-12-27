#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The TurboGrafx-16 core's DE10 text: tb/de25/de10_same.sh (the framework's) narrowed to the core's own files. Every Verilog
# file this branch changed outside de25/, sys/ and tb/ (TurboGrafx16.sv, rtl/) is compared with the base by tb/offstate.sh's
# method (iverilog -E, its tokenizer; comments and whitespace aside), preprocessed with MISTER_DE25 undefined, under
# every macro set built from the names either revision tests: none, each alone, all, and all but each. sys/ is the
# framework's (tb/offstate.sh and its own de10_same.sh show its DE10 text); this tree's sys/ is copied beside the
# base so an `include "sys/..." reads the same text on both sides. The allowlist is tb/de25/tgfx_de10_same.allow
# (Rule B, as the framework's): it has no entry, so every set must give the base's stream. The control: a file with
# MISTER_DE25 code preprocesses to a different stream with MISTER_DE25 than without, unless its edits are comments.
# Then: no other DE10 source or project file outside sys/ changed at all (VHDL has no preprocessor), and each VHDL copy
# in de25/rtl/ equals its DE10 file but for its header, the lines named below and psg.vhd's record split.
# usage: tb/de25/tgfx_de10_same.sh [BASE]   (default 604c8c7, the upstream commit this port starts from)
# env:   DE25_TB_OUT (default tb/out/de25); DE25_TB_IMAGE as tb/de25/top.sh, when the host has no iverilog
set -eu
cd "$(dirname "$0")/../.."
BASE=${1:-604c8c7}
O=${DE25_TB_OUT:-tb/out/de25}
mkdir -p "$O"
B="$O/base-$BASE"
if [ -z "${DE25_TB_INNER:-}" ]; then
	files=$(git diff --name-only "$BASE" -- '*.v' '*.sv' '*.vh' ':!de25' ':!sys' ':!tb')
	rm -rf "$B" && mkdir -p "$B"
	# the changed files at the base, beside this tree's sys/ (the framework's): only the core's own edits are compared
	# shellcheck disable=SC2086
	git archive "$BASE" $files | tar -x -C "$B"
	cp -R sys "$B/sys"
	echo "$files" > "$B/.files"
	if ! command -v iverilog >/dev/null; then
		[ -n "${DE25_TB_IMAGE:-}" ] || { echo "tb/de25/tgfx_de10_same.sh: needs iverilog, or DE25_TB_IMAGE" >&2; exit 2; }
		exec docker run --rm -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w \
			"$DE25_TB_IMAGE" sh tb/de25/tgfx_de10_same.sh "$BASE"
	fi
fi
if [ -z "${DE25_TB_INNER:-}" ] || git rev-parse -q --verify "$BASE" >/dev/null 2>&1; then
	other=$(git diff --name-only --diff-filter=MDRT "$BASE" -- ':!*.v' ':!*.sv' ':!*.vh' ':!sys' ':!.gitignore' ':!ReadMe.md')
	[ -z "$other" ] && echo "ok   no other DE10 file changed" || { echo "FAIL changed DE10 files: $other"; exit 1; }
	# each VHDL copy against the base's file: the changed lines must be exactly the ones named here. psg.vhd's record split
	# is undone first: the three types' fields, joined, must be the base's, and each field must have one owner.
	for f in HUC6280/psg.vhd huc6270.vhd pce_top.vhd; do git show "$BASE:rtl/$f" > "$O/copy.${f##*/}"; done
	python3 -I - "$O" <<'EOF'
import re, sys
O = sys.argv[1]
Z = "(others=>'0')"
WANT = {
 'psg.vhd': [('DATA := CH(1).WF_DATA(conv_integer(CH(1).WF_ADDR)) xor "1000";',
              'DATA := CH(1).WF_DATA(conv_integer(CH(1).WF_ADDR)) xor "01000";')],
 'huc6270.vhd': [('SPR_CACHE <= (others=>(%s,%s,%s,\'0\',"00",\'0\',\'0\',"00",\'0\',\'0\',\'0\',\'0\',\'0\'));' % (Z, Z, Z),
                  'SPR_CACHE <= (others=>(%s,%s,%s,\'0\',"0000",\'0\',\'0\',"00",\'0\',\'0\',\'0\',\'0\',\'0\'));' % (Z, Z, Z))],
 'pce_top.vhd': [('signal GENIE : boolean;', 'signal GENIE : std_logic;'),
                 ('genie_ovr : out boolean;', 'genie_ovr : out std_logic;'),
                 ('GENIE_DI <= GENIE_DO when GENIE else CPU_DI;', "GENIE_DI <= GENIE_DO when GENIE = '1' else CPU_DI;")]}
def norm(t): return [' '.join(l.split()) for l in t.split('\n')]
def field(l): return re.match(r'(\w+) : std_logic|(\w+) : wavedata_t', l)
def die(f, *m): print('FAIL de25/rtl/%s:' % f, *m); sys.exit(1)
def split(f, new, old):
    a, z = new.index('-- written by the CPU interface process'), new.index('signal CHC : chanarrayc_t;')
    oa, oz = old.index('type chan_t is'), old.index('signal CH : chanarray_t;')
    own, k = {}, None
    for l in new[a:z + 1]:
        m = re.match(r'type chan([abc])_t is$', l)
        if m: k = m.group(1).upper()
        elif field(l):
            n = l.split(' :')[0]
            if n in own: die(f, n, 'is in two records')
            own[n] = (k, l)
        elif not re.match(r'(-- written by .*|record|end record;|type chanarray([abc])_t is array\(0 to 5\) of chan\2_t;|'
                          r'signal CH([ABC]) : chanarray[abc]_t;)$', l): die(f, 'unexpected line', l)
    if sorted(l for _, l in own.values()) != sorted(l for l in old[oa:oz] if field(l)): die(f, 'the record fields differ')
    if [l for l in old[oa:oz + 1] if l and not field(l) and not l.startswith('--')] != ['type chan_t is', 'record', 'end record;',
        'type chanarray_t is array(0 to 5) of chan_t;', 'signal CH : chanarray_t;']: die(f, "the base's record block changed")
    rest = new[:a] + ['@'] + new[z + 1:]
    for l in rest:           # CHx(<index>).FIELD: x must be FIELD's owner
        for m in re.finditer(r'\bCH([ABC])\(', l):
            d, j = 1, m.end()
            while d: d += {'(': 1, ')': -1}.get(l[j], 0); j += 1
            n = re.match(r'\.(\w+)', l[j:])
            if not n or own[n.group(1)][0] != m.group(1): die(f, 'wrong record in', l)
    if any(re.search(r'\bCH\(', l) for l in rest): die(f, 'CH() is left')
    return [re.sub(r'\bCH[ABC]\(', 'CH(', l) for l in rest], old[:oa] + ['@'] + old[oz + 1:]
for f, want in WANT.items():
    new, old = norm(open('de25/rtl/' + f).read()), norm(open(O + '/copy.' + f).read())
    if not (new[0].startswith('-- The DE25-Nano copy of') and new[1].startswith('--')): die(f, 'no two-line header')
    new = new[2:]
    if f == 'psg.vhd': new, old = split(f, new, old)
    if len(new) != len(old): die(f, '%d lines, not %d' % (len(new), len(old)))
    d = [(a, b) for a, b in zip(old, new) if a != b]
    if d != want: die(f, 'differs as', d)
    print('ok   de25/rtl/%s: the base\'s but for %d line%s%s' % (f, len(d), 's' * (len(d) > 1),
          ' and the split of the CH record' if f == 'psg.vhd' else ''))
EOF
fi
mkdir -p "$O"; printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
exec python3 -I - "$B" "$O" <<'EOF'
import os, re, subprocess, sys
B, O = sys.argv[1], sys.argv[2]
files = open(os.path.join(B, '.files')).read().split()
TOK = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S', re.S)
def tokens(text):
    return [t for t in TOK.findall(text) if not t.startswith('//') and not t.startswith('/*')]
# the tree as `include sees it, less the generated, git-ignored build_id.v a Quartus build leaves (O's is read)
def tree_noid():
    d = os.path.abspath(os.path.join(O, 'tree_noid'))
    os.makedirs(d, exist_ok=True)
    top = os.path.relpath(d).split(os.sep)[0]   # O's own top directory: no link loop
    for e in os.listdir('.'):
        if e not in ('build_id.v', top) and not os.path.lexists(os.path.join(d, e)):
            os.symlink(os.path.abspath(e), os.path.join(d, e))
    return d
TREE = None
def pp(path, defs, cwd):
    global TREE
    if cwd == '.':
        TREE = TREE or tree_noid(); cwd = TREE
    out = os.path.abspath(os.path.join(O, 'de10_same.pp'))
    r = subprocess.run(['iverilog', '-E', '-I', os.path.abspath(O), '-o', out] + ['-D' + d for d in defs] + [path],
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, cwd=cwd)
    return (tokens(open(out, errors='replace').read()), '') if r.returncode == 0 else (None, r.stdout.strip())
checks = fails = deltas = 0
def fail(msg):
    global fails; fails += 1; print('FAIL ' + msg)
# the allowlist: file|macros|id|commit|signoff|reason, one per line; '#' lines and blank lines are skipped
ALLOW = 'tb/de25/tgfx_de10_same.allow'
entries = []
for ln, line in enumerate(open(ALLOW).read().split('\n') if os.path.exists(ALLOW) else [], 1):
    if not line.strip() or line.lstrip().startswith('#'):
        continue
    p = [x.strip() for x in line.split('|', 5)]
    checks += 1
    if len(p) != 6 or not all(p[k] for k in (0, 1, 2, 3, 5)) or \
       not all(re.match(r'\w+$', m) for m in p[1].split()):
        fail('%s:%d: malformed entry (file|macros|id|commit|signoff|reason): %s' % (ALLOW, ln, line)); continue
    if not p[4]:
        fail('%s:%d: entry %s has no signoff' % (ALLOW, ln, p[2])); continue
    if p[3] == '-':
        print('NOTE %s: commit not recorded (%s)' % (p[2], p[0]))
    entries.append({'file': p[0], 'macros': set(p[1].split()), 'id': p[2], 'line': ln, 'used': 0})
if not os.path.exists(ALLOW):
    fail('%s: no allowlist' % ALLOW)
if not files:
    print('de10_same: no shared Verilog file differs from the base'); files = []
for f in files:
    cur, base = open(f).read(), open(os.path.join(B, f)).read()
    names, local = set(), set()
    for text in (cur, base):
        names |= set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', text))
        local |= set(re.findall(r'`define\s+(LW_\w*)', text))   # a framework file's own macros begin with LW_
    names.discard('MISTER_DE25')
    names = sorted(names - local)
    mine_e = [e for e in entries if e['file'] == f]
    for e in mine_e:
        for m in sorted(e['macros'] - set(names)):
            checks += 1; fail('%s:%d: entry %s lists %s, which %s does not test' % (ALLOW, e['line'], e['id'], m, f))
    sets = [('no macro', [])] + [(n, [n]) for n in names] + [('all', names)] + \
           [('all but ' + n, [m for m in names if m != n]) for n in names]
    bad = nd = 0
    for label, defs in sets:
        mine, e1 = pp(os.path.abspath(f), defs, '.')
        theirs, e2 = pp(os.path.abspath(os.path.join(B, f)), defs, B)
        checks += 1
        if mine is None or theirs is None:
            bad += 1; fail('%s [%s]: preprocessor error %s%s' % (f, label, e1, e2)); continue
        if mine != theirs:
            # Rule B: a set is admitted by an entry naming a macro it defines; "no macro" (Rule A's floor) never is
            hit = [e for e in mine_e if e['macros'] & set(defs)]
            if hit:
                for e in hit:
                    e['used'] += 1
                deltas += 1; nd += 1
                print('delta %s [%s]: allowlisted (%s)' % (f, label, ', '.join(sorted({e['id'] for e in hit}))))
                continue
            n = next((i for i in range(min(len(mine), len(theirs))) if mine[i] != theirs[i]), min(len(mine), len(theirs)))
            bad += 1
            fail('%s [%s]: token %d differs: ... %s ... base: ... %s ...' %
                 (f, label, n, ' '.join(mine[max(0, n - 6):n + 6]), ' '.join(theirs[max(0, n - 6):n + 6])))
    print('%s %s: the base\'s token stream under %d of %d macro sets (%s), %d allowlisted' %
          ('ok  ' if not bad else 'FAIL', f, len(sets) - bad - nd, len(sets), ' '.join(names), nd))
    # the control: the file against itself, with MISTER_DE25 and without (a Rule B delta cannot make it pass)
    comments = not bad and tokens(cur) == tokens(base) and cur != base
    if 'MISTER_DE25' not in tokens(cur):   # a comment naming it is not DE25 text
        print('ok   %s: %s' % (f, 'comments only' if comments else 'no MISTER_DE25 text (a Rule B delta only)'))
        continue
    a, e1 = pp(os.path.abspath(f), names + ['MISTER_DE25'], '.')
    b, e2 = pp(os.path.abspath(f), names, '.')
    checks += 1
    if a is None or b is None:
        fail('%s: preprocessor error in the MISTER_DE25 control %s%s' % (f, e1, e2))
    elif a != b:
        print('ok   %s: differs with MISTER_DE25' % f)
    elif comments:
        print('ok   %s: comments only, the base\'s token stream under %d macro sets and with MISTER_DE25' %
              (f, len(sets)))
    else:
        fail('%s: identical with MISTER_DE25 (the DE25 edits are not live)' % f)
for e in entries:
    checks += 1
    if e['file'] not in files:
        fail('%s:%d: stale entry %s: %s is not in the diff' % (ALLOW, e['line'], e['id'], e['file']))
    elif not e['used']:
        fail('%s:%d: stale entry %s: no differing set of %s lists its macros (%s)' %
             (ALLOW, e['line'], e['id'], e['file'], ' '.join(sorted(e['macros']))))
print('%s: de10_same %d checks, %d allowlisted deltas, %d failures (base %s)' %
      ('PASSED' if not fails else 'FAILED', checks, deltas, fails, os.path.basename(B)[5:]))
sys.exit(1 if fails else 0)
EOF

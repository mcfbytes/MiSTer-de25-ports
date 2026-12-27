#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The X68000 core's DE10 text: every Verilog file this branch changed outside de25/, sys/ and tb/ is compared with
# the base, its conditional directives applied with MISTER_DE25 undefined, under every macro set built from the names
# either revision tests: none, each alone, all, and all but each. The token streams (comments and white space aside)
# must be equal; other macros are compared as text, which is stricter than after their expansion. sys/ is the
# framework's (tb/offstate.sh, tb/de25/de10_same.sh). The control: with MISTER_DE25 a changed file must differ.
# It also holds the DE10 Verilog and RAM files that de25/rtl/ replaces to the text the replacements were written from.
# No simulator is needed: python3 and git only.
# usage: tb/de25/x68k_de10_same.sh [BASE]   (default 4ed1454, upstream, the commit the branch was cut from)
set -eu
cd "$(dirname "$0")/../.."
exec python3 -I - "${1:-4ed1454}" <<'PYEOF'
import re, subprocess, sys
BASE = sys.argv[1]
def git(*a):
    return subprocess.run(['git'] + list(a), check=True, stdout=subprocess.PIPE).stdout.decode(errors='replace')
checks = fails = 0
def check(ok, msg):
    global checks, fails
    checks += 1
    if not ok:
        fails += 1; print('FAIL ' + msg)
    return ok
STR = r'"(?:\\.|[^"\\\n])*"'
COMMENT = re.compile(STR + r'|//[^\n]*|/\*.*?\*/', re.S)
TOK = re.compile(STR + r'|`?[A-Za-z_$][\w$]*|\d[\w\'.]*|\'[sS]?[bodhBODH]\w*|\S')
def tokens(text, defs):
    text = COMMENT.sub(lambda m: m.group(0) if m.group(0)[0] == '"' else ' ', text)
    toks, out, stack, live, i, defs = TOK.findall(text), [], [], True, 0, set(defs)
    while i < len(toks):
        t = toks[i]
        if t in ('`ifdef', '`ifndef', '`elsif'):
            i += 1
            yes = (toks[i] in defs) != (t == '`ifndef')
            if t == '`elsif':
                parent, taken = stack.pop(); yes = yes and not taken
            else:
                parent, taken = live, False
            stack.append((parent, taken or yes)); live = parent and yes
        elif t == '`else':
            parent, taken = stack.pop(); stack.append((parent, True)); live = parent and not taken
        elif t == '`endif':
            live = stack.pop()[0]
        elif live:
            out.append(t)
            # a macro the file itself sets (fx68k.sv) counts from there on
            if t == '`define': defs.add(toks[i + 1])
            elif t == '`undef': defs.discard(toks[i + 1])
        i += 1
    if stack: raise ValueError('`ifdef without `endif')
    return out
# upstream's VHDL and other sources must not change at all: VHDL has no preprocessor
other = [f for f in git('diff', '--name-only', BASE, '--', ':!de25', ':!sys', ':!tb', ':!docs').split()
         if not re.search(r'\.(v|sv|vh|svh)$', f) and f not in ('.gitignore', 'readme.md', 'COPYING.GPL3', 'X68000_DE25.qsf', 'X68000_DE25.qpf', 'X68000_DE25.sdc')]
check(not other, 'changed outside the DE25 files: %s' % ' '.join(other))
files = git('diff', '--name-only', BASE, '--', '*.v', '*.sv', '*.vh', '*.svh', ':!de25', ':!sys', ':!tb').split()
check(files, 'no core file differs from %s' % BASE)
for f in files:
    cur, base = open(f, errors='replace').read(), git('show', '%s:%s' % (BASE, f))
    names = set(re.findall(r'`(?:ifdef|ifndef|elsif)\s+(\w+)', cur + base)) - {'MISTER_DE25'}
    for t in (cur, base):
        check(not re.search(r'`(define|undef)\s+MISTER_DE25\b', t), '%s sets MISTER_DE25' % f)
    names = sorted(names)
    sets = [[]] + [[n] for n in names] + [names] + [[m for m in names if m != n] for n in names]
    good = 0
    for s in sets:
        a, b = tokens(cur, set(s)), tokens(base, set(s))
        n = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
        good += check(a == b, '%s [%s]: token %d differs: %s | base: %s' % (f, ' '.join(s) or 'no macro', n, ' '.join(a[max(0, n-6):n+6]), ' '.join(b[max(0, n-6):n+6])))
    live = check(tokens(cur, set(names) | {'MISTER_DE25'}) != tokens(cur, set(names)), '%s: the same with MISTER_DE25 (its edits are not live)' % f)
    print('%s %s: the base\'s tokens under %d of %d macro sets%s' % ('ok  ' if good == len(sets) and live else 'FAIL', f, good, len(sets), ', differs with MISTER_DE25' if live else ''))
for f, by, blob in (('rtl/memory/tvram_ddr.sv', 'de25/rtl/tvram_ddr_a5.sv', '3063040834596c9096fdc9792fb172fe5b059bb2'),
                    ('rtl/VIDEO/x68k_video_clock.sv', 'de25/rtl/x68k_video_clock_a5.sv', '6e34a9232a1ffa8d0b897228edf558081e121648'),
                    ('rtl/cycV/CACHEMEMN.vhd', 'de25/rtl/x68k_ram_a5.vhd', '42e90dee6c164e4766aa85a550c40fb68c76eb51'),
                    ('rtl/cycV/CACHEMEMWN.vhd', 'de25/rtl/x68k_ram_a5.vhd', '9560a033e929a5ae5f9bb599d882e67ad7cbe734'),
                    ('rtl/GPALETTE/gpram.vhd', 'de25/rtl/x68k_ram_a5.vhd', '1ac408e298e3bdc1a85fad61ac545f8e44489e4c'),
                    ('rtl/LIB/dpssram.vhd', 'de25/rtl/x68k_ram_a5.vhd', '3afce694095c290cf24627c373a214ce7b23fe41'),
                    ('rtl/MFP/KBIF/ktble0_m.vhd', 'de25/rtl/x68k_ram_a5.vhd', 'a23d4eed7623f5226d772a0f95bc1159608b5828'),
                    ('rtl/MFP/KBIF/ktbln_m.vhd', 'de25/rtl/x68k_ram_a5.vhd', '2e37c678d6222ecbbeb259f0e5dd8f082c5fb4a5'),
                    ('rtl/SPRITE/sprreg.vhd', 'de25/rtl/x68k_ram_a5.vhd', '5ebc6cf709fb49612c5dbc3404ce8b003eae321a'),
                    ('rtl/SPRITE/slinebuf.vhd', 'de25/rtl/x68k_ram_a5.vhd', '1556a4402ebe1250544f3780933755db556e7348'),
                    ('rtl/SPRITE/pcgram.vhd', 'de25/rtl/x68k_ram_a5.vhd', 'e6340ef9b0aa8966a6f50920d7e6f1de4cfe56ab'),
                    ('rtl/SPRITE/bgvram.vhd', 'de25/rtl/x68k_ram_a5.vhd', 'c890987c960a803b468d70755756138fb06a4227'),
                    ('rtl/VIDEO/txtpraml.vhd', 'de25/rtl/x68k_ram_a5.vhd', 'ea4dc607f68402c9614dee3f6ff068a258da014b'),
                    ('rtl/VIDEO/txtpramh.vhd', 'de25/rtl/x68k_ram_a5.vhd', 'a618cafe9f4f8bdf3269af4c50b0ba568ddfceb7'),
                    ('rtl/memory/gvram_bram.vhd', 'de25/rtl/x68k_ram_a5.vhd', 'd30296c29b25d4ec86d5fdd9855a1b420d1dd3b2'),
                    ('rtl/diskemu/sramram.vhd', 'de25/rtl/x68k_ram_a5.vhd', 'f7d2c80fdfe0a51c27a2a5e71f406344a3680101'),
                    ('rtl/diskemu/sxsidrv_rom.vhd', 'de25/rtl/x68k_ram_a5.vhd', '3861ef5ff6eb3117d84c653486a6184de3c96f3d'),
                    ('rtl/diskemu/sectram.vhd', 'de25/rtl/x68k_ram_a5.vhd', 'f58128fb0d2129b10f133b8cd384fef876333c60'),
                    ('rtl/diskemu/fecbuf.vhd', 'de25/rtl/x68k_ram_a5.vhd', 'ede72a61473b56b8ce93482229e5d21d495979b4'),
                    ('rtl/pll/pll_0002.v', 'de25/core_mhz', 'f8ba26bc27ce35d7567b803692f562728c3458c2'),
                    ('X68000.sdc', 'X68000_DE25.sdc', '069b7a6b9e7d4bf1dd73338685b4d4568d54f389'),
                    ('rtl/FX68K/fx68k.sdc', 'X68000_DE25.sdc', '2c1134e0b18965be8893e92342d458e499c94998')):
    if check(git('hash-object', f).strip() == blob, '%s changed since %s was written from it: compare the two, then update the hash here' % (f, by)):
        print('ok   %s: the text %s was written from' % (f, by))
print('%s: x68k_de10_same, %d checks, %d failures (base %s)' % ('FAILED' if fails else 'PASSED', checks, fails, BASE))
sys.exit(1 if fails else 0)
PYEOF

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Reads the three logs of tb/de25/tsconf_top.sh. usage: tsconf_top_check.py OUT
# A width that does not fit is let through by rule in two cases: a test for "not 0", and a line that is upstream's own (it is also
# in the text without MISTER_DE25, and tsconf_decl.py shows that every name on it has upstream's width). All else needs an entry.
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tsconf_decl
O = sys.argv[1]; fail = []
allow = {tuple(l.rstrip('\n').split('|')): 0 for l in open('tb/de25/tsconf_top.allow') if l.strip() and l[0] != '#'}


def ok(f, k, text):
    for a in allow:
        if a[0] == f and a[1] == k and a[2] in text: allow[a] += 1; return True


def rel(f): return re.sub(r'^.*/f/(?=TSConf\.sv$|rtl/|de25/)', '', f)


def lines(f):
    if f not in CACHE:
        t = open(f, errors='replace', newline='').read()
        up = {re.sub(r'\s+', '', x) for _, x in tsconf_decl.text(t, False)} if not f.startswith('de25/') else set()
        CACHE[f] = up, t.replace('\r', '').split('\n')
    return CACHE[f]


CACHE = {}
L = open(O + '/lint.log', errors='replace').read().split('\n'); seen = tests = up = opens = 0
DIR = {}      # the directions of each port name in the listed files: an output may be left open
for f in open(O + '/files').read().split():
    for m in re.finditer(r'\b(input|output|inout)\b([^;)]*?)(?=[;)]|\b(?:input|output|inout)\b)', re.sub(r'//.*', '', open(f, errors='replace').read())):
        for n in re.findall(r'(\w+)\s*(?:=[^,]*)?(?=,|\s*$)', re.sub(r'\[[^\]]*\]', '', m[2])): DIR.setdefault(n, set()).add(m[1])
ANY = ('IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'PINNOTFOUND', 'BLKANDNBLK', 'MODDUP')
WID = ('WIDTHTRUNC', 'WIDTHEXPAND', 'WIDTHXZEXPAND', 'WIDTHCONCAT', 'SELRANGE', 'CASEINCOMPLETE')
CORE = ('UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'PINMISSING', 'PINCONNECTEMPTY') + WID
for i, l in enumerate(L):
    m = re.match(r'%(Error|Warning)(?:-(\w+))?: (?:(\S+?):(\d+):\d+: )?(.*)', l)
    if not m or 'Exiting due to' in l: continue
    seen += 1; kind, tag, f, ln, text = m.groups(); f = rel(f or '')
    mine = f == 'TSConf.sv' or f.startswith(('rtl/', 'de25/rtl/'))
    if kind == 'Warning' and not (tag in ANY or mine and tag in CORE): continue
    if tag in ('PINMISSING', 'PINCONNECTEMPTY') and any(re.match(r'\s*\d+ \|\s*output\b', x) for x in L[i + 1:i + 8]): continue   # an open output
    if tag == 'PINCONNECTEMPTY':
        p = re.search(r"'(\w+)'$", text)[1]
        if DIR.get(p) == {'output'}: opens += 1; continue
    if tag in WID:
        if tag == 'WIDTHTRUNC' and re.search(r'^Logical operator|on the Conditional Test', text): tests += 1; continue
        src = lines(f)
        if re.sub(r'\s+', '', re.sub(r'//.*', '', src[1][int(ln) - 1])) in src[0]: up += 1; continue
    if not ok(f, tag, text): fail.append('verilator %s %s:%s: %s' % (tag or kind, f, ln, text[:220]))
if not seen: fail.append('verilator said nothing')
s = open(O + '/slang.log', errors='replace').read()
if not re.search(r'^Build (succeeded|failed)', s, re.M): fail.append('slang did not run: ' + s[-300:])
# framework text, the same as in the NES and SNES that build and run: module localparams in port lists, and late names
FW = {'sys/hps_io.sv': 'VD AW DW fp_dout byte_cnt gamma_en vid_int vid_hcnt vid_vcnt vid_htime vid_vtime vid_pix vid_vtime_hdmi vid_ccnt vid_pixrep vid_de_h vid_de_v vid_fclks',
      'sys/video_mixer.sv': 'DWIDTH', 'sys/gamma_corr.sv': 'gamma gamma_index', 'sys/scandoubler.v': 'DWIDTH hbo', 'sys/hq2x.sv': 'DWIDTH AWIDTH nextpatt'}
for l in s.split('\n'):
    if ': ERROR: ' not in l: continue
    m = re.match(r"(\S+?):\d+: ERROR: identifier '(\w+)' used before its declaration", l)
    if m and (m[2] in FW.get(m[1], '').split() or ok(rel(m[1]), 'slang', m[2])): continue
    fail.append('slang ' + l[:240])
y = open(O + '/yosys.log', errors='replace').read()
if len(re.findall(r'^Found and reported \d+ problems', y, re.M)) != 2: fail.append('yosys did not reach its two checks: ' + y[-300:])
got = {}
for l in y.split('\n'):
    if not (': ERROR: ' in l or l.startswith('ERROR') or re.search(r'conflicting (drivers|with a constant)|onflicting with a constant|has no driver|logic loop|\$dlatch|Latch inferred', l)): continue
    if re.search(r'conflicting drivers for (emu\.)?\S*a5_tdp\$?\S*\.\\?i \[', l): continue    # a5_tdp's loop variable, no hardware
    k = re.sub(r'\[\d+\]', '[]', l)[:240]; got[k] = got.get(k, 0) + 1
for k, n in got.items():
    if not ok('yosys', 'net', k): fail.append('yosys %s (%d bits)' % (k, n))
fail += ['tsconf_top.allow: nothing matches ' + '|'.join(a) for a in allow if not allow[a]]
for x in fail[:80]: print('FAIL ' + x)
print('tsconf_top: %d verilator messages, %d tests for not 0, %d widths on upstream\'s own lines, %d open outputs, %d allowed by name, %d failures' % (seen, tests, up, opens, sum(allow.values()), len(fail)))
sys.exit(bool(fail))

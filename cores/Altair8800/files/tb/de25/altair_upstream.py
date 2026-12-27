#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes upstream's machine and front panel (commit BASE) into OUT/upstream.sv with every module name prefixed up_, so
# that a bench can hold them beside this branch's text; and OUT/<name>.hex, the pictures' .mif files for $readmemh.
# Changed on the way, for a simulator's sake only: the include of unused enums is dropped; nets that upstream assigns in
# always blocks are `logic`; d_flip_flop's `=` is `<=`, because chained stages would race (the hardware is a shift register).
# usage: python3 -I tb/de25/altair_upstream.py OUT [BASE]   (BASE: a commit, or a directory that holds upstream's files)
import os, re, subprocess, sys
OUT = sys.argv[1]
BASE = sys.argv[2] if len(sys.argv) > 2 else 'a142e9f'
FILES = ['rtl/core/' + f for f in ('debounce_pb.v', 'deposit.v', 'deposit_next.v', 'examine.v', 'examine_next.v',
         'frequency_divider.v', 'jmp_boot.v', 'mc6850.v', 'ram_memory.v', 'reset.v', 'sense_switch.v', 'simpleuart.v',
         'vm80a.v', 'altair.sv')] + \
        ['rtl/roms/altair/turnmon_mem.v', 'rtl/roms/altair/samples_mem_bin_io.sv'] + \
        ['rtl/display/' + f for f in ('cursor.v', 'd_flip_flop.v', 'delay.v', 'front_panel.sv')]
NETS = {'front_panel.sv': ['background_address', 'sprites_address', 'useSpriteColor', 'cursorSelected', 'current_sprite_x',
                           'current_sprite_y', 'sprite_index', 'sw_sprite_index', 'current_x', 'current_y']}


def show(path):
    if os.path.isdir(BASE):                                      # a directory with upstream's text, for a tree without its history
        return open(os.path.join(BASE, path), encoding='utf-8').read()
    return subprocess.run(['git', 'show', f'{BASE}:{path}'], check=True, stdout=subprocess.PIPE).stdout.decode()


text = {f: show(f) for f in FILES}
mods = sorted({m for t in text.values() for m in re.findall(r'^\s*module\s+(\w+)', t, re.M)} | {'sram_image'})
out = []
for f in FILES:
    t = re.sub(r'^\s*`include.*$', '', text[f], flags=re.M)
    # a definition, or an instance: NAME #( / NAME instance ( / NAME at a line's end with the instance on the next
    for m in mods:
        t = re.sub(r'(^\s*module\s+)%s\b' % m, r'\1up_' + m, t, flags=re.M)
        t = re.sub(r'(^\s*)%s(?=\s*#\s*\(|\s+\w+\s*\()' % m, r'\1up_' + m, t, flags=re.M)
    for n in NETS.get(f.split('/')[-1], []):
        t, k = re.subn(r'^(\s*)wire(\s*(?:\[[^\]]*\]\s*)?%s\b\s*(?:\[[^\]]*\])?)\s*(?:=\s*0)?\s*;' % n, r'\1logic\2;', t, flags=re.M)
        assert k == 1, (f, n, k)
    if f.endswith('front_panel.sv'):
        for old in ('output [1:0] switches_status', 'output vga_hs', 'output vga_vs'):
            assert t.count(old) == 1, old
            t = t.replace(old, old.replace('output', 'output logic'))
        t = t.replace('localparam BACKGROUND_WIDTH = 1280;',
                                      'localparam BACKGROUND_WIDTH = 1280;\n\treg [10:0] cnt_h, cnt_v; wire [10:0] h_cntr, v_cntr;', 1)
        for old in ('\treg [10:0] cnt_h;\n\treg [10:0] cnt_v;\n', '\treg [10:0] h_cntr;\n\treg [10:0] v_cntr;\n'):
            assert t.count(old) == 1, old
            t = t.replace(old, '')
        t = t.replace('\treg request;', '\twire request;')
    if f.endswith('d_flip_flop.v'):
        t = t.replace('q = 0;', 'q <= 0;').replace('q = d;', 'q <= d;')
    if f.endswith('altair.sv'):                                  # cpu_ce below the enables it reads
        line = re.search(r'^  wire cpu_ce = onestep.*\n', t, re.M).group(0)
        t = t.replace(line, '')
        anchor = '  assign reset_en = reset_latch && pauseModeSW;\n'
        assert t.count(anchor) == 1
        t = t.replace(anchor, anchor + line)
    out.append(f'// {f} at {BASE}\n{t}\n')
open(OUT + '/upstream.sv', 'w').write('\n'.join(out))

for name, path in (('background', 'graphics/background.mif'), ('background_2px', 'de25/rtl/background_2px.mif'),
                   ('background_palette', 'graphics/background_palette.mif'), ('sprites', 'graphics/sprites.mif'),
                   ('sprites_palette', 'graphics/sprites_palette.mif')):
    s = open(path).read()
    depth = int(re.search(r'DEPTH\s*=\s*(\d+)', s)[1])
    words = [None] * depth
    for a, b, v in re.findall(r'^\s*\[?([0-9a-fA-F]+)(?:\.\.([0-9a-fA-F]+)\])?\s*:\s*([0-9a-fA-F]+)\s*;', s.split('BEGIN')[1], re.M):
        lo = int(a, 16)
        for i in range(lo, (int(b, 16) if b else lo) + 1):
            words[i] = v
    assert None not in words, name
    open(f'{OUT}/{name}.hex', 'w').write('\n'.join(words) + '\n')
print(f'altair_upstream: {len(FILES)} files at {BASE}, {len(mods)} modules, 5 pictures')

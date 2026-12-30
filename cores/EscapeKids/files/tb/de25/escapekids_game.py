#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The game with this board's texts in lockstep with the DE10's (escapekids_game_tb.sv): real CPUs, video, sound chips, SDRAM
controller and strict chip, on made-up bytes. The DE10's RAM text leaves open what a port reads in the clock in which it writes.

usage: escapekids_game.py <scratch folder> [new|old|faults]... [--us N]     default: new faults
  new     the DE10's RAMs give the new word there, as we understand Cyclone V's block RAM to do: no clock may differ
  old     they give the old word, as upstream's Verilog reads: only reported, no verdict
  faults  three planted faults in this board's RAM text and SDRAM capture, each must be seen
Needs iverilog, vvp and iverilog-vpi."""
import os, random, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
PRJ = os.path.dirname(os.path.dirname(HERE))
os.chdir(PRJ)
arg = sys.argv[1:]
us = 10500
if '--us' in arg:
    i = arg.index('--us')
    us = int(arg[i + 1])
    del arg[i:i + 2]
out, arms = os.path.abspath(arg[0]), arg[1:] or ['new', 'faults']
os.makedirs(out, exist_ok=True)
INC = ['rtl/vendor/jtcores/modules/jtframe/hdl/inc', 'rtl/vendor/jtcores/modules/jtkcpu/hdl', 'rtl']
files = [f for f in re.findall(r'qip_path\) \.\./(\S+)', open('de25/files_de25.qip').read())
         if f.startswith('rtl/') and '/target/' not in f and not f.endswith('_emu.sv')]
macros = [m for m in re.findall(r'VERILOG_MACRO "([^"]+)"', open('EscapeKids_DE25.qsf').read()) if not m.startswith('MISTER')]
RAM = 'de25/rtl/jtframe_de25_dual_ram.v'
SDR = next(f for f in files if f.endswith('/jtframe_sdram64.v'))


def run(a, **k):
    r = subprocess.run(a, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, **k)
    if r.returncode:
        sys.exit('escapekids_game: %s failed\n%s' % (a[0], r.stdout[-3000:]))
    return r.stdout


def program():
    """What the game does, in short: registers, palette, sprites, tiles, then a loop with an interrupt that starts the sprites' DMA"""
    rng = random.Random(7)
    p = []
    sta = lambda ad, v: p.extend([0x10, v, 0x3a, 0x07, ad >> 8, ad & 255])                 # LDA #v, STA ad
    lda = lambda ad: p.extend([0x12, 0x07, ad >> 8, ad & 255])
    p += [0x48, 0x1f, 0x00]                                                                # LDS #1F00
    for a, v in enumerate((1, 0x7f, 0, 0x10, 0, 0x0f, 0, 0, 0, 0x3f, 5, 9, 0x23)):         # the K053252: 384 x 64
        sta(0x3fc0 + a, v)
    sta(0x3fd0, 0x10)
    for a in range(8):
        sta(0x3fa0 + a, 0x18 if a == 5 else 0)
    for a in range(13):
        sta(0x3fb0 + a, rng.randrange(64))
    sta(0x3fd2, 0x01)                                                                      # palette and sprites
    for a in range(0x4000, 0x4000 + 200):
        sta(a, rng.randrange(256))
    # sixteen places on the screen, at each an opaque sprite and before it one of pen 15 alone, a shadow; the other 224 off
    for s in range(256):
        g = s // 2
        w = [0x8f00 | (0x10 + g if s & 1 else 0xc0 + g), 0x100 if s & 1 else 0x200 + rng.randrange(0x1000), g * 64, 0x40 + g * 77 & 0x3ff,
             (0x20, 0x20, 0x30, 0x18)[g % 4], (0x20, 0x20, 0x40)[g % 3], (1 + g % 3 << 10 if s & 1 else 0) | rng.randrange(0x100)]
        for k, v in enumerate(w if s < 32 else [0]):
            sta(0x2000 + s * 16 + 2 * k, v >> 8)
            if s < 32:
                sta(0x2001 + s * 16 + 2 * k, v & 255)
    sta(0x3fd2, 0x00)
    for a in (0x3c80, 0x3d00, 0x3d80, 0x3e80, 0x3f00):
        sta(a, rng.randrange(256) & 0x3f | (4 if a == 0x3d00 else 0))
    for k in range(100):
        sta(rng.choice((0x2000, 0x2800, 0x3000, 0x4000, 0x4800, 0x5000)) + rng.randrange(0x7f0), rng.randrange(256))
    sta(0x3fd2, 0x44)
    p += [0x3c, 0xaf]                                                                      # ANDCC: interrupts on
    loop = len(p)
    for k in range(260):
        r = 0x0100 + rng.randrange(0x1c00)
        p += [0x8b, 0x07, r >> 8, r & 255]                                                 # INC
        lda(r)
        if k % 5 == 0:
            p += [0x3a, 0x07] + list((0x4000 + rng.randrange(0x1000)).to_bytes(2, 'big'))
        if k % 40 == 0:
            sta(0x3fd6 + k % 80 // 40, rng.randrange(256))
            sta(0x3fd4, 0)
        if k % 17 == 0:
            lda(rng.choice((0x3f80, 0x3f92, 0x3f93, 0x3fd6, 0x2100, 0x4100, 0x6100)))
    p += [0x68] + list(((loop - len(p) - 3) & 0xffff).to_bytes(2, 'big'))                  # LBRA
    irq = len(p)
    sta(0x3fd2, 0x04)
    sta(0x3fa6, 0)
    p += [0x8b, 0x07, 0x00, 0x10]
    sta(0x3fd2, 0x44)
    p += [0x9f]                                                                            # RTI
    assert len(p) < 0x7ff0
    rom = {0x18000 + k: v for k, v in enumerate(p)}
    for v in range(0xfff0, 0xfffe, 2):
        rom[0x18000 + (v & 0x7fff)], rom[0x18001 + (v & 0x7fff)] = (0x8000 + irq).to_bytes(2, 'big')
    rom[0x1fffe], rom[0x1ffff] = 0x80, 0x00
    # the sound CPU: every register of the YM2151 and the K053260 once, then the four voices started again and again
    z = [0x31, 0xf0, 0xf7, 0xed, 0x56]                                                     # LD SP,F7F0; IM 1
    out8 = lambda ad, v: z.extend([0x3e, v, 0x32, ad & 255, ad >> 8])                      # LD A,v; LD (ad),A
    for a, v in [(0x20 + k, 0xc0 | rng.randrange(64)) for k in range(8)] + [(0x28 + k, rng.randrange(128)) for k in range(8)] + \
            [(0x40 + k, rng.randrange(128)) for k in range(32)] + [(0x60 + k, rng.randrange(32)) for k in range(32)] + \
            [(0x80 + k, 0x1f) for k in range(32)] + [(0x08, 0x78 | k) for k in range(8)]:
        out8(0xf800, a)
        out8(0xf801, v)
    for ch in range(4):
        for k, v in enumerate((rng.randrange(256), 0x0e, 0x40, 0x00, rng.randrange(256), rng.randrange(256), rng.randrange(8), 0x7f)):
            out8(0xfc08 + ch * 8 + k, v)
    out8(0xfc2a, 0x5a), out8(0xfc2c, 0x1c), out8(0xfc2d, 0x23), out8(0xfc2f, 0x06)
    z += [0xfb]                                                                            # EI
    again = 0x100 + len(z)
    for v in (0x20, 0x2f):
        out8(0xfc28, v)
        z += [0x06, 0x00, 0x10, 0xfe] * 2                                                  # LD B,0; DJNZ: a wait
    z += [0x3a, 0x29, 0xfc, 0x32, 0x00, 0xf0, 0xc3, again & 255, again >> 8]               # the voices' state into RAM; JP
    snd = dict(enumerate([0xf3, 0xc3, 0x00, 0x01]))                                        # DI; JP 0100
    snd.update((0x38 + k, v) for k, v in enumerate([0xf5, 0x3a, 0x00, 0xfc, 0x32, 0x02, 0xfc, 0xf1, 0xfb, 0xc9]))    # interrupt
    snd.update((0x66 + k, v) for k, v in enumerate([0xf5, 0x32, 0x00, 0xfa, 0xf1, 0xed, 0x45]))                      # NMI
    snd.update((0x100 + k, v) for k, v in enumerate(z))
    rom.update((1 << 17 | k, v) for k, v in snd.items())
    # the loader swaps nothing here: an even address is the word's low byte
    with open(os.path.join(out, 'game.hex'), 'w') as fh:
        fh.write(''.join('%x\n' % (a << 8 | v) for a, v in sorted(rom.items())))
    return len(rom)


def build(name, own_new, ram=RAM, swap=None):
    d = ['-D' + m for m in macros]
    inc = [x for i in INC for x in ('-I', i)]
    gold = os.path.join(out, 'gold.v')     # a line's end between the files: some end in a comment without one
    run(['iverilog', '-E', '-g2012', '-o', gold] + d + inc +
        [x for f in files for x in (f, NL)] + ['tb/de25/escapekids_game_half.sv'])
    t = re.sub(r'`line \d+ "[^"\n]*" \d', '', open(gold).read())
    t = re.sub(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', lambda m: m.group(0) if m.group(0)[0] == '"' else ' ', t, flags=re.S)
    if own_new:
        for a, b, n in ((r'qq0 <= mem\[addr0_m\];', 'qq0 <= we0_m ? data0_m : mem[addr0_m];', 1),
                        (r'qq1 <= mem\[addr1_m\];', 'qq1 <= we1_m ? data1_m : mem[addr1_m];', 1),
                        (r'q_m <= mem\[addr_m\];', 'q_m <= cen_m && we_m ? data_m : mem[addr_m];', 1)):
            t, k = re.subn(a, b, t)
            assert k == n, (a, k)
    names = set(re.findall(r'^\s*module\s+(\w+)', t, re.M))
    t = re.sub(r'\b(%s)\b' % '|'.join(names), r'gold_\1', t)
    open(gold, 'w').write(t)
    src = [swap[1] if swap and f == swap[0] else f for f in files]
    vvp = os.path.join(out, name + '.vvp')
    run(['iverilog', '-g2012', '-gno-strict-declaration', '-s', 'escapekids_game_tb', '-DMISTER_DE25', '-DRUN_US=%d' % us, '-DROM_BYTES=%d' % rom, '-o', vvp] + d + inc +
        [TS, gold] + src + [ram, 'tb/de25/escapekids_game_half.sv', 'tb/de25/escapekids_sdram_strict.v', 'tb/de25/escapekids_game_tb.sv'])
    r = subprocess.run(['vvp', '-n', '-M', out, '-m', 'power0', vvp], cwd=out, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout
    os.remove(vvp)
    v = [x for x in r.splitlines() if x in ('PASS', 'DIFFERENT') or x.startswith('IDLE')]
    print('\n'.join(x for x in r.splitlines() if x.startswith('  ')))
    return v[0] if v else 'did not run: ' + r[-600:]


rom = program()
TS = os.path.join(out, 'timescale.v')
open(TS, 'w').write('`timescale 1ns/1ps\n')
NL = os.path.join(out, 'newline.v')
open(NL, 'w').write('\n')
run(['iverilog-vpi', '--name=power0', os.path.join(HERE, 'escapekids_power0.c')], cwd=out)
bad = 0


def want(v, what, r):
    global bad
    bad += r != v
    print('%s %s: %s' % ('ok  ' if r == v else 'BAD ', what, r), flush=True)


def fault(name, f, a, b):
    t = open(f).read()
    assert t.count(a) == 1, (name, t.count(a))
    g = os.path.join(out, name + '.v')
    open(g, 'w').write(t.replace(a, b))
    return g


for arm in arms:
    if arm == 'new':
        want('PASS', "this board's texts and the DE10's", build('new', True))
    elif arm == 'old':
        print('note a DE10 whose RAMs gave the old word: %s' % build('old', False), flush=True)
    elif arm == 'faults':
        want('DIFFERENT', 'fault: a port that writes reads the old word',
             build('f1', True, fault('f1', RAM, 'sel0 <= we0 || pw0', 'sel0 <= pw0')))
        want('DIFFERENT', "fault: port 1's writes, the line buffers' clearing, are lost",
             build('f2', True, fault('f2', RAM, 'if( pw1 ) mem[pa1] <= pd1;', '')))
        want('DIFFERENT', 'fault: the SDRAM word a clock late',
             build('f3', True, swap=(SDR, fault('f3', SDR, 'always @(posedge clk_dq) dout <= sdram_dq;',
                                                'reg [15:0] late;\nalways @(posedge clk_dq) { dout, late } <= { late, sdram_dq };'))))
    else:
        sys.exit('no arm ' + arm)
print('escapekids_game: ' + ('FAIL' if bad else 'PASS'))
sys.exit(bad != 0)

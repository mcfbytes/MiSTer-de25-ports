#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes de25/rtl/*_a5.vhd from the core's four VHDL files with RAMs; fails when a file differs from what is made.
usage: pacman_copies.py [--write | --control | --ref DIR]   (--ref: the DE10 files with `entity` written, for simulation)"""
import re
import sys

FILES = ['pacman', 'pacman_video', 'pacman_audio', 'pacman_rom_descrambler']
HEAD = '-- Made by tb/de25/pacman_copies.py from rtl/%s.vhd: do not edit (de25/NOTES.md, "RAMs").\n'
# instance: kind, address bits, data bits.  romAB: port A writes, port B reads.  romBA: the other way round.
KIND = {
    'u_jr_prog_rom': ('romBA', 16, 8), 'u_rams': ('tdp', 12, 8), 'u_ram2': ('spe', 10, 8),
    'sprite_xy_ram': ('sdp', 4, 8), 'char_rom_5ef': ('romAB', 14, 8), 'col_rom_4a': ('romAB', 8, 8), 'u_sprite_ram': ('sdp', 8, 6),
    'col_rom_7f': ('romAB', 5, 8), 'jr_pal_lo': ('romAB', 8, 8), 'jr_pal_hi': ('romAB', 8, 8),
    'vol_ram': ('sdp', 4, 4), 'frq_ram': ('sdp', 4, 4), 'audio_rom_1m': ('romAB', 8, 8),
    'u_program_rom0': ('romAB', 14, 8), 'u_program_rom1': ('romAB', 14, 8),
}
COMPONENTS = {
    'sdp': ('pacman_sdp_a5', [('clock', 'in', 0), ('we', 'in', 0), ('wa', 'in', 'AW'), ('d', 'in', 'DW'), ('re', 'in', 0), ('ra', 'in', 'AW'), ('q', 'out', 'DW')]),
    'spe': ('pacman_spe_a5', [('clock', 'in', 0), ('enable', 'in', 0), ('wren', 'in', 0), ('address', 'in', 'AW'), ('data', 'in', 'DW'), ('q', 'out', 'DW')]),
    'tdp': ('pacman_ram_a5', [('clock', 'in', 0), ('wren_a', 'in', 0), ('address_a', 'in', 'AW'), ('data_a', 'in', 'DW'), ('q_a', 'out', 'DW'),
                              ('enable_b', 'in', 0), ('wren_b', 'in', 0), ('address_b', 'in', 'AW'), ('data_b', 'in', 'DW'), ('q_b', 'out', 'DW')]),
}
INST = re.compile(r'^([ \t]*)(\w+) *: *work\.dpram generic map *\((\d+), *(\d+)\)[ \t]*\n[ \t]*port map\s*\((.*?)\);[ \t]*\n', re.M | re.S)


def die(msg):
    sys.exit('FAIL pacman_copies: ' + msg)


def assoc(body):
    """the port map's associations, comments out, split at the commas of depth 0"""
    body = re.sub(r'--[^\n]*', ' ', body)
    out, depth, cur = [], 0, ''
    for c in body:
        depth += (c == '(') - (c == ')')
        if c == ',' and depth == 0:
            out.append(cur)
            cur = ''
        else:
            cur += c
    out.append(cur)
    d = {}
    for a in out:
        k, v = a.split('=>')
        d[' '.join(k.split())] = ' '.join(v.split())
    return d


def block(name, comp, generics, ports):
    return ' %s : %s generic map (%s)\n port map (\n  %s\n );\n' % (name, comp, generics, ',\n  '.join('%s => %s' % p for p in ports))


def gated(wren, enable):
    return wren if enable is None else '(%s) and %s' % (wren, enable)


def instance(m, used):
    name, aw, dw, p = m.group(2), int(m.group(3)), int(m.group(4)), assoc(m.group(5))
    if name not in KIND or KIND[name][1:] != (aw, dw):
        die('an instance that is not in the table: %s %d %d' % (name, aw, dw))
    kind = KIND[name][0]
    used.append(name)
    if p.get('clock_a', '').lower() != 'clk' or p.get('clock_b', '').lower() != 'clk':
        die(name + ': not on one clock')
    known = {'clock_a', 'clock_b', 'address_a', 'data_a', 'q_a', 'wren_a', 'enable_a', 'address_b', 'data_b', 'q_b', 'wren_b', 'enable_b'}
    for k in p:
        if k.split('(')[0] not in known:
            die(name + ': port ' + k)
    b_addr = [(k, v) for k, v in p.items() if k.startswith('address_b')]
    if kind in ('romAB', 'romBA'):
        w, r = ('a', 'b') if kind == 'romAB' else ('b', 'a')
        other = {'wren_' + r, 'data_' + r, 'q_' + w, 'enable_a', 'enable_b'}
        if other & set(p) - {'data_a' if kind == 'romBA' else ''}:
            die(name + ': the read port writes or a port has an enable')
        if kind == 'romBA' and p.get('data_a') != 'x"00"':
            die(name + ': data_a of the read port')
        ports = [('clock0', 'clk')] + ([('address_a', p['address_' + w])]) + [('data_a', p['data_' + w]), ('wren_a', p['wren_' + w]), ('clock1', 'clk')]
        ports += [(k.replace('address_a', 'address_b'), v) for k, v in p.items() if k.startswith('address_' + r)]
        ports.append(('q_b', p['q_' + r]))
        return block(name, 'entity work.dpram_difclk', '%d,%d,%d,%d' % (aw, dw, aw, dw), ports)
    if kind == 'sdp':
        if 'wren_b' in p or 'q_a' in p:
            die(name + ': port B writes or port A is read')
        ports = [('clock', 'clk'), ('we', gated(p['wren_a'], p.get('enable_a'))), ('wa', p['address_a']), ('d', p['data_a']),
                 ('re', p.get('enable_b', "'1'")), ('ra', p['address_b']), ('q', p['q_b'])]
        return block(name, 'pacman_sdp_a5', '%d,%d' % (aw, dw), ports)
    if kind == 'spe':
        if 'wren_b' in p or 'q_b' in p or p['address_b'] != p['address_a']:
            die(name + ': port B is used')
        ports = [('clock', 'clk'), ('enable', p['enable_a']), ('wren', p['wren_a']), ('address', p['address_a']), ('data', p['data_a']), ('q', p['q_a'])]
        return block(name, 'pacman_spe_a5', '%d,%d' % (aw, dw), ports)
    if 'enable_a' in p or len(b_addr) != 1:
        die(name + ': port A has an enable')
    ports = [(k, 'clk' if k == 'clock' else p[k]) for k, _, _ in COMPONENTS['tdp'][1]]
    return block(name, 'pacman_ram_a5', '%d,%d' % (aw, dw), ports)


def component(kind):
    name, ports = COMPONENTS[kind]
    lines = []
    for n, d, w in ports:
        lines.append('   %s : %s %s' % (n, d, 'std_logic' if not w else 'std_logic_vector(%s-1 downto 0)' % w))
    return ' component %s is\n  generic (AW : integer; DW : integer);\n  port (\n%s\n  );\n end component;\n' % (name, ';\n'.join(lines))


def read(stem):
    return open('rtl/%s.vhd' % stem, encoding='latin-1', newline='').read().replace('\r\n', '\n')


def entity_written(s):
    """`u : work.x` without `entity` is not VHDL; `library UNISIM;` names a library nothing here has or uses"""
    # the Verilog top names the entity in small letters
    s = re.sub(r'^(entity )PACMAN( is)\b', r'\1pacman\2', s, flags=re.M)
    s = re.sub(r'^library UNISIM;[ \t]*\n', '', s, flags=re.M | re.I)
    return re.sub(r'^([ \t]*\w+[ \t]*:[ \t]*)(work\.)', r'\1entity \2', s, flags=re.M)


def make(stem, used):
    s = read(stem)
    here = []
    s = INST.sub(lambda m: instance(m, here), s)
    used += here
    need = sorted({KIND[n][0] for n in here} & set(COMPONENTS))
    if need:
        m = re.search(r'^begin[ \t]*$', s[s.index('architecture'):], re.M | re.I)
        # the architecture's begin is the first one at the left margin that no function body owns
        for m in re.finditer(r'^begin[ \t]*\n', s, re.M | re.I):
            if not re.search(r'\bend function;', s[m.end():m.end() + 2000]) and m.start() > s.index('architecture'):
                break
        s = s[:m.start()] + ''.join(component(k) for k in need) + s[m.start():]
    s = entity_written(s)
    if re.search(r'work\.dpram\b(?!_)', s):
        die('a dpram instance is left in ' + stem)
    return HEAD % stem + s


if '--ref' in sys.argv:
    out = sys.argv[sys.argv.index('--ref') + 1]
    for stem in FILES:
        open('%s/%s.vhd' % (out, stem), 'w', encoding='latin-1').write(entity_written(read(stem)))
    sys.exit(0)
used = []
want = {stem: make(stem, used) for stem in FILES}
if sorted(used) != sorted(KIND):
    die('instances: %s' % sorted(set(KIND) ^ set(used)))
if '--write' in sys.argv:
    for stem, t in want.items():
        open('de25/rtl/%s_a5.vhd' % stem, 'w', encoding='latin-1', newline='').write(t)
    print('wrote %d files' % len(want))
    sys.exit(0)
have = {stem: open('de25/rtl/%s_a5.vhd' % stem, encoding='latin-1', newline='').read() for stem in FILES}
if '--control' in sys.argv:
    have['pacman'] = have['pacman'].replace("enable => ena_6", "enable => '1'")
    print('ok   control: a hand edit is found' if have != want else 'FAIL control')
    sys.exit(0 if have != want else 1)
bad = [s for s in FILES if have[s] != want[s]]
print('%s: pacman_copies, %d files%s' % ('FAILED' if bad else 'PASSED', len(FILES), ', differing: %s' % bad if bad else ''))
sys.exit(1 if bad else 0)

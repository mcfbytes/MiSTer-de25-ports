# SPDX-License-Identifier: GPL-3.0-or-later
# Writes de25/rtl/jag_roms_a5.sv from the core's five inferred ROMs (Tom's colour tables, the GPU/DSP microcode, the
# sine table): the same modules and contents, the array declared before its use and filled with blocking assignments.
# usage: python3 -I tb/de25/jag_roms.py [--check]   (from the root; --check compares and writes nothing)
import re
import sys

OUT = 'de25/rtl/jag_roms_a5.sv'
SRC = ['rtl/Tom/ra8008a.v', 'rtl/Tom/ra8008b.v', 'rtl/Tom/ra8008c.v', 'rtl/jaguar_common/ra6032a.v', 'rtl/Jerry/raa016a.v']
HEAD = '''// SPDX-License-Identifier: GPL-3.0-or-later
// The Jaguar core's ROMs for the DE25-Nano, written by tb/de25/jag_roms.py from
// %s.
// Upstream fills them with non-blocking assignments above the array's declaration; contents and timing are the same here.
`default_nettype none
'''


def module(path):
    s = open(path, newline='').read().replace('\r', '')
    s = re.sub(r'/\*.*?\*/', '', s, flags=re.S)
    s = re.sub(r'//[^\n]*', '', s)
    name = re.search(r'module (\w+)', s).group(1)
    ports = re.search(r'module \w+\s*\((.*?)\);', s, re.S).group(1)
    ini = re.search(r'\ninitial begin\n(.*?)\nend\n', s, re.S).group(1)
    decl = re.findall(r'reg\s*\[(\d+):0\]\s*rom_blk\s*\[0:\(1<<(\d+)\)-1\]\s*;', s)
    if len(decl) != 1:
        sys.exit('jag_roms: %s: %d rom_blk declarations' % (path, len(decl)))
    dw, aw = int(decl[0][0]) + 1, int(decl[0][1])
    n = len(re.findall(r'rom_blk\[', ini))
    idx = sorted(int(x, 16) for x in re.findall(r"rom_blk\['h\s*([0-9A-Fa-f]+)\]", ini))
    if idx != list(range(2 ** aw)) or n != 2 ** aw:
        sys.exit('jag_roms: %s: not every word is set once' % path)
    body = '\n'.join('\t' + re.sub(r'\s+', ' ', x.replace("'h ", "'h")).strip() + ';' for x in ini.replace('<=', '=').split(';') if x.strip())
    zw = int(re.search(r'output\s*\[(\d+):0\]', ports).group(1)) + 1
    o = ['', 'module %s' % name]
    if 'parameter JERRY' in s:
        o += ['#(parameter JERRY = 0)']
    o += ['(']
    p = []
    for d, w, nm in re.findall(r'(input|output)\s*(\[[^\]]*\])?\s*(\w+)', ports):
        p.append('\t%s wire %s%s' % (d, w + ' ' if w else '', nm))
    o += [',\n'.join(p), ');', '']
    o += ['(* ramstyle = "M20K" *) reg [%d:0] rom_blk [0:%d];' % (dw - 1, 2 ** aw - 1),
          'reg [%d:0] r_z = 0;' % (zw - 1), '', 'initial begin', body, 'end', '',
          'always @(posedge sys_clk) r_z <= rom_blk[a][%d:0];' % (zw - 1), '']
    if name == '_raa016a':
        o += ['reg r_z_oe = 1\'b0;', 'always @(posedge sys_clk) r_z_oe <= ~cs;', '', 'assign z_oe = r_z_oe;', 'assign z_out = r_z;']
    else:
        o += ['assign z = r_z;']
    return '\n'.join(o + ['', 'endmodule', ''])


text = HEAD % ', '.join(SRC) + '\n'.join(module(p) for p in SRC) + '\n`default_nettype wire\n'
if '--check' in sys.argv:
    ok = open(OUT).read() == text
    print('jag_roms: %s is %s the core\'s ROMs' % (OUT, 'made from' if ok else 'NOT the text made from'))
    sys.exit(0 if ok else 1)
open(OUT, 'w').write(text)
print('jag_roms: %s written' % OUT)

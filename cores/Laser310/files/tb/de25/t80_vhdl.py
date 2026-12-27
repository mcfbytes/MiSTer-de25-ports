#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of rtl/T80/T80.vhd and T80pa.vhd, as edits: de25/rtl/T80_a5.vhd and T80pa_a5.vhd must be those
# files with exactly the replacements below. VHDL has no preprocessor, so the DE10 build keeps the originals.
# The script is the Jupiter Ace port's, for this other text of T80.vhd. TRS-80 has the same T80.vhd and takes T80_a5.vhd and
# this script unchanged; its T80pa.vhd (93a8af06) lacks the one line that resets IntCycleD_n here, so --write makes its own.
# usage: python3 -I tb/de25/t80_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import hashlib
import os
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
EDITS = {
    'T80': (('f180bda2',), [
        # `and` of 9 bits and 4 is refused (13825); Quartus 17 pairs them from the right and clears bits 8..4
        ('\t\t\t\t\t\tioq := (ioq and x"7") xor (\'0\'&BusA);\n',
         '\t\t\t\t\t\tioq := ("000000" & ioq(2 downto 0)) xor (\'0\'&BusA);\n'),
        # a direct instance needs the keyword `entity`
        ('\tmcode : work.T80_MCode\n', '\tmcode : entity work.T80_MCode\n'),
        ('\talu : work.T80_ALU\n', '\talu : entity work.T80_ALU\n'),
        ('\tRegs : work.T80_Reg\n', '\tRegs : entity work.T80_Reg\n')]),
    'T80pa': (('78a161e6', '93a8af06'), [
        ('\tu0 : work.T80\n', '\tu0 : entity work.T80\n'),
        # the clock enable made in the port map gets a signal
        ('\tsignal CEN_pol\t\t\t: std_logic;\n', '\tsignal CEN_pol\t\t\t: std_logic;\n\tsignal CEN_cpu\t\t\t: std_logic;\n'),
        ('\tBUSAK_n <= BUSAK;\n', '\tBUSAK_n <= BUSAK;\n\tCEN_cpu <= CEN_p and not CEN_pol;\n'),
        ('\t\t\tCEN     => CEN_p and not CEN_pol,\n', '\t\t\tCEN     => CEN_cpu,\n')]),
}
fails = 0


def fail(msg):
    global fails
    fails += 1
    print('FAIL ' + msg)


qip = open('de25/files_de25.qip').read()
for name, (sha, edits) in EDITS.items():
    src, dst = 'rtl/T80/%s.vhd' % name, 'de25/rtl/%s_a5.vhd' % name
    raw = open(src, 'rb').read()
    if hashlib.sha256(raw).hexdigest()[:8] not in sha:
        fail('%s is not the text these edits were read against (sha256 %s): read it again' % (src, hashlib.sha256(raw).hexdigest()[:8]))
    t = raw.decode('latin-1').replace('\r\n', '\n')
    for a, b in edits:
        if t.count(a) != 1:
            fail('%s: %d of %r, wanted 1' % (src, t.count(a), a))
        t = t.replace(a, b)
    if ': work.' in t:
        fail('%s: an instance without `entity` is left' % dst)
    t = '-- %s for the DE25-Nano: tb/de25/t80_vhdl.py holds the edits and checks this copy\n' % src + t
    if '--write' in sys.argv:
        open(dst, 'w', newline='', encoding='latin-1').write(t)
    if not os.path.exists(dst) or open(dst, newline='', encoding='latin-1').read() != t:
        fail('%s is not %s with its edits' % (dst, src))
    if '/T80/%s.vhd ' % name in qip or ' rtl/%s_a5.vhd ' % name not in qip:
        fail('de25/files_de25.qip: %s_a5.vhd belongs there, %s.vhd does not' % (name, name))
print('%s: t80_vhdl, %d copies' % ('FAILED' if fails else 'PASSED', len(EDITS)))
sys.exit(1 if fails else 0)

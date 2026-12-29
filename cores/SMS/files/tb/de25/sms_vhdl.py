#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copies of upstream VHDL files that Quartus Prime Pro refuses, as edits: each de25/rtl/*_a5.vhd must be
# its original with exactly the replacements below (de25/NOTES.md, "VHDL"). VHDL has no preprocessor to use here.
# usage: tb/de25/sms_vhdl.py [--write]   (check, or write the copies again after an upstream change)
import os, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
ST = dict(COMPARE='001', LOAD_N='010', LOAD_X='011', LOAD_0='100', LOAD_1='101', LOAD_2='110', LOAD_3='111')
sprites = [(1, '\tsignal state:\t\tstd_logic_vector(2 downto 0) := WAITING;\n',
               '\tsignal state:\t\tstd_logic_vector(2 downto 0) := WAITING;\n\tsignal m4_state:\tstd_logic_vector(3 downto 0);\n'),
           (1, "\twith smode_M4 & state select\n", "\tm4_state <= smode_M4 & state;\n\twith m4_state select\n"),
           (1, "case smode_M4 & state is", "case m4_state is")]
for m in '01':
    for s, v in ST.items():
        if m + s != '0LOAD_3':
            sprites.append((2, "'%s' & %s" % (m, s), '"%s%s"' % (m, v)))
EDITS = {
 # `and` of unequal lengths; numeric truth is the same (bits 8..4 cleared)
 ('rtl/T80/T80.vhd', 'T80_a5.vhd'): [
  (1, 'ioq := (ioq and x"7") xor', 'ioq := (ioq and "000000111") xor'),
  (1, ': work.T80_MCode', ': entity work.T80_MCode'), (1, ': work.T80_ALU', ': entity work.T80_ALU'),
  (1, ': work.T80_Reg', ': entity work.T80_Reg')],
 ('rtl/T80/T80s.vhd', 'T80s_a5.vhd'): [(1, 'u0 : work.T80', 'u0 : entity work.T80')],
 ('rtl/system.vhd', 'system_a5.vhd'): [
  (1, 'genie_ovr   : out boolean;', 'genie_ovr   : out std_logic;'),
  (1, '\tsignal GENIE\t\t: boolean;\n', '\tsignal GENIE\t\t: std_logic;\n\tsignal mix_audioL, mix_audioR : signed(15 downto 0);\n'),
  (1, 'GENIE_DO when GENIE else', "GENIE_DO when GENIE='1' else"),
  (1, 'fm: work.opll', 'fm: entity work.opll'),
  (1, 'std_logic_vector(audio_l) => audioL,', 'audio_l => mix_audioL,'),
  (1, 'std_logic_vector(audio_r) => audioR\n);\n',
      'audio_r => mix_audioR\n);\naudioL <= std_logic_vector(mix_audioL);\naudioR <= std_logic_vector(mix_audioR);\n')],
 # these name only the 0/1 choices of a case over std_logic_vector: CASES below
 ('rtl/mapper_ctrl.vhd', 'mapper_ctrl_a5.vhd'): [],
 ('rtl/vdp.vhd', 'vdp_a5.vhd'): [
  (1, '\tsignal old_RD_n:', '\tsignal reg_sel:\t\t\tSTD_LOGIC_VECTOR(5 downto 0);\n\tsignal port_sel:\t\t\tSTD_LOGIC_VECTOR(2 downto 0);\n\tsignal old_RD_n:'),
  (1, '\nbegin\n', '\nbegin\n\treg_sel  <= D_in(7 downto 6)&D_in(3 downto 0);\n\tport_sel <= A(7 downto 6)&A(0);\n'),
  (1, 'case D_in(7 downto 6)&D_in(3 downto 0) is', 'case reg_sel is'),
  (1, 'case A(7 downto 6)&A(0) is', 'case port_sel is')],
 ('rtl/vdp_sprites.vhd', 'vdp_sprites_a5.vhd'): sprites,
 ('rtl/VM2413/controller.vhd', 'controller_a5.vhd'): [
  (1, "array (ch_type'range) of", 'array (ch_type) of')],
 ('rtl/VM2413/envelopegenerator.vhd', 'envelopegenerator_a5.vhd'): [],
 ('rtl/VM2413/voicememory.vhd', 'voicememory_a5.vhd'): [(1, "array (VOICE_ID_TYPE'range) of", 'array (VOICE_ID_TYPE) of')],
 ('rtl/VM2413/voicerom.vhd', 'voicerom_a5.vhd'): [(1, "array (VOICE_ID_TYPE'range) of", 'array (VOICE_ID_TYPE) of')],
}
def others(text):
    """add `when others => null;` to each case statement without one; gives the text and how many"""
    out, stack, n = [], [], 0
    for line in text.split('\n'):
        w = line.split('--')[0].lower().replace(';', ' ; ').split()
        if stack and w[:2] == ['when', 'others']:
            stack[-1] = True
        if w[-3:] == ['end', 'case', ';']:
            has = stack.pop()
            if not has:
                out.append(line[:len(line) - len(line.lstrip())] + '\twhen others => null;'); n += 1
        elif w[:1] == ['case'] and w[-1] == 'is':
            stack.append(False)
        out.append(line)
    assert not stack
    return '\n'.join(out), n
# how many case statements get an `others` arm
CASES = {'mapper_ctrl_a5.vhd': 3, 'controller_a5.vhd': 2, 'envelopegenerator_a5.vhd': 3}
bad = 0
for (src, dst), edits in EDITS.items():
    t = open(src, encoding='latin-1', newline='').read().replace('\r\n', '\n')
    for n, a, b in edits:
        if t.count(a) != n:
            print('FAIL %s: %d of %r, wanted %d' % (src, t.count(a), a, n)); bad = 1
        t = t.replace(a, b)
    if dst in CASES:
        t, n = others(t)
        if n != CASES[dst]:
            print('FAIL %s: %d case statements without others, wanted %d' % (src, n, CASES[dst])); bad = 1
    # comments are ASCII in the copy: some of these files hold bytes of two encodings
    t = ''.join(c if ord(c) < 128 else '?' for c in t)
    t = '-- %s for the DE25-Nano: tb/de25/sms_vhdl.py holds the edits and checks this copy\n' % src + t
    p = 'de25/rtl/' + dst
    if '--write' in sys.argv:
        open(p, 'w', newline='').write(t)
    ok = os.path.exists(p) and open(p, encoding='latin-1', newline='').read() == t
    print('%s %s = %s + its edits' % ('ok  ' if ok else 'FAIL', p, src)); bad |= not ok
print('FAILED: sms_vhdl' if bad else 'PASSED: sms_vhdl, %d copies' % len(EDITS))
sys.exit(bad)

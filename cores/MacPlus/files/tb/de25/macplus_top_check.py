#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges one log of tb/de25/macplus_top.sh.  usage: macplus_top_check.py verilator|slang|check|loops LOG
An allowance is one file and one name; one that is not needed any more is a failure too."""
import re
import sys

CORE = re.compile(r'(MacPlus\.sv|rtl/|de25/rtl/)')

# inputs left open in upstream's text too; Quartus ties them low, which is what they mean here
OPEN_INPUTS = {('MacPlus.sv', n) for n in
               ['joystick_%d_%s' % (i, k) for i in range(6) for k in ('rumble', 'ffb')] +
               ['ps2_kbd_clk_in', 'ps2_kbd_data_in', 'ps2_mouse_clk_in', 'ps2_mouse_data_in', 'video_rotated', 'new_vmode',
                'gamma_bus', 'status_in', 'status_set', 'info_req', 'info', 'ioctl_upload_req', 'ioctl_upload_index', 'ioctl_din',
                'EXT_BUS', 'save_idle']}                                 # all of hps_io; gamma_bus and EXT_BUS are inout: no gamma, no second port
# written as `.name()` upstream; every one is an output of its module
EMPTY_OUTPUTS = {(f, n) for f, names in {
    'MacPlus.sv': 'VGA_DE ramSoldered configROMSize configRAMSize machineType romSlot drive800k phase display E BGn oHALTEDn bg_n',
    'rtl/dataController_top.sv': 'phi2_ref hdsel dbg dbg_vread', 'rtl/tg68k/tg68k.v': 'clr_berr', 'rtl/fx68k/fx68k.sv': 'lineBmap',
    'rtl/floppy.v': 'busy', 'rtl/scc.v': 'o_ck_uart', 'rtl/fdhd_cell_drive.sv': 'dbg', 'rtl/se30_flp_encoder.v': 'overflow'}.items()
    for n in names.split()}
# the framework's names used above their declaration (parameters in port lists, inout helpers); not this core's to change
EARLY = {('sys/' + f, n) for f, names in {
    'hps_io.sv': 'AW DW VD byte_cnt fp_dout gamma_en vid_ccnt vid_de_h vid_de_v vid_fclks vid_hcnt vid_htime vid_int '
                 'vid_pix vid_pixrep vid_vcnt vid_vtime vid_vtime_hdmi'}.items() for n in names.split()}
# a5_tdp's integer is the index of for loops in two always blocks; the loops unroll and nothing else reads it
LOOPS = {('a5_tdp', 'i')}
# the arguments of static functions which two processes call: static in the language, no hardware
LOOPS |= {('se30_flp_encoder', 'gcr.v'), ('se30_swim', 'crc1.c'), ('se30_swim', 'crc1.d')}

# upstream's narrow connections: (file, the message, why nothing is lost)
NARROW = [('rtl/cd_audio.sv', "'FRAC_STEP' expects 17 bits", 'the constant 92'),
          ('rtl/cd_audio.sv', "ASSIGN expects 4 bits.*SUB generates 8", 'units of a decimal number, 0 to 9'),
          ('rtl/cd_audio.sv', "ASSIGNW expects 10 bits.*ADD generates 12", 'at most 61 x 8 + 2'),
          ('rtl/cd_audio.sv', "ASSIGNDLY expects 9 bits.*ADD generates 10", 'at most 4 + 60 x 8 + 7'),
          ('rtl/cd_audio.sv', "ASSIGNDLY expects 7 bits.*COND generates 8", 'a track number, held to 98 or 99 in the same line'),
          ('rtl/scsi.v', "ASSIGN expects 4 bits.*SUB generates 8", 'units of a decimal number, 0 to 9'),
          ('rtl/scsi.v', "ASSIGNW expects 7 bits.*COND generates 10", 'the number of descriptors, 61 at most'),
          ('rtl/scsi.v', "ASSIGNW expects 9 bits.*COND generates 10", 'the byte address of a table of 492 at most'),
          ('rtl/floppy_moof.v', "ASSIGNDLY expects 20 bits.*COND generates 32", 'bitCount is below 2^18 on this branch'),
          ('rtl/se30_flp_encoder.v', "ASSIGNW expects 4 bits.*COND generates 5", 'a sector number, 11 at most'),
          ('rtl/se30_flp_encoder.v', "'chunk' expects 3 bits.*SUB generates 10", 'jn - 59 for jn from 59 to 64'),
          ('rtl/dcd_link.v', r"Bit extraction of var\[63:0\] requires 6 bit index, not 7", 'rxCount is below 8 on this branch'),
          ('MacPlus.sv', "'ioctl_addr' expects 27 bits.*'ioctl_addr' generates 25", 'ROM files, 32 MB'),
          ('MacPlus.sv', "'ioctl_index' expects 16 bits.*'dio_index' generates 8", 'the menu index and the part of a boot ROM'),
          ('MacPlus.sv', "'status' expects 128 bits.*'status' generates 32", 'the menu ends at bit 29'),
          ('rtl/fx68k/fx68k.sv', "ASSIGN expects 4 bits.*'i' generates 32", 'a loop index, 0 to 15')]
# messages without a net's name, by file: a clocked case that keeps its registers in the other cases; combinational blocks
# written with <=; an indentation in the SCC's CTS latch (both boards latch it on every cep)
PLAIN = {('rtl/iwm.v', 'CASEINCOMPLETE'), ('rtl/dcd_link.v', 'CASEINCOMPLETE'), ('rtl/ps2_kbd.sv', 'CASEINCOMPLETE'),
         ('rtl/iwm.v', 'COMBDLY'), ('rtl/floppy.v', 'COMBDLY'), ('rtl/scc.v', 'MISINDENT')}
# two processes write different fields of one structure; slang and yosys, which know the fields, look for a doubled one
FIELDS = {('rtl/fx68k/fx68k.sv', 'Nanod'), ('rtl/fx68k/fx68k.sv', 'Irdecod')}
# written by the clocked block and by the initial one above it
FIELDS |= {('rtl/fx68k/fx68k.sv', 'regs68L'), ('rtl/fx68k/fx68k.sv', 'regs68H'), ('rtl/dataController_top.sv', 'resetDelay')}
# upstream's resets that also gate a clocked block or feed a synchronous reset
RESETS = {('rtl/dataController_top.sv', 'resetDelay'), ('MacPlus.sv', '_cpuReset'), ('MacPlus.sv', 'n_reset'), ('rtl/scc.v', 'reset'),
          ('rtl/iwm.v', '__Vcellinp__i___reset'), ('rtl/fdhd_cell_drive.sv', 'media_reset_n')}

def harmless(what, text):
    """Widening with zeros, but not a net narrower than the output that drives it; a vector tested for not being zero."""
    return (what == 'WIDTHEXPAND' and 'Output port connection' not in text) or \
        (what == 'WIDTHTRUNC' and re.match(r'Logical operator (LOGNOT|LOGAND|LOGOR|COND|IF|GENIF) expects 1 bit', text) is not None)


mode, log = sys.argv[1], open(sys.argv[2], encoding='utf-8', errors='replace').read()
bad, used, allow = [], set(), set()


def judge(f, name, text):
    if (f, name) in allow:
        used.add((f, name))
    else:
        bad.append(text)


if mode == 'verilator':
    allow = OPEN_INPUTS | EMPTY_OUTPUTS
    warn = []
    for m in re.finditer(r'^%(Warning|Error)(?:-(\w+))?: (?:([^\s:]+):(\d+):\d+: )?(.*)$', log, re.M):
        end = log.find('\n%', m.end())
        warn.append((m[1], m[2] or '', m[3] or '', m[4] or '', m[5], log[m.end():end if end > 0 else len(log)]))
    if not warn:
        bad.append('verilator said nothing')
    tally, seen, plain = {}, set(), set()
    for kind, what, f, no, text, more in warn:
        line = '%s %s:%s: %s' % (what or kind, f, no, text)
        core = bool(CORE.match(f))
        if core:
            tally[what] = tally.get(what, 0) + 1
        name = re.search(r"'([\w.]+)'", text)
        if what in ('MULTIDRIVEN', 'ALWCOMBORDER') and name and (f, name.group(1).split('.')[-1]) in FIELDS:
            continue
        if kind == 'Error' or what in ('IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'BLKANDNBLK', 'MODDUP'):
            bad.append(line)
        elif core and what in ('PINMISSING', 'PINCONNECTEMPTY'):
            pin = re.search(r"'(\w+)'", text).group(1)     # an open output is no fault: its port line follows the message
            if not re.search(r'\boutput\b[^;)]*\b%s\b' % pin, more):
                judge(f, pin, line)
        elif core and harmless(what, text):
            pass
        elif core and what.startswith('WIDTH') and any(n[0] == f and re.search(n[1], text) for n in NARROW):
            seen |= {n for n in NARROW if n[0] == f and re.search(n[1], text)}
        elif (f, what) in PLAIN:
            plain.add((f, what))
        elif what == 'SYNCASYNCNET' and name and (f, name.group(1).split('.')[-1]) in RESETS:
            pass
        elif what == 'UNOPTFLAT':
            pass    # by the word or the structure; `loops` looks bit by bit
        elif core and what not in ('PROCASSINIT', 'SIMILARNAME', 'VARHIDDEN', 'IMPORTSTAR', 'BLKSEQ', 'GENUNNAMED'):   # style, not nets
            bad.append(line)
    bad += ['allowance not needed: %s %s' % n[:2] for n in NARROW + sorted(PLAIN) if n not in seen | plain]
    print('verilator: %d messages; in the core\'s files: %s' %
          (len(warn), ', '.join('%s %d' % x for x in sorted(tally.items())) or 'none'))
elif mode == 'slang':
    allow = EARLY
    if 'Top level design units' not in log:
        bad.append('slang did not elaborate')
    for f, text in re.findall(r'^(?:([^\s:]+):\d+: )?ERROR: (.*)$', log, re.M):
        m = re.match(r"identifier '(\w+)' used before its declaration", text)
        if text.startswith('Design elaboration failed'):
            continue
        judge(f, m.group(1) if m else '', '%s: %s' % (f, text))
    print('slang: %d names of the framework used before their declaration, allowed one by one' % len(used))
elif mode == 'loops':                           # bit by bit, after techmap
    if not re.search(r'Found and reported \d+ problems', log):
        bad.append('yosys loop check did not run: ' + (re.findall(r'^.*ERROR.*$', log, re.M) or ['no error line'])[0])
    for loop in re.findall(r'^Warning: (found logic loop.*\n(?:    .*\n)*)', log, re.M):
        bad.append('found logic loop through ' + ' '.join(dict.fromkeys(re.findall(r'^    wire \\?(\S+)', loop, re.M))))
    print('loops: %s' % (re.findall(r'Found and reported \d+ problems', log) or ['no verdict'])[-1])
else:
    allow = LOOPS
    if not re.search(r'Found and reported \d+ problems', log):
        bad.append('yosys check did not run: ' + (re.findall(r'^.*ERROR.*$', log, re.M) or ['no error line'])[0])
    for text in re.findall(r'^Warning: ((?:Wire|multiple|Drivers).*)$', log, re.M):
        m = re.match(r'multiple conflicting drivers for (\w+)\S*\.\\([^\s:]+)', text)
        judge(*(m.groups() if m else ('', '')), text)
    print('check: %s' % (re.findall(r'Found and reported \d+ problems', log) or ['no verdict'])[-1])
bad += ['allowance not needed: %s %s' % x for x in sorted(allow - used)]
for b in bad[:120]:
    print('FAIL macplus_top %s: %s' % (mode, b))
print('%s macplus_top %s: %d findings' % ('FAIL' if bad else 'ok  ', mode, len(bad)))
sys.exit(1 if bad else 0)

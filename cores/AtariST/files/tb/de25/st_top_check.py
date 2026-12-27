#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges one log of tb/de25/st_top.sh.  usage: st_top_check.py verilator|slang|check|loops LOG
An allowance is one file and one name; one that is not needed any more is a failure too."""
import re
import sys

CORE = re.compile(r'(AtariST\.sv|hps_ext\.v|rtl/|de25/rtl/)')

# inputs left open in upstream's text too; Quartus ties them low, which is what they mean here
OPEN_INPUTS = {('AtariST.sv', n) for n in
               ['joystick_%d_%s' % (i, k) for i in range(6) for k in ('rumble', 'ffb')] +
               ['ps2_kbd_clk_in', 'ps2_kbd_data_in', 'ps2_mouse_clk_in', 'ps2_mouse_data_in', 'ps2_kbd_led_status', 'ps2_kbd_led_use',
                'video_rotated', 'ioctl_upload_req', 'ioctl_upload_index', 'ioctl_din', 'status_in', 'status_set', 'save_idle',  # hps_io
                'HBlank', 'VBlank',                         # gamma_fast: only its unused HBlank_out, VBlank_out
                'SEL',                                      # ym2149: 0, no further divider
                'floppy_motor', 'img_ds']}                  # fdc1772: EXT_MOTOR is 0; a BBC format's flag
OPEN_INPUTS |= {('rtl/mfp/mfp.v', 'T_I'),                   # timers C and D have no trigger input
                ('rtl/ikbd/ikbd.sv', 'DI')}                 # mode 7: nothing on the 6301's external bus
DI_INSIDE = 'ikbd.HD63701V0_M6.bidsel.dx'                   # the same DI under its name in the flattened design
# outputs left open with an empty pin, each read as an output in its module; verilator does not say which way a pin goes
OPEN_OUTPUTS = {('rtl/gstmcu/gstmcu.v', n) for n in ('clk mhz8 mhz8_en1 mhz8_en2 mhz4 mhz4_en clk4 m2clock m2clock_en_p '
                'm2clock_en_n').split()}                    # clockgen_t: only its turbo times are used
OPEN_OUTPUTS |= {('rtl/ikbd/ikbd.sv', n) for n in ('RW', 'DO', 'PO1')}
OPEN_OUTPUTS |= {('rtl/fx68k/fx68k.sv', 'lineBmap'), ('AtariST.sv', 'RAM_N'), ('AtariST.sv', 'oHALTEDn')}
# the framework's names used above their declaration (parameters in port lists, inout helpers); not this core's to change
EARLY = {('sys/' + f, n) for f, names in {
    'hps_io.sv': 'AW DW VD byte_cnt fp_dout gamma_en vid_ccnt vid_de_h vid_de_v vid_fclks vid_hcnt vid_htime vid_int '
                 'vid_pix vid_pixrep vid_vcnt vid_vtime vid_vtime_hdmi',
    'gamma_corr.sv': 'gamma gamma_index', 'mt32pi.sv': 'sda_out'}.items() for n in names.split()}
# the core's parameters used in a port list above their declaration, upstream's text: the form hps_io.sv has (VD, DW), which
# the released cores build with
EARLY |= {('rtl/gstmcu/latch.v', 'WIDTH'), ('rtl/gstmcu/register.v', 'WIDTH'), ('rtl/fdc1772/fdc1772.sv', 'W'),
          ('rtl/linedoubler.v', 'COLOR_DEPTH')}

# a5_tdp's integer is the index of for loops in two always blocks; the loops unroll and nothing else reads it
LOOPS = {('a5_tdp', 'i')}
# the arguments of fdc1772.sv's function crc, which two processes call: static in the language, no hardware
LOOPS |= {('fdc1772', 'crc.' + n) for n in ('curcrc', 'val', 'i')}

# upstream's narrow connections: (file, the message, why nothing is lost)
NARROW = [('rtl/fdc1772/fdc1772.sv', r"Bit extraction of (array|var)\[1:0\] requires 1 bit index, not 2", 'the drive number, 0 or 1 in 2 bits'),
          ('rtl/fdc1772/fdc1772.sv', r"'address_a' expects 9 bits.*'fifo_sdptr' generates 10", 'its top bit is 0: {s_odd, 8 bits}'),
          ('rtl/fdc1772/scp_track.sv', r"ASSIGN expects 16 bits.*'CELL_M(IN|AX)' generates 32", 'the constants 960 and 1600'),
          ('rtl/fdc1772/scp_track.sv', r'ASSIGNDLY expects 16 bits.*ADD generates 17', 'rem: a cell of at most 1600 and a phase below it'),
          ('rtl/fx68k/fx68k.sv', r"ASSIGN expects 4 bits.*'i' generates 32", 'pren: a loop index of 15 to 0'),
          ('AtariST.sv', r"'joystick_[0-3]' expects 32 bits.*'joy[0-3]' generates 21", 'the core has 21 buttons'),
          ('AtariST.sv', r"'ps2_mouse_ext' expects 16 bits.*'ps2_mouse_ext' generates 8", 'the wheel only'),
          ('AtariST.sv', r"'status' expects 128 bits.*'status' generates 64", 'the menu uses 46'),
          ('AtariST.sv', r"'ioctl_addr' expects 27 bits.*'ioctl_addr' generates 25", 'a file for 16 MB of address space'),
          ('AtariST.sv', r"'ioctl_index' expects 16 bits.*'ioctl_index' generates 8", 'the menu index'),
          ('AtariST.sv', r"'acsi_enable' expects 8 bits.*'acsi_enable' generates 9", 'its top bit is 0: status[17:10]'),
          ('AtariST.sv', r"'floppy_drive' expects 2 bits.*REPLICATE generates 4", "two constant 1s for drives 2 and 3")]
# two processes write different fields of one structure; slang and yosys, which know the fields, look for a doubled one
FIELDS = {('rtl/fx68k/fx68k.sv', 'Nanod'), ('rtl/fx68k/fx68k.sv', 'Irdecod')}
# written by the clocked block and by the simulation-only zeros above it
FIELDS |= {('rtl/fx68k/fx68k.sv', 'fx68k.excUnit.regs68' + n) for n in 'LH'}
# upstream's resets that also gate a clocked block (de25/NOTES.md, risk 5)
RESETS = {('rtl/gstmcu/gstmcu.v', '__Vcellinp__gstmcu__resb'), ('rtl/stBlitter.sv', 'busy'), ('rtl/gstmcu/gstmcu.v', 'ixdma'),
          ('AtariST.sv', 'ikbd_reset'), ('rtl/dma.v', 'cpu_dma_mode_direction_toggle'),
          ('AtariST.sv', 'peripheral_reset'), ('AtariST.sv', 'reset'), ('rtl/gstmcu/gstmcu.v', '__Vcellinp__gstmcu__porb')}
# (file, message, why): no net is concerned
OTHER = [('rtl/acsi.v', 'UNSIGNED Comparison is constant', 'cmd_code >= 0 is always true, as meant'),
         ('rtl/stBlitter.sv', r'CASEINCOMPLETE .*example pattern 0x3\b', 'nxtMask, in a clocked block: the register holds'),
         ('rtl/gstmcu/register.v', 'EOFNEWLINE ', 'no newline at the end of the file')]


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
    allow = OPEN_INPUTS | OPEN_OUTPUTS
    warn = []
    for m in re.finditer(r'^%(Warning|Error)(?:-(\w+))?: (?:([^\s:]+):(\d+):\d+: )?(.*)$', log, re.M):
        end = log.find('\n%', m.end())
        warn.append((m[1], m[2] or '', m[3] or '', m[4] or '', m[5], log[m.end():end if end > 0 else len(log)]))
    if not warn:
        bad.append('verilator said nothing')
    tally, seen = {}, set()
    for kind, what, f, no, text, more in warn:
        line = '%s %s:%s: %s' % (what or kind, f, no, text)
        core = bool(CORE.match(f))
        if core:
            tally[what] = tally.get(what, 0) + 1
        name = re.search(r"'([\w.]+)'", text)
        if what in ('MULTIDRIVEN', 'ALWCOMBORDER') and name and (f, name.group(1)) in FIELDS:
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
        elif what == 'SYNCASYNCNET' and name and ((f, name.group(1).split('.')[-1]) in RESETS or name.group(1).endswith('emu.gamma_bus')):
            pass    # gamma_bus: the framework's own bus between hps_io and gamma_fast, clock and data in one vector
        elif any(n[0] == f and re.match(n[1], what + ' ' + text) for n in OTHER):
            seen |= {n for n in OTHER if n[0] == f and re.match(n[1], what + ' ' + text)}
        elif what == 'UNOPTFLAT':
            pass    # by the word or the structure; `loops` looks bit by bit
        elif core and what not in ('PROCASSINIT', 'SIMILARNAME', 'VARHIDDEN', 'IMPORTSTAR', 'BLKSEQ', 'GENUNNAMED'):   # style, not nets
            bad.append(line)
    bad += ['allowance not needed: %s %s' % n[:2] for n in NARROW + OTHER if n not in seen]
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
    bad += re.findall(r'^Warning: (found logic loop.*\n(?:    .*\n){0,8})', log, re.M)
    kinds, twice, nets = {}, set(), {}
    for text in re.findall(r'^Warning: (.*)$', log, re.M):
        k = 'two drivers' if text.startswith('multiple') else 'loop' if 'logic loop' in text else 'no driver' if 'no driver' in text else 'other'
        kinds[k] = kinds.get(k, 0) + 1
        if k == 'no driver':                    # flattened, an open net between two modules shows here first
            n = re.sub(r'^Wire \w+\.\\?(\S+).*', r'\1', text)
            if n != DI_INSIDE and n.split('.')[-1] not in {x for _, x in OPEN_INPUTS}:
                nets[n] = nets.get(n, 0) + 1
        if k == 'other':
            bad.append(text)
        if k == 'two drivers':
            m = re.match(r'multiple conflicting drivers for \w+\.\\(\S+)', text)
            twice.add(m.group(1) if m else text)
    bad += ['no driver: %s, %d bits' % x for x in sorted(nets.items())]
    # the function arguments and the loop index that `check` allows, now under their full names
    bad += ['two drivers: ' + n for n in sorted(twice) if not any(n.endswith('.' + v) for _, v in LOOPS)]
    print('loops: %s' % (', '.join('%s %d' % x for x in sorted(kinds.items())) or 'nothing reported'))
else:
    allow = LOOPS
    if not re.search(r'Found and reported \d+ problems', log):
        bad.append('yosys check did not run: ' + (re.findall(r'^.*ERROR.*$', log, re.M) or ['no error line'])[0])
    for text in re.findall(r'^Warning: ((?:Wire|multiple|Drivers).*)$', log, re.M):
        m = re.match(r'multiple conflicting drivers for (\w+)\S*\.\\(\S+)', text)
        judge(*(m.groups() if m else ('', '')), text)
    print('check: %s' % (re.findall(r'Found and reported \d+ problems', log) or ['no verdict'])[-1])
bad += ['allowance not needed: %s %s' % x for x in sorted(allow - used)]
for b in bad[:120]:
    print('FAIL st_top %s: %s' % (mode, b))
print('%s st_top %s: %d findings' % ('FAIL' if bad else 'ok  ', mode, len(bad)))
sys.exit(1 if bad else 0)

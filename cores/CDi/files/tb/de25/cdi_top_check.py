#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges one log of tb/de25/cdi_top.sh.  usage: cdi_top_check.py verilator|slang|check LOG
An allowance is one file and one name, with its reason; one that is not needed any more is a failure too."""
import re
import sys

CORE = re.compile(r'(CDi\.sv|rtl/|de25/rtl/)')
# hps_io's inputs that upstream's CDi.sv leaves open too (0 in both Quartus versions): no rumble, no PS/2 to the host, no
# menu bits set by the core, no upload, no rotated or switched video mode
OPEN_INPUTS = {('CDi.sv', n) for n in (
    ['joystick_%d_%s' % (i, k) for i in range(6) for k in ('rumble', 'ffb')] +
    'ps2_kbd_clk_in ps2_kbd_data_in ps2_kbd_led_status ps2_kbd_led_use ps2_mouse_clk_in ps2_mouse_data_in video_rotated '
    'new_vmode status_in status_set ioctl_upload_req ioctl_upload_index ioctl_din save_idle'.split())}
# upstream's widths, the same text on the DE10
WIDTHS = {
    ('CDi.sv', 'ioctl_addr'): 'the top 2 of 27 address bits: no file reaches 32 MB',
    ('CDi.sv', 'sd_buff_addr'): 'only bit 0 is read, as a strobe; the mailbox\'s address output is open',
    ('CDi.sv', 'joystick_0'): 'the menu string names no button above bit 15',
    ('CDi.sv', 'joystick_1'): 'as joystick_0',
    ('CDi.sv', "10'h10e"): 'a 10-bit constant into a 12-bit size',
    ('CDi.sv', "10'hd8"): 'a 10-bit constant into a 12-bit size',
    ('CDi.sv', 'ar'): '!ar of 2 bits is the test for 0',
    ('CDi.sv', 'ARX'): 'at most 4 in 13 bits, into 12',
    ('CDi.sv', 'ARY'): '0 or 3 in 13 bits, into 12',
    ('CDi.sv', 'SCALE'): 'two bits: the menu has the first four scales',
}
UNDRIVEN = {}
# framework text, 152b982 unchanged; built and run in the finished ports
EARLY = {('sys/hps_io.sv', n) for n in 'VD AW DW fp_dout byte_cnt gamma_en vid_int vid_hcnt vid_vcnt vid_htime vid_vtime '
         'vid_pix vid_vtime_hdmi vid_ccnt vid_pixrep vid_de_h vid_de_v vid_fclks'.split()} | {
         ('sys/gamma_corr.sv', n) for n in ('gamma', 'gamma_index')}
DRIVERS = {}

mode, log = sys.argv[1], open(sys.argv[2], encoding='utf-8', errors='replace').read()
bad, used, allow = [], set(), set()


def judge(f, name, text):
    if (f, name) in allow:
        used.add((f, name))
    else:
        bad.append(text)


if mode == 'verilator':
    allow = OPEN_INPUTS | set(WIDTHS) | set(UNDRIVEN)
    warn = re.findall(r'^%(Warning|Error)(?:-(\w+))?: (?:([^\s:]+):(\d+):\d+: )?(.*(?:\n(?!%).*)*)', log, re.M)
    if not warn:
        bad.append('verilator said nothing')
    tally = {}
    for kind, what, f, ln, text in warn:
        line = '%s %s:%s: %s' % (what or kind, f, ln, text.split('\n')[0])
        core = bool(CORE.match(f))
        if core:
            tally[what] = tally.get(what, 0) + 1
        if kind == 'Error' or what in ('IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'PINNOTFOUND', 'BLKANDNBLK', 'MODDUP'):
            bad.append(line)
        elif core and what == 'PINMISSING':
            # the port's own declaration is printed below the message; an open output is no fault
            if not re.search(r'\|\s*output\b', text):
                judge(f, re.search(r"'(\w+)'", text).group(1), line)
        elif core and what in ('UNDRIVEN', 'LATCH', 'UNOPTFLAT', 'WIDTHTRUNC', 'WIDTHEXPAND', 'WIDTHXZEXPAND', 'SELRANGE'):
            names = re.findall(r"(?:VARREF|signal|driven|SEL|port connection|Signal[^']*):? '([\w.]+)'", text) or re.findall(r"CONST '([^ ]+)'", text) or ['']
            judge(f, names[0], line)
    print('verilator: %d messages; in the core\'s files: %s' %
          (len(warn), ', '.join('%s %d' % x for x in sorted(tally.items())) or 'none'))
elif mode == 'slang':
    allow = EARLY
    if not re.search(r'^Build (succeeded|failed)', log, re.M):
        bad.append('slang did not run')
    lines = re.findall(r'^(?:([^\s:]+):(\d+): )?ERROR: (.*)$', log, re.M)
    # the closing line says only that there were errors
    for f, ln, text in [x for x in lines if not (len(lines) > 1 and x[2].startswith('Design elaboration failed'))]:
        m = re.match(r"identifier '(\w+)' used before its declaration", text)
        judge(f, m.group(1) if m else '', '%s:%s: %s' % (f, ln, text))
else:
    allow = set(DRIVERS)
    if not re.search(r'Found and reported \d+ problems', log):
        bad.append('yosys check did not run: ' + (re.findall(r'^.*ERROR.*$', log, re.M) or ['no error line'])[0])
    for text in re.findall(r'^Warning: ((?:Wire|multiple|found logic loop|Drivers).*)$', log, re.M):
        m = re.match(r'(?:multiple conflicting drivers for|Wire) (\w+)\S*\.\\(\S+)', text)
        judge(*(m.groups() if m else ('', '')), text)
    print('check: %s' % (re.findall(r'Found and reported \d+ problems', log) or ['no verdict'])[-1])
bad += ['allowance not needed: %s %s' % x for x in sorted(allow - used)]
for b in bad[:100]:
    print('FAIL cdi_top %s: %s' % (mode, b))
print('%s cdi_top %s: %d findings, %d allowed' % ('FAIL' if bad else 'ok  ', mode, len(bad), len(used)))
sys.exit(1 if bad else 0)

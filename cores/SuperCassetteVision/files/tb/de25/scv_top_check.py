#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges one log of tb/de25/scv_top.sh.  usage: scv_top_check.py verilator|slang|check LOG
An allowance is one file and one identifier, with its reason; one that is not needed any more is a failure too."""
import re
import sys

CORE = re.compile(r'(scv\.sv$|rtl/|de25/rtl/)')

# hps_io inputs that upstream's scv.sv has never connected, on the DE10 either: an open input reads 0
OPEN_INPUTS = {('scv.sv', 'PINMISSING', n) for n in
               ['joystick_%d_%s' % (i, k) for i in range(6) for k in ('rumble', 'ffb')] +
               'ps2_kbd_clk_in ps2_kbd_data_in ps2_kbd_led_status ps2_kbd_led_use ps2_mouse_clk_in ps2_mouse_data_in '
               'video_rotated new_vmode ioctl_upload_req ioctl_upload_index ioctl_din status_in status_set info info_req '
               'sd_lba sd_blk_cnt sd_rd sd_wr sd_buff_din save_idle'.split()}
# left open by name, `.pin ()`: outputs nobody reads, and hps_io's two optional buses (inout)
EMPTY = {('scv.sv', 'PINCONNECTEMPTY', n) for n in ('EXT_BUS', 'gamma_bus')} | \
    {('rtl/scv/scv.sv', 'PINCONNECTEMPTY', n) for n in ('M1', 'PA_O', 'PA_OE', 'PB_O', 'PB_OE', 'PC_OE')}
# upstream's text where a value is widened with zeros, or cut without losing a bit that counts. The name goes with both
# widths, so that a net that changes its width is a finding again
WIDTHS = {
    ('scv.sv', 'WIDTHTRUNC', 'ar 2 to 1'),              # !ar tests both bits
    ('scv.sv', 'WIDTHEXPAND', 'ar 2 to 13'),            # ar - 1 is 0 to 2
    ('scv.sv', 'WIDTHEXPAND', "12'h4 12 to 13"),        # the aspect ratio's constants
    ('scv.sv', 'WIDTHEXPAND', "12'h3 12 to 13"),
    ('scv.sv', 'WIDTHEXPAND', "12'h0 12 to 13"),
    ('scv.sv', 'WIDTHEXPAND', 'ioctl_index 8 to 16'),   # the menu index is 0 or 1; bits 8 to 15 are not read
    ('scv.sv', 'WIDTHEXPAND', 'ioctl_addr 25 to 27'),   # a cartridge needs 17
    ('scv.sv', 'WIDTHEXPAND', 'rominit_addr 17 to 25'),  # zeros above
    ('rtl/rominit.sv', 'WIDTHEXPAND', "24'h1000 24 to 27"),  # constants of an address compare
    ('rtl/rominit.sv', 'WIDTHEXPAND', "24'h1400 24 to 27"),
    ('rtl/rominit.sv', 'WIDTHEXPAND', "24'h1800 24 to 27"),
}
# style only: power-up values are wanted, names are case sensitive, an import outside a module, a genvar scope
STYLE = ('PROCASSINIT', 'SIMILARNAME', 'IMPORTSTAR', 'VARHIDDEN')
# the framework's names used above their declaration (parameters in port lists, inout helpers); not this core's to change
EARLY = {('sys/' + f, 'EARLY', n) for f, names in {
    'hps_io.sv': 'AW DW VD byte_cnt fp_dout gamma_en vid_ccnt vid_de_h vid_de_v vid_fclks vid_hcnt vid_htime vid_int '
                 'vid_pix vid_pixrep vid_vcnt vid_vtime vid_vtime_hdmi'}.items() for n in names.split()}
# two static functions of the CPU are called from two blocks each: their argument and local variable are one storage,
# written before it is read in every call and read nowhere else. As `function automatic` none of this is reported
STATIC = {('upd7800', 'DRIVERS', '%s.%s' % (f, v)) for f in ('resolve_rfs_ir', 'resolve_abs_ir') for v in ('in', 'out')}

mode, log = sys.argv[1], open(sys.argv[2], encoding='utf-8', errors='replace').read()
log = re.sub(r'[^\s:]*/plant/', '', log)      # a planted fault's copy of a file goes by the file's own name
bad, used, allow = [], set(), set()


def judge(key, text):
    if key in allow:
        used.add(key)
    else:
        bad.append(text)


if mode == 'verilator':
    allow = OPEN_INPUTS | WIDTHS | EMPTY
    outputs = set(re.findall(r"output\s+(?:reg|wire|logic)?\s*(?:\[[^]]*\]\s*)?(\w+)", open('sys/hps_io.sv').read()))
    warn = re.findall(r'^%(Warning|Error)(?:-(\w+))?: (?:([^\s:]+):\d+:\d+: )?(.*)$', log, re.M)
    if not warn:
        bad.append('verilator said nothing')
    tally = {}
    for kind, what, f, text in warn:
        line = '%s %s: %s' % (what or kind, f, text)
        core = bool(CORE.match(f))
        if core:
            tally[what] = tally.get(what, 0) + 1
        if kind == 'Error' or what in ('IMPLICIT', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODMISSING', 'BLKANDNBLK', 'MODDUP'):
            bad.append(line)
        elif core and what == 'PINMISSING':
            pin = re.search(r"'(\w+)'", text).group(1)
            if f == 'scv.sv' and (pin in outputs or pin == 'locked'):
                continue    # an output nobody reads; the PLL's `locked` is open upstream too
            judge((f, what, pin), line)
        elif core and what == 'PINCONNECTEMPTY':
            judge((f, what, re.search(r"'(\w+)'", text).group(1)), line)
        elif core and what not in STYLE:
            m = re.search(r"expects (\d+) bits? on .*(?:CONST|VARREF) '(\S+)' generates (\d+) bits", text)
            judge((f, what, '%s %s to %s' % (m.group(2), m.group(3), m.group(1)) if m else ''), line)
    print('verilator: %d messages; in the core\'s files: %s' %
          (len(warn), ', '.join('%s %d' % x for x in sorted(tally.items())) or 'none'))
elif mode == 'slang':
    allow = EARLY
    if 'Top level design units' not in log:
        bad.append('slang did not elaborate')
    for f, text in re.findall(r'^(?:([^\s:]+):\d+: )?ERROR: (.*)$', log, re.M):
        m = re.match(r"identifier '(\w+)' used before its declaration", text)
        if not text.startswith('Design elaboration failed'):
            judge((f, 'EARLY', m.group(1)) if m else (f, '', ''), '%s: %s' % (f, text))
    print('slang: %d names of the framework used before their declaration, allowed one by one' % len(used))
else:
    allow = STATIC
    if not re.search(r'Found and reported \d+ problems', log):
        bad.append('yosys check did not run: ' + (re.findall(r'^.*ERROR.*$', log, re.M) or ['no error line'])[0])
    for text in re.findall(r'^Warning: ((?:Wire|multiple|found logic loop|Drivers).*)$', log, re.M):
        m = re.match(r'multiple conflicting drivers for (\w+)\$\S+\.\\(\S+) ', text)
        judge((m.group(1), 'DRIVERS', m.group(2)) if m else ('', '', ''), text)
    print('check: %s' % (re.findall(r'Found and reported \d+ problems', log) or ['no verdict'])[-1])
bad += ['allowance not needed: %s %s %s' % x for x in sorted(allow - used)]
for b in bad[:60]:
    print('FAIL scv_top %s: %s' % (mode, b))
print('%s scv_top %s: %d findings' % ('FAIL' if bad else 'ok  ', mode, len(bad)))
sys.exit(1 if bad else 0)

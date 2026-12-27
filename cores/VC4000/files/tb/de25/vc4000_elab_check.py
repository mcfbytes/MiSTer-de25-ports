#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges the logs of tb/de25/vc4000_elab.sh.  usage: vc4000_elab_check.py DIR
An allowance is one file and one name; one that is not needed any more is a failure too."""
import re
import sys

O = sys.argv[1]
CORE = re.compile(r'(vc4000\.sv|rtl/|de25/rtl/)')
ANYWHERE = ('IMPLICIT', 'PINNOTFOUND', 'MODMISSING', 'MULTIDRIVEN', 'PROCASSWIRE', 'MODDUP')
V = 'vc4000.sv'
# inputs of the framework's hps_io that upstream's core leaves open on the DE10 too; Quartus ties them low
OPEN = {(V, n) for n in
        ['joystick_%d_%s' % (i, k) for i in range(6) for k in ('rumble', 'ffb')] +
        ['ps2_%s_%s_in' % (d, s) for d in ('kbd', 'mouse') for s in ('clk', 'data')] +
        ['ps2_kbd_led_status', 'ps2_kbd_led_use', 'video_rotated', 'new_vmode', 'status_in', 'status_set', 'status_menumask',
         'info_req', 'info', 'sd_lba', 'sd_blk_cnt', 'sd_rd', 'sd_wr', 'sd_buff_din', 'ioctl_upload_req', 'ioctl_upload_index',
         'ioctl_din', 'save_idle']}
# names of the framework's hps_io used above their declaration; its text, not this core's
EARLY = {('sys/hps_io.sv', n) for n in
         'AW DW VD byte_cnt fp_dout gamma_en vid_ccnt vid_de_h vid_de_v vid_fclks vid_hcnt vid_htime vid_int vid_pix '
         'vid_pixrep vid_vcnt vid_vtime vid_vtime_hdmi'.split()}
# upstream's buttons and reset beside the ports BUTTONS and RESET: Verilog is case sensitive
CASE = {(V, 'buttons'), (V, 'reset')}
# the cartridge RAM's shared loop variable: the loops unroll and nothing else reads it
LOOPS = {('a5_tdp', 'i')}
# "TAG name": hps_io's ports are wider than upstream's nets (the core reads 14, 8 and 13 bits of them); the aspect code
# puts 12-bit constants and the 2-bit ar in the framework's 13-bit ports: nothing is lost, bit 12 is 0 as wanted
WIDTH = {(V, 'WIDTHEXPAND ' + n) for n in ('status', 'ioctl_index', 'ioctl_addr', 'VIDEO_ARX', 'VIDEO_ARY')} | {
    (V, 'WIDTHTRUNC VIDEO_ARX'), (V, 'WIDTHTRUNC VIDEO_ARY')}       # !ar tests both bits
# read by nobody: upstream's spare nets, the framework RAM's second clock and its INIT (a5_dpram refuses a file)
RAM = 'de25/rtl/ram_a5.sv'
UNREAD = {(V, 'UNUSEDSIGNAL ' + n) for n in ('status', 'forced_scandoubler', 'clksys_ntsc', 'pll_locked')} | {
    (RAM, 'UNUSEDSIGNAL clock_b'), (RAM, 'UNUSEDPARAM INIT')}
# altera_syncram's ports of the mode not used, in two modules this core does not use; pll.sv's counter has a start value
RAMS = {(RAM, 'PINMISSING ' + n) for n in ('clock1', 'address_b', 'q_a', 'q_b')}
START = {('de25/rtl/pll.sv', 'PROCASSINIT por')}
# GHDL: ram_a5.vhd's Verilog half, which Verilator and yosys then read
UNBOUND = {('de25/rtl/ram_a5.vhd', 'a5_dpram')}
ALLOW = {'ghdl': UNBOUND, 'verilator': OPEN | CASE | WIDTH | UNREAD | RAMS | START, 'slang': EARLY, 'check': LOOPS}
outputs = set(re.findall(r'(?m)^\s*output\s+(?:reg|wire|logic)?\s*(?:\[[^]]*\]\s*)?(\w+)', open('sys/hps_io.sv').read()))
bad = []


def judge(mode, f, name, text, tag=''):
    for key in ((f, '%s %s' % (tag, name)), (f, name)):
        if key in ALLOW[mode]:
            seen[mode].add(key)
            return
    bad.append('%s: %s' % (mode, text))


def read(log):
    """A log, with the planted copy of vc4000.sv under the file's own name, however the tool writes its path."""
    return re.sub(r'[^\s:]*/fault/vc4000\.sv', V, open('%s/%s' % (O, log), errors='replace').read())


def target(f, ln):
    """The net a line of the core assigns: a width message about an expression names only its parts."""
    m = re.match(r'\s*assign (\w+) *=', open(f).read().splitlines()[int(ln) - 1])
    return m and m.group(1)


seen = {mode: set() for mode in ALLOW}
for f, text in re.findall(r'^([^\s:]+):\d+:\d+:(?:warning|error): (.*)$', open(O + '/core_nl.err').read(), re.M):
    m = re.search(r'of component "(\w+)" is not bound', text)
    if not text.startswith('(in default configuration'):
        judge('ghdl', f, m.group(1) if m else '', '%s: %s' % (f, text))
for log in ('top.log',):
    msgs = re.findall(r'^%(Warning|Error)(?:-(\w+))?: (?:([^\s:]+):(\d+):\d+: )?(.*)$', read(log), re.M)
    if log == 'top.log' and not msgs:
        bad.append('verilator said nothing')    # sys/ always has warnings under -Wall
    for kind, tag, f, ln, text in msgs:
        if 'Exiting due to' in text:
            continue
        mine = bool(CORE.match(f))
        if tag == 'PINMISSING' and f == V and re.search(r"'(\w+)'", text).group(1) in outputs:
            continue        # an open output
        name = re.search(r"'([^']+)'", text)
        name = (tag.startswith('WIDTH') and mine and f == V and target(V, ln)) or (name.group(1) if name else '')
        if kind == 'Error' or tag in ANYWHERE or mine:
            judge('verilator', f, name, '%s %s:%s: %s' % (tag or kind, f, ln, text[:200]), tag)
    print('vc4000_elab: %s, %d messages' % (log, len(msgs)))
log = read('slang.log')
if 'Top level design units' not in log:
    bad.append('slang did not elaborate')
for f, text in re.findall(r'^(?:([^\s:]+):\d+: )?ERROR: (.*)$', log, re.M):
    if not text.startswith('Design elaboration failed'):
        m = re.match(r"identifier '(\w+)' used before its declaration", text)
        judge('slang', f, m.group(1) if m else '', '%s: %s' % (f, text))
log = read('check.log')
if not re.search(r'Found and reported \d+ problems', log):
    bad.append('yosys check did not run: ' + (re.findall(r'^.*ERROR.*$', log, re.M) or ['no error line'])[0])
for text in re.findall(r'^Warning: ((?:Wire|multiple|found logic loop|Drivers).*)$', log, re.M):
    m = re.match(r'(?:multiple conflicting drivers for|Wire) (\w+)\S*\.\\(\S+)', text)
    judge('check', *(m.groups() if m else ('', '')), text)
print('vc4000_elab: check, %s' % (re.findall(r'Found and reported \d+ problems', log) or ['no verdict'])[-1])
for mode in ALLOW:
    bad += ['%s: allowance not needed: %s %s' % ((mode,) + x) for x in sorted(set(ALLOW[mode]) - seen[mode])]
for b in bad[:80]:
    print('FAIL ' + b)
print('vc4000_elab: %s, %d findings' % ('FAIL' if bad else 'PASS', len(bad)))
sys.exit(1 if bad else 0)

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Verilator's lint of de25_top (tb/de25/x68k_elab.sh), the messages about the X68000 core's own files.

usage: python3 -I tb/de25/x68k_elab_check.py lint.log
Each message below must be allowed by its file and name. An operand that a wider operator extends (WIDTHEXPAND on an
"Operator") loses nothing and is not listed; a net narrower than the output that drives it is. UNOPTFLAT looks at whole
words: yosys looks for loops bit by bit instead (x68k_elab.sh). Exit 1 on a finding."""
import re, sys

CORE = re.compile(r'^%Warning-(WIDTHTRUNC|WIDTHEXPAND|WIDTHCONCAT|UNDRIVEN|LATCH|PINMISSING): (?:\S*/(?:fault|m)/)?((?:X68000\.sv|rtl/|de25/rtl/)[^:]*):\d+:\d+: (.*)')
ALLOW = [   # file, message, reason: all are upstream's lines
    ('rtl/FX68K/fx68k.sv', r"Operator ASSIGN expects 4 bits on the Assign RHS, but Assign RHS's VARREF 'i' ", 'a loop index of 15 to 0'),
    ('rtl/xe1ap.v', r"Operator ASSIGNDLY expects 2 bits .*SUB generates 32 or 3 bits", 'cycle_count - 1 where cycle_count is 1 to 3 (proto_speed >= cycle_count)'),
    ('X68000.sv', r"Input port connection 'status_menumask' expects 16 bits", 'three items are hidden by it; the rest is 0'),
    ('X68000.sv', r"Input port connection 'info' expects 8 bits", 'texts 1 to 12'),
    ('X68000.sv', r"Output port connection 'sd_buff_addr' expects 14 bits", 'sectors of 512 bytes'),
    ('X68000.sv', r"Output port connection 'img_readonly' expects 1 bits", 'hps_io gives one flag, for the image mounted last'),
    ('X68000.sv', r"Output port connection 'ioctl_index' expects 16 bits", 'the lower 8 bits: menu entry and file type'),
    ('X68000.sv', r"Output port connection 'ioctl_addr' expects 27 bits", 'boot.rom has 1 MB'),
    ('X68000.sv', r"Output port connection 'ps2_key' expects 11 bits", 'nothing reads this net'),
    ('X68000.sv', r"Output port connection 'joystick_[01]' expects 32 bits", 'the menu string defines 8 buttons'),
    ('X68000.sv', r"Input port connection 'joystick_0' expects 32 bits", 'XE1AP reads the lower 16'),
    ('X68000.sv', r"Input port connection 'SCALE' expects 3 bits", 'the menu has four choices'),
    ('X68000.sv', r"Bit extraction of (array|var)\[7:0\] requires 3 bit index, not 4 bits", 'a loop index of 0 to 7'),
]
# Open inputs of hps_io, as upstream leaves them (Quartus grounds them): functions the core does not use.
OPEN = set("""joystick_1_rumble joystick_2_rumble joystick_3_rumble joystick_4_rumble joystick_5_rumble
joystick_1_ffb joystick_2_ffb joystick_3_ffb joystick_4_ffb joystick_5_ffb joystick_0_rumble joystick_0_ffb ps2_kbd_led_status ps2_kbd_led_use
video_rotated new_vmode status_in status_set sd_blk_cnt ioctl_upload_req ioctl_upload_index ioctl_din save_idle EXT_BUS""".split())
# Ports of the RAM primitive that the operation mode given there does not use (de25/rtl/ram_a5.sv, the framework's file).
RAM_OPEN = {'clock1', 'address_b', 'q_b', 'q_a'}


def main():
    lines, bad, used = open(sys.argv[1], errors='replace').read().split('\n'), 0, set()
    for i, line in enumerate(lines):
        m = CORE.match(line)
        if not m:
            continue
        kind, name, text = m.groups()
        if kind == 'WIDTHEXPAND' and re.match(r"Operator ", text):
            continue
        if kind == 'WIDTHTRUNC' and re.match(r"Logical operator \w+ expects 1 bit", text):
            continue       # a vector tested for not being zero
        if kind == 'PINMISSING':
            pin = re.search(r"missing pin: '(\w+)'", text).group(1)
            if name == 'de25/rtl/ram_a5.sv' and pin in RAM_OPEN:
                continue
            near = ' '.join(lines[i + 1:i + 6])
            port = re.search(r'\|\s*(input|output|inout)\b', near)
            if not port:
                print('FAIL x68k_elab_check: no port line for %s' % line); bad = 1; continue
            if port.group(1) == 'output' or name == 'X68000.sv' and 'hps_io.sv' in near and pin in OPEN:
                continue
        hit = [n for n, a in enumerate(ALLOW) if a[0] == name and re.match(a[1], text)]
        if hit:
            used.update(hit)
            continue
        print('FAIL verilator ' + line[:260])
        bad = 1
    for n, a in enumerate(ALLOW):
        if n not in used and '/fault/' not in ''.join(lines):
            print('FAIL x68k_elab_check: the allowance for %s "%s" is not used' % a[:2]); bad = 1
    sys.exit(bad)


main()

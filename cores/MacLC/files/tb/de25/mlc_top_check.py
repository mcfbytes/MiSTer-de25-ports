#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges one log of tb/de25/mlc_top.sh.  usage: mlc_top_check.py verilator|slang|check|loops LOG
An allowance is one file and one name; one that is not needed any more is a failure too."""
import re
import sys

CORE = re.compile(r'(MacLC\.sv|rtl/|de25/rtl/)')

# inputs left open in upstream's text too; Quartus ties them low, which is what they mean here
OPEN_INPUTS = {('MacLC.sv', n) for n in
               ['joystick_%d_%s' % (i, k) for i in range(6) for k in ('rumble', 'ffb')] +
               ['ps2_kbd_clk_in', 'ps2_kbd_data_in', 'ps2_mouse_clk_in', 'ps2_mouse_data_in', 'video_rotated', 'new_vmode',
                'gamma_bus', 'status_in', 'status_set', 'sd_blk_cnt', 'ioctl_upload_req', 'ioctl_upload_index', 'ioctl_din',
                'EXT_BUS', 'save_idle']}                 # all of hps_io; gamma_bus and EXT_BUS are inout; sd_blk_cnt 0 is one block a request
OPEN_INPUTS |= {('rtl/ncr5380.sv', 'sys_rst')}             # of the two disks: it clears the CD player's settings only
OPEN_INPUTS |= {('rtl/dataController_top.sv', 'rxd_b')}     # the SCC's second port has no connector on either board
# written as `.name()` upstream; every one is an output of its module
EMPTY_OUTPUTS = {(f, n) for f, names in {
    'MacLC.sv': 'E VGA_DE a_dout bg_n cd_io_wr', 'rtl/dataController_top.sv': 'dbg_scsi3 phi2_ref nmi_680x0 dbg_cen dbg_pb_out dbg_pc_out',
    'rtl/tg68k/tg68k.v': 'clr_berr', 'rtl/floppy.v': 'amark amark_cyl amark_head amark_sector', 'rtl/scc.v': 'o_ck_uart',
    'rtl/ncr5380.sv': 'dbg_cmd dbg_hs dbg_hs2 dbg_mounted dbg_phase dbg_ring dbg_selsnap dbg_wrfb dbg_wrsnap dbg_wrstall',
    'rtl/swim.v': 'wrCommitAddr wrCommitDone wrSdAddr wrSdBufAddr wrSdBufData wrSdBufWr wrSdData wrSdReq wrSecAddr wrSecNum '
                  'wrSecValid'}.items() for n in names.split()}
# the framework's names used above their declaration (parameters in port lists, inout helpers); not this core's to change
EARLY = {('sys/' + f, n) for f, names in {
    'hps_io.sv': 'AW DW VD byte_cnt fp_dout gamma_en vid_ccnt vid_de_h vid_de_v vid_fclks vid_hcnt vid_htime vid_int '
                 'vid_pix vid_pixrep vid_vcnt vid_vtime vid_vtime_hdmi'}.items() for n in names.split()}
# a5_tdp's integer is the index of for loops in two always blocks; the loops unroll and nothing else reads it
LOOPS = {('a5_tdp', 'i')}

# upstream's narrow connections: (file, the message, why nothing is lost)
NARROW = [('rtl/cd_audio.sv', "ASSIGNW expects 10 bits.*ADD generates 12", 'at most 61 x 8 + 2'),
          ('rtl/cd_audio.sv', "ASSIGNDLY expects 9 bits.*ADD generates 10", 'at most 4 + 60 x 8 + 7'),
          ('rtl/cd_audio.sv', "ASSIGNDLY expects 7 bits.*COND generates 8", 'a track number, held to 98 or 99 in the same line'),
          ('rtl/scsi.v', "ASSIGNW expects 23 bits.*SHIFTR generates 32", '32 bits shifted right by 9'),
          ('rtl/scsi.v', "ASSIGNW expects 9 bits.*SHIFTR generates 17", '17 bits shifted right by 9'),
          ('rtl/scsi.v', "ASSIGNW expects 7 bits.*COND generates 10", 'the number of descriptors, 61 at most'),
          ('rtl/scsi.v', "ASSIGNW expects 9 bits.*COND generates 10", 'the byte address of a table of 492 at most'),
          ('rtl/scsi.v', "ASSIGN expects 8 bits.*OR generates 12", 'two decimal digits of a number below 100'),
          ('rtl/egret/egret_wrapper.sv', "ASSIGNW expects 8 bits.*SUB generates 9", '0 to 255 wherever it is used (pram_region_wr)'),
          ('rtl/swim.v', "VARREF 'ism_error' generates 8 bits", 'a debug copy of the three bits that exist'),
          ('rtl/swim.v', "ASSIGNW expects 32 bits.*REPLICATE generates 37", 'a debug word: five zeros too many at its top'),
          ('rtl/swim.v', r"array\[1:0\] requires 1 bit index, not 2", 'the level less one, 0 or 1 where it is not empty'),
          ('rtl/ncr5380.sv', "ASSIGNDLY expects 8 bits.*VARREF 'wdata' generates 16", 'eight-bit registers on the low byte'),
          ('rtl/addrController_top.v', "ASSIGNDLY expects 24 bits.*VARREF 'cpuAddr' generates 32", 'the machine has 24 address lines'),
          ('MacLC.sv', "'status' expects 128 bits.*'status' generates 32", 'the menu ends at bit 31 without the Ethernet lines'),
          ('MacLC.sv', "'ioctl_index' expects 16 bits.*'dio_index' generates 8", 'one entry, F0'),
          ('MacLC.sv', "'ioctl_addr' expects 27 bits.*'ioctl_addr' generates 25", 'a ROM of 512 KB'),
          ('MacLC.sv', "'addr' expects 24 bits.*'sdram_addr_q' generates 25", 'its two top bits are constants 0')]
# messages without a net's name, by file
PLAIN = {(f, 'CASEINCOMPLETE') for f in ('rtl/egret/egret_wrapper.sv', 'rtl/ps2_kbd.sv', 'rtl/maclc_v8_video.sv')}   # clocked: they hold
PLAIN |= {('rtl/swim.v', 'COMBDLY'), ('rtl/floppy.v', 'COMBDLY')}                 # combinational blocks written with <=
PLAIN |= {('rtl/scc.v', 'MISINDENT')}                                             # the CTS latch loads on every cep, on both boards
PLAIN |= {('rtl/scsi.v', 'UNSIGNED')}                                             # a one-sector ring in the disks without the Toolbox
# written by the clocked block and by an initial one, or different fields of one structure
FIELDS = {('rtl/dataController_top.sv', 'resetDelay')}
# upstream's resets that also gate a clocked block or feed a synchronous reset
RESETS = {('MacLC.sv', 'n_reset'), ('rtl/swim.v', '__Vcellinp__sw___reset'), ('rtl/floppy_track_encoder.v', '__Vcellinp__enc__rst'),
          ('rtl/floppy_track_encoder.v', 'state'), ('rtl/scc.v', 'reset'), ('rtl/scc.v', 'reset_a'), ('rtl/scc.v', 'reset_b')}

def harmless(what, text):
    """Widening with zeros, but not a net narrower than the output that drives it; a vector tested for not being zero."""
    return (what == 'WIDTHEXPAND' and 'Output port connection' not in text) or \
        (what == 'WIDTHTRUNC' and re.match(r'Logical operator (LOGNOT|LOGAND|LOGOR|COND|IF|GENIF) expects 1 bit', text) is not None)


mode, log = sys.argv[1], open(sys.argv[2], encoding='utf-8', errors='replace').read()
bad, used, allow, joined = [], set(), set(), set()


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
        elif core and what not in ('PROCASSINIT', 'SIMILARNAME', 'VARHIDDEN', 'IMPORTSTAR', 'BLKSEQ', 'GENUNNAMED', 'EOFNEWLINE'):   # style, not nets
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
    # joined, the hierarchy may show a bit without a driver or with two that no module shows by itself
    for text in re.findall(r'^Warning: ((?:Wire|multiple|Drivers).*)$', log, re.M):
        m = re.match(r'Wire emu\.\\(hps_io|hps_io\.video_calc|dataController\.s)\.(\w+)(?: \[\d+\])? is used but has no driver', text)
        if not m or m.group(2) not in {n for _, n in OPEN_INPUTS}:      # the open inputs of hps_io and of the SCC, as above
            joined.add(re.sub(r'\[\d+\]', '[]', text))
    bad += sorted(joined)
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
for b in bad[:300]:
    print('FAIL mlc_top %s: %s' % (mode, b))
print('%s mlc_top %s: %d findings' % ('FAIL' if bad else 'ok  ', mode, len(bad)))
sys.exit(1 if bad else 0)

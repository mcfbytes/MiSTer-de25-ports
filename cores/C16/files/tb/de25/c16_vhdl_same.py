#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25-Nano's copy of an upstream VHDL file (VHDL has no conditional text), from the VIC20 port, whose original is the
# same file: de25/rtl/c1530_a5.vhd must be rtl/c1530.vhd with exactly the replacements below, and that must be upstream's.
# Line ends are LF in the copy. The reasons are in de25/NOTES.md, "The VHDL copies". python3 and git only.
# usage: tb/de25/c16_vhdl_same.py [--write] [BASE]   (--write makes the copies again; BASE default 0f48b99)
import os
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
args = [a for a in sys.argv[1:] if a != '--write']
WRITE, BASE = '--write' in sys.argv, args[0] if args else '0f48b99'
bad = edits = copies = 0


def fail(msg):
    global bad
    bad += 1
    print('FAIL ' + msg)


class F:
    def __init__(s, src, dst, what):
        s.src, s.dst = src, dst
        with open(src, 'rb') as fh:
            raw = fh.read()
        if subprocess.run(['git', 'show', '%s:%s' % (BASE, src)], stdout=subprocess.PIPE, check=True).stdout != raw:
            fail('%s is not %s\'s text' % (src, BASE))
        s.t = raw.decode('utf-8').replace('\r\n', '\n')
        s.head = '-- %s: %s for Quartus Prime Pro (the DE25-Nano build).\n-- %s\n' % (dst, src, what)

    def r(s, a, b, n=1):                 # every one of the N places that read A reads B
        global edits
        if s.t.count(a) != n:
            sys.exit('FAIL %s: %d of %r, wanted %d' % (s.src, s.t.count(a), a[:80], n))
        s.t = s.t.replace(a, b)
        edits += 1

    def cut(s, a, b, new=''):            # the text from A to the end of the next B becomes NEW
        global edits
        if s.t.count(a) != 1 or b not in s.t[s.t.index(a):]:
            sys.exit('FAIL %s: %r is not there once' % (s.src, a[:80]))
        i = s.t.index(a)
        s.t = s.t[:i] + new + s.t[s.t.index(b, i) + len(b):]
        edits += 1

    def first(s, a, b):                  # the text from A to the file's end moves before B
        global edits
        if s.t.count(a) != 1 or s.t.count(b) != 1:
            sys.exit('FAIL %s: %r or %r is not there once' % (s.src, a[:80], b[:80]))
        i = s.t.index(a)
        s.t = (s.t[:i].rstrip('\n') + '\n').replace(b, s.t[i:].strip('\n') + '\n\n' + b)
        edits += 1

    def save(s):
        global copies
        copies += 1
        if WRITE:
            with open(s.dst, 'w', encoding='utf-8', newline='') as fh:
                fh.write(s.head + s.t)
        with open(s.dst, encoding='utf-8', newline='') as fh:
            if fh.read() != s.head + s.t:
                fail('%s is not %s with the edits here' % (s.dst, s.src))
            else:
                print('ok   %s' % s.dst)


W = 'The changes and their reasons: de25/NOTES.md, "The VHDL copies"; tb/de25/c16_vhdl_same.py checks them.'

# ---- the tape player: only its FIFO, an scfifo of 64 x 8 without show-ahead
f = F('rtl/c1530.vhd', 'de25/rtl/c1530_a5.vhd', W)
f.r('LIBRARY altera_mf;\nUSE altera_mf.all;\n\n', '')
f.cut('ARCHITECTURE SYN OF tap_fifo IS\n', 'END SYN;', '''ARCHITECTURE A5 OF tap_fifo IS

	COMPONENT snes_fifo_a5
	GENERIC (WIDTH : INTEGER; WIDTHU : INTEGER);
	PORT (
			clock	: IN STD_LOGIC ;
			aclr	: IN STD_LOGIC ;
			sclr	: IN STD_LOGIC ;
			data	: IN STD_LOGIC_VECTOR (WIDTH-1 DOWNTO 0);
			wrreq	: IN STD_LOGIC ;
			rdreq	: IN STD_LOGIC ;
			q	: OUT STD_LOGIC_VECTOR (WIDTH-1 DOWNTO 0);
			empty	: OUT STD_LOGIC ;
			full	: OUT STD_LOGIC ;
			usedw	: OUT STD_LOGIC_VECTOR (WIDTHU-1 DOWNTO 0)
	);
	END COMPONENT;

	SIGNAL fifo_q	: STD_LOGIC_VECTOR (7 DOWNTO 0);
	SIGNAL fifo_empty	: STD_LOGIC ;
	SIGNAL q_reg	: STD_LOGIC_VECTOR (7 DOWNTO 0) := (OTHERS => '0');

BEGIN
	empty <= fifo_empty;
	q     <= q_reg;

	-- the FIFO shows its next word; the register gives the original's delay (lpm_showahead OFF)
	fifo : snes_fifo_a5
	GENERIC MAP (WIDTH => 8, WIDTHU => 6)
	PORT MAP (
		clock => clock,
		aclr => aclr,
		sclr => '0',
		data => data,
		wrreq => wrreq,
		rdreq => rdreq,
		q => fifo_q,
		empty => fifo_empty,
		full => full,
		usedw => OPEN
	);

	PROCESS(clock) BEGIN
		IF rising_edge(clock) THEN
			IF rdreq = '1' AND fifo_empty = '0' THEN
				q_reg <= fifo_q;
			END IF;
		END IF;
	END PROCESS;

END A5;''')
# `entity work.tap_fifo` must be analysed before c1530 uses it: the FIFO moves to the top
f.first('\nLIBRARY ieee;\nUSE ieee.std_logic_1164.all;\n\nENTITY tap_fifo IS\n', 'library ieee;\n')
f.save()

print('%s: c16_vhdl_same, %d copies, %d edits (base %s)' % ('FAILED' if bad else 'PASSED', copies, edits, BASE))
sys.exit(1 if bad else 0)

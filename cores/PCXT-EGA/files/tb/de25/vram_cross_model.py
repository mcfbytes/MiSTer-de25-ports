#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/vram_read_cross.sv's timing, register for register, as event times in Python: random phases, both video rates,
# read requests with gaps, the first flop free to miss an edge, and the bounds of PCXT-EGA_DE25.sdc. The bench of the
# Verilog itself is tb/de25/pcxtega_vram.sh.   usage: python3 -I tb/de25/vram_cross_model.py
import random, sys
random.seed(1)
TR, RAM_CO, SETUP = 10.0, 3.0, 0.5                          # ns: clk_ram, the RAM's and a flop's share
worst = {}
bad = reads = 0
for name, tv in (('28.636 MHz', 1000 / 28.636364), ('25.2 MHz', 1000 / 25.2)):
    room, still = 1e9, 1e9
    for run in range(400):
        ph, p_req = random.uniform(0, TR), random.choice((1.0, 0.5, 0.125))
        turn_dly, addr_dly, data_dly = random.uniform(0, 5), random.uniform(0, 10), random.uniform(0, 12)
        slot_wr = {0: [], 1: []}                             # when each slot was written, and by which read
        hold_wr = {0: [], 1: []}
        turn, want = 0, []
        for n in range(200):
            t = n * tv
            if random.random() < p_req:
                turn ^= 1
                slot_wr[turn].append((t, n))
                # turn reaches turn_s[0]; an edge inside the flop's window may take it or miss it
                k = int((t + turn_dly - ph) // TR) + 1
                if ph + k * TR - (t + turn_dly) < SETUP and random.random() < 0.5:
                    k += 1
                # turn_s[0] at k, turn_s[1] k+1, ram_addr k+2, the RAM's data after k+3, hold at k+4
                take, hold = ph + (k + 2) * TR, ph + (k + 4) * TR
                hold_wr[turn].append((hold, n))
                want.append((n, turn, take, hold))
        for n, s, take, hold in want:
            reads += 1
            t_wr = n * tv
            nxt = [w for w, m in slot_wr[s] if m > n]
            still = min(still, take - (t_wr + addr_dly) - SETUP, (nxt[0] - take) if nxt else 1e9)
            # the slot must be this read's when ram_addr takes it
            bad += not (t_wr + addr_dly + SETUP <= take and (not nxt or nxt[0] > take))
            # q_second is taken at the end of clock n+2 (the edge that starts n+3), and stands until then
            use = (n + 2) * tv
            room = min(room, use - (hold + data_dly) - SETUP)
            later = [h for h, m in hold_wr[s] if m > n]
            bad += not (hold + data_dly + SETUP <= use and (not later or later[0] > use + tv - 1e-9 or later[0] > use))
    print('%s: %.1f ns to spare for the data, %.1f ns for the address' % (name, room, still))
print('vram_cross_model: %s, %d reads, %d bad' % ('FAILED' if bad else 'PASSED', reads, bad))
sys.exit(bool(bad))

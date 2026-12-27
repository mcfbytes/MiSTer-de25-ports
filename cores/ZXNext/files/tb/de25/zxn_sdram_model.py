#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/mister/sdram.sv against de25/rtl/sdram_a5.sv, both transcribed by hand to one step per 112 MHz clock, each with its
# own master (the Z80: random fetch, read, write and idle cycles; or the DMA, memory to memory, in its 2, 3 and 4 clock cycles; WAIT as
# t80na, dma.vhd and zxnext.vhd use it) and one Layer 2 stream. Checks: the clock at which each bus cycle ends, the bytes read and written,
# every Layer 2 byte at its deadline and the 112 MHz clocks it has to spare, and for the DE25 the chip's times in clocks.
# A transcription, not a simulation of the RTL: zxn_sdram.sh does that (de25/NOTES.md, "Owed before the first build").
# usage: python3 -I tb/de25/zxn_sdram_model.py [CYCLES] [--gap0] [--fill0]
#   --gap0 starts a refresh in any clock, --fill0 reads a line that is not full: planted faults, both must be found
import random
import sys
N = int(next((a for a in sys.argv[1:] if a.isdigit()), '3000'))
RF = 8


def init_byte(a):
    return (a * 7 + (a >> 8) * 13 + (a >> 13) * 29) & 255


class Mem(dict):
    def __missing__(self, k):
        return init_byte(k)


class Sd:
    """both controllers; new: the DE25's. step(pins) works from the values before the edge, as non-blocking text does"""
    def __init__(self, new):
        self.new, self.mem, self.t = new, Mem(), 0
        self.state = self.rf = self.olda = self.oldb = self.early = 0
        self.wait = self.we = self.ram = self.ch0 = self.ch1 = self.a = self.data = 0
        self.la = self.lb = None
        self.da, self.db = [0] * 4, [0] * 4
        self.ado = self.bdo = self.reg = self.adir = self.bdir = self.afill = self.bfill = self.fb = self.fh = 0
        self.store = None
        self.pipe = {}
        self.act = self.ref = -99
        self.err, self.gap, self.lref, self.nref, self.bt = [], 0, 0, 0, 0

    def outs(self):
        by = (self.reg >> 8) & 255 if self.fb else self.reg & 255
        return (by if self.adir else self.ado, by if self.bdir else self.bdo, self.wait)

    def activate(self):
        if self.new and self.t - self.act < 8:
            self.err.append('ACTIVE %d after ACTIVE' % (self.t - self.act))
        if self.new and self.t - self.ref < RF + 1:
            self.err.append('ACTIVE %d after REFRESH' % (self.t - self.ref))
        self.act = self.t

    def refresh(self):
        if self.t - self.act < 8 or self.t - self.ref < (RF + 1 if self.new else 8):
            self.err.append('REFRESH too soon')
        self.gap = max(self.gap, self.t - self.lref)
        self.lref = self.ref = self.t
        self.nref += 1

    def cas(self):                                   # READ or WRITE leaves the registers at this edge
        if self.we:
            self.mem[self.a] = self.data
        else:
            w = self.a & ~1
            for k, x in enumerate((w, w ^ 2)):       # a burst of two wraps inside its four bytes
                self.pipe[self.t + (4 if self.new else 3) + k] = self.mem[x] | self.mem[x + 1] << 8

    def step(self, aa, areq, ard, adi, ba, breq):
        s = self
        st, rf, wait, ram, ch0, ch1, a = s.state, s.rf, s.wait, s.ram, s.ch0, s.ch1, s.a
        adir, bdir, afill, bfill, fh, reg = s.adir, s.bdir, s.afill, s.bfill, s.fh, s.reg
        da, db, oldb, store, we = s.da[:], s.db[:], s.oldb, s.store, s.we
        by = s.outs()
        rfn = min(rf + 1, 511)
        edge = areq and not s.olda
        fetch = ard or s.la != aa >> 2
        ago = (edge and (fetch or rf >= 256)) or wait
        bnew = oldb != breq
        bsame = s.lb == ba >> 2
        odd = s.t & 1 if s.new and '--gap0' not in sys.argv else 1
        full = 510 if s.new and '--gap0' not in sys.argv else 511
        if s.new and s.ram and st == 3 or not s.new and s.ram and st == 3:
            s.cas()
        if not s.new and st == 1:                    # the DE10's command comes a clock after the request
            s.activate() if s.ram else s.refresh()
        waitn, stn = wait, st
        if edge and not s.new:
            if rf >= 256 or fetch:
                waitn = 1
            else:
                s.ado = da[aa & 3]
        if bnew and bsame and not (s.new and (bdir or bfill) and '--fill0' not in sys.argv):
            s.oldb = breq
            s.bdo, s.bt = db[ba & 3], s.t + 1
        if st == 0:
            tb = bnew and not bsame
            ta = not tb and ago and (fetch or odd)
            tr = not tb and not ago and rf >= full and odd
            s.we, s.ram, s.ch0, s.ch1 = int(bool(ta and ard)), int(bool(tb or (ta and fetch))), int(bool(ta)), int(tb)
            if tb:
                s.oldb, s.a, s.lb = breq, ba, ba >> 2
            elif ta:
                s.a, s.data = aa, adi
                s.la = None if ard else aa >> 2
            elif tr:
                rfn = 0
            s.early = int(tr and rf == 510)
            if tb or ta or tr:
                stn = 1
                if s.new:
                    s.activate() if s.ram else s.refresh()
        else:
            stn = 0 if st == (7 if ram or not s.new else RF) else st + 1
        if s.new:
            s.adir = s.bdir = 0
            s.afill, s.bfill = adir, bdir
            if adir:
                s.ado = by[0]
                s.da[fh:fh + 2] = [reg & 255, reg >> 8]
            if bdir:
                s.bdo = by[1]
                s.db[fh:fh + 2] = [reg & 255, reg >> 8]
            if afill:
                s.da[2 - fh:4 - fh] = [reg & 255, reg >> 8]
            if bfill:
                s.db[2 - fh:4 - fh] = [reg & 255, reg >> 8]
        elif store:
            (s.db if store[0] else s.da)[store[1]:store[1] + 2] = [reg & 255, reg >> 8]
            s.store = None
        if st == (8 if s.early else 7) and not ram:
            rfn = 0
        if st == 7:
            s.bt = s.t + 1 if ch1 else s.bt           # the edge from which Layer 2's byte can be taken
            w = [reg & 255, reg >> 8]
            if ch0:
                waitn = 0
                if not ram:
                    s.ado = da[a & 3]
                elif we:
                    s.ado = s.data
                elif not s.new:
                    s.ado, s.da[a & 2:(a & 2) + 2], s.store = w[a & 1], w, (0, 2 - (a & 2))
            if ch1 and not s.new:
                s.bdo, s.db[a & 2:(a & 2) + 2], s.store = w[a & 1], w, (1, 2 - (a & 2))
            if s.new:
                s.adir, s.bdir, s.fb, s.fh = int(ch0 and ram and not we), ch1, a & 1, a & 2
            s.ch0 = s.ch1 = 0
        if edge and s.new:
            if rf >= 256 or fetch:
                waitn = 1
            else:
                s.ado = da[aa & 3]
        s.olda, s.rf, s.wait, s.state = areq, rfn, waitn, stn
        s.reg = s.pipe.pop(s.t, 0xEEEE)
        s.t += 1


class Cpu:
    """fetch M, read R, write W, idle I. Times are 112 MHz clocks; the clock of P clocks rises at t % P == 0"""
    def __init__(self, P, prog):
        self.P, self.prog, self.pc, self.T, self.ts, self.log, self.ends = P, prog, 0, 1, 0, [], []
        self.mreq = self.rd = self.wr = self.cnt = self.reqd = self.swait = 0
        self.max = {4: 0, 8: 1, 16: 3, 32: 7}[P]

    def pins(self):
        k, ad, d = self.prog[self.pc]
        req = self.mreq and self.cnt == self.max and (self.rd or self.wr)
        return ad, int(bool(req and not self.reqd)), int(not self.rd), d, req

    def step(self, t, wait, di):
        k = self.prog[self.pc][0]
        req, reqt = self.pins()[4], self.pins()[1]
        rise, fall = t % self.P == 0, t % self.P == self.P // 2
        w = wait or self.swait
        T, mreq, rd = self.T, self.mreq, self.rd
        if rise:
            self.ts += 1
            if T == 2 and w and k != 'I':
                pass
            elif T == {'M': 4, 'R': 3, 'W': 3, 'I': 1}[k]:
                self.pc, self.T = self.pc + 1, 1
                self.ends.append(t)
            else:
                if T == 2 and k == 'M':
                    self.log.append(di)
                    self.mreq = self.rd = 0
                self.T += 1
        if fall and k != 'I':
            if T == 1:
                self.mreq, self.rd = 1, int(k != 'W')
            if T == 2 and k == 'W':
                self.wr = 1
            if T == 3 and k != 'M':
                if k == 'R':
                    self.log.append(di)
                self.mreq = self.rd = self.wr = 0
        if t % 4 == 0:                               # CLK_28
            self.reqd = int(bool(req))
            self.swait = int(self.P == 4 and reqt and rd)
        if t % 4 == 2:                               # its falling edge
            self.cnt = 0 if not mreq else min(self.cnt + 1, self.max)


class Dma:
    """dma.vhd between memory and memory: T is its READ_n or WRITE_n, R bus cycles and W ones in turn, L clocks each"""
    def __init__(self, P, prog, L):
        self.P, self.prog, self.L, self.pc, self.T, self.ts, self.log, self.ends = P, prog, L, 0, 0, 0, [], []
        self.rds = self.wrs = self.wns = self.dn = self.dp = self.cnt = self.reqd = self.swait = 0
        self.max = {4: 0, 8: 1, 16: 3, 32: 7}[P]

    def pins(self):
        k, ad, _ = self.prog[self.pc]
        ext = self.P == 8 and self.T == 4            # dma_rw_extend
        rds, wrs = self.rds or (ext and k == 'R'), self.wrs or (ext and k == 'W')
        self.mreq, self.rd = int(bool(rds or wrs)), int(bool(rds and k == 'R'))
        req = self.mreq and self.cnt == self.max and (self.rd or (wrs and k == 'W'))
        return ad, int(bool(req and not self.reqd)), int(not self.rd), self.dp if self.P == 8 else self.dn, req

    def step(self, t, wait, di):
        k = self.prog[self.pc][0]
        _, reqt, _, _, req = self.pins()
        mreq, rd, go = self.mreq, self.rd, not (wait or self.swait)
        if t % self.P == self.P // 2:
            stop = go and self.T == 4                # dma_rw_cancel
            self.rds, self.wrs, self.wns = int(k == 'R' and not stop), int(k == 'W' and not stop), int(go)
            if k == 'R':
                self.dn = di
        if t % self.P == 0:
            self.ts += 1
            if k == 'R':
                self.dp = di
            if self.T < 4:
                self.T = 6 - self.L if self.T == 1 else self.T + 1
            elif self.wns:
                if k == 'R':
                    self.log.append(self.dp if self.P == 8 else self.dn)
                self.pc, self.T = self.pc + 1, 1
                self.ends.append(t)
        if t % 4 == 0:
            self.reqd = int(bool(req))
            self.swait = int(self.P == 4 and reqt and rd)
        if t % 4 == 2:
            self.cnt = 0 if not mreq else min(self.cnt + 1, self.max)


def copies(r, n):
    """the DMA's program: blocks of 1 to 64 bytes, each address going up, down or staying"""
    prog = []
    while len(prog) < n:
        src, dst, a, b = r.randrange(64, 0x3FFC0), r.randrange(64, 0x3FFC0), r.choice((1, 1, -1, 0)), r.choice((1, 1, -1, 0))
        for i in range(r.randrange(1, 65)):
            prog += [('R', src + i * a, 0), ('W', dst + i * b, 0)]
    return prog + [('R', 0, 0)]


def program(r, n):
    prog, ad = [('I', 0, 0)] * 2, 0x1000
    for _ in range(n):
        k = r.choice('MMMRWWI')
        ad = ad + 1 if r.random() < .5 else r.randrange(0x1000, 0x1200) if r.random() < .7 else r.randrange(0x40000)
        prog.append((k, ad & 0x3FFFF, r.randrange(256)))
    return prog + [('I', 0, 0)]


def layer2(r, mode):
    """(enable, address) for each pixel; bank 0x100000 up, which the CPU never writes"""
    x = 0
    while True:
        x += 256 if mode == 'column' else 1
        yield (r.random() > .1 if mode != 'off' else 0), 0x100000 | (x if r.random() < .9 else r.randrange(1 << 18)) & 0x3FFFF


bad, runs = 0, [(P, 0) for P in (4, 8, 16, 32)] + [(P, L) for P in (4, 8, 16, 32) for L in (2, 3, 4)]
for P, L in runs:                                    # L: 0 is the CPU, else the DMA's clocks for a bus cycle
    for mode in ('off', 'line', 'column'):
        res = []
        for new in (0, 1):
            prog = copies(random.Random(P + L), N) if L else program(random.Random(P), N)
            cpu, sd, l2, mem = Dma(P, prog, L) if L else Cpu(P, prog), Sd(new), layer2(random.Random(9), mode), Mem()
            want, last = [], 0
            for k, ad, d in prog[:-1]:
                if k in 'MR':
                    last = mem[ad]
                    want.append(last)
                if k == 'W':
                    mem[ad] = last if L else d
            t = late = pix = breq = 0
            ba, due, spare = 0, None, 99
            while cpu.pc < len(prog) - 1:
                ado, bdo, wait = sd.outs()
                p = cpu.pins()
                sd.step(p[0], p[1], p[2], p[3], ba, breq)
                cpu.step(t, wait, ado)
                if t % 16 == 0:                      # sc = 0: the byte of the last request is taken, the next one goes out
                    if due is not None:
                        pix += 1
                        late += bdo != init_byte(due)
                        spare = min(spare, t - sd.bt)
                    en, ba = next(l2)
                    due = ba if en else None
                    breq ^= int(en)
                t += 1
            right = cpu.log[:len(want)] == want and all(sd.mem[a] == mem[a] for a in mem)
            res.append((cpu.ts, right, late, pix, sd.gap, sd.nref, sd.err, cpu.ends, spare))
        o, n = res
        # the one case that is not the DE10's to the clock: the DMA at 28 MHz with Layer 2 along columns (NOTES, "SDRAM")
        same = n[7] == o[7] or (L and P == 4 and mode == 'column' and n[0] - o[0] <= o[0] * .0005)
        ok = n[1] and not n[2] and not n[6] and same and t / n[5] < 875 and n[4] < 4 * 875 and n[8] >= 0
        bad += not ok or not o[1] or o[2] != 0
        print('%-4s %s %4.1f MHz, Layer 2 %-6s clocks %d, %+d (%+.3f%%); bytes %s; Layer 2 late %d and %d of %d%s; refresh every %d clocks, %d at most %s' % (
            'ok' if ok else 'FAIL', 'DMA %d' % L if L else 'Z80  ', 112 / P, mode, o[0], n[0] - o[0], 100 * (n[0] / o[0] - 1), 'right' if n[1] and o[1] else 'WRONG', o[2], n[2], n[3],
            ', to spare %d and %d' % (o[8], n[8]) if n[3] else '', t // max(n[5], 1), n[4], n[6][:2] or ''))
print('%s: zxn_sdram_model, %d bus cycles a line' % ('FAILED' if bad else 'PASSED', N))
sys.exit(1 if bad else 0)

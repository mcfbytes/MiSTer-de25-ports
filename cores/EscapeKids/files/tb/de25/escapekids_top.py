#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Elaborates the DE25 build's real top (de25_top, emu, hps_io) with Icarus and runs escapekids_top_tb.sv on it, on made-up
ROM bytes. From JTFRAME's de25 target (ver/top/run.py).

usage: escapekids_top.py <scratch folder> [--elab] [--no-scaler] [--quick] [--ms N] [--bytes N]
Every net of the core must be declared before its use. --elab stops after that and the check of the two-port RAMs' clocks.
Needs iverilog, vvp and ghdl."""
import argparse, os, random, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
PRJ = os.path.dirname(os.path.dirname(HERE))
# the HPS port's own delays that give what was measured on the board from the core's side
DDR_READ, DDR_WRITE = 320, 250


def sh(args, cwd, out=None):
    r = subprocess.run(args, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if r.returncode:
        sys.exit('escapekids_top.py: %s ... failed:\n%s%s' % (' '.join(args[:3]), r.stdout[-3000:] if out is None else '', r.stderr[-4000:]))
    if out:
        with open(out, 'w') as fh:
            fh.write(r.stdout)
    return r.stdout + r.stderr


def put(name, text):
    with open(name, 'w') as fh:
        fh.write(text)


def main():
    p = argparse.ArgumentParser()
    p.add_argument('out')
    p.add_argument('--elab', action='store_true')
    p.add_argument('--no-scaler', action='store_true', help='an empty ascal and slow HDMI clocks, for longer runs')
    p.add_argument('--quick', action='store_true', help='the CPU and the picture only, no loads and saves')
    p.add_argument('--ms', type=int, default=2)
    p.add_argument('--bytes', type=int, default=1604)
    a = p.parse_args()
    prj, out = PRJ, os.path.abspath(a.out)
    os.makedirs(out, exist_ok=True)
    sys.dont_write_bytecode = True
    sys.path.insert(0, os.path.join(prj, 'de25', 'tools'))
    import qfiles
    files, macros = [], {}
    for name in ('de25/de25.qip', 'EscapeKids_DE25.qsf'):
        for e in qfiles.parse(name, prj):
            if e.kind == 'VERILOG_MACRO':
                k, _, v = e.value.partition('=')
                macros[k] = v
            else:
                f = os.path.normpath(os.path.join(prj, e.value))
                if f not in files:
                    files.append(f)

    # what the framework's own bench replaces, made by the scripts in its top.sh
    top = open(os.path.join(prj, 'tb', 'de25', 'top.sh')).read()
    here = re.findall(r"^python3 -I - ([^\n]*)<<'PYEOF'\n(.*?)^PYEOF$", top, re.M | re.S)
    osd = [b for h, b in here if 'osd_tb.v' in h][0]
    wrap = [b for h, b in here if 'ascal_wrap.sv' in h][0]
    nl = os.path.join(out, 'ascal_nl.v')
    gen = re.search(r'ghdl --synth.*?sys/ascal\.vhd -e ascal', top, re.S).group(0)
    if not os.path.exists(nl):
        sh(['ghdl', '--synth', '--std=08', '-frelaxed', '-Wno-hide', '--workdir=' + out, '--out=verilog'] +
           re.findall(r'-g\w+=\S+', gen) + ['sys/ascal.vhd', '-e', 'ascal'], prj, nl)
    sh([sys.executable, '-I', '-c', wrap, nl, os.path.join(out, 'ascal_wrap.sv')], prj)
    sh([sys.executable, '-I', '-c', osd, 'sys/osd.v', os.path.join(out, 'osd_tb.v')], prj)
    svc = open(os.path.join(prj, 'sys', 'ddr_svc.sv')).read()
    svc, n = re.subn(r'^(\toutput)  \[7:0\] ram_bcnt,', r'\1 reg [7:0] ram_bcnt,', svc, flags=re.M)
    assert n == 1
    put(os.path.join(out, 'ddr_svc_tb.sv'), svc)
    stubs = open(os.path.join(prj, 'tb', 'de25', 'de25_stubs.sv')).read()
    stubs, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', stubs, flags=re.M | re.S)
    assert n == 1
    put(os.path.join(out, 'build_id.v'), '`define BUILD_DATE "000000"')
    bfm = open(os.path.join(prj, 'tb', 'de25', 'hps_subsys_bfm.sv')).read()
    # the core's DDR at 0x3000_0000: the ROM that the host left there
    bfm, n = re.subn(r'^(\telse) (f2s_rd = f2s_beat\(a\);)$', r"\1 if (a[39:28] == 12'h00B) f2s_rd = escapekids_top_tb.ddr_line(a);\n\1 \2",
                     bfm, flags=re.M)
    bfm, m = re.subn(r'arq_t\.push_back\(f2s_now \+ F2S_LAT\)', 'arq_t.push_back(f2s_now + %d)' % (DDR_READ // 10), bfm)
    bfm, w = re.subn(r'bq_t\.push_back\(f2s_now \+ F2S_LAT\)', 'bq_t.push_back(f2s_now + %d)' % (DDR_WRITE // 10), bfm)
    assert (n, m, w) == (1, 1, 1)
    bfm = re.sub(r'^.*\$display\("  -- f2s: A[RW] outside.*$', '', bfm, flags=re.M)
    put(os.path.join(out, 'hps_subsys_bfm.sv'), bfm)
    txps = re.search(r'^PIX_TX_PS=(\d+)$', open(os.path.join(prj, 'de25', 'ip', 'make-ip.sh')).read(), re.M).group(1)

    swap = {'osd.v': 'osd_tb.v', 'ddr_svc.sv': 'ddr_svc_tb.sv'}
    drop = {'audio_out.sv', 'i2s.v', 'spdif.v', 'sigma_delta_dac.v', 'iir_filter.v'}
    src = [os.path.join(out, 'timescale.v')]    # for the files that have none
    put(src[0], '`timescale 1ns/1ps\n')
    ver = [f for f in files if re.search(r'\.s?v$', f)]
    for f in ver:
        b = os.path.basename(f)
        if os.path.dirname(f) == os.path.join(prj, 'sys') and (b in swap or b in drop):
            if b in swap:
                src.append(os.path.join(out, swap[b]))
        elif 'de25_lp4b' not in b:
            src.append(f)
    src += [os.path.join(out, 'stubs.sv'), os.path.join(out, 'ascal_wrap.sv'), nl, os.path.join(out, 'hps_subsys_bfm.sv')]
    src += [os.path.join(HERE, x) for x in ('audio_out_stub.sv', 'escapekids_sdram_strict.v', 'escapekids_top_tb.sv')]

    mhz = open(os.path.join(prj, 'de25', 'core_mhz')).read().split()
    f_sd, ps = mhz[3][:-2].split('@')
    assert float(f_sd) == float(mhz[0])

    # made-up ROM bytes at the start of each bank's region, behind the header (byte 0 is 3: Escape Kids' board; byte 1 is 1: two players)
    def num(k):
        return int(macros[k].split('h')[-1], 16 if 'h' in macros[k] else 10)
    rng = random.Random(1)
    head = num('JTFRAME_HEADER')
    starts = [0] + [num('JTFRAME_BA%d_START' % k) for k in (1, 2, 3)]
    part = max(256, (a.bytes - head) // 4) & ~1
    rom = [(0, (3, 1, 0, 0)[k], k) for k in range(head)] + [(1, rng.randrange(256), head + s + k) for s in starts for k in range(part)]
    # the main CPU's program: the reset vector and four jumps (LBRA) that lead round, too far apart for the ROM cache
    prog = {0x1fffe: (0x80, 0x00)}
    for k in range(4):
        here, there = 0x8000 + 0x1000 * k, 0x8000 + 0x1000 * ((k + 1) % 4)
        prog[0x10000 | here] = (0x68,) + tuple(((there - here - 3) & 0xffff).to_bytes(2, 'big')) + (0x68,)
    rom += [(1, v, head + ad + k) for ad in sorted(prog) for k, v in enumerate(prog[ad])]
    put(os.path.join(out, 'load.hex'), ''.join('%x%07x%02x\n' % x for x in ((k << 3, ad, v) for k, v, ad in rom)))
    d = ['-D%s=%s' % kv for kv in macros.items()]
    d += ['-DJTFRAME_DE25_CLKCHECK=1', '-DDE25_PIX_TX_PS=' + txps, '-DMISTER_OCRAM_POLL=8', '-DEMU=dut.sys_top.emu.u_jtframe',
          '-DFRAME=dut.sys_top.emu.u_jtframe.u_frame', '-DTB_BASE_MHZ=' + mhz[0], '-DTB_SDRAM_NS=%g' % (int(ps) / 1000),
          '-DTB_MS=%d' % a.ms, '-DTB_BYTES=%d' % len(rom), '-DTB_OUT="%s"' % out]
    vvp = os.path.join(out, 'top.vvp')
    inc = ['.', out, 'de25', 'rtl/vendor/jtcores/modules/jtframe/hdl/inc', 'rtl/vendor/jtcores/modules/jtkcpu/hdl',
           'sys/de25', 'sys']
    iv = ['iverilog', '-g2012', '-Wimplicit', '-s', 'escapekids_top_tb'] + d + [x for i in inc for x in ('-I', i)]
    if a.no_scaler:
        w = open(os.path.join(out, 'ascal_wrap.sv')).read()
        put(os.path.join(out, 'ascal_none.sv'), re.sub(r'^ascal_nl nl\(.*$', '', w, flags=re.M))
        # the HDMI and audio clocks do not reach the core: slow ones save time
        for half in ('3.367', '20.345'):
            stubs = stubs.replace(half, '200.0')
        src = [os.path.join(out, 'ascal_none.sv') if x.endswith('/ascal_wrap.sv') else x for x in src if x != nl]
    put(os.path.join(out, 'stubs.sv'), stubs)
    # the framework's files use some names before their declaration, which Quartus takes; the core's must not
    strict = subprocess.run(iv + ['-gstrict-declaration', '-tnull'] + src, cwd=prj, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True).stdout
    put(os.path.join(out, 'strict.log'), strict)
    early = sorted({x for x in re.findall(r'^.*(?:Unable to bind|used before|declared here|before its declaration).*$', strict, re.M)
                    if re.search(r'(^|/)rtl/', x) and '/de25/rtl/' not in x})
    if early:
        sys.exit('FAIL names used before their declaration:\n' + '\n'.join(early[:40]))
    log = subprocess.run(iv + ['-gno-strict-declaration', '-o', vvp] + src, cwd=prj,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    put(os.path.join(out, 'elab.log'), log.stdout)
    imp = sorted(set(re.findall(r'^.*implicit definition.*$', log.stdout, re.M)))
    if log.returncode or imp:
        sys.exit('FAIL elaboration (%s/elab.log)\n%s' % (out, '\n'.join(imp[:20]) or log.stdout[-3000:]))
    print('PASS elaboration of de25_top: %d Verilog files, no implicit net' % len(ver))
    sh(['iverilog-vpi', '--name=power0', os.path.join(HERE, 'escapekids_power0.c')], out)
    with open(os.path.join(out, 'run.log'), 'w') as fh:
        subprocess.run(['stdbuf', '-oL', 'vvp', '-n', '-M', out, '-m', 'power0', vvp] + (['+clocks'] if a.elab else []) + (['+quick'] if a.quick else []), cwd=out,
                       stdout=fh, stderr=subprocess.STDOUT)
    log = open(os.path.join(out, 'run.log')).read()
    print('\n'.join(x for x in log.splitlines() if re.match(r'  |PASS|FAIL', x)))
    if 'PASS escapekids_top' not in log or re.search('^FAIL', log, re.M):
        sys.exit(1)


if __name__ == '__main__':
    main()

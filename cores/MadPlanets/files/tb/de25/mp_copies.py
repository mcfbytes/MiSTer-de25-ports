#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""de25/rtl's clock-enable copies of upstream files: each is the original plus the edits below, and nothing else.
usage: mp_copies.py [--write | --control]   (default: compare; --write makes them again; --control: a hand edit of each
copy must be found. An edit that no longer matches the original stops the script in every mode)"""
import re
import sys

HEAD = ('// Made by tb/de25/mp_copies.py from %s: do not edit. Every register runs on clk_sys (or CPU_CORE_CLK)\n'
        '// with an enable where upstream clocks it from another register (de25/NOTES.md, "One clock").\n')
FF = 'always @(posedge clk)'


def once(t, a, b, n=1):
    if t.count(a) != n:
        sys.exit('FAIL mp_copies: %d matches, not %d, of: %s' % (t.count(a), n, a))
    return t.replace(a, b)


def hoist(t):
    """Module-level nets are declared above their first use; `wire x = e;` becomes a declaration and an assign."""
    head, body = t.split('\n);\n', 1)
    decl, rest = [], []
    for l in body.split('\n'):
        m = re.match(r'(wire|reg)( +signed)?( *\[[^\]]*\])? +(\w+) *= *(.*;.*)$', l)
        if m and m.group(1) == 'wire':
            decl.append('wire%s %s;' % (m.group(3) or '', m.group(4)))
            rest.append('assign %s = %s' % (m.group(4), m.group(5)))
        elif re.match(r'(wire|reg)\b[^=]*;', l):
            decl.append(l)
        else:
            rest.append(l)
    return head + '\n);\n\n' + '\n'.join(decl) + '\n\n' + '\n'.join(rest)


def cell(t, inst, frm, to):
    """An edit inside one instance, found by its instance name."""
    m = re.search(r'^\w+ +(#\([^\n]*\) *)?%s ?\(.*?^\);' % inst, t, re.M | re.S)
    if not m:
        sys.exit('FAIL mp_copies: no instance ' + inst)
    return t[:m.start()] + once(m.group(0), frm, to) + t[m.end():]


def mylstar(t):
    t = hoist(t)
    t = once(t, '  input         CLK,\n', '  input         CLK,\n  input         CE_P,  // CLK rises at this edge of clk_sys\n'
             '  input         CE_N,  // CLK falls at it\n')
    # the edges upstream uses as clocks, each foretold from the next value of the register that makes it
    t = once(t, 'always @(posedge clk_sys) reactor_s <= reactor;\n', '''wire [3:0] J16_nx, K17_nx, G6_nx;
wire [5:0] G16_d = { H16_3, H16_11, H16_8, J16_Q[2:0] };
wire [5:0] G17_d = { K14_6, H17_6, H17_3, H17_11, H17_8, H16_6 };
wire c5_r   = CE_P & ~CLK5;                                   // CLK5 rises
wire c5_f   = CE_P &  CLK5;                                   // CLK5 falls
wire hbl_r  = c5_r & ~K17_Q[0] &  K17_nx[0];                  // HBLANK rises
wire hh0_f  = c5_r &  G16_Q[3] & ~G16_d[3];                   // HH[0] falls
wire g161_r = c5_r & ~G16_Q[1] &  G16_d[1];                   // G16_Q[1] rises
wire g175_r = c5_r & ~G17_Q[5] &  G17_d[5];                   // G17_Q[5] rises
wire g63_f  = c5_r &  G6_Q[3]  & ~G6_nx[3];                   // G6_Q[3] falls
wire h1_r   = c5_r & ~J16_Q[1] &  J16_nx[1];                  // H[1] rises
wire j911_r = CE_N & G8_nQ2;                                  // J9_11 rises
wire j74_r  = c5_f & J16_Q[0] & ~J16_Q[1] & ~J16_Q[2];        // J7_4 rises
wire wr_end;                                                  // WR_n rises, on CPU_CORE_CLK

always @(posedge clk_sys) reactor_s <= reactor;
''')
    # the CPU's side
    t = once(t, 'always @(posedge nWR)\n  if (~', 'always @(posedge CPU_CORE_CLK)\n  if (wr_end & ~', 3)
    t = once(t, '''always @(posedge CPU_CLK) begin
  nmi <= VSync;
  if (~INTA_n) nmi <= 1'b0;
end
''', '''reg cpu_clk_d;
wire nmi_now = (CPU_CLK & ~cpu_clk_d) ? VSync & INTA_n : nmi; // in the clock in which CPU_CLK rises, as upstream
always @(posedge CPU_CORE_CLK) begin
  cpu_clk_d <= CPU_CLK;
  nmi <= nmi_now;
end
''')
    t = cell(t, 'B1', '.NMI(nmi)', '.NMI(nmi_now)')
    t = cell(t, 'B1', '.WR_n(WR_n)', '.WR_n(WR_n),\n  .WR_END(wr_end)')
    t = cell(t, 'B1', '.INTR(0)', ".INTR(1'b0)")
    # registers
    t = once(t, 'always @(posedge G17_Q[5])\n  E16', 'always @(posedge clk_sys) if (g175_r)\n  E16')
    t = once(t, 'always @(posedge CLK5)\n  G16_Q <= { H16_3, H16_11, H16_8, J16_Q[2:0] };', 'always @(posedge clk_sys) if (c5_r)\n  G16_Q <= G16_d;')
    t = once(t, 'always @(posedge CLK5)\n  G17_Q <= { K14_6, H17_6, H17_3, H17_11, H17_8, H16_6 };', 'always @(posedge clk_sys) if (c5_r)\n  G17_Q <= G17_d;')
    t = re.sub(r'always @\(posedge CLK\) (H5_P|H6_P|K1_D|K2_D|K3_D)', r'always @(posedge clk_sys) if (CE_P) \1', t)
    # cells: their type, their clock's pin, its enable
    for i, ty, ck, ce in [
            ('D11', 'x74374', '.clk(G16_Q[1])', 'g161_r'), ('G11', 'x74374', '.clk(~HH[0])', 'hh0_f'),
            ('D17', 'x74161', '.clk(HBLANK)', 'hbl_r'), ('F16', 'x74161', '.clk(HBLANK)', 'hbl_r'),
            ('G6', 'x74161', '.clk(CLK5)', 'c5_r'), ('J16', 'x74161', '.clk(CLK5)', 'c5_r'),
            ('J17', 'x74161', '.clk(CLK5)', 'c5_r'), ('K17', 'x74161', '.clk(CLK5)', 'c5_r'),
            ('H5', 'x74161', '.clk(J9_11)', 'j911_r'), ('H6', 'x74161', '.clk(J9_11)', 'j911_r'),
            ('L12', 'x74161', '.clk(~CLK)', 'CE_N'), ('H12', 'x74298', '.clk(~CLK5)', 'c5_r'),
            ('K1', 'x74379', '.clk(J7_4)', 'j74_r'), ('K2', 'x74379', '.clk(J7_4)', 'j74_r'),
            ('K3', 'x74379', '.clk(J7_4)', 'j74_r'), ('L4_5', 'x74166', '.clk(CLK)', 'CE_P'),
            ('L5_6', 'x74166', '.clk(CLK)', 'CE_P'), ('L6_7', 'x74166', '.clk(CLK)', 'CE_P'),
            ('L7_8', 'x74166', '.clk(CLK)', 'CE_P')]:
        t = once(t, '%s %s(' % (ty, i), '%s_a5 %s(' % (ty, i))
        t = cell(t, i, ck, '.clk(clk_sys), .ce(%s)' % ce)
    for i in ('J16', 'K17', 'G6'):
        t = cell(t, i, '.Q(%s_Q)' % i, '.Q(%s_Q), .nx(%s_nx)' % (i, i))
    for i in ('G8', 'J13', 'L10'):
        t = once(t, 'x7474 %s(' % i, 'x7474_a5 %s(' % i)
    t = cell(t, 'G8', '.clk1(J7_8)', '.clk(clk_sys), .ce1(g63_f)')
    t = cell(t, 'G8', '.clk2(CLK)', '.ce2(CE_P)')
    t = cell(t, 'J13', '.clk1(J16_Q[1])', '.clk(clk_sys), .ce1(h1_r)')
    t = cell(t, 'J13', '.clk2(H[1])', '.ce2(h1_r)')
    t = cell(t, 'L10', '.clk1(G16_Q[1])', '.clk(clk_sys), .ce1(g161_r)')
    t = cell(t, 'L10', '.Q1(L10_Q1)', ".Q1(L10_Q1),\n  .ce2(1'b0), .clr2(1'b1), .pre2(1'b1), .D2(1'b0)")
    # memories on CLK
    for i in ('G13', 'G14', 'G15'):
        t = once(t, 'dpram #(.addr_width(4),.data_width(4)) %s(' % i, 'cram_a5 %s(' % i)
        t = cell(t, i, '.clk(CLK)', '.clk(clk_sys), .en(CE_P)')
    for i in ('J10', 'J11'):
        t = once(t, 'ram #(.addr_width(8), .data_width(4)) %s(' % i, 'ram_en_a5 #(.addr_width(8), .data_width(4)) %s(' % i)
        t = cell(t, i, '.clk(CLK)', '.clk(clk_sys), .en(CE_P)')
    # E7 alone uses the write port's read; no part drives E13_Q and Quartus 17 builds it as 0
    t = cell(t, 'E7', 'dpram #(.addr_width(10),', 'dpram #(.DOUTB(1),.addr_width(10),')
    t = once(t, 'E11_12_Q|E13_Q', 'E11_12_Q', 2)
    if re.search(r'posedge (?!clk_sys|CPU_CORE_CLK)', t):
        sys.exit('FAIL mp_copies: a clock is left: ' + re.search(r'posedge (?!clk_sys|CPU_CORE_CLK).*', t).group(0))
    return t


def ma216(t):
    t = hoist(t)
    t = once(t, '  input clk,\n  input clk_sys,\n', '  input clk_sys,\n  input CE_P,  // the sound clock rises at this edge of clk_sys\n'
             '  input CE_N,  // it falls at it\n')
    t = re.sub(r'always @\(posedge clk\)', 'always @(posedge clk_sys) if (CE_P)', t)
    t = once(t, 'cpu6502 U3(\n  .clk(clk),', 'cpu6502_a5 U3(\n  .clk(clk_sys),\n  .ce(CE_P),')
    t = once(t, 'riot U15(\n  .PHI2(clk),', 'riot_a5 U15(\n  .clk(clk_sys),\n  .ce(CE_N),')
    t = once(t, '    .audio_out_u(),\n', '')        # VotraxSound has no such port
    # SB1 has no driver, 0 in Quartus 17
    t = once(t, 'reg [7:0] SB1, U11_18, U7_8;', 'reg [7:0] U11_18, U7_8;')
    t = once(t, '~SB1[5:0]', "6'h3F")
    return t


def cpu6502(t):
    t = once(t, 'module cpu6502( clk, reset,', 'module cpu6502_a5( clk, ce, reset,')
    t = once(t, 'input clk; ', 'input ce;               // clock enable\ninput clk; ')
    t = once(t, '''always @(posedge clk or posedge reset)
    if( reset )
        state <= BRK0;
    else if( RDY ) case( state )''', '''always @(posedge clk)
    if( reset )
        state <= BRK0;
    else if( RDY & ce ) case( state )''')
    keep = t.index('always @(posedge clk)\n    if( reset )\n        state <= BRK0;')
    n = len('always @(posedge clk)')
    a, b = t[:keep], t[keep + n:]
    f = lambda s: re.sub(r'always @\(posedge clk ?\)', 'always @(posedge clk) if( ce )', s)
    t = f(a) + 'always @(posedge clk)' + f(b)
    return once(t, '.RDY(RDY) );', '.RDY(RDY & ce) );')


def riot(t):
    t = once(t, 'module riot(\n  input PHI2,', 'module riot_a5(\n  input clk,\n  input ce,')
    t = once(t, 'always @(negedge PHI2) begin', 'always @(posedge clk) if (ce) begin')
    # Quartus Prime Pro refuses a variable with both kinds of assignment: PA_O and PB_O have = alone, as here
    return t


def votrax(t):
    """The 64-bit division by a constant, in one clock, becomes the table of its 256 results."""
    row = []
    for dac in range(256):
        hz = 950000 + (max(dac, 0x40) - 0xA0) * 5500
        row.append('x"%08X"' % (((hz << 32) // (18 * 50000000)) & 0xFFFFFFFF))
    tab = ',\n'.join('        ' + ', '.join(row[i:i + 8]) for i in range(0, 256, 8))
    t = once(t, '    constant DEN_SC01 : integer := 18 * CLK_HZ;\n', '    type inc_t is array (0 to 255) of unsigned(31 downto 0);\n'
             '    -- floor(sc_hz * 2**32 / (18 * 50000000)), sc_hz = 950000 + (max(dac, 64) - 160) * 5500\n'
             '    constant INC_ROM : inc_t := (\n' + tab + ');\n')
    a, b = t.index('        variable dac_i : integer;'), t.index('                inc_sc01 <= resize(numerator / DEN_SC01, 32);')
    t = t[:a] + """    begin
        if rising_edge(clk) then
            if reset_n = '0' then
                inc_sc01 <= (others => '0');
            else
                inc_sc01 <= INC_ROM(to_integer(unsigned(clk_dac)));""" + t[b + len('                inc_sc01 <= resize(numerator / DEN_SC01, 32);'):]
    return once(t, 'begin\n    -- =====', "begin\n    assert CLK_HZ = 50_000_000 report \"INC_ROM is for CLK_HZ 50000000\" severity failure;\n\n    -- =====")


def iir(t):
    """The two reports go: their text is made from signals, which is for a simulator only."""
    t, n = re.subn(r' *report "IIR\[".*?severity warning;\n', '', t, flags=re.S)
    if n != 2:
        sys.exit('FAIL mp_copies: %d reports in iir_filter_slow' % n)
    return t


def sc01a(t):
    """An expression in a port map is not VHDL-93: it gets a signal."""
    t = once(t, "            reset_n   => reset_n AND NOT filt_flush,\n", "            reset_n   => filt_reset_n,\n")
    t = once(t, "    signal filt_flush  : std_logic := '0';", "    signal filt_reset_n : std_logic;\n    signal filt_flush  : std_logic := '0';")
    return once(t, '    filt_start  <= sclock_en;\n', '    filt_reset_n <= reset_n and not filt_flush;\n    filt_start  <= sclock_en;\n')


VHEAD = '-- Made by tb/de25/mp_copies.py from %s: do not edit (de25/NOTES.md, "Copies").\n'
COPIES = [('rtl/votrax_sound.vhd', 'de25/rtl/votrax_sound_a5.vhd', votrax),
          ('rtl/sc01a/iir_filter_slow.vhd', 'de25/rtl/iir_filter_slow_a5.vhd', iir),
          ('rtl/sc01a/sc01a.vhd', 'de25/rtl/sc01a_a5.vhd', sc01a),
          ('rtl/mylstar_board.v', 'de25/rtl/mylstar_board_a5.v', mylstar), ('rtl/ma216_board.v', 'de25/rtl/ma216_board_a5.v', ma216),
          ('rtl/6502/cpu6502.v', 'de25/rtl/cpu6502_a5.v', cpu6502), ('rtl/riot.v', 'de25/rtl/riot_a5.v', riot)]


def main():
    arg = sys.argv[1] if len(sys.argv) > 1 else ''
    bad = 0
    for src, dst, f in COPIES:
        t = (VHEAD if src.endswith('.vhd') else HEAD) % src + f(open(src, encoding='latin-1', newline='').read().replace('\r', ''))
        if arg == '--write':
            open(dst, 'w', encoding='latin-1').write(t)
            print('wrote', dst)
            continue
        have = open(dst, encoding='latin-1').read()
        if arg == '--control':
            have += ' '
        ok = have == t
        bad += not ok
        print('%s %s' % ('ok  ' if ok else 'DIFFERS', dst))
    if arg == '--control':
        print('PASSED: control, each hand edit found' if bad == len(COPIES) else 'FAILED: control')
        sys.exit(bad != len(COPIES))
    if arg != '--write':
        print('FAILED: mp_copies' if bad else 'PASSED: mp_copies, %d copies' % len(COPIES))
        sys.exit(1 if bad else 0)


main()

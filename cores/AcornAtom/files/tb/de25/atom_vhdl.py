#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# VHDL has no preprocessor, so the DE25-Nano build has copies of four upstream files in de25/rtl/. Each copy must be its
# original with exactly the replacements below (de25/NOTES.md, "VHDL"). usage: tb/de25/atom_vhdl.py [--write]
import os
import re
import sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))


def cut(path, first, last):
    """upstream's text from the line that starts with `first` to the end of `last`, each once in the file"""
    t = open(path, encoding='latin-1', newline='').read()
    i, j = t.index(first), t.index(last) + len(last)
    if t.count(first) != 1 or t.count(last) != 1 or j <= i:
        sys.exit('atom_vhdl: %s: the marks of a cut are not unique' % path)
    return t[i:j]


AVR = 'rtl/AVR8/uC/AVR8.vhd'
CORE = 'rtl/AtomFpga_Core.vhd'
VRAM = 'rtl/MC6847/VideoRam.vhd'
NC = ('            portdout(0)       => avr_portd_nc(0),\n'
      '            portdout(1)       => avr_portd_nc(1),\n'
      '            portdout(2)       => avr_portd_nc(2),\n'
      '            portdout(3)       => avr_portd_nc(3),\n'
      '            portdout(4)       => SDSS,\n'
      '            portdout(5)       => avr_portd_nc(5),\n'
      '            portdout(6)       => avr_portd_nc(6),\n'
      '            portdout(7)       => avr_portd_nc(7),\n')
# (how often the text occurs, upstream's text, the copy's)
EDITS = {
    # open nets get the 0 that Quartus 17 gives them, unused pins are 0 and not 'Z'; the JTAG programmer, whose pins
    # nobody drives, is replaced by what it does then: the program address is the PC (de25/NOTES.md, "VHDL")
    (AVR, 'de25/rtl/AVR8_a5.vhd'): [
        (1, "core_irqlines(13 downto 10) <= ( others => '0');\n",
            "core_irqlines(15 downto 8) <= ( others => '0');\n"),
        (1, "io_port_out(11 to 15) <= (others => (others => '0'));\n",
            "io_port_out(11 to 15) <= (others => (others => '0'));\n"
            "io_port_out_en(4) <= '0';\nio_port_out(4) <= (others => '0');\n"
            "io_port_out_en(5) <= '0';\nio_port_out(5) <= (others => '0');\n"
            "io_port_out_en(8) <= '0';\nio_port_out(8) <= (others => '0');\n"
            "spi_mosii <= '0';\nspi_scki <= '0';\n"),
        (1, "porteout(i) <= PortEReg(i) when DDREReg(i)='1' else 'Z';\n",
            "porteout(i) <= PortEReg(i) when DDREReg(i)='1' else '0';\n"),
        (1, " portc <= (others => 'Z');", " portc <= (others => '0');"),
        (1, " porteout <= (others => 'Z');", " porteout <= (others => '0');"),
        (1, " portf <= (others => 'Z');", " portf <= (others => '0');"),
        (1, cut(AVR, 'JTAGOCDPrgTop_Inst:component', '\t\t\t\t\t\t  jtag_rst     => JTAG_Rst\n                          );\n'),
            "pm_adr   <= core_pc;\npm_l_we  <= '0';\npm_din   <= (others => '0');\nJTAG_Rst <= '0';\n"),
        (1, "TDO <= TDO_Out when TDO_OE='1' else 'Z';", ''),
    ],
    # read by the open output `cvbs` only
    ('rtl/MC6847/mc6847.vhd', 'de25/rtl/mc6847_a5.vhd'): [
        (1, '    -- only write to the linebuffer during active display\n',
            "    cvbs_char_d_o <= (others => '0');\n\n    -- only write to the linebuffer during active display\n"),
    ],
    # whole vectors on the ports that upstream connects in parts; the upper half of i8255_pc_data had no driver
    (CORE, 'de25/rtl/AtomFpga_Core_a5.vhd'): [
        (1, '    signal i8255_pc_data     : std_logic_vector(7 downto 0);\n',
            '    signal i8255_pc_data     : std_logic_vector(3 downto 0);\n'),
        (1, '    signal cpu_addr_hi  : std_logic_vector(7 downto 0);\n'
            '    signal avr_portb_nc : std_logic_vector(7 downto 0);\n'
            '    signal avr_portd_nc : std_logic_vector(7 downto 0);\n',
            '    signal cpu_a        : std_logic_vector(23 downto 0);\n'
            '    signal sid_we       : std_logic;\n'
            '    signal kbd_reset    : std_logic;\n'
            '    signal avr_portbin  : std_logic_vector(7 downto 0);\n'
            '    signal avr_portbout : std_logic_vector(7 downto 0);\n'
            '    signal avr_portdout : std_logic_vector(7 downto 0);\n'),
        (1, '        A(23 downto 16) => cpu_addr_hi,\n'
            '        A(15 downto 0) => cpu_addr(15 downto 0),\n'
            '        DI(7 downto 0) => cpu_din(7 downto 0),\n'
            '        DO(7 downto 0) => cpu_dout(7 downto 0));\n',
            '        A              => cpu_a,\n'
            '        DI             => cpu_din,\n'
            '        DO             => cpu_dout);\n\n'
            '    cpu_addr      <= cpu_a(15 downto 0);\n'),
        (1, cut(CORE, "            portbin(0)        => '0',\n", "            portbin(7)        => '0',\n"),
            '            portbin           => avr_portbin,\n'),
        (1, cut(CORE, '            portbout(0)       => nARD,\n', '            portbout(7)       => LED2n,\n'),
            '            portbout          => avr_portbout,\n'),
        (1, NC, '            portdout          => avr_portdout,\n'),
        # no expression as a port's actual: VHDL-93 forbids it, GHDL refuses it
        (1, '                we => (sid_cs and not_cpu_R_W_n),\n', '                we => sid_we,\n'),
        (1, '        reset     => not ext_reset_n,\n', '        reset     => kbd_reset,\n'),
        (1, '    not_cpu_R_W_n <= not cpu_R_W_n;\n',
            '    not_cpu_R_W_n <= not cpu_R_W_n;\n    sid_we        <= sid_cs and not_cpu_R_W_n;\n    kbd_reset     <= not ext_reset_n;\n'),
        (1, '        Inst_AVR8: entity work.AVR8\n',
            '        avr_portbin <= "000" & AVRInt & "0000";\n'
            '        nARD        <= avr_portbout(0);\n'
            '        nAWR        <= avr_portbout(1);\n'
            '        AVRA0       <= avr_portbout(3);\n'
            '        LED1n       <= avr_portbout(6);\n'
            '        LED2n       <= avr_portbout(7);\n'
            '        SDSS        <= avr_portdout(4);\n\n'
            '        Inst_AVR8: entity work.AVR8\n'),
    ],
    # M20K has no RAM with two ports on two clocks that both read: two copies, written together
    (VRAM, 'de25/rtl/VideoRam_a5.vhd'): [
        (1, cut(VRAM, '-- Shared memory\n', 'end BEHAVIORAL;\n'), '''\
    component a5_spram_sz is
        generic (addr_width : integer; data_width : integer; numwords : integer; mem_init_file : string; mem_name : string);
        port (
            clock   : in  std_logic;
            address : in  std_logic_vector(addr_width-1 downto 0);
            data    : in  std_logic_vector(data_width-1 downto 0);
            enable  : in  std_logic;
            wren    : in  std_logic;
            q       : out std_logic_vector(data_width-1 downto 0);
            cs      : in  std_logic
            );
    end component;

    component a5_dpram_difclk is
        generic (addr_width_a : integer; data_width_a : integer; addr_width_b : integer; data_width_b : integer;
                 mem_init_file : string);
        port (
            clock0    : in  std_logic;
            address_a : in  std_logic_vector(addr_width_a-1 downto 0);
            data_a    : in  std_logic_vector(data_width_a-1 downto 0);
            enable_a  : in  std_logic;
            wren_a    : in  std_logic;
            q_a       : out std_logic_vector(data_width_a-1 downto 0);
            cs_a      : in  std_logic;
            clock1    : in  std_logic;
            address_b : in  std_logic_vector(addr_width_b-1 downto 0);
            data_b    : in  std_logic_vector(data_width_b-1 downto 0);
            enable_b  : in  std_logic;
            wren_b    : in  std_logic;
            q_b       : out std_logic_vector(data_width_b-1 downto 0);
            cs_b      : in  std_logic
            );
    end component;

    signal ram_q  : std_logic_vector(7 downto 0);
    signal wea_d  : std_logic := '0';
    signal dina_d : std_logic_vector(7 downto 0) := (others => '0');

begin

    -- port A's copy: a write reads back its own data, which a one-port M20K does not promise
    ram_a : a5_spram_sz
    generic map (13, 8, 8192, " ", "MEM")
    port map (clock => clka, address => addra, data => dina, enable => '1', wren => wea, q => ram_q, cs => '1');

    process (clka)
    begin
        if rising_edge(clka) then
            wea_d  <= wea;
            dina_d <= dina;
        end if;
    end process;
    douta <= dina_d when wea_d = '1' else ram_q;

    -- port B's copy: written by port A, read on clkb. web and dinb are not used: the core holds web at 0
    ram_b : a5_dpram_difclk
    generic map (13, 8, 13, 8, " ")
    port map (clock0 => clka, address_a => addra, data_a => dina, enable_a => '1', wren_a => wea, q_a => open, cs_a => '1',
              clock1 => clkb, address_b => addrb, data_b => dinb, enable_b => '1', wren_b => '0', q_b => doutb, cs_b => '1');

end BEHAVIORAL;
'''),
    ],
}
bad = 0
for (src, dst), edits in EDITS.items():
    t = open(src, encoding='latin-1', newline='').read()
    for n, a, b in edits:
        if t.count(a) != n:
            print('FAIL %s: %d of %r, wanted %d' % (src, t.count(a), a, n))
            bad = 1
        t = t.replace(a, b)
    t = '-- %s for the DE25-Nano: tb/de25/atom_vhdl.py holds the edits and checks this copy\n' % src + t
    if '--write' in sys.argv[1:]:
        open(dst, 'w', encoding='latin-1', newline='').write(t)
    ok = os.path.exists(dst) and open(dst, encoding='latin-1', newline='').read() == t
    print('%s %s = %s and its %d edits' % ('ok  ' if ok else 'FAIL', dst, src, len(edits)))
    bad |= not ok
    left = [n for n, s in enumerate(t.split('\n'), 1) if re.search(r"'Z'", s.split('--')[0]) and not ('PortCReg' in s or 'PortFReg' in s)]
    if left:
        print("FAIL %s: 'Z' on line %s" % (dst, left))
        bad = 1
# the build lists the copies and not the originals
qip = open('de25/files_de25.qip').read()
for src, dst in EDITS:
    if '../' + src in qip or dst[5:] not in qip:
        print('FAIL de25/files_de25.qip must list %s in place of %s' % (dst, src))
        bad = 1
print('%s: atom_vhdl' % ('FAILED' if bad else 'PASSED'))
sys.exit(bad)

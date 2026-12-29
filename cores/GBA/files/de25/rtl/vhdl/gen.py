#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes the DE25-Nano copies of the core's VHDL (de25/NOTES.md, "The VHDL copies"); --check compares them, --upstream DIR
# writes upstream's own files as the benches read them. Every edit states how often it must match.
import os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.normpath(os.path.join(HERE, '../../../rtl'))
HEAD = '-- DE25-Nano copy of rtl/%s, written by de25/rtl/vhdl/gen.py: do not edit it here.\n'

FILES = '''gba_cpu gba_dma gba_dma_module gba_gpioRTCSolarGyro gba_gpu gba_gpu_drawer gba_gpu_timing gba_joypad
gba_memorymux gba_reservedregs gba_savestates gba_serial gba_sound gba_sound_ch1 gba_sound_ch3 gba_sound_ch4
gba_sound_dma gba_timer gba_timer_module gba_top proc_bus_gba gba_drawer_mode0 gba_drawer_mode345
gba_drawer_obj'''.split()

RET = {'gb_bus': 'gb_ret', 'savestate_bus': 'savestate_ret'}


class Text:
    def __init__(self, name, text):
        self.name, self.t = name, text

    def sub(self, old, new, n=1):
        """old is literal text that must occur exactly n times"""
        c = self.t.count(old)
        if c != n:
            sys.exit('gen.py: %s: %d matches, not %d, of: %s' % (self.name, c, n, old))
        self.t = self.t.replace(old, new)

    def rx(self, pat, new, n):
        self.t, c = re.subn(pat, new, self.t, flags=re.M)
        if c != n:
            sys.exit('gen.py: %s: %d matches, not %d, of: %s' % (self.name, c, n, pat))


def bus(x):
    """the register buses: upstream's internal tri-state record becomes an input record and an AND-OR return"""
    count = {'gb_bus': 0, 'savestate_bus': 0}
    wire = lambda b, i: '%s_w(%s)' % (RET[b], i)
    out = []
    loop = None
    for line in x.t.split('\n'):
        code = line.split('--')[0]
        m = re.search(r'^\s*\w+\s*:\s*for i in 0 to (\d+) generate', code)
        if m:
            loop = int(m.group(1)) + 1
        if re.search(r'^\s*end generate', code):
            loop = None
        # a register: eProcReg_gba ( clk, bus, Din, ... ) gains its return after the bus
        m = re.search(r'(entity work\.eProcReg_gba\s+generic map\s*\((.*?)\)\s*port map\s*\(\s*clk100\s*,\s*(gb_bus|savestate_bus)\s*),', line)
        if m and 'eProcReg_gba' in code:
            b = m.group(3)
            if re.search(r',\s*i\s*$', m.group(2)):
                idx = 'i' if count[b] == 0 else '%d + i' % count[b]
                n = loop
            else:
                idx, n = str(count[b]), 1
            line = line[:m.end(1)] + ', ' + wire(b, idx) + line[m.end(1):]
            count[b] += n
        elif 'eProcReg_gba' in code:
            sys.exit('gen.py: %s: a register the script does not read: %s' % (x.name, line))
        # an entity port
        m = re.match(r'(\s*)(gb_bus|savestate_bus)(\s*): inout\s+proc_bus_gb_type\b[^;]*?(;?)\s*$', code)
        if m:
            pad, b, sp, end = m.groups()
            w = len(b) + len(sp)
            line = '%s%s: in    proc_bus_gb_type;\n%s%s: out   proc_bus_ret_type%s' % (pad, b.ljust(w), pad, RET[b].ljust(w), end)
        # a sub-module's port map
        m = re.match(r'(\s*)(gb_bus|savestate_bus)(\s*)=> (gb_bus|savestate_bus)\b(.*)$', line)
        if m:
            pad, b, sp, act, rest = m.groups()
            if b != act:
                sys.exit('gen.py: %s: %s' % (x.name, line))
            line = '%s\n%s%s=> %s,' % (line, pad, RET[b].ljust(len(b) + len(sp)), wire(b, count[b]))
            count[b] += 1
        out.append(line)
    x.t = '\n'.join(out)
    decl = ''
    body = ''
    for b in ('gb_bus', 'savestate_bus'):
        if count[b]:
            decl += '   signal %s_w : proc_bus_ret_array(0 to %d) := (others => PROC_BUS_RET_NONE);\n' % (RET[b], count[b] - 1)
            body += '   %s <= wired_or(%s_w);\n' % (RET[b], RET[b])
    return decl, body


def returns(x, decl, body):
    """declares the return wires at the end of the architecture's declarations and joins them after its begin"""
    m = re.search(r'^architecture \w+ of \w+ is\b', x.t, re.M | re.I)
    b = re.compile(r'^begin[ \t]*$', re.M).search(x.t, m.end())
    x.t = x.t[:b.start()] + decl + '\n' + x.t[b.start():b.end()] + '\n\n' + body + x.t[b.end():]


def f_proc_bus_gba(x):
    x.sub('      Dout : std_logic_vector(proc_buswidth-1 downto 0);\n', '')
    x.sub('      done : std_logic;\n', '')
    x.sub('''   end record;
  
end package;
''', '''   end record;

   -- what a register drives back; done: a part of this word can be read. Nobody answers: the CPU gets the open bus
   type proc_bus_ret_type is record
      Dout : std_logic_vector(proc_buswidth-1 downto 0);
      done : std_logic;
   end record;
   constant PROC_BUS_RET_NONE : proc_bus_ret_type := ((others => '0'), '0');
   type proc_bus_ret_array is array(natural range <>) of proc_bus_ret_type;
   function wired_or(r : proc_bus_ret_array) return proc_bus_ret_type;

end package;

package body pProc_bus_gba is
   function wired_or(r : proc_bus_ret_array) return proc_bus_ret_type is
      variable v : proc_bus_ret_type := PROC_BUS_RET_NONE;
   begin
      for i in r'range loop
         v.Dout := v.Dout or r(i).Dout;
         v.done := v.done or r(i).done;
      end loop;
      return v;
   end function;
end package body;
''')
    # `default` is a reserved word from VHDL-2008 on; the aggregates that fill the record are positional
    x.sub('      default     : integer;', '      startval    : integer;')
    x.sub('Reg.default', 'Reg.startval', 2)
    x.rx(r'^      proc_bus  : inout proc_bus_gb_type := .*$',
         '      proc_bus  : in    proc_bus_gb_type;\n      proc_ret  : out   proc_bus_ret_type;', 1)
    a = x.t.index('   goutput : if (Reg.acccesstype')
    b = x.t.index('end architecture;', a)
    x.t = x.t[:a] + '''   process (proc_bus.Adr, Adr, Din)
   begin
      proc_ret <= PROC_BUS_RET_NONE;
      if (proc_bus.Adr = Adr) then
         if (Reg.acccesstype = readwrite or Reg.acccesstype = readonly) then
            proc_ret.Dout(Reg.upper downto Reg.lower) <= Din;
         end if;
         if (Reg.acccesstype /= writeonly) then
            proc_ret.done <= '1';
         end if;
      end if;
   end process;

''' + x.t[b:]


def f_gba_reservedregs(x):
    bus(x)
    # its list of unreadable addresses is not needed: an address that nobody answers is unreadable
    a = x.t.index("   gb_bus.done <=")
    e = "                   'Z';\n"
    x.t = x.t[:a] + '   gb_ret <= PROC_BUS_RET_NONE;\n' + x.t[x.t.index(e, a) + len(e):]
    x.sub('   signal addr : unsigned(27 downto 0);\n', '')
    x.sub('   addr <= unsigned(gb_bus.Adr);\n', '')


def f_gba_memorymux(x):
    d, b = bus(x)
    returns(x, d, b)
    x.rx(r'^      gb_bus_out           : inout  proc_bus_gb_type := .*$',
         "      gb_bus_out           : out    proc_bus_gb_type := ((others => '0'), (others => '0'), '0', '0', \"00\", \"0000\", '0');\n"
         '      gb_ret_in            : in     proc_bus_ret_type;', 1)
    # a word with no readable register is the open bus, as on a GBA; an unused bit of a readable word is 0
    x.sub("if (gb_bus_out.done /= '0') then", "if (gb_ret.done = '1') then")
    a = x.t.index("                        if (is_simu = '0') then\n                           rotate_data <= gb_bus_out.Dout;")
    e = '                        end if;\n                        state <= rotate;'
    b = x.t.index(e, a)
    x.t = x.t[:a] + '                        rotate_data <= gb_ret.Dout;\n' + x.t[b + len('                        end if;\n'):]
    x.sub("gb_bus_out.adr'left", 'proc_busadr-1', 2)
    # a timing lever, off: the joined return goes through a register, and a read waits one clock for it. The value is
    # still the one of upstream's clock.
    x.sub('      is_simu : std_logic;\n', '      is_simu : std_logic;\n      bus_reg : integer := 0;\n')
    x.sub('   signal wait_timer         : integer range 0 to 7 := 0;\n', '''   signal wait_timer         : integer range 0 to 7 := 0;
   signal gb_ret, gb_ret_q   : proc_bus_ret_type := PROC_BUS_RET_NONE;
   signal ret_taken          : std_logic := '0';
''')
    x.sub('               wait_timer <= 0;\n', "               wait_timer <= 0;\n               ret_taken  <= '0';\n")
    x.sub('                  wait_timer <= wait_timer - 1;\n', '''                  wait_timer <= wait_timer - 1;
               elsif (bus_reg /= 0 and read_operation = '1' and ret_taken = '0') then
                  ret_taken <= '1';
''')
    m = re.search(r'^begin[ \t]*$', x.t, re.M)
    x.t = x.t[:m.end()] + '''

   process (clk100)
   begin
      if rising_edge(clk100) then
         gb_ret_q <= gb_ret_in;
      end if;
   end process;
   gb_ret   <= gb_ret_q when bus_reg /= 0 else gb_ret_in;
''' + x.t[m.end():]


def f_gba_savestates(x):
    x.rx(r'^      internal_bus_out       : inout  proc_bus_gb_type := .*$',
         "      internal_bus_out       : buffer proc_bus_gb_type := ((others => '0'), (others => '0'), '0', '0', \"00\", \"0000\", '0');\n"
         '      internal_ret           : in     proc_bus_ret_type;', 1)
    x.rx(r'^      gb_bus                 : inout  proc_bus_gb_type := .*$', '      gb_bus                 : in     proc_bus_gb_type;', 1)
    x.sub('internal_bus_out.done', 'internal_ret.done', 4)
    for lo, hi, at in (('0', '31', 'i'), ('32', '63', '32 + i')):
        x.sub('''                     if (is_simu = '0') then
                        internal_databuffer(%s downto %s) <= internal_bus_out.Dout;
                     else
                        for i in 0 to 31 loop
                           if (internal_bus_out.Dout(i) = '0') then internal_databuffer(%s) <= '0'; else internal_databuffer(%s) <= '1'; end if;
                        end loop;
                     end if;
''' % (hi, lo, at, at), '                     internal_databuffer(%s downto %s) <= internal_ret.Dout;\n' % (hi, lo))


def f_gba_top(x):
    x.sub('port map ( clk100, gb_bus);', 'port map ( clk100, gb_bus, gb_ret_w(0));')
    # the master ports: the savestate machine and the memory mux drive the buses and read the joined returns
    x.sub('      internal_bus_out      => savestate_bus,', '      internal_bus_out      => savestate_bus_int,\n      internal_ret          => savestate_ret,')
    x.sub('      gb_bus                => gb_bus,', '      gb_bus                => gb_bus_int,')
    x.sub('      gb_bus_out           => gb_bus,', '      gb_bus_out           => gb_bus_int,\n      gb_ret_in            => gb_ret,')
    x.sub("      is_simu                  : std_logic := '0';\n", "      is_simu                  : std_logic := '0';\n      bus_reg                  : integer := 0;\n")
    x.rx(r'^(igba_memorymux|   igba_memorymux)( *: entity work\.gba_memorymux\n   generic map\n   \(\n)', r'\1\2      bus_reg                  => bus_reg,\n', 1)
    d, b = bus(x)
    # return 0 is the reserved registers', so every index the pass gave out moves up by one
    x.t = re.sub(r'gb_ret_w\((\d+)\)', lambda m: 'gb_ret_w(%d)' % (int(m.group(1)) + 1), x.t)
    x.sub('port map ( clk100, gb_bus, gb_ret_w(1));', 'port map ( clk100, gb_bus, gb_ret_w(0));')
    d = re.sub(r'(signal gb_ret_w : proc_bus_ret_array\(0 to )(\d+)', lambda m: m.group(1) + str(int(m.group(2)) + 1), d)
    x.sub('gb_bus_int', 'gb_bus', 2)
    x.sub('savestate_bus_int', 'savestate_bus')
    x.rx(r'^   signal gb_bus      : proc_bus_gb_type;$', '   signal gb_bus      : proc_bus_gb_type;\n   signal gb_ret      : proc_bus_ret_type;', 1)
    x.rx(r'^   signal savestate_bus        : proc_bus_gb_type;$',
         '   signal savestate_bus        : proc_bus_gb_type;\n   signal savestate_ret        : proc_bus_ret_type;', 1)
    returns(x, d, b)


# ---- exact forms: the value upstream's text gives in hardware (its low bits), written so that no tool can read it
# another way, and so that a simulator does not stop on it. The benches make the same edits to upstream's own files.
def e_mosaic(x):
    # the actual counts to 228: a port of the actual's range
    x.rx(r'^(      ypos_mosaic +: in +integer range 0 to )159;', r'\g<1>239;', 1)


def e_palette(n):
    # the palette addresses are 7 bits, their RAMs 128 words: the ranges reach 128 by mistake and make 8-bit ports
    return lambda x: x.rx(r'^( *(?:signal )? *PALETTE_(?:BG|OAM)_addr *: *(?:in|out)? *integer range 0 to )128\b', r'\g<1>127', n)


def e_obj(x):
    # a pixel beside a rotated sprite has a negative place: its address is worked out and never used
    e_mosaic(x)
    x.rx(r'to_unsigned\((.*), 15\);', r'resize(unsigned(to_signed(\1, 32)), 15);', 8)


def e_mode345(x):
    # 40 bits, and negative beside the picture: the address is 17 bits of it
    x.rx(r'to_integer\(unsigned\((yyy \* \d+ \+ .*)\)\);', r'to_integer(resize(unsigned(\1), 17));', 3)


EXACT = {'gba_gpu': e_palette(2), 'gba_gpu_drawer': e_palette(2), 'gba_memorymux': e_palette(2), 'gba_top': e_palette(2),
         'gba_drawer_mode0': e_mosaic, 'gba_drawer_obj': e_obj, 'gba_drawer_mode345': e_mode345}
NO_BUS = ('gba_drawer_mode0', 'gba_drawer_obj', 'gba_drawer_mode345')

SPECIAL = {k[2:]: v for k, v in globals().items() if k.startswith('f_')}


def make(name):
    path = os.path.join(SRC, name + '.vhd')
    x = Text(name + '.vhd', open(path, encoding='latin-1', newline='').read().replace('\r\n', '\n'))
    if name in SPECIAL:
        SPECIAL[name](x)
    elif name in NO_BUS:
        pass
    else:
        returns(x, *bus(x))
    if name in EXACT:
        EXACT[name](x)
    text = HEAD % (name + '.vhd') + re.sub(r'[ \t]+$', '', x.t, flags=re.M).rstrip('\n') + '\n'
    if re.search(r"'Z'|\binout\b|others => 'Z'", re.sub(r'--[^\n]*', '', text)):
        sys.exit('gen.py: %s: a tri-state is left' % name)
    return text


def upstream(out):
    """upstream's files for GHDL: the exact forms above, `default` renamed, and its own simulation reading of a 'Z'"""
    for f in sorted(os.listdir(SRC)):
        if not f.endswith('.vhd'):
            continue
        name = f[:-4]
        x = Text(f, open(os.path.join(SRC, f), encoding='latin-1', newline='').read().replace('\r\n', '\n'))
        if name in EXACT:
            EXACT[name](x)
        if name == 'proc_bus_gba':
            x.sub('      default     : integer;', '      startval    : integer;')
            x.sub('Reg.default', 'Reg.startval', 2)
        if name == 'gba_memorymux':
            # an address that no register drives is the open bus in the copies; 0x070 has a register, but none at bit 0
            x.sub("(gb_bus_out.done /= '0')", "(gb_bus_out.done = '1' or unsigned(gb_bus_out.adr) = 16#70#)")
        if name in ('gba_memorymux', 'gba_savestates'):
            x.sub("if (is_simu = '0') then", 'if (false) then', {'gba_memorymux': 1, 'gba_savestates': 2}[name])
        if name == 'gba_savestates':
            # it reads an undriven bit as 1 there and as 0 in the memory mux: 0 for both, no register takes those bits
            for at in ('i', '32 + i'):
                x.sub("(i) = '0') then internal_databuffer(%s) <= '0'; else internal_databuffer(%s) <= '1';" % (at, at),
                      "(i) = '1') then internal_databuffer(%s) <= '1'; else internal_databuffer(%s) <= '0';" % (at, at))
        open(os.path.join(out, f), 'w', encoding='latin-1').write(x.t)


def main():
    if len(sys.argv) == 3 and sys.argv[1] == '--upstream':
        return upstream(sys.argv[2])
    check = sys.argv[1:] == ['--check']
    bad = 0
    for name in FILES:
        text = make(name)
        dst = os.path.join(HERE, name + '.vhd')
        if check:
            if not os.path.exists(dst) or open(dst, encoding='latin-1').read() != text:
                print('FAIL %s is not what gen.py writes' % os.path.relpath(dst)); bad = 1
        else:
            open(dst, 'w', encoding='latin-1').write(text)
    if check:
        print('%s: gen.py --check (%d files)' % ('FAILED' if bad else 'PASSED', len(FILES)))
    sys.exit(bad)


main()

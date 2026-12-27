#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The parts whose structure differs from the DE10 text, each beside upstream's own text (taken out of the sources here):
#   the cassette averager (Icarus), against ti994a_units_tb.sv; vdp18_hor_vert, tms9900 and tispeechsyn with all below it
#   (GHDL), against ti994a_vhdl_tb.vhd. usage: tb/de25/ti994a_units.sh   needs iverilog and ghdl on PATH; env DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
for t in iverilog vvp ghdl; do command -v $t >/dev/null || { echo "ti994a_units.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/ti994a_units; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd); fail=0
python3 -I - "$O" <<'EOP'
import re, sys
O, t = sys.argv[1], open('Ti994a.sv').read()
m = re.findall(r'`ifdef MISTER_DE25\n`ifdef TI994A_TAPE_ADC\n(.*?)`endif\n`else\n(.*?)`endif\n', t, re.S)
if len(m) != 1: sys.exit('FAIL: %d averagers in Ti994a.sv' % len(m))
def mod(name, s):   # without the ADC itself and the two nets it drives
    s = re.sub(r'wire \[11:0\] adc_data;\nwire +adc_sync;\n', '', s)
    s, n = re.subn(r'ltc2308 #.*?\);\n', '', s, flags=re.S)
    if n != 1: sys.exit('FAIL: no ltc2308 in ' + name)
    bit = '' if 'reg adc_cassette_bit;' in s else 'reg adc_cassette_bit;\n'
    return 'module %s(input CLK_50M, input [11:0] adc_data, input adc_sync, output bit_o, output [11:0] avg_o);\n%s%s' \
           'assign bit_o = adc_cassette_bit; assign avg_o = adc_avg;\nendmodule\n' % (name, bit, s)
a, u = mod('avg_a5', m[0][0]), mod('avg_up', m[0][1])
u = u.replace('reg adc_sync_d;', 'reg adc_sync_d = 0;').replace('reg [11:0] adc_val[0:511];', 'reg [11:0] adc_val[0:511]; initial for(ii=0; ii<512; ii=ii+1) adc_val[ii] = 0;')
u = u.replace('reg [11:0] adc_value;', 'reg [11:0] adc_value = 0;')
a = a.replace('reg adc_sync_d;', 'reg adc_sync_d = 0;').replace('reg [11:0] adc_value;', 'reg [11:0] adc_value = 0;')
open(O + '/avg.sv', 'w').write(u + a)
EOP
iverilog -g2012 -s ti994a_units_tb -o "$O/avg.vvp" tb/de25/ti994a_units_tb.sv "$O/avg.sv"
vvp -n "$O/avg.vvp" > "$O/avg.log"; cat "$O/avg.log"
grep -q '^PASS' "$O/avg.log" || fail=1
sed "s/adc_total - adc_old/adc_total - adc_ring[adc_ptr+9'd1]/" "$O/avg.sv" > "$O/off1.sv"   # the control: a ring one sample short
cmp -s "$O/avg.sv" "$O/off1.sv" && { echo "FAIL control: the edit matched nothing"; fail=1; }
iverilog -g2012 -s ti994a_units_tb -o "$O/ctl.vvp" tb/de25/ti994a_units_tb.sv "$O/off1.sv"
if vvp -n "$O/ctl.vvp" | grep -q '^PASS'; then echo "FAIL control: a ring one sample short passed"; fail=1; else echo "ok   control: a ring one sample short differs"; fi
# ---- the VHDL. The Verilog multiplier and the unused scratchpad RAM as small entities, the same in both libraries
cat > "$O/parts.vhd" <<'EOP'
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity multiplier is port (clk : in std_logic; a, b : in std_logic_vector(17 downto 0); p : out std_logic_vector(35 downto 0); done : out std_logic); end;
architecture rtl of multiplier is begin
  process (clk) begin if rising_edge(clk) then p <= std_logic_vector(unsigned(a) * unsigned(b)); end if; end process;
  done <= '1';
end rtl;
library ieee; use ieee.std_logic_1164.all;
entity scratchpad is port (addr : in std_logic_vector(7 downto 1); din : in std_logic_vector(15 downto 0); dout : out std_logic_vector(15 downto 0); clk, wr : in std_logic); end;
architecture rtl of scratchpad is begin dout <= (others => '0'); end rtl;
EOP
G="-Wno-hide -Wno-binding --std=08 -fsynopsys -fexplicit -frelaxed"; S=fpga/src
# Upstream's speech files are not legal for GHDL in six places: a slice of a type conversion, instances by a name from a `use`
# clause. And its two clock registers start at 0 in the chip, but unknown in a simulator. The copies change those lines only.
python3 -I - "$O" <<'EOP'
import re, sys
E = {'tms5220': [('case std_logic_vector(to_signed(SampleData, 10))(9 downto 7) is', 'case sample_v(9 downto 7) is'),
        ('begin\n\nprocess(clk_i)\n', "\tsignal sample_v : std_logic_vector(9 downto 0);\nbegin\nsample_v <= std_logic_vector(to_signed(SampleData, 10));\nprocess(clk_i)\n"),
        ('\tsignal Clk512kHz   : std_logic;', "\tsignal Clk512kHz   : std_logic := '0';"),
        ('\tsignal ClkCounter  : unsigned(6 downto 0);', "\tsignal ClkCounter  : unsigned(6 downto 0) := (others => '0');"),
        ('SpeechSynth : LPC10_Speech_Synthetizer', 'SpeechSynth : entity work.LPC10_Speech_Synthetizer'),
        # an index out of range (16 with a full FIFO, or below 0) keeps its low four bits in the chip and stops a simulator
        ('fifo(to_integer(unsigned(in_fifo)-unsigned(fifo_len)))', 'fifo(to_integer(unsigned(in_fifo)-unsigned(fifo_len)) mod 16)')],
     'tispeechsyn': [('tms5220_b : tms5220', 'tms5220_b : entity work.tms5220'), ('tms6100_b : tms6100', 'tms6100_b : entity work.tms6100')]}
def wrap(t):   # the synthesiser's filter (10 bits, products of 19) overflows on random speech: the chip wraps, a simulator stops. The same in both texts
    n = 0
    for a, b in ((r'(X\d+C +<= |YNext <= )(Operation[24]);', r'\1wrap10(\2);'), (r'YNext <=  \(Valeur\*EC\)/64;', 'YNext <=  wrap10((Valeur*EC)/64);'),
                 (r'Operation3 <=  KBUS  \*  Operation2;', 'Operation3 <=  wrap19(KBUS  *  Operation2);')):
        t, k = re.subn(a, b, t); n += k
    t, k = re.subn(r'(?m)^signal ET ', 'function wrap10(i : integer) return integer is begin return (i + 512) mod 1024 - 512; end function;\n'
                   'function wrap19(i : integer) return integer is begin return (i + 262144) mod 524288 - 262144; end function;\nsignal ET ', t)
    # a register without a start value: 0 in the chip, -512 in a simulator, which would be one sound sample more. The copy has the 0 written
    t = t.replace('SampleData  : out integer range -512 to 511;', 'SampleData  : out integer range -512 to 511 := 0;')
    if (n, k) != (13, 1): sys.exit('FAIL: the synthesiser reads differently: %d, %d' % (n, k))
    return t
for a, b in (('fpga/src/plc10_speech_synthetizer.vhd', 'up_plc10.vhd'), ('de25/rtl/plc10_speech_synthetizer_a5.vhd', 'a5_plc10.vhd')):
    open(sys.argv[1] + '/' + b, 'w', encoding='latin-1').write(wrap(open(a, encoding='latin-1', newline='').read().replace('\r\n', '\n')))
for f, e in E.items():
    t = open('fpga/src/%s.vhd' % f, encoding='latin-1', newline='').read().replace('\r\n', '\n')
    for a, b in e:
        if t.count(a) != 1: sys.exit('FAIL: %d of %r in %s.vhd' % (t.count(a), a, f))
        t = t.replace(a, b)
    open('%s/up_%s.vhd' % (sys.argv[1], f), 'w', encoding='latin-1').write(t)
EOP
# each library in a directory of its own: they have files of the same name, and GHDL writes an object file for each
mkdir "$O/up"
A5="de25/rtl/vdp18_hor_vert_a5.vhd de25/rtl/tms9900_a5.vhd $O/a5_plc10.vhd de25/rtl/tms6100_a5.vhd de25/rtl/tms5220_a5.vhd de25/rtl/tispeechsyn_a5.vhd"
# shellcheck disable=SC2086
ghdl -a $G --workdir="$O/up" --work=up "$O/parts.vhd" rtl/vdp18/vdp18_pack-p.vhd rtl/vdp18/vdp18_hor_vert.vhd $S/tms9900.vhd \
	"$O/up_plc10.vhd" $S/tms6100.vhd "$O/up_tms5220.vhd" "$O/up_tispeechsyn.vhd"
bench() { # DIRECTORY TESTBENCH [FILE SED-EXPRESSION]: the bench with the copies, one of them changed
	mkdir -p "$1/a5" "$1/t"; B="$G -Wno-shared -P$O/up -P$1/a5"; l=
	for x in $A5; do
		if [ -n "${3:-}" ] && [ "$(basename "$x")" = "$3" ]; then
			sed "$4" "$x" > "$1/$3"; ! cmp -s "$x" "$1/$3" || { echo "the edit matched nothing"; return 1; }; x=$1/$3
		fi; l="$l $x"
	done
	# shellcheck disable=SC2086
	{ ghdl -a $B --workdir="$1/a5" --work=a5 "$O/parts.vhd" rtl/vdp18/vdp18_pack-p.vhd $l && ghdl -a $B --workdir="$1/t" tb/de25/ti994a_vhdl_tb.vhd &&
		cd "$1/t" && ghdl --elab-run $B --workdir="$1/t" "$2" --ieee-asserts=disable; } 2>&1
}
for t in ti994a_hv_tb ti994a_cpu_tb ti994a_speech_tb; do (bench "$O/b_$t" $t > "$O/$t.log" || true) & done
# planted faults in the copies: the bench must finish and count differences
n=0
while IFS='|' read -r name t f e; do n=$((n + 1)); names="${names:-} $name:$t"; (bench "$O/b_$name" "$t" "$f" "$e" > "$O/f_$name.log" || true) & done <<'EOF'
first_line_off|ti994a_hv_tb|vdp18_hor_vert_a5.vhd|s/cnt_vert_q <= first_line_s;/cnt_vert_q <= first_line_s + 1;/
branch_a_clock_longer|ti994a_cpu_tb|tms9900_a5.vhd|s/to_unsigned(8\*cycle_clks_g/to_unsigned(9*cycle_clks_g/
hold_lost_in_reset|ti994a_cpu_tb|tms9900_a5.vhd|s/holda <= hold;.*during reset.*/holda <= '0';/
synthesiser_a_step_late|ti994a_speech_tb|tms5220_a5.vhd|s/^\t\t\tclear_start_speaking <= start_speaking;/\t\t\tclear_start_speaking <= start_speaking and speaking;/
speech_address_not_loaded|ti994a_speech_tb|tms5220_a5.vhd|s/LastAdr <= RomAdr;/LastAdr <= (others => '0');/
fifo_one_byte_off|ti994a_speech_tb|tms5220_a5.vhd|s/^\(fifo_ptr .*\);/\1 - 1;/
EOF
wait
for t in ti994a_hv_tb ti994a_cpu_tb ti994a_speech_tb; do
	grep -v 'warning' "$O/$t.log" | tail -8; grep -q "PASSED: $t" "$O/$t.log" && ! grep -q 'assertion error\|FAILED\|error:' "$O/$t.log" || { echo "FAIL $t"; fail=1; }
done
for x in $names; do
	l=$O/f_${x%%:*}.log; w=$(grep -m1 "FAILED: ${x#*:}, " "$l" || true)
	[ -n "$w" ] && echo "ok   fault ${x%%:*}: ${w##*FAILED: }" || { echo "FAIL fault ${x%%:*}: not caught, or did not run"; tail -3 "$l"; fail=1; }
done
[ $fail = 0 ] && echo "PASSED: ti994a_units, $((n + 1)) planted faults caught" || { echo "FAILED: ti994a_units"; exit 1; }

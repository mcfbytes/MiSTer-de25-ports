# SPDX-License-Identifier: GPL-3.0-or-later
# Judges the logs of oric_top.sh: Verilator's, slang's and yosys's. usage: python3 -I tb/de25/oric_top.py OUT ARM [fault]
# oric_top.allow has one finding a line: TOOL or TOOL@ARM ; regular expression (one file, one name) ; reason
import re
import sys

if sys.argv[1] == 'prepare':
    # Small repairs of the netlist, stubs with a two-output de25_pll_core, a RAM block
    O = sys.argv[2]
    n = open(O + '/core.v').read()
    # GHDL writes a ROM as one number of 131072 digits, which no tool here takes: its ports and one register instead
    n, k = re.subn(r'(?ms)^(module (\w+)_Bprom\b.*?\);\n).*?^endmodule', lambda m: m.group(1) + '  reg [7:0] rom_q;\n  assign data = rom_q;\n'
        '  always @(posedge clk) rom_q <= %saddr[7:0];\nendmodule' % ('{8{bank}} ^ ' if 'bank' in m.group(1) else ''), n)
    if k != 5: sys.exit('FAIL oric_top: %d ROMs in the netlist, wanted 5' % k)
    # yosys-slang makes the same name for \a.b when it flattens; registers without a start value power up at 0
    n = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', n)
    n = re.sub(r'(?m)^( *reg +(?:\[[^]]+\] +)?[A-Za-z_]\w*) *;', r'\1 = 0;', n)
    open(O + '/core.v', 'w').write(n)
    s = open('tb/de25/de25_stubs.sv').read()
    t = re.sub(r'module de25_pll_core\(.*?endmodule\n', '', s, flags=re.S)
    if t == s: sys.exit('FAIL oric_top: no de25_pll_core in de25_stubs.sv')
    open(O + '/stubs.sv', 'w').write(t + """
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk; assign outclk_1 = refclk; assign locked = ~rst;
endmodule
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= mem[address_a]; end
endmodule
""")
    sys.exit(0)
O, arm = sys.argv[1:3]
bad = []
VHD = r'^%Warning-\w+: (?:[^: ]*/)?core_kw\.v:'      # the VHDL's netlist: its ports only (`()` is an open output: VHDL has no open input)


def log(tool):
    s = open('%s/%s.%s.log' % (O, arm, tool), errors='replace').read()
    return re.sub(r'[^\s:]*/planted/', '', s)           # a planted Oric.sv is judged as the file it stands for


# every Verilator message with its first indented lines, as one line; an open pin's direction is in the port line below it
msgs = re.split(r'(?m)^(?=%(?:Warning|Error))', log('lint'))[1:]
CORE = r"^%Warning-\w+: (?:[^: ]*/)?(Oric\.sv|(?:de25/)?rtl/[^: ]*\.s?v|[^: ]*/ltc2308\.sv|[^: ]*/adc\.sv):"
ANY = r'^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|PINNOTFOUND|BLKANDNBLK|MODDUP):'
OWN = r'^%Warning-(WIDTH\w*|UNDRIVEN|LATCH|UNOPTFLAT|PINMISSING|PINCONNECTEMPTY|CASEINCOMPLETE|CASEOVERLAP|SELRANGE|COMBDLY|BLKSEQ|INITIALDLY|MULTITOP|ALWCOMBORDER):'
for m in msgs:
    head = m.split('\n')[0]
    if re.search(ANY, head):
        bad.append(('verilator', head))
    elif re.search(VHD, head) and re.search(r'^%Warning-PINMISSING|port connection', head) and not re.search(r'\|\s*output\b', m):
        bad.append(('verilator', head))
    elif re.search(CORE, head) and re.search(OWN, head):
        if 'WIDTHEXPAND: sys/ltc2308.sv' in head:
            continue                                   # framework text, values widened with zeros: nothing of the core is cut
        if ': Logical operator ' in head:
            continue                                   # `!bus`, `if (bus)`, `bus && x`: every bit is tested, none is cut
        if head.startswith('%Warning-PIN') and re.search(r'\|\s*output\b', m):
            continue                                   # an output left open
        bad.append(('verilator', head))
s = log('slang')
if not re.search(r'(?m)^Build (succeeded|failed)', s):
    bad.append(('slang', 'did not run: ' + s[-300:].replace('\n', ' ')))
bad += [('slang', x) for x in s.split('\n') if ': ERROR: ' in x]
y = log('yosys')
if len(re.findall(r'(?m)^Found and reported \d+ problems', y)) != 2:
    bad.append(('yosys', 'did not reach its check: ' + y[-300:].replace('\n', ' ')))
yl = y.split('\n')
for i, x in enumerate(yl):
    if re.search(r'ERROR: |onflicting|has no driver|logic loop', x) and not x.startswith('Found and'):
        bad.append(('yosys', x))
allow = [[p.strip() for p in x.split(' ; ')] for x in open('tb/de25/oric_top.allow') if x.strip() and x[0] != '#']
allow = [[t.split('@')[0], rx, why] for t, rx, why in allow if t.split('@')[1:] in ([], [arm])]    # TOOL@adc: that arm only
left, used = [], set()
for tool, text in bad:
    for i, (t, rx, why) in enumerate(allow):
        if t == tool and re.search(rx, text):
            used.add(i)
            break
    else:
        left.append('%s %s' % (tool, re.sub(r' \[\d+\]', ' [n]', text)[:300]))
for x in sorted(set(left)):
    print('FAIL ' + x)
idle = [] if len(sys.argv) > 3 and sys.argv[3] else [allow[i][1] for i in range(len(allow)) if i not in used]
for x in idle:
    print('FAIL oric_top.allow: matches nothing: ' + x)
print('oric_top %s: %d messages of verilator, %d findings allowed, %d not' % (arm, len(msgs), len(bad) - len(left), len(left)))
sys.exit(1 if left or idle else 0)

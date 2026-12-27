#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as VIC20_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), the VHDL as GHDL
# netlists (tb/de25/vic20_vhdl.sh; ascal with the build's generics), stand-ins for the HPS, the PLLs and the clock cells.
#   verilator   an error, an implicit net, a missing pin or module or a doubly driven net anywhere; and in the core's own
#               Verilog an undriven net, a latch, a loop, an open input or a width that does not fit
#   slang       emu with the VHDL's netlist, as IEEE 1800: a name used above its declaration (Verilator says nothing)
#   yosys       the same text, elaborated: a net without a driver, or with two (Verilator misses two assigns)
# usage: tb/de25/vic20_top.sh [F]   F: planted faults in VIC20.sv, each of which must fail with its own message
# needs GHDL, Verilator 5, yosys with slang   env: DE25_TB_OUT (default tb/out/de25); FAULT, a sed script (the F arm's)
# Status: see de25/NOTES.md, "Checks".
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/vic20_top_faults; mkdir -p "$L"; bad=0
	while IFS='|' read -r n w s; do
		if FAULT=$s DE25_TB_OUT=$L/$n sh tb/de25/vic20_top.sh > "$L/$n.log" 2>&1; then echo "FAIL $n: not found"; bad=1
		elif grep -qE "$w" "$L/$n.log"; then echo "ok   $n: found"
		else echo "FAIL $n: failed, but without $w"; tail -3 "$L/$n.log"; bad=1; fi
	done <<'EOF'
no_declaration|IMPLICIT.*pll_locked|s/^wire        clk_sys, clk_sdram, pll_locked;/wire clk_sys, clk_sdram;/
no_driver|UNDRIVEN.*sdram_parked|/^sdram ram/,/^);/s/\.parked(sdram_parked),/.parked(),/
two_drivers|MULTIDRIVEN|s/^assign AUDIO_S = 0;/reg dup; always @(posedge clk_sys) dup <= reset; always @(posedge CLK_50M) dup <= reset; assign AUDIO_S = dup;/
wrong_pin|PINNOTFOUND.*rom_stdx|s/\.rom_std(rom_std)/.rom_stdx(rom_std)/
open_pin|PINMISSING.*conf_clk|/^\t\.conf_clk(clk_sys),/d
narrow_net|WIDTH.*audio|s/^wire  \[5:0\] audio;/wire [4:0] audio;/
late_use|slang .*'mc_wait' used before its declaration|/^wire        mc_wait   =/d; s/^wire mc_dl = /wire mc_wait = (mc_cnt != 0); &/
two_assigns|conflicting drivers for .*AUDIO_MIX|s/^assign AUDIO_MIX = 0;/&  assign AUDIO_MIX = {2{reset}};/
no_wait_driver|yosys .*mc_nvram_sel.* no driver|s/^\t\.mc_nvram_sel(mc_nvram_sel),/\t.mc_nvram_sel(),/
EOF
	[ $bad = 0 ] && echo "PASSED: vic20_top faults" || { echo "FAILED: vic20_top faults"; exit 1; }
	exit 0
fi
for t in ghdl verilator yosys; do command -v $t >/dev/null || { echo "vic20_top.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/vic20_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
sh tb/de25/vic20_vhdl.sh "$O" netlist
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v05" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v05"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('VIC20_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL vic20_top: missing %s' % missing)
if os.environ.get('FAULT'):
    import subprocess
    new = subprocess.run(['sed', os.environ['FAULT'], 'VIC20.sv'], capture_output=True, encoding='latin-1', check=True).stdout
    if new == open('VIC20.sv', encoding='latin-1', newline='').read(): sys.exit('FAIL vic20_top: the fault changes nothing')
    open(O + '/VIC20.sv', 'w', encoding='latin-1', newline='').write(new)
    hdl = [O + '/VIC20.sv' if f.endswith('VIC20.sv') else f for f in hdl]
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
# GHDL's netlists: every module once. An entity the core's Verilog instantiates gets a shell if a name in it is spelled in
# another case there: Quartus matches VHDL names without regard to case, Verilator does not
sv = ''.join(open(f, encoding='latin-1').read() for f in ('VIC20.sv', 'rtl/iec_drive/c1541_logic.sv'))
spell = {n.lower(): n for n in re.findall(r'\.(\w+)\s*\(', sv)}
seen, out = set(), []
for ent, top in (('vic20', 'VIC20'), ('c1530', 'c1530'), ('t65', 'T65'), ('iecdrv_via6522', 'iecdrv_via6522')):
    t = open('%s/%s.v' % (O, ent)).read()
    t = re.sub(r'\\(\w+)\.(\w+)(?=\s)', r'\1__\2', t)      # GHDL 7's `\ram.q_b `: yosys makes the same name itself
    for m in re.finditer(r'^module (\S+)(.*?)^endmodule', t, re.M | re.S):
        if m.group(1) not in seen:
            seen.add(m.group(1)); out.append(m.group(0))
    m = re.search(r'^module (%s)\s*\((.*?)\);' % ent, t, re.M | re.S | re.I)
    if not m: sys.exit('FAIL vic20_top: no module %s in the netlist' % ent)
    ports = re.findall(r'(input|output)\s+(\[[^\]]+\])?\s*(\w+)', m.group(2))
    if m.group(1) != top or any(spell.get(p[2].lower(), p[2]) != p[2] for p in ports):
        out = [re.sub(r'^module %s\b' % m.group(1), 'module %s_nl' % ent, o) for o in out]
        out.append('module %s(%s);\n%s_nl u(%s);\nendmodule' % (top,
            ', '.join('%s wire %s %s' % (d, w, spell.get(p.lower(), p)) for d, w, p in ports), ent,
            ', '.join('.%s(%s)' % (p, spell.get(p.lower(), p)) for d, w, p in ports)))
open(O + '/vic20_vhdl.v05', 'w').write('\n\n'.join(out) + '\n')
print('vic20_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# shellcheck disable=SC2046
verilator --lint-only +1364-2005ext+v05 --no-timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
	$(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv "$O/fw_stubs.sv" \
	tb/de25/vic20_stubs.sv $(cat "$O/files") "$O/vic20_vhdl.v05" "$O/ascal.v05" > "$O/lint.log" 2>&1 || true
fail=0
C='([^: ]*/)?(VIC20\.sv|rtl/[^:]*|de25/rtl/[^:]*):'
echo "verilator: $(grep -c '^%Warning' "$O/lint.log" || true) warnings, $(grep -c '^%Error' "$O/lint.log" || true) errors; in the core's Verilog:"
grep -E "^%Warning-[A-Z]*: $C" "$O/lint.log" | sed -n 's/^%Warning-\([A-Z]*\).*/\1/p' | sort | uniq -c
grep -q '%Warning' "$O/lint.log" || { echo "FAIL vic20_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP|PINNOTFOUND):' "$O/lint.log" || true)
[ -z "$bad" ] || { echo "FAIL vic20_top verilator:"; echo "$bad" | cut -c1-300 | head -30; fail=1; }
core=$(grep -E "^%Warning-(WIDTH[A-Z]*|UNDRIVEN|LATCH|UNOPTFLAT|PINMISSING): $C" "$O/lint.log" || true)
# Allowed, each for its reason:
no() { core=$(echo "$core" | grep -vE "$1" || true); }
# a vector tested for zero, and an operand widened with zeros, lose nothing
no '^%Warning-WIDTHTRUNC: .*: Logical operator (LOGNOT|LOGAND|LOGOR|IF|COND) expects 1 bit|^%Warning-WIDTHEXPAND: .*: Operator [A-Z]+ expects'
# hps_io: every output may stay open, and these inputs of features the core has not; they read 0. EXT_BUS is for ARM-side extensions
out=$(sed -n 's@//.*@@; s/=.*//; s/\[VDNUM\]//; s/[[:space:],]*$//; s/^[[:space:]]*output.*[[:space:]]//p' sys/hps_io.sv | tr '\n' '|')
no "VIC20\.sv:.*missing pin: '(${out}joystick_[0-5]_(rumble|ffb)|ps2_(kbd|mouse)_(clk|data)_in|ps2_kbd_led_(status|use)|video_rotated|new_vmode|status_(in|set)|info(_req)?|ioctl_(upload_req|upload_index|din)|save_idle|EXT_BUS)'"
# outputs of the machine and of video_cleaner that upstream leaves open too
no "VIC20\.sv:.*missing pin: '(cass_write|VGA_DE|DE_out)'"
# outputs of the drives' CPU, VIAs and RAMs, open upstream too, and the ports altera_syncram does not have in the mode each instance sets
no "c1541_(logic|multi)\.sv:.*missing pin: '(Sync|EF|MF|XF|ML_n|VP_n|VDA|VPA|Regs|NMI_ack|phi2_ref|q_a)'"
no "ram_a5\.sv:.*missing pin: '(clock1|address_b|q_b|q_a)'"
# hps_io's wide outputs, whose upper bits upstream leaves out: 64 options, 25 address bits, a byte of index, 32 bits of size, 16 buttons
no "VIC20\.sv:.*Output port connection '(status|ioctl_index|ioctl_addr|img_size|joystick_[01])' expects (128|16|27|64|32) bits .* VARREF '(status|ioctl_index|ioctl_addr|img_size|joy[ab])' generates (64|8|25|32|16) bits"
# four bits of colour through an 8-bit cleaner, in and out at the same end; five menu flags of 16; two bits of scale
no "VIC20\.sv:.*(Input port connection '[RGB]' expects 8 bits .* VARREF '[rgb]' generates 4 bits|Output port connection 'VGA_[RGB]' expects 8 bits .* VARREF '[RGB]' generates 4 bits)"
no "VIC20\.sv:.*Input port connection '(status_menumask' expects 16 bits .* REPLICATE generates 5 bits|SCALE' expects 3 bits .* SEL generates 2 bits)"
# upstream's counters are wider than the arrays they index: the table of tracks (0 to 41 for a D64; a G64 does not use the
# result), five bits of a nibble (0 to 4), and the two drives' slots of four: a read of no drive goes nowhere, a write is none
no "c1541_track\.sv:.*Bit extraction of array\[40:0\] requires 6 bit index, not 7 bits"
no "c1541_gcr\.sv:.*Bit extraction of var\[4:0\] requires 3 bit index, not 4 bits"
no "c1541_multi\.sv:.*Bit extraction of array\[1:0\] requires 1 bit index, not 2 bits"
[ -z "$core" ] || { echo "FAIL vic20_top, in the core's own Verilog:"; echo "$core" | cut -c1-260; fail=1; }
# emu a second time, without the shell: GHDL's netlist as Verilog-2005
{ echo '`begin_keywords "1364-2005"'; cat "$O/vic20_vhdl.v05"; echo '`end_keywords'; } > "$O/vic20_vhdl_y.v"
SL="--std 1800-2017 --blackboxed-module altera_syncram --blackboxed-module video_freak --error-limit 0 --unroll-limit 20000 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys"
SL="$SL $(grep -v 'de25/de25_top\.sv' "$O/files" | tr '\n' ' ') $O/fw_stubs.sv tb/de25/vic20_stubs.sv $O/vic20_vhdl_y.v"
yosys -m slang -p "read_slang --ast-compilation-only $SL" > "$O/slang.log" 2>&1 || true
yosys -m slang -p "read_slang --keep-hierarchy --allow-use-before-declare $SL; hierarchy; proc; check" > "$O/yosys.log" 2>&1 || true
grep -qE '^Build (succeeded|failed)' "$O/slang.log" || { echo "FAIL vic20_top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
grep -q '^Found and reported [0-9]* problems' "$O/yosys.log" || { echo "FAIL vic20_top: yosys did not reach its check"; tail -3 "$O/yosys.log"; fail=1; }
# Framework text that every released core builds with, by file and name; `pol` goes with framework fix C7
late=$(grep ': ERROR: ' "$O/slang.log" | grep -vE "^sys/(hps_io\.sv:[0-9]+: ERROR: identifier '(VD|AW|DW|fp_dout|byte_cnt|gamma_en|vid_(int|hcnt|vcnt|htime|vtime|pix|vtime_hdmi|ccnt|pixrep|de_h|de_v|fclks))|(video_mixer\.sv|scandoubler\.v|hq2x\.sv):[0-9]+: ERROR: identifier 'DWIDTH|scandoubler\.v:[0-9]+: ERROR: identifier 'hbo|hq2x\.sv:[0-9]+: ERROR: identifier '(nextpatt|AWIDTH)|gamma_corr\.sv:[0-9]+: ERROR: identifier 'gamma(_index)?|video_cleaner\.sv:[0-9]+: ERROR: identifier 'pol)' used before its declaration" || true)
[ -z "$late" ] || { echo "$late" | sed 's/^/FAIL slang /' | cut -c1-260 | head -30; fail=1; }
# `i` is the loop variable of a5_tdp's two always blocks, set before each use: no hardware
drv=$(grep -E 'ERROR: |conflicting drivers|Drivers conflicting with a constant|used but has no driver|logic loop' "$O/yosys.log" | grep -vE 'conflicting drivers for a5_tdp\$[^ ]*\.\\i \[[0-9]+\]:$' || true)
[ -z "$drv" ] || { echo "$drv" | sed 's/^/FAIL yosys /' | cut -c1-260 | head -40; fail=1; }
[ $fail = 0 ] && echo "PASSED: vic20_top" || { echo "FAILED: vic20_top"; exit 1; }

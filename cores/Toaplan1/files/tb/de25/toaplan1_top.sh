#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Toaplan1_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), ascal as a GHDL
# netlist with the build's generics, stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error or implicit net is a failure; in the core's files also a port width mismatch
#               or truncation (de25/rtl/ alone: upstream's text has many), an undriven net, a latch and a missing pin, less the hps_io pins Suna8bit.sv leaves open (OPEN)
#   slang       the core's Verilog read by yosys's slang front end as IEEE 1800: use before declaration, a procedural
#               assignment to a net, two drivers of a variable are errors, as in Quartus Prime Pro. The framework's sys/ files have such uses
#               of their own (hps_io.sv's VD and others); they are not this core's and are not counted
#   yosys       emu elaborated whole; its check command: two drivers, an undriven net that is read, a combinational loop
#   controls    the DE10 text of rtl/mem/cache.v must fail slang, and the faults planted in ddram_arb.sv must fail verilator and yosys
# usage: tb/de25/toaplan1_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/toaplan1_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the Z80's VHDL as a netlist (93); the core's other VHDL modules are stand-ins (toaplan1_stubs.sv)
mkdir -p "$O/vhdl"
VH="rtl/modules/T80/T80_Pack.vhd rtl/modules/T80/T80_MCode.vhd rtl/modules/T80/T80_ALU.vhd rtl/modules/T80/T80_Reg.vhd rtl/modules/T80/T80.vhd rtl/modules/T80/T80pa.vhd"
# shellcheck disable=SC2086
ghdl -a --std=93 -fsynopsys -fexplicit --workdir="$O/vhdl" $VH 2> "$O/vhdl.err" || { cat "$O/vhdl.err"; echo "FAIL toaplan1_top: VHDL"; exit 1; }
ghdl --synth --std=93 -fsynopsys -fexplicit --syn-binding --workdir="$O/vhdl" --out=verilog T80pa > "$O/t80.v" 2> "$O/t80.err" || { grep error "$O/t80.err"; exit 1; }
grep -q '^module t80_reg' "$O/t80.v" || { echo "FAIL toaplan1_top: the CPU's netlist is not whole"; exit 1; }
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Toaplan1_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL toaplan1_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
inc = re.findall(r'^set_global_assignment -name SEARCH_PATH\s+\[file join \$::quartus\(qip_path\) (\S+) ?\]', open('de25/files_de25.qip').read(), re.M)
open(O + '/inc', 'w').write(''.join('-I%s\n' % d for d in sorted(set([os.path.normpath('de25/' + d) for d in inc] + [os.path.dirname(f) for f in hdl]))))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('toaplan1_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# upstream text: fx68k writes fields of one struct both ways; the OPL2 and the TMS320C10 give a variable an initial value
# beside its one block. Whether Quartus Prime Pro takes these is for the first build to show (de25/NOTES.md)
cat > "$O/waive.vlt" <<'VLT'
`verilator_config
lint_off -rule BLKANDNBLK -file "*fx68k.sv"
lint_off -rule MULTIDRIVEN -file "*/opl2_fpga_MiSTer/src/*.sv"
lint_off -rule MULTIDRIVEN -file "*/IKA32010.sv"
VLT
fail=0
# NAME FILELIST: emu read by the same front end, then yosys's own driver check into NAME.log. It cannot lower fx68k, the
# TMS320C10 or the OPL2's operators: black boxes here, so their drivers are not checked. video_freak, the
# framework's, mixes the two kinds of assignment in one block, which this front end does not take: a black box here
drive() {
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 100000 --blackboxed-module video_freak --blackboxed-module T80pa --blackboxed-module fx68k --blackboxed-module IKA32010 --blackboxed-module control_operators \
		--error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Irtl/modules/fx68k \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc") $(tr '\n' ' ' < "$2") tb/de25/toaplan1_stubs.sv $O/t80.v; proc; check; opt_clean" > "$O/$1.log" 2>&1 || true
}
# NAME FILELIST: verilator over the whole design into NAME.log
vlint() {
	# shellcheck disable=SC2046
	verilator --lint-only --timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		-UVERILATOR $(cat "$O/defs") -I"$O" -I. -Irtl/modules/fx68k -Isys/de25 -Isys $(cat "$O/inc") --top-module de25_top "$O/waive.vlt" tb/de25/hps_subsys_bfm.sv \
		"$O/fw_stubs.sv" tb/de25/toaplan1_stubs.sv $(cat "$2") "$O/ascal.v" "$O/t80.v" > "$O/$1.log" 2>&1 || true
}
# NAME FILELIST: slang over emu into NAME.log
slang() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Irtl/modules/fx68k \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc") $(tr '\n' ' ' < "$2") tb/de25/toaplan1_stubs.sv $O/t80.v" > "$O/$1.log" 2>&1 || true
}
CORE='(Arcade-Toaplan1\.sv|rtl/|de25/rtl/|ctl/)'
SL="^$CORE.*(ERROR|error:)"
WARN="^%Warning-((UNDRIVEN|LATCH|PINMISSING): $CORE|WIDTH[A-Z]*: de25/rtl/)"
vlint lint "$O/files"
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/lint.log" | grep -vE 'MULTIDRIVEN.*: (sys/de25/de25_rst_sync|rtl/modules/fx68k/|rtl/modules/IKA32010/)' || true)
own=$(grep -E "$WARN" "$O/lint.log" | grep -vFf tb/de25/toaplan1_top.allow || true)
grep -q '%Warning' "$O/lint.log" || { echo "FAIL toaplan1_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL toaplan1_top verilator:"; printf "%s\n" "$bad" | head -30; fail=1; }
[ -z "$own" ] || { echo "FAIL toaplan1_top, the core's files:"; printf "%s\n" "$own" | head -30; fail=1; }
slang slang "$O/files"
grep -q 'slang\|SLANG' "$O/slang.log" || { echo "FAIL toaplan1_top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
bad=$(grep -E "$SL" "$O/slang.log" || true)
[ -z "$bad" ] || { echo "FAIL toaplan1_top slang:"; printf "%s\n" "$bad" | head -30; fail=1; }
drive drive "$O/files"
# allowed: Hq2x's mono, left open by sys/scandoubler.v (its input is not used); the loop variable of the framework's a5_tdp,
# the static locals of the save-state interface's functions, and data_b of one RAM, whose default the stand-in's reader drops
EXT="^Warning: Wire video_mixer.*sd[.]Hq2x[.]mono is used but has no driver|^Warning: multiple conflicting drivers for emu[.].*[.]ram[.]ram[.]i \[|^Warning: multiple conflicting drivers for emu[.].*t1_ss[.]ssbus[.]|^Warning: Wire emu[.].*rom_controller[.]sound_rom[.]data_b"
bad=$(grep -E '^Warning: (multiple conflicting drivers|Wire .* is used but has no driver|found logic loop|Driver-driver conflict)' "$O/drive.log" | \
	grep -vE "$EXT" || true)
[ -z "$bad" ] || { echo "FAIL toaplan1_top drivers:"; printf "%s\n" "$bad" | head -30; fail=1; }
# the controls, on copies under $O/ctl
mkdir -p "$O/ctl"
sed 's/MISTER_DE25$/T1_CTL_OFF/' rtl/mem/cache.v > "$O/ctl/cache.v"
sed 's/^endmodule/wire ctl_u, ctl_v = ctl_u; wire [3:0] ctl_n = {8{ctl_v}}; reg ctl_l; assign ctl_i = ctl_v;\
always @* if (ctl_v) ctl_l = ctl_n[0];\
wire ctl_m; assign ctl_m = ctl_v; assign ctl_m = ctl_l;\
wire [1:0] ctl_x; assign ctl_x = {ctl_x[0], ~ctl_x[1]};\
endmodule/' rtl/ddram_arb.sv > "$O/ctl/ddram_arb.sv"
sed "s|^rtl/mem/cache.v\$|$O/ctl/cache.v|" "$O/files" > "$O/files_s"
sed "s|^rtl/ddram_arb.sv\$|$O/ctl/ddram_arb.sv|" "$O/files" > "$O/files_v"
slang ctl_slang "$O/files_s"; vlint ctl_lint "$O/files_v"; drive ctl_drive "$O/files_v"
seen() { if sed "s|[^ ]*toaplan1_top/ctl/|ctl/|" "$O/$1.log" | grep -qE "$2"; then echo "ok   control: $3"; else echo "FAIL control not seen: $3"; fail=1; fi; }
seen ctl_slang "$SL.*cache_din" "slang, a use before declaration in rtl/mem/cache.v"
for w in UNDRIVEN:ctl_u WIDTHTRUNC: IMPLICIT:ctl_i LATCH:ctl_l; do
	seen ctl_lint "^%Warning-${w%%:*}: ctl/ddram_arb.sv.*${w#*:}" "verilator, ${w%%:*}"
done
seen ctl_drive "^Warning: (multiple conflicting drivers|Driver-driver conflict) for .*ctl_m" "yosys, two drivers"
seen ctl_drive "^Warning: Wire .*ctl_u.* is used but has no driver" "yosys, an undriven net"
seen ctl_drive "^Warning: found logic loop" "yosys, a combinational loop"
[ $fail = 0 ] && echo "toaplan1_top: PASS" || { echo "toaplan1_top: FAIL"; exit 1; }

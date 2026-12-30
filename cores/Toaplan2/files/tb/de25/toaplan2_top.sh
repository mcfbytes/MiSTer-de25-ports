#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as Toaplan2_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), ascal as a GHDL
# netlist with the build's generics, stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error or implicit net is a failure; in the core's files also a port width mismatch
#               or truncation (de25/rtl/ alone: upstream's text has many), an undriven net, a latch and a missing pin, less what toaplan2_top.allow lists
#   slang       the core's Verilog read by yosys's slang front end as IEEE 1800: use before declaration, a procedural
#               assignment to a net, two drivers of a variable are errors, as in Quartus Prime Pro. The framework's sys/ files have such uses
#               of their own (hps_io.sv's VD and others); they are not this core's and are not counted
#   yosys       emu elaborated whole; its check command: two drivers, an undriven net that is read, a combinational loop
#   controls    the DE10 text of rtl/board/t2_board.sv must fail slang, and the faults planted in t2_reset.sv must fail verilator and yosys
# usage: tb/de25/toaplan2_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/toaplan2_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the Z80's VHDL as a netlist (93)
mkdir -p "$O/vhdl"
VH="rtl/modules/T80/T80_Pack.vhd rtl/modules/T80/T80_ALU.vhd rtl/modules/T80/T80_Reg.vhd rtl/modules/T80/T80_MCode.vhd rtl/modules/T80/T80.vhd"
# one instance label renamed in the copy: "alu" and its port Q make GHDL's netlist name a net like the signal ALU_Q
for f in $VH; do sed -E 's/^([[:space:]]*)alu([[:space:]]*:[[:space:]]*T80_ALU)/\1u_alu\2/I' "$f" > "$O/vhdl/$(basename "$f")"; done
# shellcheck disable=SC2086
(cd "$O/vhdl" && ghdl -a --std=93 -fsynopsys -fexplicit -Wno-hide $(basename -a $VH)) 2> "$O/vhdl.err" || { cat "$O/vhdl.err"; echo "FAIL toaplan2_top: VHDL"; exit 1; }
ghdl --synth --std=93 -fsynopsys -fexplicit --syn-binding -gMode=0 -gIOWait=1 --workdir="$O/vhdl" --out=verilog T80 > "$O/t80.v" 2> "$O/t80.err" || { grep error "$O/t80.err"; exit 1; }
sed -i 's/^module [Tt]80$/module T80 #(parameter Mode = 0, IOWait = 1)/' "$O/t80.v"
grep -q '^module t80_reg' "$O/t80.v" || { echo "FAIL toaplan2_top: the CPU's netlist is not whole"; exit 1; }
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O = sys.argv[1]
e = qfiles.parse('Toaplan2_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL toaplan2_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
inc = re.findall(r'^set_global_assignment -name SEARCH_PATH\s+\[file join \$::quartus\(qip_path\) (\S+) ?\]', open('de25/files_de25.qip').read(), re.M)
open(O + '/inc', 'w').write(''.join('-I%s\n' % d for d in sorted(set([os.path.normpath('de25/' + d) for d in inc] + [os.path.dirname(f) for f in hdl]))))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('toaplan2_top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
# upstream text: fx68k writes fields of one struct both ways; the OPL2 gives a variable an initial block beside its one always_ff.
# Whether Quartus Prime Pro takes these is for the first build to show (de25/NOTES.md)
cat > "$O/waive.vlt" <<'VLT'
`verilator_config
lint_off -rule BLKANDNBLK -file "*fx68k.sv"
lint_off -rule MULTIDRIVEN -file "*/opl2_fpga_MiSTer/src/*.sv"
VLT
fail=0
# NAME FILELIST: emu read by the same front end, then yosys's own driver check into NAME.log. It cannot lower the modules named
# as black boxes here, so their drivers are not checked. video_freak, the
# framework's, mixes the two kinds of assignment in one block, which this front end does not take: a black box here
drive() {
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 100000 --blackboxed-module video_freak --blackboxed-module raizing_z80 --blackboxed-module T80 --blackboxed-module fx68k --blackboxed-module control_operators \
		--error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Irtl/modules/fx68k \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc") $(tr '\n' ' ' < "$2") tb/de25/toaplan2_stubs.sv $O/t80.v; proc; check; opt_clean" > "$O/$1.log" 2>&1 || true
}
# NAME FILELIST: verilator over the whole design into NAME.log
vlint() {
	# shellcheck disable=SC2046
	verilator --lint-only --timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		-UVERILATOR $(cat "$O/defs") -I"$O" -I. -Irtl/modules/fx68k -Isys/de25 -Isys $(cat "$O/inc") --top-module de25_top "$O/waive.vlt" tb/de25/hps_subsys_bfm.sv \
		"$O/fw_stubs.sv" tb/de25/toaplan2_stubs.sv $(cat "$2") "$O/ascal.v" "$O/t80.v" > "$O/$1.log" 2>&1 || true
}
# NAME FILELIST: slang over emu into NAME.log
slang() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. -Irtl/modules/fx68k \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc") $(tr '\n' ' ' < "$2") tb/de25/toaplan2_stubs.sv $O/t80.v" > "$O/$1.log" 2>&1 || true
}
CORE='(Arcade-Toaplan2\.sv|rtl/|de25/rtl/|ctl/)'
SL="^$CORE.*(ERROR|error:)"
WARN="^%Warning-((UNDRIVEN|LATCH|PINMISSING): $CORE|WIDTH[A-Z]*: de25/rtl/)"
vlint lint "$O/files"
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/lint.log" | grep -vE 'MULTIDRIVEN.*: (sys/de25/de25_rst_sync|rtl/modules/fx68k/)' || true)
own=$(grep -E "$WARN" "$O/lint.log" | grep -vFf tb/de25/toaplan2_top.allow || true)
grep -q '%Warning' "$O/lint.log" || { echo "FAIL toaplan2_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL toaplan2_top verilator:"; printf "%s\n" "$bad" | head -30; fail=1; }
[ -z "$own" ] || { echo "FAIL toaplan2_top, the core's files:"; printf "%s\n" "$own" | head -30; fail=1; }
slang slang "$O/files"
grep -q 'slang\|SLANG' "$O/slang.log" || { echo "FAIL toaplan2_top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
bad=$(grep -E "$SL" "$O/slang.log" || true)
[ -z "$bad" ] || { echo "FAIL toaplan2_top slang:"; printf "%s\n" "$bad" | head -30; fail=1; }
# t2_sdram_la.sv's table of constants has a romstyle, which this front end takes for a memory only: read without it here
sed 's/^(\* romstyle = "logic" \*) //' rtl/platform/t2_sdram_la.sv > "$O/t2_sdram_la.sv"
nola() { sed -i "s|^rtl/platform/t2_sdram_la.sv\$|$O/t2_sdram_la.sv|" "$1"; }
cp "$O/files" "$O/files_d"; nola "$O/files_d"; drive drive "$O/files_d"
grep -q "Executing CHECK pass" "$O/drive.log" || { echo "FAIL toaplan2_top: yosys did not reach its check"; grep -m3 "ERROR" "$O/drive.log"; fail=1; }
# allowed: Hq2x's mono, left open by sys/scandoubler.v (its input is not used); the loop variable of the framework's a5_tdp;
# the hidden result variable of a function that returns in every arm
EXT="^Warning: Wire video_mixer.*sd[.]Hq2x[.]mono is used but has no driver|^Warning: Wire emu[.].*t2_state_pkg[.]oki_words[.]oki_words.* is used but has no driver|^Warning: multiple conflicting drivers for emu[.].*[.]ram[.]i \\["
bad=$(grep -E '^Warning: (multiple conflicting drivers|Wire .* is used but has no driver|found logic loop|Driver-driver conflict)' "$O/drive.log" | \
	grep -vE "$EXT" || true)
[ -z "$bad" ] || { echo "FAIL toaplan2_top drivers:"; printf "%s\n" "$bad" | head -30; fail=1; }
# the controls, on copies under $O/ctl
mkdir -p "$O/ctl"
sed 's/MISTER_DE25$/TP_CTL_OFF/' rtl/board/t2_board.sv > "$O/ctl/t2_board.sv"
sed 's/^endmodule/wire ctl_u, ctl_v = ctl_u; wire [3:0] ctl_n = {8{ctl_v}}; reg ctl_l; assign ctl_i = ctl_v;\
always @* if (ctl_v) ctl_l = ctl_n[0];\
wire ctl_m; assign ctl_m = ctl_v; assign ctl_m = ctl_l;\
wire [1:0] ctl_x; assign ctl_x = {ctl_x[0], ~ctl_x[1]};\
endmodule/' rtl/platform/t2_reset.sv > "$O/ctl/t2_reset.sv"
sed "s|^rtl/board/t2_board.sv\$|$O/ctl/t2_board.sv|" "$O/files" > "$O/files_s"
sed "s|^rtl/platform/t2_reset.sv\$|$O/ctl/t2_reset.sv|" "$O/files" > "$O/files_v"
slang ctl_slang "$O/files_s"; vlint ctl_lint "$O/files_v"; nola "$O/files_v"; drive ctl_drive "$O/files_v"
seen() { if sed "s|[^ ]*toaplan2_top/ctl/|ctl/|" "$O/$1.log" | grep -qE "$2"; then echo "ok   control: $3"; else echo "FAIL control not seen: $3"; fail=1; fi; }
seen ctl_slang "$SL.*" "slang, a use before declaration in rtl/board/t2_board.sv"
for w in UNDRIVEN:ctl_u WIDTHTRUNC: IMPLICIT:ctl_i LATCH:ctl_l; do
	seen ctl_lint "^%Warning-${w%%:*}: ctl/t2_reset.sv.*${w#*:}" "verilator, ${w%%:*}"
done
seen ctl_drive "^Warning: (multiple conflicting drivers|Driver-driver conflict) for .*ctl_m" "yosys, two drivers"
seen ctl_drive "^Warning: Wire .*ctl_u.* is used but has no driver" "yosys, an undriven net"
seen ctl_drive "^Warning: found logic loop" "yosys, a combinational loop"
[ $fail = 0 ] && echo "toaplan2_top: PASS" || { echo "toaplan2_top: FAIL"; exit 1; }

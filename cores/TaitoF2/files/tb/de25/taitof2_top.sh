#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as TaitoF2_DE25.qsf builds it: its macros and its file list (de25/tools/qfiles.py), ascal as a GHDL
# netlist with the build's generics, stand-ins for the HPS, the PLLs and the clock gate.
#   verilator   the whole design: any error or implicit net is a failure; in the core's files also an undriven net, a latch
#               and a missing pin (less the pins OPEN lists), in de25/rtl/ a width mismatch too
#   slang       the core read by yosys's slang front end as IEEE 1800: use before declaration, a procedural assignment to a
#               net, two drivers of a variable are errors, as in Quartus Prime Pro
#   yosys       emu elaborated whole; its check command: two drivers, an undriven net that is read, a combinational loop
#   controls    the DE10 text of tc0100scn.sv must fail slang, and the faults planted in coin_pulse.sv must fail verilator and yosys
# usage: tb/de25/taitof2_top.sh   (needs GHDL, Verilator, yosys with slang)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
CORENAME=TaitoF2
O=${DE25_TB_OUT:-tb/out/de25}/taito_top
mkdir -p "$O"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" "$CORENAME" <<'PYEOF'
import os, re, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O, name = sys.argv[1], sys.argv[2]
e = qfiles.parse(name + '_DE25.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
inc = re.findall(r'^set_global_assignment -name SEARCH_PATH\s+\[file join \$::quartus\(qip_path\) (\S+) ?\]', open('de25/files_de25.qip').read(), re.M)
open(O + '/inc', 'w').write(''.join('-I%s\n' % os.path.normpath('de25/' + d) for d in inc))
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join("-D" + m for m in mac) + '\n')
print('top: %d Verilog files; macros %s' % (len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
fail=0
# NAME FILELIST: emu read in full by the same front end, then yosys's own driver check into NAME.log. video_freak, the
# framework's, mixes the two kinds of assignment in one block, which this front end does not take: a black box here
drive() {
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 100000 --blackboxed-module video_freak \
		--error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc") $(tr '\n' ' ' < "$2") tb/de25/taito_stubs.sv; proc; check; opt_clean" > "$O/$1.log" 2>&1 || true
}
# NAME FILELIST: verilator over the whole design into NAME.log
vlint() {
	# shellcheck disable=SC2046
	verilator --lint-only --timing -Wall -Wno-fatal -Wno-BLKANDNBLK -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		-UVERILATOR $(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys $(cat "$O/inc") --top-module de25_top tb/de25/hps_subsys_bfm.sv \
		"$O/fw_stubs.sv" tb/de25/taito_stubs.sv $(cat "$2") "$O/ascal.v" > "$O/$1.log" 2>&1 || true
}
# NAME FILELIST: slang over emu into NAME.log
slang() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $(tr '\n' ' ' < "$O/defs") -I$O -I. \
		-Isys/de25 -Isys $(tr '\n' ' ' < "$O/inc") $(tr '\n' ' ' < "$2") tb/de25/taito_stubs.sv" > "$O/$1.log" 2>&1 || true
}
CORE="(Arcade-$CORENAME\\.sv|rtl/|de25/rtl/)"
SL="^$CORE.*(ERROR|error:)"
WARN="^%Warning-((UNDRIVEN|LATCH|PINMISSING): $CORE|WIDTH[A-Z]*: de25/rtl/)"
vlint lint "$O/files"
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/lint.log" | grep -v 'MULTIDRIVEN.*: sys/de25/de25_rst_sync' | \
	grep -vE "MULTIDRIVEN: rtl/fx68k/hdl/fx68k(Alu)?\.sv" || true)
# hps_io's pins for what the core has not got are left open; the ones it uses must be connected
USED="'(clk_sys|HPS_BUS|joystick_[0-3]|joystick_l_analog_[01]|spinner_[01]|paddle_[01]|ps2_key|status|status_in|status_set|status_menumask|info_req|info|ioctl_(download|index|wr|rd|addr|dout|din|wait|upload|upload_req|upload_index))'"
own=$(grep -E "$WARN" "$O/lint.log" | grep -vE "^%Warning-PINMISSING: Arcade-$CORENAME\.sv:" || true)
own="$own$(grep -E "^%Warning-PINMISSING: Arcade-$CORENAME\.sv:.*pin: $USED" "$O/lint.log" || true)"
grep -q '%Warning' "$O/lint.log" || { echo "FAIL top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
[ -z "$bad" ] || { echo "FAIL top verilator:"; printf "%s\n" "$bad" | head -40; fail=1; }
[ -z "$own" ] || { echo "FAIL top, the core's files:"; printf "%s\n" "$own" | head -60; printf "%s\n" "$own" | wc -l; fail=1; }
slang slang "$O/files"
grep -qE '^Build (succeeded|failed)' "$O/slang.log" || { echo "FAIL top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
bad=$(grep -E "$SL" "$O/slang.log" || true)
[ -z "$bad" ] || { echo "FAIL top slang:"; printf "%s\n" "$bad" | head -30; fail=1; }
# yosys takes no <= in an initial block: fx68k's gets = in a copy
sed "s/regs68\([LH]\)\[i\] <= '0;/regs68\1[i] = '0;/; s/^\(.*\)\bregs68\([LH]\)\[\([^]]*\)\] <= \('0\|0\);\s*$/\1regs68\2[\3] = \4;/" rtl/fx68k/hdl/fx68k.sv |
	sed 's|"\([a-z]*rom.mem\)"|"rtl/fx68k/hdl/\1"|' > "$O/fx68k_drv.sv"
sed '/^module IIR_filter/,/^endmodule/d' sys/iir_filter.v > "$O/iir_drv.v"
drv() { sed "s|^rtl/fx68k/hdl/fx68k.sv\$|$O/fx68k_drv.sv|; s|^\(.*/\)*sys/iir_filter.v\$|$O/iir_drv.v|" "$1" > "$1.drv"; echo tb/de25/taito_iir_stub.sv >> "$1.drv"; echo "$1.drv"; }
drive drive "$(drv "$O/files")"
grep -q 'Executing CHECK pass' "$O/drive.log" || { echo "FAIL top: yosys check did not run"; tail -5 "$O/drive.log"; fail=1; }
# allowed, none of them hardware: Hq2x's mono (sys/scandoubler.v leaves it open); the loop variable i of the framework's a5_tdp;
# the arguments of the savestate bus's interface functions, one copy for every caller; fx68kAlu's variable stype
EXT="^Warning: (Wire video_mixer.*sd[.]Hq2x[.]mono is used but has no driver|multiple conflicting drivers for .*[.](ram[.]i|ssb[^ ]*[.](access|setup|read_response|write_ack)[.][a-z]+) \\[)"
bad=$(grep -E '^Warning: (multiple conflicting drivers|Wire .* is used but has no driver|found logic loop|Driver-driver conflict)' "$O/drive.log" | \
	grep -vE "$EXT" || true)
loops=$(grep -c '^Warning: found logic loop' "$O/drive.log" || true)
stype=$(grep -c 'wire .*rowDecoder.*stype' "$O/drive.log" || true)
[ "$loops" = "$stype" ] || { echo "FAIL top: $loops logic loops, $stype of them stype"; fail=1; }
bad=$(printf "%s\n" "$bad" | grep -v '^Warning: found logic loop' || true)
[ -z "$bad" ] || { echo "FAIL top drivers:"; printf "%s\n" "$bad" | head -60; printf "%s\n" "$bad" | wc -l; fail=1; }
# the controls, on copies under $O/ctl
mkdir -p "$O/ctl"
sed 's/MISTER_DE25$/TAITO_CTL_OFF/' rtl/tc0100scn.sv > "$O/ctl/tc0100scn.sv"
sed '0,/^endmodule/s/^endmodule/wire ctl_u, ctl_v = ctl_u; wire [3:0] ctl_n = {8{ctl_v}}; reg ctl_l; assign ctl_i = ctl_v;\
always @* if (ctl_v) ctl_l = ctl_n[0];\
wire ctl_m; assign ctl_m = ctl_v; assign ctl_m = ctl_l;\
wire [1:0] ctl_x; assign ctl_x = {ctl_x[0], ~ctl_x[1]};\
endmodule/' rtl/coin_pulse.sv > "$O/ctl/coin_pulse.sv"
sed "s|^rtl/tc0100scn.sv\$|$O/ctl/tc0100scn.sv|" "$O/files" > "$O/files_s"
sed "s|^rtl/coin_pulse.sv\$|$O/ctl/coin_pulse.sv|" "$O/files" > "$O/files_v"
slang ctl_slang "$O/files_s"; vlint ctl_lint "$O/files_v"; drive ctl_drive "$(drv "$O/files_v")"
seen() { if sed "s|[^ ]*taito_top/ctl/|ctl/|" "$O/$1.log" | grep -qE "$2"; then echo "ok   control: $3"; else echo "FAIL control not seen: $3"; fail=1; fi; }
seen ctl_slang "tc0100scn.sv.*used before its declaration" "slang, a use before declaration in tc0100scn.sv"
for w in UNDRIVEN:ctl_u WIDTHTRUNC: IMPLICIT:ctl_i LATCH:ctl_l; do
	seen ctl_lint "^%Warning-${w%%:*}: ctl/coin_pulse.sv.*${w#*:}" "verilator, ${w%%:*}"
done
seen ctl_drive "^Warning: (multiple conflicting drivers|Driver-driver conflict) for .*ctl_m" "yosys, two drivers"
seen ctl_drive "^Warning: Wire .*ctl_u.* is used but has no driver" "yosys, an undriven net"
seen ctl_drive "wire .*ctl_x" "yosys, a combinational loop"
[ $fail = 0 ] && echo "taito_top: PASS" || { echo "taito_top: FAIL"; exit 1; }

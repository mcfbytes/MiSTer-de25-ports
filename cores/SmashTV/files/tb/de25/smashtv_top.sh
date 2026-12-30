#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top as <revision>.qsf builds it: its macros and file list (de25/tools/qfiles.py), ascal as a GHDL netlist,
# stand-ins for the HPS, the PLLs and the clock gate. Nothing is simulated.
#   verilator   the whole design: an error, an implicit or doubly driven net is a failure; in the core's files also an undriven
#               net, a latch, an input left open and, in de25/rtl/, a width that does not fit
#   slang       emu as IEEE 1800: use before declaration, a procedural assignment to a net, two drivers. The framework's sys/ files
#               have such uses of their own (hps_io.sv's VD); they are not this core's and are not counted
#   yosys       emu's netlist: two drivers, a net that is read and has none, a loop
#   controls    a file's DE10 text must fail slang, and planted faults must fail verilator and yosys
# usage: tb/de25/smashtv_top.sh [REVISION...]   default both. Needs GHDL, Verilator, yosys with slang; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
if [ $# -ne 1 ]; then
	[ $# -gt 0 ] || set -- SmashTV_DE25 TotalCarnage_DE25
	for r in "$@"; do sh tb/de25/smashtv_top.sh "$r"; done
	exit
fi
REV=$1
O=${DE25_TB_OUT:-tb/out/de25}/smashtv_top_$REV
mkdir -p "$O/ctl"; O=$(cd "$O" && pwd)
ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
	-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 -gPALETTE2=false \
	sys/ascal.vhd -e ascal > "$O/ascal.v" 2> "$O/ascal.err"
sed -i 's/^module ascal$/module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "", DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304)/' "$O/ascal.v"
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
# the framework's stand-ins less its one-output core PLL
sed '/^module de25_pll_core/,/^endmodule/d' tb/de25/de25_stubs.sv > "$O/fw_stubs.sv"
python3 -B -I - "$O" "$REV" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.abspath('de25/tools'))
import qfiles
O, rev = sys.argv[1:]
e = qfiles.parse(rev + '.qsf')
hdl = [x.value for x in e if x.kind in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE')]
missing = [f for f in hdl if not os.path.exists(f)]
if missing: sys.exit('FAIL smashtv_top: missing %s' % missing)
mac = [x.value for x in e if x.kind == 'VERILOG_MACRO']
open(O + '/files', 'w').write('\n'.join(hdl) + '\n')
open(O + '/defs', 'w').write('\n'.join('-D' + m for m in mac) + '\n')
print('smashtv_top: %s, %d Verilog files; macros %s' % (rev, len(hdl), ' '.join(mac)))
PYEOF
grep '^PIX_TX_PS=' de25/ip/make-ip.sh | sed 's/^PIX_TX_PS=/-DDE25_PIX_TX_PS=/' >> "$O/defs"
EMU=$(grep '^Arcade-' "$O/files")
fail=0
YI="$(tr '\n' ' ' < "$O/defs") -I$O -I. -Isys/de25 -Isys"
# video_freak, the framework's, mixes the two kinds of assignment in one block, which yosys does not take: a black box there
drive() {
	yosys -m slang -p "read_slang --std 1800-2017 --allow-use-before-declare --unroll-limit 100000 --blackboxed-module video_freak \
		--error-limit 0 --top emu $YI $(tr '\n' ' ' < "$2") tb/de25/smashtv_stubs.sv; proc; check; opt_clean" > "$O/$1.log" 2>&1 || true
}
vlint() {
	# shellcheck disable=SC2046
	verilator --lint-only --timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		-UVERILATOR $(cat "$O/defs") -I"$O" -I. -Isys/de25 -Isys --top-module de25_top tb/de25/hps_subsys_bfm.sv \
		"$O/fw_stubs.sv" tb/de25/smashtv_stubs.sv $(cat "$2") "$O/ascal.v" > "$O/$1.log" 2>&1 || true
}
slang() {
	yosys -m slang -p "read_slang --std 1800-2017 --ast-compilation-only --error-limit 0 --top emu $YI $(tr '\n' ' ' < "$2") tb/de25/smashtv_stubs.sv" > "$O/$1.log" 2>&1 || true
}
CORE='(Arcade-[A-Za-z]*\.sv|rtl/|ext_snd/|de25/rtl/|ctl/)'
SL="^$CORE.*(ERROR|error:)"
WARN="^%Warning-((UNDRIVEN|LATCH|PINMISSING): $CORE|WIDTH[A-Z]*: de25/rtl/)"
# open on purpose, and 0 on the DE10 too: hps_io's inputs for things this core has not. Its outputs may be open
HPS="($(python3 -I -c "import re
t = re.sub(r'//.*', '', open('sys/hps_io.sv').read())
print('|'.join(re.findall(r'^\s*output\b[^,;=]*?(\w+)\s*(?:=[^,]*)?,?\s*$', t[:t.index(');')], re.M)))")|joystick_._rumble|status_in|status_set|status_menumask|info_req|info|new_vmode|video_rotated|sd_[a-z_]*|ioctl_upload_req|ioctl_upload_index|ioctl_din|EXT_BUS|ps2_[a-z_0-9]*|save_idle|.*_ffb)"
vlint lint "$O/files"
grep -q '%Warning' "$O/lint.log" || { echo "FAIL smashtv_top: verilator said nothing"; tail -5 "$O/lint.log"; fail=1; }
bad=$(grep -E '^%Error|^%Warning-(IMPLICIT|MULTIDRIVEN|PROCASSWIRE|MODMISSING|BLKANDNBLK|MODDUP)' "$O/lint.log" | grep -v 'MULTIDRIVEN.*: sys/de25/de25_rst_sync' || true)
[ -z "$bad" ] || { echo "FAIL smashtv_top verilator:"; printf "%s\n" "$bad" | head -30; fail=1; }
# outputs nobody reads: the 6809's RegData, and the blitter's row limits, which upstream does not take to its reader either
own=$(grep -E "$WARN" "$O/lint.log" | grep -vE "PINMISSING: (Arcade-.*pin: '$HPS'|rtl/snd/.*pin: 'RegData'|rtl/smashtv_core.sv:.*pin: 'gfx_row_(last|next)')" || true)
[ -z "$own" ] || { echo "FAIL smashtv_top, the core's files:"; printf "%s\n" "$own" | head -40; fail=1; }
# Error 17440 of Quartus Prime Pro, which none of the three tools has
# shellcheck disable=SC2046
python3 -I tb/de25/nettype.py "$O/defs" $(cat "$O/files") > "$O/nettype.log" 2>&1 || { echo "FAIL smashtv_top, ports without a net type:"; tail -20 "$O/nettype.log"; fail=1; }
slang slang "$O/files"
grep -qi 'slang' "$O/slang.log" || { echo "FAIL smashtv_top: slang did not run"; tail -3 "$O/slang.log"; fail=1; }
bad=$(grep -E "$SL" "$O/slang.log" || true)
[ -z "$bad" ] || { echo "FAIL smashtv_top slang:"; printf "%s\n" "$bad" | head -30; fail=1; }
drive drive "$O/files"
grep -q 'Executing CHECK pass' "$O/drive.log" && grep -q 'Executing OPT_CLEAN pass' "$O/drive.log" || { echo "FAIL smashtv_top: yosys did not elaborate emu"; grep ERROR "$O/drive.log" | head; fail=1; }
# allowed: Hq2x's mono, left open by sys/scandoubler.v (its input is not used)
EXT="^Warning: Wire video_mixer.*sd[.]Hq2x[.]mono is used but has no driver"
bad=$(grep -E '^Warning: (multiple conflicting drivers|Wire .* is used but has no driver|Driver-driver conflict|found logic loop)' "$O/drive.log" | grep -vE "$EXT" || true)
[ -z "$bad" ] || { echo "FAIL smashtv_top drivers:"; printf "%s\n" "$bad" | head -30; fail=1; }
# the controls, on copies under $O/ctl
sed 's/MISTER_DE25\r*$/STV_CTL_OFF/' rtl/smashtv_core.sv > "$O/ctl/smashtv_core.sv"
sed 's/^endmodule/wire ctl_u, ctl_v = ctl_u; wire [3:0] ctl_n = {8{ctl_v}}; reg ctl_l; assign ctl_i = ctl_v;\
always @* if (ctl_v) ctl_l = ctl_n[0];\
wire ctl_m; assign ctl_m = ctl_v; assign ctl_m = ctl_l;\
wire [1:0] ctl_x; assign ctl_x = {ctl_x[0], ~ctl_x[1]};\
endmodule/; s/`default_nettype none/`default_nettype wire/' rtl/smashtv_field.sv > "$O/ctl/smashtv_field.sv"
sed "s|^rtl/smashtv_core.sv\$|$O/ctl/smashtv_core.sv|" "$O/files" > "$O/files_s"
sed "s|^rtl/smashtv_field.sv\$|$O/ctl/smashtv_field.sv|" "$O/files" > "$O/files_v"
sed 's/MISTER_DE25\r*$/STV_CTL_OFF/' rtl/cpu/tms34010_decode.sv > "$O/ctl/tms34010_decode.sv"
python3 -I tb/de25/nettype.py "$O/defs" "$O/ctl/tms34010_decode.sv" > "$O/ctl_nettype.log" 2>&1 || true
slang ctl_slang "$O/files_s"; vlint ctl_lint "$O/files_v"; drive ctl_drive "$O/files_v"
seen() { if sed "s|[^ ]*/ctl/|ctl/|" "$O/$1.log" | grep -qE "$2"; then echo "ok   control: $3"; else echo "FAIL control not seen: $3"; fail=1; fi; }
seen ctl_slang "$SL.*pause_halt" "slang, a use before declaration in smashtv_core.sv"
seen ctl_nettype "input instr_word_t instr. has no net type" "a port without a net type under default_nettype none"
for w in UNDRIVEN:ctl_u WIDTHTRUNC: IMPLICIT:ctl_i LATCH:ctl_l; do
	seen ctl_lint "^%Warning-${w%%:*}: ctl/smashtv_field.sv.*${w#*:}" "verilator, ${w%%:*}"
done
seen ctl_drive "^Warning: (multiple conflicting drivers|Driver-driver conflict) for .*ctl_m" "yosys, two drivers"
seen ctl_drive "^Warning: Wire .*ctl_u.* is used but has no driver" "yosys, an undriven net"
seen ctl_drive "^Warning: found logic loop" "yosys, a combinational loop"
[ $fail = 0 ] && echo "smashtv_top $REV: PASS" || { echo "smashtv_top $REV: FAIL"; exit 1; }

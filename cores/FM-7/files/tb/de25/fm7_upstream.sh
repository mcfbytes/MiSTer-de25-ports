#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's own module benches (verilator/*_tb.sv, the files of its Makefile) on the DE10's text and on the port's
# (MISTER_DE25). avmem_tb and smem-test get ROMs of our own that hold the few bytes they ask for, and avmem_tb's one outdated
# expectation ($FD12 now carries the blanking bits; it fails on upstream's text too) is changed in a copy.
# Not on the port's text: pal and keyboard, which move SFTCLK or WFD02n in a way the machine never does (de25/NOTES.md).
# usage: tb/de25/fm7_upstream.sh   env: DE25_TB_OUT; Verilator 5 and a C++ compiler on PATH
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "fm7_upstream.sh: needs verilator" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/fm7_upstream; rm -rf "$O"; mkdir -p "$O/w/roms"; O=$(cd "$O" && pwd)
python3 -I - "$O/w/roms" <<'PY'
import sys
def rom(n, size, **at):
    b = bytearray(size)
    for k, v in at.items(): b[int(k[1:], 16)] = v
    open(sys.argv[1] + '/' + n + '.rom.mem', 'w').write('\n'.join('%02X' % x for x in b) + '\n')
rom('fm77av_boot_basic', 480, x0=0x20); rom('fm77av_boot_dos', 480); rom('subsys_m153', 2048); rom('subsys_m154', 8192)
rom('fm77av_subsyscg', 8192, xd30=0x08, x1000=0x7E); rom('fm77av_subsys_a', 8192); rom('fm77av_subsys_b', 8192)
PY
sed 's/8.hff, "AV 320x200 mode status"/8'"'"'hfd, "AV 320x200 mode status"/' verilator/avmem_tb.sv > "$O/avmem_tb.sv"
cmp -s verilator/avmem_tb.sv "$O/avmem_tb.sv" && { echo "FAILED: fm7_upstream, avmem_tb.sv has changed"; exit 1; }
cat > "$O/syncram.sv" <<'SV'
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= mem[address_a]; end
endmodule
SV
RAM="$O/syncram.sv de25/rtl/ram_a5.sv de25/rtl/fm7_ram_a5.sv de25/rtl/de25_ev.sv"
JT12=$(sed -n 's/^set_global.*\[file join \S* \.\.\/\(rtl\/jt12\/\S*\) \]$/\1/p' de25/files_de25.qip)
bad=0; n=0
arm() { # TEXT NAME TOP FILES
	x=$1; t=$2; top=$3; shift 3; n=$((n + 1)); rc=0; L=$O/$t.$x.log; D=; [ "$x" = up ] || D="+define+MISTER_DE25"
	# shellcheck disable=SC2086
	{ verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style $D -Irtl --Mdir "$O/$t.$x" --top-module "$top" "$@" && ( cd "$O/w" && "$O/$t.$x/V$top" ) > "$L"; } > "$L.build" 2>&1 </dev/null || rc=$?
	last=$(grep 'TEST PASS\|, 0 failures\|checks passed' "$L" 2>/dev/null | tail -1)
	if [ $rc = 0 ] && [ -n "$last" ] && ! grep -q '^FAIL' "$L"; then echo "ok   $t, $([ "$x" = up ] && echo "DE10's text" || echo "port's text"): $last"
	else bad=1; echo "FAIL $t, $x (exit $rc)"; { grep '%Error' "$L.build" | head -3; grep 'FAIL' "$L" | head -3; } 2>/dev/null || :; fi
}
C="rtl/clocks.svh rtl/clk_en.v"; V=verilator
# shellcheck disable=SC2086
for x in up a5; do
	if [ $x = up ]; then R=rtl/wd1793_dpram.v; E=; else R=$RAM; E=de25/rtl/de25_ev.sv; fi
	arm $x crtram crtram_tb $V/crtram_tb.sv rtl/CRTRAM.v $R
	arm $x avmem avmem_tb "$O/avmem_tb.sv" rtl/AVMEM.v $R
	arm $x clkturbo clkturbo_tb $V/clkturbo_tb.sv $C rtl/CLKCTRL.v $E
	arm $x mb60h010 mb60h010_tb $V/mb60h010_tb.sv $C rtl/MB60H010.v $E
	arm $x sound sound_tb $V/sound_tb.sv $C rtl/SOUND.v rtl/AUDIOMIX.v $JT12
	arm $x smem smem_tb $V/smem-test.sv rtl/SMEM.v rtl/ram.v rtl/rom.v rtl/rom_loadable.v
	arm $x tapebar tapebar_tb $V/tapebar_tb.sv rtl/TAPEBAR.sv
	[ $x = a5 ] && continue
	arm $x keyboard keyboard_tb $V/keyboard_tb.sv rtl/KEYBOARD.v
	arm $x pal PAL_tb $V/pal_tb.sv rtl/PAL.v
	# these modules have no MISTER_DE25 text
	arm $x joykeys joykeys_tb $V/joykeys_tb.sv rtl/JOYKEYS.v
	arm $x avhdraw avhdraw_tb $V/avhdraw_tb.sv rtl/AVHDRAW.v
	arm $x avkeyboard avkeyboard_tb $V/avkeyboard_tb.sv rtl/AVKEYBOARD.v
	arm $x avpixel AVPIXEL_tb $V/avpixel_tb.sv rtl/AVPIXEL.v
done
[ $bad = 0 ] && echo "PASSED: fm7_upstream, $n runs" || { echo "FAILED: fm7_upstream"; exit 1; }

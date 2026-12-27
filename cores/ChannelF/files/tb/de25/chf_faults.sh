#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Planted faults for chf_elab.sh and chf_boot.sh: the clean tree must pass, each fault must fail with its own message.
# Works in a copy of the tree under DE25_TB_OUT (default tb/out/de25). Needs what those two scripts need.
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}; T=$O/faults; rm -rf "$T"; mkdir -p "$T"
cp -r channel_f.sv ChannelF_DE25.qsf rtl sys de25 "$T/"; mkdir -p "$T/tb/de25"; cp tb/de25/*.sv tb/de25/*.sh tb/de25/*.cpp "$T/tb/de25/"
unset DE25_TB_OUT; cd "$T"
bad=0 n=0
tb/de25/chf_elab.sh > log 2>&1 || { cat log; echo "FAILED: chf_faults, the clean tree does not pass"; exit 1; }
tail -n 1 log
# name, file, sed script, the message it must cause
try() {
	n=$((n + 1)); cp "$2" keep; sed -i "$3" "$2"
	if cmp -s "$2" keep; then echo "FAIL $1: changes nothing"; bad=$((bad + 1)); return; fi
	if tb/de25/chf_elab.sh > log 2>&1; then echo "FAIL $1: stays green"; bad=$((bad + 1))
	elif grep -qE "$4" log; then printf 'ok   %s: %s\n' "$1" "$(grep -m1 -E "$4" log | cut -c1-150)"
	else echo "FAIL $1: red, but not for its reason"; tail -n 8 log; bad=$((bad + 1)); fi
	cp keep "$2"
}
F=channel_f.sv V=rtl/chf/channel_f.vhd
try implicit $F 's/\.vga_clk(CLK_VIDEO)/.vga_clk(CLK_VIDE0)/' "CLK_VIDE0"
try undriven $F 's/\.outclk_0(clk_sys),/.outclk_0(),/' "FAIL UNDRIVEN .*'clk_sys'"
try multiple $F 's/^assign LED_USER = 0;/assign LED_USER = 0; assign LED_USER = RESET;/' "LED_USER"
try narrow $F 's/^wire \[31:0\] joystick_0,joystick_1;/wire [7:0] joystick_0; wire [31:0] joystick_1;/' "FAIL WIDTH.*joystick_0"
try pinname $F 's/\.audio_l(AUDIO_L)/.audio_ll(AUDIO_L)/' "audio_ll"
try openpin $F '/^    \.ioctl_wr(ioctl_wr),/d' "FAIL open input .*'ioctl_wr'"
try emptypin $F 's/\.reset(RESET | status\[0\])/.reset()/' "chf_core.reset is used but has no driver"
try early $F 's/^assign LED_USER = 0;/assign LED_USER = later; wire later = RESET;/' "FAIL order .*'later'"
try loop $F 's/^assign VGA_SL = 0;/wire lp1, lp2; assign lp1 = ~lp2; assign lp2 = lp1 \& status[5]; assign VGA_SL = {lp1,lp2};/' "found logic loop"
try rom $V 's/arr_uv8(INIT_SL31254)/INIT_ZERO/' "FAIL INIT_SL31254"
try vhdlundriven $V 's/^  vram_dw<= po1_n(7 DOWNTO 6);//' "vram_dw.*never assigned"
tb/de25/chf_elab.sh > log 2>&1 || { bad=$((bad + 1)); echo "FAIL the tree does not pass after the faults"; }
for f in rom load mask; do
	n=$((n + 1))
	if CHF_FAULT=$f tb/de25/chf_boot.sh > log 2>&1; then echo "FAIL boot $f: stays green"; bad=$((bad + 1))
	elif grep -q '^FAILED: chf_boot' log; then echo "ok   boot $f: $(grep -m1 '^FAIL ' log)"
	else echo "FAIL boot $f: no verdict"; tail -n 8 log; bad=$((bad + 1)); fi
done
[ $bad = 0 ] && echo "PASSED: chf_faults, $n faults, each seen for its own reason" || { echo "FAILED: chf_faults, $bad of $n"; exit 1; }

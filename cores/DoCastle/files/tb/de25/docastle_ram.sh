#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The two files whose RAMs changed most, rtl/docastle_rom.sv and rtl/docastle_video.sv, with MISTER_DE25 and without it in
# lockstep (docastle_ram_tb.sv), and planted faults that must be seen. The small RAMs of the CPUs are in docastle_emu.sh.
# usage: tb/de25/docastle_ram.sh   (Verilator 5)   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/docastle_ram; mkdir -p "$O"; O=$(cd "$O" && pwd)
for m in rom video; do   # the DE10's text under another name
	verilator -E -P rtl/docastle_$m.sv | sed "s/^module docastle_$m\$/module ${m}_de10/" > "$O/${m}_de10.sv"
	grep -q "^module ${m}_de10" "$O/${m}_de10.sv" || { echo "FAIL docastle_ram: no DE10 text of $m"; exit 1; }
done
go() {   # NAME ROM VIDEO
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 1 -Wno-fatal -Wno-lint -Wno-style --timescale 1ns/1ps --top-module docastle_ram_tb \
		-CFLAGS -O2 --Mdir "$O/$1" -o sim -DMISTER_DE25=1 "$O/rom_de10.sv" "$O/video_de10.sv" rtl/docastle_crtc.sv rtl/docastle_pcb_sprite.sv de25/rtl/sdp_a5.sv "$2" "$3" \
		tb/de25/docastle_ram_tb.sv > "$O/$1.build" 2>&1 < /dev/null || { grep -A3 '%Error' "$O/$1.build" | head; echo "FAIL docastle_ram: $1 does not build"; exit 1; }
	"$O/$1/sim" > "$O/$1.log" 2>&1 < /dev/null || true
}
fail=0; n=0
go good rtl/docastle_rom.sv rtl/docastle_video.sv; grep '^PASS\|^FAIL' "$O/good.log" || true; grep -q '^PASS' "$O/good.log" || fail=1
while IFS='~' read -r name m expr; do
	n=$((n + 1)); sed "$expr" rtl/docastle_$m.sv > "$O/f_$m.sv"
	if cmp -s "$O/f_$m.sv" rtl/docastle_$m.sv; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if [ $m = rom ]; then go f "$O/f_rom.sv" rtl/docastle_video.sv; else go f rtl/docastle_rom.sv "$O/f_video.sv"; fi
	if grep '^FAIL docastle_ram' "$O/f.log" | grep -qv ' 0 differ'; then echo "ok   fault $name: $(grep '^FAIL docastle_ram' "$O/f.log")"; else echo "FAIL fault $name: not seen"; fail=1; fi
done <<'EOF2'
sub_end~rom~s/ioctl_addr < 25'h14000),/ioctl_addr <= 25'h14000),/
gfx_place~rom~s/.wa(sprite_gfx_wr_off\[16:0\])/.wa(ioctl_addr[16:0])/
prom_end~rom~s/ioctl_addr < 25'h48400),/ioctl_addr < 25'h48401),/
fresh~video~s/assign entry_data\[8\*lane +: 8\] = fresh ? fresh_d : q;/assign entry_data[8*lane +: 8] = q;/
lane~video~s/sprite_cpu_addr\[1:0\] == lane/sprite_cpu_addr[1:0] == (lane ^ 1)/
bank~video~s/pend_bank <= prep_bank;/pend_bank <= ~prep_bank;/
occupied~video~s/ \&\& !line1_odd_q\[9\]//
clear~video~s/clear1 ? clear_x : even_pend_addr/clear1 ? {1'b0,clear_x[5:0]} : even_pend_addr/
stop~video~s/if (render_state == ST_GUSE \&\& byte_index == 3'd7 \&\& scan_index != 0)/if (render_state == ST_GUSE \&\& byte_index == 3'd7)/
colour_copy~video~s/color_ram_s (.clk(clk), .we(color_cpu_we)/color_ram_s (.clk(clk), .we(color_cpu_we \&\& !color_cpu_addr[9])/
EOF2
[ $fail = 0 ] && echo "PASSED: docastle_ram, $n planted faults seen" || { echo "FAILED: docastle_ram"; exit 1; }

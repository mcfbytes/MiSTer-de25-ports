#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The modules whose RAMs and ROMs have a DE25 form beside their DE10 texts (dec8_ram_tb.sv), the 8051 and the 6502 with their microcode
# among them; then planted faults that must fail. usage: tb/de25/dec8_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/dec8_ram; mkdir -p "$O"; O=$(cd "$O" && pwd)
J=rtl/vendor/jt8051 K=rtl/vendor/jt65c02
F="rtl/d8_dpram.sv rtl/d8_mcu.sv $J/jt8051.v $J/jt8051_alu.v $J/jt8051_ctrl.v $J/jt8051_periph.v $J/jt8051_serial.v $J/jt8051_regs.v
	$K/jt65c02.v $K/jt65c02_alu.v $K/jt65c02_ctrl.v $K/jt65c02_regs.v rtl/vendor/hiscore/hiscore.v"
cp $J/jt8051.uc de25/rtl/jt8051_a5.hex $K/deco222.uc "$O/"
# shellcheck disable=SC2086
iverilog -E -g2012 -I$J -I$K -DMISTER_DE25 -o "$O/de25.sv" $F de25/rtl/credits_rom.sv
# shellcheck disable=SC2086
iverilog -E -g2012 -I$J -I$K -DVERILATOR -o "$O/de10.p" $F credits/generated/credits_rom.sv
sed -E 's/\b(d8_dpram|d8_mcu|jt8051(_(alu|ctrl|periph|regs|serial))?|jt65c02(_(alu|ctrl|regs))?|d8_hiscore_engine|dpram_hs|credits_rom)\b([^.]|$)/\1_de10\6/g' "$O/de10.p" > "$O/de10.sv"
# upstream's jt8051.v uses three nets above their declaration, which Icarus does not take: the assignments go to the module's end
awk '/^module jt8051_de10\(/{m=1} m&&/^assign sfr_w[rad] /{h=h $0 "\n"; n++; next} m&&/^endmodule/{printf "%s", h; m=0} {print} END{exit n!=3}' "$O/de10.sv" > "$O/de10.q" || { echo "FAIL dec8_ram: jt8051.v's assignments were not found"; exit 1; }
mv "$O/de10.q" "$O/de10.sv"
run() { iverilog -g2012 -s dec8_ram_tb -o "$O/t.vvp" tb/de25/dec8_ram_tb.sv "$1" "$O/de10.sv" > "$O/t.err" 2>&1 || { grep -m9 error "$O/t.err"; echo "FAIL dec8_ram: does not compile"; exit 1; }
	(cd "$O" && timeout 900 vvp -n t.vvp > t.log 2>&1) || true; }
fail=0
run "$O/de25.sv"; grep -v finish "$O/t.log" || true; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"; cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL dec8_ram' "$O/t.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
the renderer's copy of the video RAM without byte enables|s/if \(we_a && be_a\[lane\]\) mem_b/if (we_a) mem_b/
the 8051's RAM: the reset does not clear it|s/ram_wr = rstl \|\|/ram_wr =/
8051: the interrupt not taken|s/uaddr_next = irq_take \? ISR_SEQA : /uaddr_next = /
8051: microcode read without the enable|s/if \(rst \|\| cen\) begin/begin/
6502: a taken branch's extra clock forgotten|s/^ *if\( nobr && !brok \) uaddr_next = .*//
6502: the interrupt not taken|s/uaddr_next = ISRV_SEQA/uaddr_next = uaddr_next/
scores: no way round|s/hit_a <= !write_a .*;/hit_a <= 0;/
one letter of the credits wrong|s/(320'h0*[1-9a-f]*)([0-8])/\19/
F
[ $fail = 0 ] && echo "dec8_ram: PASS" || { echo "dec8_ram: FAIL"; exit 1; }

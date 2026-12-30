#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The modules whose RAMs and ROMs have a DE25 form beside their DE10 texts (heavyunit_ram_tb.sv), the 8051 with its microcode among
# them; then planted faults that must fail. usage: tb/de25/heavyunit_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/heavyunit_ram; mkdir -p "$O"; O=$(cd "$O" && pwd)
J=rtl/cpu_vendor/jt8051
F="rtl/heavyunit_memory.sv rtl/heavyunit_mcu_ram.sv rtl/heavyunit_mermaid.sv $J/jt8051_alu.v $J/jt8051_ctrl.v $J/jt8051_periph.v $J/jt8051_serial.v rtl/cpu_vendor/derived/jt8051_regs.v rtl/hiscore_vendor/hiscore.sv"
cp $J/jt8051.uc de25/rtl/jt8051_a5.hex "$O/"
# shellcheck disable=SC2086
iverilog -E -g2012 -I$J -DMISTER_DE25 -o "$O/de25.sv" $F de25/rtl/credits_rom.sv
# shellcheck disable=SC2086
iverilog -E -g2012 -I$J -DSIMULATION -o "$O/de10.p" $F credits/generated/credits_rom.sv
sed -E 's/\b(heavyunit_(memory|mcu_ram|mermaid|jt8051)|jt8051_(alu|ctrl|periph|regs|serial)|hiscore|dpram_hs|credits_rom)\b([^.]|$)/\1_de10\4/g' "$O/de10.p" > "$O/de10.sv"
run() { iverilog -g2012 -s heavyunit_ram_tb -o "$O/t.vvp" tb/de25/heavyunit_ram_tb.sv "$1" "$O/de10.sv" > "$O/t.err" 2>&1 || { grep -m9 error "$O/t.err"; echo "FAIL heavyunit_ram: does not compile"; exit 1; }
	(cd "$O" && timeout 900 vvp -n t.vvp > t.log 2>&1) || true; }
fail=0
run "$O/de25.sv"; grep -v finish "$O/t.log" || true; grep -q '^PASS' "$O/t.log" || fail=1
while IFS='|' read -r n e; do
	sed -E "$e" "$O/de25.sv" > "$O/f.sv"; cmp -s "$O/de25.sv" "$O/f.sv" && { echo "FAIL fault $n: changes nothing"; fail=1; continue; }
	run "$O/f.sv"; if grep -q '^FAIL heavyunit_ram' "$O/t.log"; then echo "ok   fault $n: $(grep -m1 '^FAIL' "$O/t.log")"; else echo "FAIL fault $n was not seen"; fail=1; fi
done <<'F'
the renderer's copy of the palette not written|s/if \(bank_we\[PALETTE_LOW\]\) pal_low_v.*/;/
the CPU's copy of the sprites one byte off|s/objects_cpu_q <= objects_cpu\[bank_addr\[11:0\]\]/objects_cpu_q <= objects_cpu[bank_addr[11:0]^1]/
microcode: the interrupt not taken|s/uaddr_next = irq_take \? ISR_SEQA : /uaddr_next = /
microcode read without the enable|s/if \(rst \|\| cen\) begin/begin/
the 8051's RAM: the reset does not clear it|s/if\(reset_l \|\| \(write_pending/if((write_pending/
scores: no way round|s/ha <= !we_a .*;/ha <= 0;/
one letter of the credits wrong|s/(320'h0*[1-9a-f]*)([0-8])/\19/
F
[ $fail = 0 ] && echo "heavyunit_ram: PASS" || { echo "heavyunit_ram: FAIL"; exit 1; }

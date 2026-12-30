#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# This board's block RAMs beside the DE10 text's (toaplan_ram_tb.sv), and faults that must fail. usage: tb/de25/toaplanv25_ram.sh   (Verilator 5)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/toaplanv25_ram; rm -rf "$O"; mkdir -p "$O/up"
F="rtl/toaplanv25/toaplan_work_ram.sv rtl/toaplanv25/toaplan_text.sv rtl/toaplanv25/toaplan_palette_ram.sv rtl/toaplanv25/toaplan_shared_ram.sv"; fail=0
# the DE10 text without its megafunctions is the arm upstream simulates; its modules are renamed
for f in $F; do iverilog -E -g2012 -o "$O/x" "$f"; sed -E 's/\b(toaplan_(work|text|palette|shared)_ram)\b/\1_up/; /^`line/d; s/\btoaplan_text\b/toaplan_text_up/' "$O/x" > "$O/up/$(basename "$f")"; done
b() { n=$1; shift; verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -DTP_V25 -DMISTER_DE25 --Mdir "$O/$n" --top-module toaplan_ram_tb rtl/toaplanv25/toaplan_profiles.sv rtl/vendor/raizing/txrow_engine.sv rtl/vendor/raizing/rztext_scanout.sv "$@" "$O"/up/*.sv tb/de25/toaplan_ram_tb.sv > "$O/$n.build" 2>&1 ||
	{ grep -m5 -A3 '%Error' "$O/$n.build"; echo "FAIL toaplanv25_ram: $n does not build"; exit 1; }; "$O/$n/Vtoaplan_ram_tb" 2>&1 | grep -v '^- ' > "$O/$n.log" || true; }
b a5 $F de25/rtl/toaplan_ram_a5.sv; cat "$O/a5.log"; grep -q '^PASS' "$O/a5.log" || fail=1
fault() { sed -E "$3" "$2" > "$O/f.sv"; if cmp -s "$2" "$O/f.sv"; then echo "FAIL fault $1 changes nothing"; fail=1; return; fi
	b "$1" $(echo "$F de25/rtl/toaplan_ram_a5.sv" | tr ' ' '\n' | sed "s|^$2\$|$O/f.sv|"); if grep -q '^FAIL' "$O/$1.log"; then echo "ok   fault $1: $(head -1 "$O/$1.log")"; else echo "FAIL fault $1 was not seen"; fail=1; fi; }
fault meet rtl/toaplanv25/toaplan_work_ram.sv 's/: !\(cpu_en && cpu_write\)/: 1'"'"'b1/'
fault hold de25/rtl/toaplan_ram_a5.sv 's/assign q_a = ea \? ra : ha;/assign q_a = ra;/'
fault new de25/rtl/toaplan_ram_a5.sv 's/if \(re\) r <= mem\[ra\];/if (re) r <= (we[i] \&\& wa == ra) ? wd[i*8 +: 8] : mem[ra];/'
fault lanes de25/rtl/toaplan_ram_a5.sv 's/if \(we\[i\]\) mem/if (we[0]) mem/'
[ $fail = 0 ] && echo "PASS toaplanv25_ram" || { echo "FAIL toaplanv25_ram"; exit 1; }

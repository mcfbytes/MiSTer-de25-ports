#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole machine (trs80_lock_tb.sv), once with upstream's trs80.vhd, videoctrl.vhd and micro_rs232.vhd and once with the DE25 copies,
# on the same random Z80 program, keys, joysticks and serial input: every output must agree on every clock, in four settings.
# Upstream's text gets one edit that GHDL needs: `when "11"` becomes `when others`. The CPU, the Verilog and the RAMs are the DE25's in both.
# Then planted faults in the copies, each of which must be seen, and no disk image and no savestate: those differ on purpose.
# usage: tb/de25/trs80_lock.sh   (needs GHDL and Verilator 5)   env: DE25_TB_OUT (default tb/out/de25); CLOCKS, a run's length (default 12000000)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "trs80_lock: DID NOT RUN, needs verilator"; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/trs80_lock
rm -rf "$O" && mkdir -p "$O"; O=$(cd "$O" && pwd)
python3 -I tb/de25/trs80_lock_prog.py > "$O/rom.hex"
build() { # NAME, the directory with other texts of *_a5.vhd
	TRS80_VHD_DIR=$2 sh tb/de25/trs80_ghdl.sh netlist "$O/$1.v" > "$O/$1.log" 2>&1 || { cat "$O/$1.log"; echo "trs80_lock: FAIL, $1 has no netlist"; exit 1; }
	verilator --binary --timing -j 2 -O3 --x-initial 0 --x-assign 0 -DMISTER_DE25 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
		-Wno-BLKANDNBLK --top-module tb --Mdir "$O/$1" tb/de25/trs80_lock_tb.sv tb/de25/trs80_stubs.sv de25/rtl/ram_a5.sv \
		de25/rtl/dpram_a5.sv rtl/keyboard.sv rtl/ym2149.sv rtl/z80_regset.sv rtl/ddram.sv rtl/fdc1771/floppy.v rtl/fdc1771/fdc1771.sv \
		"$O/$1.v" > "$O/$1.log" 2>&1 || { grep -m20 '%Error' "$O/$1.log"; echo "trs80_lock: FAIL, $1 does not build"; exit 1; }
}
run() { # NAME, setting: the bench's own lines
	"$O/$1/Vtb" "+rom=$O/rom.hex" "+set=$2" "+clocks=${CLOCKS:-12000000}" 2>&1 | grep -E '^(H|C|END)' > "$O/$1.$2" || true
	grep -q '^END' "$O/$1.$2" || { echo "trs80_lock: FAIL, $1 $2 did not end"; exit 1; }
}
mkdir "$O/up"
for f in trs80 videoctrl micro_rs232; do sed 's/when "11" =>/when others =>/' rtl/$f.vhd > "$O/up/${f}_a5.vhd"; done
fault() { # NAME, file, sed
	mkdir "$O/s_$1"; sed "$3" "de25/rtl/$2" > "$O/s_$1/$2"
	! cmp -s "$O/s_$1/$2" "de25/rtl/$2" || { echo "trs80_lock: FAIL, $1 plants nothing"; exit 1; }
}
fault mapper trs80_a5.vhd 's/iow=.0. and cpua(7 downto 0)=x"00"/iow='"'0'"' and cpua(7 downto 0)=x"01"/'
fault speed trs80_a5.vhd 's/when others => clk1774_div <= "000001"/when others => clk1774_div <= "000011"/'
fault screen videoctrl_a5.vhd 's/vram_wr <= not cs and not wr;/vram_wr <= not cs;/'
fault rxfifo micro_rs232_a5.vhd 's/RX_FIFO_WR1 <= RX_FIFO_WR + 1;/RX_FIFO_WR1 <= RX_FIFO_WR;/'
fault baud micro_rs232_a5.vhd 's/(speed (31 downto  9)) = 0/(speed (31 downto  9)) = 1/'
build up "$O/up"; build de25 de25/rtl
for n in mapper speed screen rxfifo baud; do build $n "$O/s_$n"; done
fail=0
for s in 0 1 2 3; do
	run up $s; run de25 $s
	if cmp -s "$O/up.$s" "$O/de25.$s"; then echo "setting $s: agree; $(grep '^C' "$O/de25.$s")"
	else echo "FAIL setting $s differs:"; diff "$O/up.$s" "$O/de25.$s" | head -4; fail=1; fi
	if grep -q ' [a-z_]*=0\b' "$O/de25.$s"; then echo "FAIL setting $s: an output that never moved"; fail=1; fi
done
for n in mapper speed screen rxfifo baud; do
	seen=""
	for s in 0 1 2 3; do run $n $s; cmp -s "$O/up.$s" "$O/$n.$s" || seen="$seen $s"; done
	if [ -n "$seen" ]; then echo "fault $n: seen in setting$seen"; else echo "FAIL fault $n: not seen"; fail=1; fi
done
[ $fail = 0 ] && echo "trs80_lock: PASS" || { echo "trs80_lock: FAIL"; exit 1; }

#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's DE10 text against its DE25 text on one random program, clock by clock (tb/de25/sv_lockstep_tb.sv), with the real
# sdram_a5.sv and RAMs that give random words where the M20K's are undefined; then planted faults that must be seen.

# usage: tb/de25/sv_lockstep.sh [--quick]   env: SEEDS (default "1 2 3"; empty: the faults only), DE25_TB_OUT. Needs verilator 5 and GHDL 4
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/lockstep; mkdir -p "$O"
for t in verilator ghdl; do command -v $t >/dev/null || { echo "sv_lockstep.sh: needs $t" >&2; exit 2; }; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
f=0

# the CPU: upstream's files in the library they name, and this board's, must give one netlist
C=rtl/r65c02_tc; V="$C/fsm_execution_unit.vhd $C/fsm_intnmi.vhd $C/reg_pc.vhd $C/reg_sp.vhd $C/regbank_axy.vhd"
# shellcheck disable=SC2086
ghdl --synth --std=93c -fsynopsys -frelaxed --work=r65c02_tc --out=verilog $V $C/core.vhd $C/r65c02_tc.vhd -e r65c02_tc > "$O/cpu_de10.v"
# shellcheck disable=SC2086
ghdl --synth --std=93c -fsynopsys -frelaxed --out=verilog $V de25/rtl/core_a5.vhd de25/rtl/r65c02_tc_a5.vhd -e r65c02_tc > "$O/cpu_de25.v"
# less GHDL's library suffix on the module names and its source line comments
for x in de10 de25; do sed -e 's/_Lr65c02_tc\b//g' -e 's|/\*#[^*]*\*/||g' "$O/cpu_$x.v" > "$O/cpu_$x.cmp"; done
if cmp -s "$O/cpu_de10.cmp" "$O/cpu_de25.cmp"; then echo "ok   the CPU: one netlist from both sets of files"; else echo "FAIL the CPU's netlists differ"; f=1; fi

# both texts through the preprocessor, their modules renamed
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\([^"]*\)"/-D\1/p' SuperVision_DE25.qsf)
text() { # SIDE OUT MACROS...
	s=$1; o=$2; shift 2; : > "$o"
	for x in Supervision.sv rtl/sv_top.sv rtl/lcd.sv rtl/audio.sv; do verilator -E -P -I. -I"$O" -Isys "$@" "$x" >> "$o"; echo >> "$o"; done
	sed -i -E "s/^(module )?(emu|supervision|lcd|audio)\b( [a-z]+)?( *\(?)\$/\1\2_$s\3\4/" "$o"
	[ "$(grep -cE "^module (emu|supervision|lcd|audio)_$s" "$o")" = 4 ] || { echo "sv_lockstep.sh: renaming failed in $o" >&2; exit 1; }
}
text de10 "$O/de10.sv"
sed -i -E 's/^(spram|dpram|sdram)\b/\1_de10/' "$O/de10.sv"
# shellcheck disable=SC2086
text de25 "$O/de25.sv" $D
awk '/^module a5_tdp /{s=1} !s{print} /^endmodule/{s=0}' de25/rtl/ram_a5.sv > "$O/ram_a5_less_tdp.sv"   # the bench has the model
cp de25/rtl/sdram_a5.sv "$O/sdram.sv"

# PROCASSWIRE: upstream assigns seven wires in always blocks, the DE10 text only (sv_static.sh lists them)
build() { # DIR DE25-TEXT SDRAM
	verilator --binary --timing -j 1 --x-initial 0 --x-assign 0 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-PROCASSWIRE -DMISTER_DE25=1 -Isys \
		--top-module tb --Mdir "$O/$1" -o sim tb/de25/sv_lockstep_tb.sv "$O/de10.sv" "$2" "$3" "$O/ram_a5_less_tdp.sv" de25/rtl/sv_ram_a5.sv \
		rtl/dma.sv "$O/cpu_de25.v" sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv \
		sys/math.sv > "$O/$1.log" 2>&1 || { tail -30 "$O/$1.log"; echo "sv_lockstep.sh: verilator failed: $O/$1.log" >&2; exit 1; }
}
build ok "$O/de25.sv" "$O/sdram.sv"
for s in ${SEEDS-1 2 3}; do
	r=$("$O/ok/sim" +SEED="$s" +LEN="${LEN:-1000000}") || true
	echo "seed $s: $(echo "$r" | grep -v '^- ')"; echo "$r" | grep -q '^OK' || f=1
done
plant() { # NAME FILE(de25|sdram) SED
	cp "$O/de25.sv" "$O/bad_de25.sv"; cp "$O/sdram.sv" "$O/bad_sdram.sv"
	sed -E "$3" "$O/$2.sv" > "$O/bad_$2.sv"
	if cmp -s "$O/bad_$2.sv" "$O/$2.sv"; then echo "FAIL fault '$1' did not apply"; f=1; return; fi
	build bad "$O/bad_de25.sv" "$O/bad_sdram.sv"
	r=$("$O/bad/sim" +SEED=1 +ROUNDS=2 +LEN=400000) || true
	if echo "$r" | grep -q '^BAD$'; then echo "ok   fault caught: $1"; else echo "FAIL fault '$1' not caught"; echo "$r" | tail -3; f=1; fi
}
if [ "${1:-}" != --quick ]; then
	plant "the cartridge byte a clock later" sdram 's/fresh \? dq_in : last_data/last_data/'
	plant "work RAM written by video RAM's select" de25 's/wram_cs && phi2/vram_cs \&\& phi2/'
	plant "the block DMA's write a clk_sys early" de25 's/(vram_cs && cpu_we\)\)) && phi2/\1 \&\& sys_div == 2'"'"'b01/'
	plant "no power-up value in lcd_xsize" de25 's/lcd_xsize = 8.d160/lcd_xsize = 8'"'"'d0/'
	plant "the two sound channels swapped" de25 's/\.CH1 +\(audio_right\[3:0\]\)/.CH1(audio_left[3:0])/; s/\.CH2 +\(audio_left\[3:0\]\)/.CH2(audio_right[3:0])/'
	plant "the last frame written at the address read" de25 's/vbuffer_addr - 1.d1/vbuffer_addr/'
fi
if [ $f = 0 ]; then echo "PASSED: sv_lockstep"; else echo "FAILED: sv_lockstep"; exit 1; fi

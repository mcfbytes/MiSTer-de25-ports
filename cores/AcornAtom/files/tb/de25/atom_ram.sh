#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# VideoRam_a5 and AcornAtom.sv's `spram` against upstream's behaviour. usage: tb/de25/atom_ram.sh
# needs GHDL 4 and Icarus Verilog 12 on PATH; env DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
for t in ghdl iverilog vvp; do command -v $t >/dev/null || { echo "atom_ram.sh: needs $t" >&2; exit 2; }; done
O=${DE25_TB_OUT:-tb/out/de25}/atom_ram; rm -rf "$O"; mkdir -p "$O"
G="--std=93c -fsynopsys -frelaxed --workdir=$O -P$O"
# shellcheck disable=SC2086
{
	ghdl -a $G --work=up rtl/MC6847/VideoRam.vhd
	ghdl -a $G --work=a5 tb/de25/atom_vram_model.vhd de25/rtl/VideoRam_a5.vhd
	ghdl -a $G tb/de25/atom_vram_tb.vhd
	ghdl --elab-run $G atom_vram_tb --ieee-asserts=disable > "$O/vram.log" 2>&1 || { cat "$O/vram.log"; exit 1; }
}
cat "$O/vram.log"
grep -q 'PASSED: atom_vram' "$O/vram.log"
# the wrapper alone, out of AcornAtom.sv
sed -n '/^module spram /,/^endmodule/p' AcornAtom.sv > "$O/spram.sv"
grep -q a5_spram_sz "$O/spram.sv"
iverilog -g2012 -DMISTER_DE25 -DATOM_RAM_TB -s atom_spram_tb -o "$O/spram.vvp" tb/de25/atom_spram_tb.sv tb/de25/atom_models.sv \
	de25/rtl/ram_a5.sv "$O/spram.sv"
vvp -n "$O/spram.vvp" | tee "$O/spram.log"
grep -q 'PASSED: atom_spram' "$O/spram.log"

# planted faults: without the write bypass both benches must fail, and the video RAM's with port B on port A's address
sed 's/assign q = we_d ? din_d : ram_q;/assign q = ram_q;/' "$O/spram.sv" > "$O/spram_f.sv"; ! cmp -s "$O/spram.sv" "$O/spram_f.sv"
iverilog -g2012 -DMISTER_DE25 -DATOM_RAM_TB -s atom_spram_tb -o "$O/spram_f.vvp" tb/de25/atom_spram_tb.sv tb/de25/atom_models.sv de25/rtl/ram_a5.sv "$O/spram_f.sv"
vvp -n "$O/spram_f.vvp" > "$O/spram_f.log" 2>&1 || :
grep -q 'FAILED: atom_spram, xx for' "$O/spram_f.log" || { echo "FAILED: atom_ram, spram without its bypass passed"; exit 1; }
n=0
for s in "s/douta <= dina_d when wea_d = '1' else ram_q;/douta <= ram_q;/" 's/address_b => addrb/address_b => addra/' "s/wea_d  <= wea;/wea_d  <= '0';/"; do
	n=$((n + 1)); w=$O/f$n; mkdir -p "$w"; sed "$s" de25/rtl/VideoRam_a5.vhd > "$w/v.vhd"; ! cmp -s de25/rtl/VideoRam_a5.vhd "$w/v.vhd"
	G="--std=93c -fsynopsys -frelaxed --workdir=$w -P$w"
	# shellcheck disable=SC2086
	{ ghdl -a $G --work=up rtl/MC6847/VideoRam.vhd; ghdl -a $G --work=a5 tb/de25/atom_vram_model.vhd "$w/v.vhd"; ghdl -a $G tb/de25/atom_vram_tb.vhd
	ghdl --elab-run $G atom_vram_tb --ieee-asserts=disable > "$w/log" 2>&1 || :; }
	grep -q 'FAILED: atom_vram, port . differs' "$w/log" || { echo "FAILED: atom_ram, video RAM fault $n passed"; exit 1; }
done
echo "PASSED: atom_ram, both benches, 4 planted faults seen"

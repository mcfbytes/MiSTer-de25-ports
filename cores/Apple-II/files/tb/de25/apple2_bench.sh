#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The parts of the core that read differently on the DE25-Nano, against upstream's text (git show ffc248a:...), in lockstep:
#   disk    the WOZ drives: a gated clock (upstream) and a clock enable, with a small WOZ image: mount, read, step, write
#           (woz_bram without its forwarding, as the RAM model gives upstream's old word; arm wram has the forwarding)
#   wram    woz_bram against upstream's, on a RAM that answers X where M20K's answer is undefined
#   ucode   the 6805's control unit: microcode read without a clock (upstream) and from block RAM
#   hdd     the hard disk's registers and sector buffer (GHDL)
#   cepix   the pixel enable falls on clk_sys's edge from every start phase, at upstream's rate
#   serial  the serial card sends with the idle levels this board gives it, and stops with CTS high (the control)
# disk, wram, ucode, hdd and cepix each run once more with a planted fault, which must be caught.
# usage: tb/de25/apple2_bench.sh [ARM...] | a5_tdp_vhd FILE   (needs Icarus Verilog 12, GHDL for hdd)   env: DE25_TB_OUT, DE25_TB_BASEDIR
set -eu
cd "$(dirname "$0")/../.."
R=$PWD BASE=ffc248a
# a behavioural a5_tdp for GHDL
a5_tdp_vhd() { cat > "$1" <<'EOS'
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity a5_tdp is
  generic (ABITS : integer; BYTES : integer; BSIZE : integer);
  port (clock : in std_logic;
    address_a : in std_logic_vector(ABITS-1 downto 0); data_a : in std_logic_vector(BYTES*BSIZE-1 downto 0);
    wren_a : in std_logic; byteena_a : in std_logic_vector(BYTES-1 downto 0); q_a : out std_logic_vector(BYTES*BSIZE-1 downto 0);
    address_b : in std_logic_vector(ABITS-1 downto 0); data_b : in std_logic_vector(BYTES*BSIZE-1 downto 0);
    wren_b : in std_logic; byteena_b : in std_logic_vector(BYTES-1 downto 0); q_b : out std_logic_vector(BYTES*BSIZE-1 downto 0));
end a5_tdp;
architecture rtl of a5_tdp is
  type mem_t is array(0 to 2**ABITS-1) of std_logic_vector(BYTES*BSIZE-1 downto 0);
  signal mem : mem_t;
begin
  process (clock) begin
    if rising_edge(clock) then
      q_a <= mem(to_integer(unsigned(address_a)));
      q_b <= mem(to_integer(unsigned(address_b)));
      if wren_a = '1' then mem(to_integer(unsigned(address_a))) <= data_a; q_a <= data_a; end if;
      if wren_b = '1' then mem(to_integer(unsigned(address_b))) <= data_b; q_b <= data_b; end if;
    end if;
  end process;
end rtl;
EOS
}
[ "${1:-}" != a5_tdp_vhd ] || { a5_tdp_vhd "$2"; exit 0; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
O=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/apple2_bench.XXXXXX"); O=$(cd "$O" && pwd); trap 'rm -rf "$O"' EXIT
fail=0
# upstream's text: from git, or from the directory DE25_TB_BASEDIR where the tree has no history
old() { if [ -n "${DE25_TB_BASEDIR:-}" ]; then cat "$DE25_TB_BASEDIR/$1"; else git show "$BASE:$1"; fi; }
need() { command -v "$1" >/dev/null || { echo "apple2_bench: needs $1" >&2; exit 2; }; }
# LABEL WANT(pass|fault) TOP DEFINES FILES: a fault arm must print FAIL, not merely stop
iv() {
	need iverilog
	# shellcheck disable=SC2086
	if ! iverilog -g2012 $4 -I"$R/rtl/mouse/jt6805" -s "$3" -o "$O/t.vvp" $5 > "$O/log" 2>&1; then echo "FAIL $1: does not compile"; grep -i error "$O/log" | head; fail=1; return; fi
	(cd "$O" && vvp -n t.vvp) > "$O/log" 2>&1 || true
	if [ "$2" = pass ]; then
		if grep -q '^PASS' "$O/log" && ! grep -q '^FAIL' "$O/log"; then echo "ok   $1: $(grep '^PASS' "$O/log")"; else echo "FAIL $1"; grep '^FAIL' "$O/log" | head -5; tail -2 "$O/log"; fail=1; fi
	elif grep -q '^FAIL' "$O/log"; then echo "ok   $1: caught"; else echo "FAIL $1: the planted fault was not caught"; tail -2 "$O/log"; fail=1; fi
}
arm_disk() {
	W="disk_ii_woz flux_drive woz_floppy_controller woz_bram woz_cell525 disk_ii_rom"
	sed 's/\(parameter FWD  *= \)1/\10/' de25/rtl/apple2_ram_a5.sv > "$O/ram_nofwd.sv"
	! cmp -s "$O/ram_nofwd.sv" de25/rtl/apple2_ram_a5.sv || { echo "FAIL disk: no FWD parameter found"; fail=1; }
	OLD=; NEW="$R/de25/rtl/ram_a5.sv $O/ram_nofwd.sv"
	for f in disk_ii_woz.sv flux_drive.v woz_floppy_controller.sv woz_bram.sv woz_cell525.sv disk_ii_rom.v; do
		old rtl/woz/$f > "$O/o_$f"
		for m in $W; do sed -i "s/\b$m\b/old_$m/g" "$O/o_$f"; done
		sed -i "s/\.DRIVE_ID(d\[1:0\])/.DRIVE_ID(2'd0)/" "$O/o_$f"   # for messages only; Icarus takes no bits of a genvar
		OLD="$OLD $O/o_$f"; [ $f = woz_bram.sv ] || NEW="$NEW $R/rtl/woz/$f"
	done
	python3 -I - "$O/disk.hex" <<'EOP'
# a WOZ2 image: tracks 0 and 1, 13 blocks and 51200 bits each, seeded random data
import random, sys
random.seed(6502)
b = bytearray(b'WOZ2\xff\n\r\n\0\0\0\0')
info = bytearray(60); info[0:4] = bytes([2, 1, 0, 0]); info[37:40] = bytes([1, 1, 32]); info[44] = 13
b += b'INFO' + (60).to_bytes(4, 'little') + info
tmap = bytearray(b'\xff' * 160); tmap[0:3] = b'\0\0\0'; tmap[3:6] = b'\1\1\1'
b += b'TMAP' + (160).to_bytes(4, 'little') + tmap
trk = bytearray(1280)
for t in range(2): trk[t*8:t*8+8] = (3 + 13*t).to_bytes(2, 'little') + (13).to_bytes(2, 'little') + (51200).to_bytes(4, 'little')
data = bytes(random.randrange(256) for _ in range(26 * 512))
b += b'TRKS' + (1280 + len(data)).to_bytes(4, 'little') + trk + data
assert len(b) == 29 * 512
open(sys.argv[1], 'w').write('\n'.join('%02x' % x for x in b) + '\n')
EOP
	iv disk pass apple2_disk_tb "-DMISTER_DE25" "$R/tb/de25/apple2_disk_tb.sv $OLD $NEW"
	iv "disk, enable ignored" fault apple2_disk_tb "-DMISTER_DE25 -DFAULT_CE" "$R/tb/de25/apple2_disk_tb.sv $OLD $NEW"
}
arm_wram() {
	old rtl/woz/woz_bram.sv | sed 's/\bwoz_bram\b/old_woz_bram/g' > "$O/o_wram.sv"
	S="$R/tb/de25/apple2_wram_tb.sv $O/o_wram.sv $R/de25/rtl/apple2_ram_a5.sv"
	iv wram pass apple2_wram_tb "" "$S"
	iv "wram, no forwarding" fault apple2_wram_tb "-DNO_FWD" "$S"
}
arm_ucode() {
	need iverilog
	mkdir -p "$O/inc"
	for f in 6805.vh 6805_param.vh jt6805_ctrl.v; do old rtl/mouse/jt6805/$f > "$O/inc/$f"; done
	cp rtl/mouse/jt6805/6805.uc "$O/"
	iverilog -g2012 -E -I"$O/inc" -o "$O/o_ctrl.v" "$O/inc/jt6805_ctrl.v"
	sed -i 's/\bjt6805_ctrl\b/old_jt6805_ctrl/' "$O/o_ctrl.v"
	iv ucode pass apple2_ucode_tb "-DMISTER_DE25" "$R/tb/de25/apple2_ucode_tb.sv $O/o_ctrl.v $R/rtl/mouse/jt6805/jt6805_ctrl.v"
	sed 's/ucode_rom\[uaddr_nx\]/ucode_rom[uaddr]/' rtl/mouse/jt6805/jt6805_ctrl.v > "$O/f_ctrl.v"
	! cmp -s "$O/f_ctrl.v" rtl/mouse/jt6805/jt6805_ctrl.v || { echo "FAIL ucode: the fault matched nothing"; fail=1; }
	iv "ucode, one clock late" fault apple2_ucode_tb "-DMISTER_DE25" "$R/tb/de25/apple2_ucode_tb.sv $O/o_ctrl.v $O/f_ctrl.v"
}
arm_hdd() {
	need ghdl
	a5_tdp_vhd "$O/a5_tdp.vhd"
	# upstream's array has two writing processes, which simulate as 'U': the reference reads it as one shared variable
	# GHDL wants a constant with bounds as the choice of a case
	old rtl/hdd.vhd | sed -e 's/entity hdd is/entity hdd_ref is/; s/end hdd;/end hdd_ref;/; s/of hdd is/of hdd_ref is/' \
		-e 's/signal sector_buf : sector_ram;/shared variable sector_buf : sector_ram;/' \
		-e 's/^\(  constant PRODOS_[A-Z_]* *: unsigned\) :=/\1(7 downto 0) :=/' \
		-e 's/\(sector_buf(to_integer([a-z_]*)) \)<= /\1:= /' > "$O/hdd_ref.vhd"
	[ "$(grep -c 'sector_buf(.*:=' "$O/hdd_ref.vhd")" = 2 ] || { echo "FAIL hdd: the reference was not made"; fail=1; return; }
	sed "/buf_we   <=/s/ and RD = '0'//" de25/rtl/hdd_a5.vhd > "$O/f1.vhd"
	sed "s/buf_sel <= '1';/buf_sel <= '0';/" de25/rtl/hdd_a5.vhd > "$O/f2.vhd"
	sed "s/buf_addr <= std_logic_vector(sec_addr);/buf_addr <= std_logic_vector(sec_addr + 1);/" de25/rtl/hdd_a5.vhd > "$O/f3.vhd"
	for v in hdd_a5 f1 f2 f3; do
		D=de25/rtl/hdd_a5.vhd; [ $v = hdd_a5 ] || { D=$O/$v.vhd; ! cmp -s "$D" de25/rtl/hdd_a5.vhd || { echo "FAIL hdd: fault $v matched nothing"; fail=1; }; }
		mkdir -p "$O/$v"; G="--std=08 -frelaxed -Wno-shared --workdir=$O/$v"
		# shellcheck disable=SC2086
		if ! { ghdl -a $G rtl/hdd_rom.vhd "$O/a5_tdp.vhd" "$O/hdd_ref.vhd" "$D" tb/de25/apple2_hdd_tb.vhd &&
			(cd "$O/$v" && ghdl -e $G apple2_hdd_tb); } > "$O/log" 2>&1; then echo "FAIL hdd $v: does not compile"; tail -5 "$O/log"; fail=1; continue; fi
		# shellcheck disable=SC2086
		(cd "$O/$v" && ghdl -r $G apple2_hdd_tb --ieee-asserts=disable-at-0) > "$O/log" 2>&1 || true
		if [ $v = hdd_a5 ]; then
			if grep -q 'PASS' "$O/log" && ! grep -q FAIL "$O/log"; then echo "ok   hdd: $(grep -o 'PASS.*' "$O/log")"; else echo "FAIL hdd"; tail -5 "$O/log"; fail=1; fi
		elif grep -q 'FAIL [1-9]' "$O/log"; then echo "ok   hdd, fault $v: caught, $(grep -o 'FAIL [1-9].*' "$O/log")"
		else echo "FAIL hdd, fault $v: not caught"; tail -2 "$O/log"; fail=1; fi
	done
}
arm_cepix() {
	python3 -I - "$O/cepix.sv" <<'EOP'
# the block of Apple-II.sv itself, in a module of its own
import sys
s = open('Apple-II.sv').read()
i = s.index('reg clk_tgl = 0;'); b = s[i:s.index('`else', i)]
assert 'ce_pix <=' in b
open(sys.argv[1], 'w').write('module cepix(input clk_sys, input CLK_VIDEO, input [127:0] status, output reg ce_pix);\n' + b + 'endmodule\n')
EOP
	iv cepix pass apple2_cepix_tb "" "$R/tb/de25/apple2_cepix_tb.sv $O/cepix.sv"
	sed 's/^\tif (clk_tgl != clk_tgl_d).*//' "$O/cepix.sv" > "$O/f_cepix.sv"
	! cmp -s "$O/cepix.sv" "$O/f_cepix.sv" || { echo "FAIL cepix: the fault matched nothing"; fail=1; }
	iv "cepix, upstream's free phase" fault apple2_cepix_tb "" "$R/tb/de25/apple2_cepix_tb.sv $O/f_cepix.sv"
}
arm_serial() {
	S="$R/tb/de25/apple2_serial_tb.sv $R/rtl/ssc/super_serial_card.v $R/rtl/ssc/uart_6551.v $R/rtl/ssc/6551rx.v $R/rtl/ssc/6551tx.v"
	iv serial pass apple2_serial_tb "-DMISTER_DE25" "$S"
	iv "serial, CTS high" fault apple2_serial_tb "-DMISTER_DE25 -DCTS_HIGH" "$S"
}
[ $# -gt 0 ] || set -- disk wram ucode hdd cepix serial
for a; do case $a in disk|wram|ucode|hdd|cepix|serial) arm_$a ;; *) echo "apple2_bench: no arm $a" >&2; exit 2 ;; esac; done
[ $fail = 0 ] && echo "PASSED: apple2_bench" || { echo "FAILED: apple2_bench"; exit 1; }

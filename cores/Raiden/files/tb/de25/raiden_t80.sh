#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The Z80's one line that Quartus Prime Pro refuses (T80.vhd: `ioq and x"7"`, 9 bits against 4; Error 13825) and its DE25 copy.
#   1  de25/rtl/T80_a5.vhd is upstream's file with that one mask written with 9 bits (raiden_t80_copy.py, with a control)
#   2  for every 9-bit ioq and every B: the 9-bit mask gives the P flag the Z80 has after INI, IND, OUTI and OUTD, parity of
#      ((k and 7) xor B); so do x"7" extended with zeros and with its top bit (which is 0); x"7" set against the top bits does not
#   3  GHDL's synthesis, which refuses operands of unequal length, refuses upstream's text at that line only and takes the whole
#      CPU with the copy: no other expression of the six files has the fault
# std_logic_1164 gives `and` of unequal lengths no value (its body stops with an assertion) and STD_LOGIC_UNSIGNED defines no `and`:
# the value Quartus 17 gives it is its own. 2 shows which values agree with the Z80.
# usage: tb/de25/raiden_t80.sh   needs GHDL, python3, git; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/raiden_t80; mkdir -p "$O/w" "$O/a" "$O/b"; O=$(cd "$O" && pwd); T=rtl/sound/t80 fail=0
python3 -B -I tb/de25/raiden_t80_copy.py || fail=1
python3 -B -I tb/de25/raiden_t80_copy.py --control || fail=1
cat > "$O/mask.vhd" <<'EOF'
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity mask is end entity;
architecture t of mask is
	function p(v : std_logic_vector(8 downto 0)) return std_logic is   -- T80.vhd's own expression for the flag
	begin return not (v(0) xor v(1) xor v(2) xor v(3) xor v(4) xor v(5) xor v(6) xor v(7)); end function;
begin
	process
		variable k, b : std_logic_vector(8 downto 0);
		variable n, top : natural := 0;
		variable x, ones : natural;
		variable z : std_logic;
	begin
		for i in 0 to 511 loop for j in 0 to 255 loop
			k := std_logic_vector(to_unsigned(i, 9)); b := std_logic_vector(to_unsigned(j, 9));
			ones := 0;                                                 -- the Z80's flag, counted in integers
			for q in 0 to 7 loop
				x := (j / 2**q) mod 2; if q < 3 then x := (x + (i / 2**q) mod 2) mod 2; end if; ones := ones + x;
			end loop;
			if ones mod 2 = 0 then z := '1'; else z := '0'; end if;
			assert p((k and "000000111") xor b) = z report "FAIL the copy's mask" severity failure;
			assert p((k and std_logic_vector(resize(unsigned'(x"7"), 9))) xor b) = z report "FAIL zeros" severity failure;
			assert p((k and std_logic_vector(resize(signed'(x"7"), 9))) xor b) = z report "FAIL the top bit" severity failure;
			if p((k and "011100000") xor b) /= z then top := top + 1; end if;
			n := n + 1;
		end loop; end loop;
		assert top > 0 report "FAIL control: the mask at the top is not told apart" severity failure;
		report "PASS " & natural'image(n) & " pairs; a mask at the top differs in " & natural'image(top);
		wait;
	end process;
end architecture;
EOF
(cd "$O/w" && ghdl -a --std=08 ../mask.vhd && ghdl -e --std=08 mask && ghdl -r --std=08 mask) > "$O/mask.log" 2>&1 || true
grep -o 'PASS.*\|FAIL.*\|error.*' "$O/mask.log" | sed 's/^/mask: /'; grep -q PASS "$O/mask.log" || fail=1
net() {   # DIR T80.vhd
	ghdl -a --std=08 -frelaxed -fsynopsys -fexplicit --workdir="$O/$1" $T/T80_MCode.vhd $T/T80_ALU.vhd $T/T80_Reg.vhd "$2" $T/T80s.vhd $T/T80pa.vhd > "$O/$1.log" 2>&1 &&
	for e in T80s T80pa; do ghdl --synth --std=08 -frelaxed -fsynopsys -fexplicit --syn-binding --latches --workdir="$O/$1" --out=verilog $e > "$O/$1/$e.v" 2>> "$O/$1.log" || return 1; done
}
if net a de25/rtl/T80_a5.vhd; then echo "ok   the CPU with the copy: every operand's length is right"; else grep error "$O/a.log"; echo "FAIL the CPU with the copy"; fail=1; fi
if net b $T/T80.vhd; then echo "FAIL control: GHDL takes upstream's line"; fail=1
elif [ "$(grep 'T80\.vhd:.*error' "$O/b.log" | cut -d: -f2 | sort -u)" = 737 ]; then echo "ok   control: upstream's text is refused, at line 737 only"
else grep error "$O/b.log" | head -5; echo "FAIL control: refused elsewhere"; fail=1; fi
[ $fail = 0 ] && echo "raiden_t80: PASS" || { echo "raiden_t80: FAIL"; exit 1; }

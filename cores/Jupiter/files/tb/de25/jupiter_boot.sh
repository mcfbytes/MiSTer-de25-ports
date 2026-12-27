#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Jupiter.sv's emu, built several times from the same tree under a stub hps_io (jupiter_boot_tb.sv): de10 as the DE10 reads it
# (rtl/dpram.v on a model of altsyncram) and de25 as the DE25 does (jupiter_ram_a5.sv on ram_a5.sv). Each run boots, types
# VLIST, and loads three made-up .ace files (jupiter_ace.py), the first once more after an OSD reset at CPU speed x4. Every
# register, the screen, the speaker, the keyboard port and the flags of OUTI and INI must read as the files say, and a hash
# of the buses, the picture and the sound at every clock must be the same in both.
# SNAP=1 leaves out the ROM's start and VLIST, so rtl/ace.mif may hold anything, and adds three arms:
#   rise     ce_pix and ce_cpu made on the rising edge (de25/NOTES.md, "Clocks"): must agree with de25 at every clock
#   fault    the loader's variables get their initial values on every clock, as Quartus Prime Pro does with upstream's
#            text: every file must fail
#   mic      a wrong bit to the tape output: only the hash can see it, and must
# Both builds use the T80 of de25/rtl/ (GHDL refuses upstream's), so the hash says nothing of those copies' edits.
# usage: tb/de25/jupiter_boot.sh   (needs GHDL 4 and Verilator 5; about 130 million clocks an arm, 37 with SNAP=1)
# env:   DE25_TB_OUT; SNAP; ARMS (default: all): only these are built and run. The verdict needs all of them from the
#        present files: a call that leaves some to do says so and ends with 3.
set -eu
cd "$(dirname "$0")/../.."
SNAP=${SNAP:-}
O=${DE25_TB_OUT:-tb/out/de25}/jupiter_boot${SNAP:+_snap}
mkdir -p "$O"; O=$(cd "$O" && pwd)
ALL="de25 de10${SNAP:+ rise fault mic}"
ARMS=${ARMS:-$ALL}
SUM=$(cat Jupiter.sv rtl/*.v rtl/*.sv rtl/*.mif rtl/T80/*.vhd de25/rtl/* sys/*.sv sys/*.v sys/*.vh tb/de25/jupiter_boot* tb/de25/jupiter_ace.py \
	tb/de25/jupiter_stubs.sv tb/de25/jupiter_vhdl.sh | sha256sum | cut -c1-16)
for a in $ARMS; do rm -f "$O/$a.txt" "$O/$a.log" "$O/$a.sum"; done
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
python3 -I tb/de25/jupiter_ace.py "$O"
sh tb/de25/jupiter_vhdl.sh "$O"
SYS="sys/video_freak.sv sys/video_mixer.sv sys/video_freezer.sv sys/gamma_corr.sv sys/scandoubler.v sys/hq2x.sv sys/math.sv"
# Both builds take the shared video files in their DE25 form: with the macro off, Verilator gives video_mixer's R_in, declared
# in a generate block, no driver (a black picture); Quartus Standard takes it.
# shellcheck disable=SC2086
{ echo '`define MISTER_DE25'; cat $SYS; echo '`undef MISTER_DE25'; } > "$O/video.v"
fail=0
arm() { # NAME, then the defines and files that differ
	n=$1; shift
	case " $ARMS " in *" $n "*) ;; *) return 0;; esac
	rm -rf "${O:?}/${n:?}"; mkdir -p "$O/$n"
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -O3 -CFLAGS -O3 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-BLKANDNBLK \
		--top-module tb --Mdir "$O/$n/obj" "-DJUP_HEX=\"$O/rom.hex\"" -I"$O" -I. -Isys "$@" tb/de25/jupiter_boot_tb.sv tb/de25/jupiter_stubs.sv \
		rtl/video.v rtl/keyboard.v "$O/video.v" "$O/core.v" > "$O/$n/build.log" 2>&1 ||
		{ grep -m20 '%Error' "$O/$n/build.log" || tail -20 "$O/$n/build.log"; echo "jupiter_boot: FAIL, $n does not build"; fail=1; return 0; }
	k=${SNAP:+"+nokeys"}
	# shellcheck disable=SC2086
	"$O/$n/obj/Vtb" "+a=$O/a.ace" "+ha=$O/a.hex" "+b=$O/b.ace" "+hb=$O/b.hex" "+c=$O/c.ace" "+hc=$O/c.hex" "+trace=$O/$n.txt" $k > "$O/$n.log" 2>&1 || true
	grep -q '^END' "$O/$n.log" || { echo "jupiter_boot $n: FAIL, the run did not end"; tail -5 "$O/$n.log"; fail=1; }
	echo "$SUM" > "$O/$n.sum"
	x='^- '; [ "$n" != fault ] || x='^(- |  )'
	echo "$n:"; grep -vE "$x" "$O/$n.log" | sed "s#$O/##" | head -60
}
plant() { # NAME FILE SED TEXT
	sed "$3" "$2" > "$O/$1.sv"
	[ "$(grep -cF "$4" "$O/$1.sv")" = 1 ] && ! cmp -s "$2" "$O/$1.sv" || { echo "jupiter_boot: FAIL, $1 is not planted"; exit 1; }
}
plant fault Jupiter.sv 's/^\(\told_download <= ioctl_download;\)/\tcnt <= 0; status <= 0; timeout <= 0;\n\1/' 'cnt <= 0; status <= 0; timeout <= 0;'
plant rise Jupiter.sv 's/^always @(negedge clk_sys) begin/always @(posedge clk_sys) begin \/\/ rise/' '// rise'
plant mic rtl/ace.sv "s/{spk,mic} <= {1'b1,cpu_dout\[3\]}/{spk,mic} <= {1'b1,cpu_dout[4]}/" "{1'b1,cpu_dout[4]}"
A5="-DMISTER_DE25 -DMISTER_LW de25/rtl/pll.sv de25/rtl/ram_a5.sv de25/rtl/jupiter_ram_a5.sv"
# shellcheck disable=SC2086
{
arm de25 $A5 rtl/ace.sv Jupiter.sv
arm de10 -DJUP_DE10 rtl/dpram.v rtl/ace.sv Jupiter.sv
arm rise $A5 rtl/ace.sv "$O/rise.sv"
arm fault $A5 rtl/ace.sv "$O/fault.sv"
arm mic $A5 "$O/mic.sv" Jupiter.sv
}
[ $fail = 0 ] || { echo "jupiter_boot: FAIL"; exit 1; }
for n in $ALL; do
	[ "$(cat "$O/$n.sum" 2>/dev/null)" = "$SUM" ] || { echo "jupiter_boot: $ARMS done; $n is still to be run with these files"; exit 3; }
done
good=5; least=100; [ -z "$SNAP" ] || { good=4; least=30; }
for n in de25 de10; do
	[ "$(grep -c '^END .* 0 failures$' "$O/$n.log")" = 1 ] && [ "$(grep -c '^ok' "$O/$n.log")" = $good ] || { echo "FAIL $n"; fail=1; }
done
lines=$(grep -c '^H' "$O/de25.txt" || true)
if [ "$lines" -gt $least ] && cmp "$O/de10.txt" "$O/de25.txt"; then echo "the two builds agree at every clock ($lines hashes)"
else echo "FAIL the two builds differ; run both again with +from=N +to=N over the first different hash"; fail=1; fi
if [ -n "$SNAP" ]; then
R=$O/de25.txt
if [ -s "$O/rise.txt" ] && cmp "$O/rise.txt" "$R"; then echo "rising-edge enables: equal at every clock"; else echo "FAIL rise differs"; fail=1; fi
if grep -q '^END .* 0 failures$' "$O/mic.log" && ! cmp -s "$O/mic.txt" "$R"; then echo "planted fault mic: seen by the hash alone"
else echo "FAIL the planted fault mic was not seen by the hash"; fail=1; fi
if [ "$(grep -c '^FAIL snapshot' "$O/fault.log" || true)" = 3 ]; then echo "planted fault in the loader: seen"
else echo "FAIL the planted fault in the loader was not seen"; fail=1; fi
fi
[ $fail = 0 ] && echo "jupiter_boot: PASS${SNAP:+ (SNAP)}" || { echo "jupiter_boot: FAIL"; exit 1; }

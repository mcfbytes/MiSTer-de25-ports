#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's own Verilator benches (rtl/**/tb/run*.sh) on both texts: as they are, and with MISTER_DE25 defined through a
# wrapper around verilator. The two must print the same lines. Left out: the scripts that need a machine pack or another file
# (machine_boot, ocm_boot: msx_boot.sh).
# run_sdram.sh and the two SRAM save benches run the real sdram.sv. They connect a split data bus and SDRAM_CLK, so the wrapper
# gives their copy of the DE25 text those ports. Both texts get a copy of these benches whose two clocks come from one process:
# upstream's come from two, and verilator then lets the core see a register of clk_sdram on the very edge that loads it, a clock
# too early. Without that both controllers have the data for the 3rd clk_core edge (the CPU's), so run_sdram's limit is the 3rd.
# Only PASS and FAIL are compared: the counts hang on the refresh. In run_sram_save_cpu.sh upstream's text then fails, in IM 2 at
# 10.7 MHz (de25/NOTES.md, "Upstream's"), and this board's must pass. run_sdram.sh's grep for one register on SDRAM_DQ is dropped.
# run_mappers_eq.sh runs once: this board's mappers against upstream's (0aac8a5), 4 million comparisons. On the DE10 text its own lint
# stops at fm_pac.sv, whose opll_wr has an initial block beside its always_ff; verilator reports that since it became stricter.
# run_nvram_backup.sh is left out: it tests a module upstream has removed.
# usage: tb/de25/msx_upstream.sh [SCRIPT ...]   needs verilator 5, bash   env: DE25_TB_OUT, DE25_TB_BASEDIR (upstream's tree, where git has not 0aac8a5)
set -eu
cd "$(dirname "$0")/../.."
V=$(command -v verilator) || { echo "msx_upstream.sh: needs verilator" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/msx_upstream; mkdir -p "$O/bin"; O=$(cd "$O" && pwd)
mkdir -p "$O/tmp"; TMPDIR=$O/tmp; export TMPDIR
mkdir -p "$O/binup"
cat > "$O/binup/verilator" <<EOW
#!/bin/sh
n=\$#
while [ \$n -gt 0 ]; do
	x=\$1; shift; n=\$((n - 1))
	case \$x in sdram_tb.sv|sram_save_cpu_tb.sv|sram_save_wait_tb.sv)
		y="$O/tmp/\$x"
		sed -e "s/^always #5.82  clk_sdram = ~clk_sdram;/int ck = 0;/" -e "s/i = 3; i < 8; i++) slow/i = 4; i < 8; i++) slow/" \\
			-e "s/^always #23.28 \([a-z_]*\) *= ~\1;/always begin #5.82; ck++; if (ck % 8 == 4) \1 = 1; if (ck % 8 == 0) \1 = 0; clk_sdram = ck % 2 == 0; end/" "\$x" > "\$y"
		[ "\$(grep -c '^int ck = 0;\|^always begin #5.82; ck++' "\$y")" = 2 ] || { echo "%Error: msx_upstream.sh did not find the clocks of \$x"; exit 1; }
		x=\$y;;
	esac
	set -- "\$@" "\$x"
done
exec "$V" "\$@"
EOW
cat > "$O/bin/verilator" <<EOW
#!/bin/sh
for x; do case \$x in */sdram_dut.sv)
	sed -i -e 's/^    inout      \[15:0\] SDRAM_DQ,/    input [15:0] SDRAM_DQ, output [15:0] SDRAM_DQ_drv,/' \\
		-e 's/^    \/\/ SDRAM_CLK is a PLL output.*/    output SDRAM_CLK,/' \\
		-e "s/^assign SDRAM_DQ = dq_oe ? dq_o : 16'hZZZZ;/assign SDRAM_DQ_drv = dq_oe ? dq_o : 16'h0; assign SDRAM_CLK = ~clk;/" "\$x"
	[ "\$(grep -c 'output \[15:0\] SDRAM_DQ_drv,\|^    output SDRAM_CLK,\|assign SDRAM_CLK = ~clk;' "\$x")" = 3 ] ||
		{ echo "%Error: msx_upstream.sh did not find sdram.sv's ports"; exit 1; };;
esac; done
case " \$* " in *" midi_port_tb "*) set -- "\$@" +define+MSX_DE25_USER_PORT;; esac   # the bench tests the user port, a seam that is off here
exec "$O/binup/verilator" "\$@" +define+MISTER_DE25
EOW
chmod +x "$O/bin/verilator" "$O/binup/verilator"
[ $# -gt 0 ] || set -- $(git ls-files | grep '/tb/run.*\.sh$' | xargs grep -l verilator | xargs grep -L 'realpath "\$1"\|\${1:?' | grep -v run_nvram_backup.sh)
REF=0aac8a5
if ! git cat-file -e $REF^{commit} 2>/dev/null; then
	[ -n "${DE25_TB_BASEDIR:-}" ] || { echo "msx_upstream.sh: no 0aac8a5 in git and no DE25_TB_BASEDIR" >&2; exit 2; }
	rm -rf "$O/base"; mkdir "$O/base"; cp -r "$DE25_TB_BASEDIR/rtl" "$O/base/"
	( cd "$O/base"; git init -q .; git add -A; git -c user.name=x -c user.email=x commit -qm base )
	git fetch -q "$O/base" HEAD; REF=$(git -C "$O/base" rev-parse HEAD)
fi
same=0; bad=0
for s; do
	n=$(echo "$s" | tr / _)
	case $s in */run_mappers_eq.sh)
		if PATH="$O/bin:$PATH" bash "$s" $REF > "$O/$n.de25" 2>&1 && grep -q '^PASS' "$O/$n.de25" && ! grep -q '^FAIL' "$O/$n.de25"; then same=$((same + 1))
		else bad=$((bad + 1)); echo "FAILS $s against upstream's mappers"; tail -5 "$O/$n.de25"; fi
		continue;;
	*/run_sram_save_cpu.sh)
		PATH="$O/bin:$PATH" bash "$s" > "$O/$n.de25" 2>&1 || :   # its exit code is 1 on a pass too: it greps for PASS at the line's start
		if [ "$(grep -c '^ *PASS' "$O/$n.de25")" = 5 ] && ! grep -q '^ *FAIL' "$O/$n.de25"; then same=$((same + 1)); else bad=$((bad + 1)); echo "FAILS $s:"; head -12 "$O/$n.de25"; fi
		PATH="$O/binup:$PATH" bash "$s" > "$O/$n.de10" 2>&1 || :
		echo "note $s: upstream's text, $(grep -c '^ *PASS' "$O/$n.de10") of 5 pass: $(grep -m1 '^ *FAIL' "$O/$n.de10" || echo none fails)"
		continue;;
	esac
	ra=0; PATH="$O/binup:$PATH" bash "$s" > "$O/$n.de10" 2>&1 || ra=$?
	rb=0; PATH="$O/bin:$PATH" bash "$s" > "$O/$n.de25" 2>&1 || rb=$?
	# simulated results only: verilator's own report has run times in it
	for x in de10 de25; do case $s in
		*/run_sram_save_wait.sh|*/run_sdram.sh) { grep -v '^FAIL SDRAM_DQ registered in 2 places' "$O/$n.$x" | grep -o '^ *PASS [a-z_]*\|^ *FAIL.*\|^%Error.*'; grep -q '^ *PASS' "$O/$n.$x" || echo "no PASS in $x"; } > "$O/$n.$x.txt" || :;;
		*) grep -v '^- \|walltime\|/tmp/' "$O/$n.$x" > "$O/$n.$x.txt" || :;;
	esac; done
	if [ $ra = $rb ] && [ -s "$O/$n.de10.txt" ] && cmp -s "$O/$n.de10.txt" "$O/$n.de25.txt"; then
		same=$((same + 1)); [ $ra = 0 ] || { echo "note $s: exit $ra on both texts"; tail -3 "$O/$n.de25" | cut -c1-200; }
	else bad=$((bad + 1)); echo "DIFFERS $s: exit $ra and $rb, see $O/$n.*"; diff "$O/$n.de10.txt" "$O/$n.de25.txt" | head -12 | cut -c1-200 || :; fi
done
echo "$same the same, $bad different"
[ $bad = 0 ] && echo "PASSED: msx_upstream" || { echo "FAILED: msx_upstream"; exit 1; }

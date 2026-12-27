#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's own benches on the DE10 text and on the DE25 text, in copies of the tree: chipset, EGA/VGA parts, the 8088, Sound
# Blaster. The DE25 text must give the DE10 text's verdict in every bench but those named in DIFFER, which the port changes on
# purpose; a bench that fails with both is listed. A planted fault must change a verdict.
# Needs iverilog 12, verilator 5 and GNU as. usage: tb/de25/pcxtega_upstream.sh [chipset|ega|8088|sound|fault]
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcxtega_upstream; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
for t in iverilog verilator; do command -v $t >/dev/null || { echo "pcxtega_upstream.sh: needs $t" >&2; exit 2; }; done
for t in de10 de25; do mkdir -p "$O/$t"; cp -r rtl de25 "$O/$t/"; done
R=$O/de25
cp de25/rtl/simple_fifo_a5.v "$R/rtl/common/simple_fifo.v"
mkdir -p "$O/bin"
P="$R/rtl/KFPC-XT/HDL/KF8237/HDL/KF8237_Common_Package.svh"      # the project lists the packages, not the files that use them
P9="$R/rtl/KFPC-XT/HDL/KF8259/HDL/KF8259_Common_Package.svh"
# the three notices have an enable here (the clock is twice as fast in the machine): the benches run them with it at 1
for b in bios_hold_notice reset_pending_notice splash_f12_pause; do
	sed -i "s/^\( *\)\.clock *(clock),/\1.clock_en(1'b1), .clock(clock),/" "$R/rtl/KFPC-XT/TESTBENCH/${b}_tb.sv"
	grep -q clock_en "$R/rtl/KFPC-XT/TESTBENCH/${b}_tb.sv"; done
f=0; n=0; only=${1:-}
# upstream's runners take no macro: these stand before the tools on PATH
tools() { # EXTRA FILES
	printf '#!/bin/sh\nexec %s -DMISTER_DE25=1 %s "$@"\n' "$1" "$3" > "$O/bin/iverilog"
	printf '#!/bin/sh\nexec %s -DMISTER_DE25=1 %s "$@"\n' "$2" "$4" > "$O/bin/verilator"
	chmod +x "$O/bin/iverilog" "$O/bin/verilator"
}
IV=$(command -v iverilog); VE=$(command -v verilator); X="$R/de25/rtl/ram_a5.sv $R/de25/rtl/vram_read_cross.sv"
run() { # SET TEXT RUNNER [ARGUMENTS]
	s=$1; t=$2; r=$3; shift 3
	( [ "$t" = de25 ] && PATH="$O/bin:$PATH"; export PATH; TB_BUILD="$O/$t.$s" bash "$O/$t/$r" "$@" ) > "$O/$s.$t" 2>&1 || :
	sed -n 's/^  \([A-Za-z0-9_][A-Za-z0-9_]*\) *\(pass\|FAIL\|BUILD FAIL\|MISSING\) .*/\1 \2/p; s/^  \([A-Za-z0-9_][A-Za-z0-9_]*\) *pass$/\1 pass/p' "$O/$s.$t" | sort -u > "$O/$s.$t.v"
}
both() { # SET RUNNER DIFFER [ARGUMENTS]
	case "$only" in ''|"$1") ;; *) return 0;; esac
	set_=$1; d=$3; r=$2; shift 3
	run "$set_" de10 "$r" "$@"; run "$set_" de25 "$r" "$@"
	for b in $d; do for t in de10 de25; do sed -i "/^$b /d" "$O/$set_.$t.v"; done; echo "     left out, changed on purpose (pcxtega_vram.sh covers it): $b"; done
	k=$(grep -c ' pass$' "$O/$set_.de25.v" || :); n=$((n+k))
	if cmp -s "$O/$set_.de10.v" "$O/$set_.de25.v" && [ "$k" -gt 0 ]; then echo "ok   $set_: $k benches pass with both texts"
	else echo "FAIL $set_: other verdicts than with the DE10 text (< DE10, > DE25)"; diff "$O/$set_.de10.v" "$O/$set_.de25.v" || :
		for b in $(diff "$O/$set_.de10.v" "$O/$set_.de25.v" | sed -n 's/^> \([^ ]*\) .*FAIL$/\1/p'); do echo "--- $b"; grep -E 'rror|FAIL' "$O/de25.$set_/$b.log" | head -6; tail -3 "$O/de25.$set_/$b.log"; done; f=1; fi
	grep -v ' pass$' "$O/$set_.de25.v" | sed 's/^/     not passing with either text: /' || :
}
tools "$IV" "$VE" "$P9" "$P"
both chipset rtl/KFPC-XT/TESTBENCH/run_tests.sh ""
both 8088 rtl/8088/TESTBENCH/run_tests.sh ""
both sound rtl/sound/TESTBENCH/run_tests.sh ""
tools "$IV" "$VE" "$X" "$X"
# the framebuffer has one 100 MHz clock here, and the two rasters send their addresses two clocks early
both ega rtl/video/TESTBENCH/run_tests.sh "vga_framebuffer_tb vga_planar16_renderer_tb vga_unchained256_renderer_tb" -v
case "$only" in ''|fault)     # the control: the F12 pause's clock enable upside down, so that it never runs in the bench
	tools "$IV" "$VE" "$P9" "$P"
	g=$R/rtl/KFPC-XT/HDL/splash_f12_pause.sv; cp "$g" "$O/keep"; sed -i 's/if (clock_en)/if (!clock_en)/' "$g"
	cmp -s "$g" "$O/keep" && { echo "FAIL the planted fault did not apply"; f=1; }
	run fault de25 rtl/KFPC-XT/TESTBENCH/run_tests.sh splash; cp "$O/keep" "$g"
	if grep -q '^splash_f12_pause_tb FAIL$' "$O/fault.de25.v"; then echo "ok   fault caught: splash_f12_pause_tb"; n=$((n+1)); else echo "FAIL the planted fault was not caught"; cat "$O/fault.de25.v"; f=1; fi;;
esac
[ $n -gt 0 ] || { echo "FAIL nothing ran"; f=1; }
[ $f = 0 ] && echo "PASSED: pcxtega_upstream, $n benches" || { echo "FAILED: pcxtega_upstream"; exit 1; }

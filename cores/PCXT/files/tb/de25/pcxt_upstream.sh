#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's own benches outside rtl/mem (those are pcxt_sdram.sh's), on the DE10 text and on the DE25 text, in copies of the
# tree: chipset, EGA parts, the shared PC library, the 8088, Sound Blaster, the floppy controller. The DE25 text must give the
# DE10 text's verdict in every bench; a bench that fails with both is listed. The floppy bench compares both texts directly.
# Needs iverilog 12 and verilator 5 on PATH. usage: tb/de25/pcxt_upstream.sh [chipset|ega|library|8088|sound|floppy]
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pcxt_upstream; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
for t in iverilog verilator; do command -v $t >/dev/null || { echo "pcxt_upstream.sh: needs $t" >&2; exit 2; }; done
for t in de10 de25; do mkdir -p "$O/$t"; cp -r rtl vendor platform de25 "$O/$t/"; done
# the DE25 copy reads the files the project lists in place of upstream's
R=$O/de25
cp de25/rtl/simple_fifo_a5.v "$R/rtl/common/simple_fifo.v"
for m in UM6845R ega_fb_capture ega_fb_readout video_scandoubler; do cp "de25/rtl/${m}_a5.v" "$R/vendor/pc_common/rtl/ega/$m.v"; done
cp de25/rtl/video_monochrome_converter_a5.sv "$R/vendor/pc_common/rtl/ega/video_monochrome_converter.sv"
# upstream's runners take no macro: these stand before the tools on PATH
mkdir -p "$O/bin"
P="$R/rtl/KFPC-XT/HDL/KF8237/HDL/KF8237_Common_Package.svh"      # the project lists the packages, not the files that use them
P9="$R/rtl/KFPC-XT/HDL/KF8259/HDL/KF8259_Common_Package.svh"
printf '#!/bin/sh\nexec %s -DMISTER_DE25=1 %s "$@"\n' "$(command -v iverilog)" "$P9" > "$O/bin/iverilog"
# three notices have an enable here (the clock is twice as fast in the machine): the benches run them with it at 1
for b in bios_hold_notice reset_pending_notice splash_f12_pause; do
	sed -i "s/^\( *\)\.clock *(clock),/\1.clock_en(1'b1), .clock(clock),/" "$R/rtl/KFPC-XT/TESTBENCH/${b}_tb.sv"
	grep -q clock_en "$R/rtl/KFPC-XT/TESTBENCH/${b}_tb.sv"; done
printf '#!/bin/sh\nexec %s -DMISTER_DE25=1 %s "$@"\n' "$(command -v verilator)" "$P" > "$O/bin/verilator"
chmod +x "$O/bin/iverilog" "$O/bin/verilator"
only=${1:-}; f=0; n=0
both() { # NAME RUNNER
	case "$only" in ''|"$1") ;; *) return 0;; esac
	for t in de10 de25; do
		( [ $t = de25 ] && PATH="$O/bin:$PATH"; export PATH; TB_BUILD="$O/$t.$1" bash "$O/$t/$2" ) > "$O/$1.$t" 2>&1 || :
		sed -n 's/^  \([A-Za-z0-9_]*\) *\(pass\|FAIL\|BUILD FAIL\|MISSING\) .*/\1 \2/p; s/^  \([A-Za-z0-9_]*\) *pass$/\1 pass/p' "$O/$1.$t" | sort -u > "$O/$1.$t.v"
	done
	k=$(grep -c ' pass$' "$O/$1.de25.v" || :); n=$((n+k))
	if cmp -s "$O/$1.de10.v" "$O/$1.de25.v" && [ "$k" -gt 0 ]; then echo "ok   $1: $k benches pass with both texts"
	else echo "FAIL $1: other verdicts than with the DE10 text (< DE10, > DE25)"; diff "$O/$1.de10.v" "$O/$1.de25.v" || :; grep -A4 FAIL "$O/$1.de25" | head -20
		for b in $(diff "$O/$1.de10.v" "$O/$1.de25.v" | sed -n 's/^> \([^ ]*\) .*FAIL$/\1/p'); do tail -5 "$O/de25.$1/$b.log"; done; f=1; fi
	grep -v ' pass$' "$O/$1.de25.v" | sed 's/^/     not passing with either text: /' || :
}
both chipset rtl/KFPC-XT/TESTBENCH/run_tests.sh
both ega rtl/KFPC-XT/TESTBENCH/run_ega_tests.sh
both library vendor/pc_common/TESTBENCH/run_tests.sh
both 8088 rtl/8088/TESTBENCH/run_tests.sh
both sound rtl/sound/TESTBENCH/run_tests.sh
case "$only" in ''|floppy)
	T=rtl/common/TESTBENCH
	# the DE10's controller and FIFO, renamed, against the DE25's, clock by clock
	sed 's/^module floppy$/module floppy_ref/;s/^module floppy\b/module floppy_ref/;s/^simple_fifo\b/simple_fifo_ref/;s/\bsimple_fifo #/simple_fifo_ref #/' rtl/common/floppy.v > "$O/floppy_ref.v"
	sed 's/^module simple_fifo\b/module simple_fifo_ref/' rtl/common/simple_fifo.v > "$O/simple_fifo_ref.v"
	sed 's#MISTER_DE25#NO_DE25#' "$O/floppy_ref.v" > "$O/floppy_ref2.v"
	# both FIFOs power up as zeros, as block RAM does; without that the DE10's text reads x until it has been filled once
	Z='initial begin : zero integer k; for (k = 0; k < (1 << widthu); k = k + 1) mem[k] = 0; end'; Q="initial begin mq = 0; bq = 0; end"
	sed "s/^endmodule/$Z $Q\n&/" de25/rtl/simple_fifo_a5.v > "$O/simple_fifo_z.v"; sed -i "s/^endmodule/$Z\n&/" "$O/simple_fifo_ref.v"
	mk() { iverilog -g2012 -DMISTER_DE25=1 -o "$O/$1.vvp" "$2" "$3" "$O/simple_fifo_z.v" "$O/floppy_ref2.v" "$O/simple_fifo_ref.v" > "$O/$1.log" 2>&1 && vvp "$O/$1.vvp" >> "$O/$1.log" 2>&1; }
	# upstream's reference was an older floppy.v without pcjr_mode; ours has the pin. PCjr mode is pcxt_equiv.sh's
	sed "s/^\( *\)floppy_ref ref0 (/&\n\1    .pcjr_mode(1'b0),/" $T/floppy_pio_equiv_tb.sv > "$O/equiv_dma.sv"
	[ "$(grep -c "pcjr_mode(1'b0)" "$O/equiv_dma.sv")" = 2 ] || { echo "FAIL the bench was not changed"; f=1; }
	cp $T/floppy_pcjr_pio_tb.sv "$O/"
	for b in equiv_dma floppy_pcjr_pio_tb; do
		if mk $b "$O/$b.sv" rtl/common/floppy.v && grep -qE ' 0 (mismatches|errors)' "$O/$b.log" && ! grep -qE 'FAIL|MISMATCH' "$O/$b.log"; then echo "ok   $b: $(grep -E '^floppy' "$O/$b.log")"; n=$((n+1))
		else echo "FAIL $b"; tail -8 "$O/$b.log"; f=1; fi
	done
	sed "s/raise_interrupt)\( *\)irq <= 1'b1/raise_interrupt)\1irq <= 1'b0/" rtl/common/floppy.v > "$O/floppy_bad.v"
	cmp -s rtl/common/floppy.v "$O/floppy_bad.v" && { echo "FAIL the planted fault did not apply"; f=1; }
	mk bad "$O/equiv_dma.sv" "$O/floppy_bad.v" || :
	if grep -qE '^MISMATCH.* irq (0/1|1/0)' "$O/bad.log"; then echo "ok   fault caught, no interrupt: $(grep -m1 -E '^MISMATCH.* irq (0/1|1/0)' "$O/bad.log")"; else echo "FAIL the planted fault was not caught"; f=1; fi
esac
[ $n -gt 0 ] || { echo "FAIL nothing ran"; f=1; }
[ $f = 0 ] && echo "PASSED: pcxt_upstream, $n benches" || { echo "FAILED: pcxt_upstream"; exit 1; }

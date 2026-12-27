#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# vdp18_hor_vert's DE25 copy against upstream's text (cv_vdp_tb.vhd), then the whole VDP with both copies, elaborated.
# Two faults planted in the copy must fail. usage: tb/de25/cv_vdp.sh   needs GHDL 4 on PATH; env DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null || { echo "cv_vdp.sh: needs ghdl" >&2; exit 2; }
T=${DE25_TB_OUT:-tb/out/de25}/cv_vdp; rm -rf "$T"; mkdir -p "$T"; T=$(cd "$T" && pwd)
V=rtl/vdp18
H=de25/rtl/vdp18_hor_vert_a5.vhd
# NAME COPY: true if the bench passes. Each library has its own folder: both hold files of the same names
bench() {
	O=$T/$1; mkdir -p "$O/up" "$O/a5"
	G="--std=93c -fsynopsys -fexplicit -frelaxed -P$O/up -P$O/a5"
	# shellcheck disable=SC2086
	{
		ghdl -a $G --workdir="$O/up" --work=up $V/vdp18_pack-p.vhd $V/vdp18_hor_vert.vhd || return 2
		ghdl -a $G --workdir="$O/a5" --work=a5 $V/vdp18_pack-p.vhd "$2" || return 2
		ghdl -a $G --workdir="$O" tb/de25/cv_vdp_tb.vhd || return 2
		# in $O, because the linker writes its files where it stands
		(cd "$O" && ghdl --elab-run $G --workdir="$O" cv_vdp_tb --ieee-asserts=disable > log 2>&1) || return 2
	}
	grep -q 'PASSED: cv_vdp' "$O/log" && ! grep -q 'assertion error\|FAILED' "$O/log"
}
rc=0
bench base $H || rc=1
cat "$T/base/log"
# the fault edits: the wrong region's first line in a reset, and no load in a reset at all
sed '/if reset_i then/,/elsif/s/cnt_vert_q <= first_line_s/cnt_vert_q <= hv_first_line_ntsc_c/' $H > "$T/region.vhd"
sed '/if reset_i then/,/elsif/s/cnt_vert_q <= first_line_s/cnt_vert_q <= cnt_vert_q/' $H > "$T/noload.vhd"
for f in region noload; do
	cmp -s $H "$T/$f.vhd" && { echo "FAIL fault $f did not apply"; rc=1; continue; }
	e=0; bench $f "$T/$f.vhd" || e=$?
	if [ $e = 1 ] && grep -q 'FAILED: cv_vdp' "$T/$f/log"; then echo "ok   fault $f caught"; else echo "FAIL fault $f, exit $e"; rc=1; fi
done
O=$T/base
# shellcheck disable=SC2086
G="--std=93c -fsynopsys -fexplicit -frelaxed --workdir=$O/a5 --work=a5"
# shellcheck disable=SC2086
ghdl -a $G $V/vdp18_col_pack-p.vhd $V/vdp18_clk_gen.vhd $V/vdp18_ctrl.vhd $V/vdp18_cpuio.vhd $V/vdp18_addr_mux.vhd \
	$V/vdp18_pattern.vhd $V/vdp18_sprite.vhd $V/vdp18_col_mux.vhd de25/rtl/vdp18_core_a5.vhd &&
	ghdl --synth $G --out=none vdp18_core || { echo "FAIL the whole VDP"; rc=1; }
[ $rc = 0 ] && echo "PASSED: cv_vdp.sh" || { echo "FAILED: cv_vdp.sh"; exit 1; }

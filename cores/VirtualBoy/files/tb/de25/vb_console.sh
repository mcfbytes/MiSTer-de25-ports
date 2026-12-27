#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core in simulation: VirtualBoy.sv and every core file of the DE25 build, SYNTHESIS not defined so that upstream's
# own checks run, on a strict SDRAM chip, with a ROM of our own (vb_console_rom.py, vb_console_tb.sv). Only hps_io's body and
# the IOPLL are stand-ins. Then three planted faults must fail.
# usage: tb/de25/vb_console.sh [WORDS]   (table words a pass, default 1500)   needs verilator 5; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
W=${1:-1500}
O=${DE25_TB_OUT:-tb/out/de25}/vb_console; mkdir -p "$O"
command -v verilator >/dev/null || { echo "vb_console.sh: needs verilator" >&2; exit 2; }
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"
ends=$(python3 -B -I tb/de25/vb_console_rom.py "$O/rom.hex" 2 "$W")
GOOD=${ends% *}
# hps_io: the framework's own port list with a body that plays the download as the mailbox player does (vb_cart_tb.sv)
{ sed '/^);/q' sys/hps_io.sv; grep '^localparam [DAV][DW] =' sys/hps_io.sv; cat <<'SV'
reg [15:0] rom [0:8191];
integer sent = 0, low = 0, pause = 6, start = 0, s = 7;
reg acked = 1;
initial begin $readmemh(`ROM_HEX, rom); ioctl_download = 0; ioctl_wr = 0; ioctl_index = 1; ioctl_addr = 0; ioctl_dout = 0; end
always @(posedge clk_sys) begin
	ioctl_wr <= 0;
	if (start < 16000) start = start + 1;      // 400 us: the SDRAM has started
	else if (!acked) begin
		low = ioctl_wait ? 0 : low + 1;
		if (low == 5) begin acked = 1; pause = (({$random(s)} % 8) == 0) ? {$random(s)} % 40 : 1; end
	end
	else if (sent == 8192) ioctl_download <= 0;
	else begin
		ioctl_download <= 1;
		if (pause > 0) pause = pause - 1;
		else begin ioctl_wr <= 1; ioctl_addr <= 2 * sent; ioctl_dout <= rom[sent[12:0]]; sent = sent + 1; acked = 0; low = -1; end
	end
end
endmodule
SV
} > "$O/hps_io.sv"
MACROS=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\([^"]*\)".*/-D\1/p' VirtualBoy_DE25.qsf | grep -v SYNTHESIS)
FILES=$(python3 -B -I - <<'PYEOF'
import os, re
for m in re.finditer(r'^set_global_assignment -name \w*VERILOG_FILE\s+(.*)$', open('de25/files_de25.qip').read(), re.M):
    f = re.search(r'qip_path\)\s+"?([^\]" ]+)', m.group(1))
    print(os.path.normpath('de25/' + f.group(1)) if f else m.group(1).strip().strip('"'))
PYEOF
)
run() {   # NAME FILE REPLACEMENT
	F=$(echo "$FILES" | sed "s|^$2\$|$3|")
	# shellcheck disable=SC2086
	verilator --binary --timing -O3 -j 1 --build-jobs 1 -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN --top-module vb_console_tb \
		-GGOOD="32'h$GOOD" $MACROS "-DROM_HEX=\"$O/rom.hex\"" -I"$O" -I. -Isys -Isys/de25 -Irtl/NECv810 --Mdir "$O/$1" -o sim \
		tb/de25/vb_console_tb.sv tb/de25/vb_sdram_model.sv "$O/hps_io.sv" sys/video_freak.sv sys/math.sv sys/de25/de25_sdram_clk.sv $F \
		> "$O/$1.err" 2>&1 || { grep -m12 -A3 Error "$O/$1.err"; echo "FAIL vb_console: $1 does not compile"; exit 1; }
	timeout 900 "$O/$1/sim" > "$O/$1.log" 2>&1 || true
}
bad() { grep -qi 'without its SDRAM data\|^FAIL\|%Error' "$O/$1.log"; }
fail=0
run base none none
grep -v '^- ' "$O/base.log" | cut -c1-330 | head -20
if bad base || ! grep -q '^PASS' "$O/base.log"; then fail=1; fi
fault() {   # NAME WHAT FILE SED
	sed -e "$4" "$3" > "$O/$1.sv"
	cmp -s "$3" "$O/$1.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$3" "$O/$1.sv"
	if bad "$1"; then echo "ok   fault $1 ($2) fails: $(grep -m1 -i 'without its SDRAM data\|^FAIL\|%Error' "$O/$1.log" | cut -c1-150)"
	else echo "FAIL fault $1 ($2) was not seen"; fail=1; fi
}
if [ $fail = 0 ]; then
	fault late "read data a clock later"  de25/rtl/sdram_a5.sv "s/W_CAS      = 5'd3/W_CAS      = 5'd4/"
	fault rcd  "READ a clock later"       de25/rtl/sdram_a5.sv "s/W_RCD      = 5'd1/W_RCD      = 5'd2/"
	fault lane "the byte lanes swapped"   de25/rtl/sdram_a5.sv 's/active_we_q ? ~active_be_q/active_we_q ? ~{active_be_q[0], active_be_q[1]}/'
fi
[ $fail = 0 ] && echo "PASSED: vb_console" || { echo "FAILED: vb_console"; exit 1; }

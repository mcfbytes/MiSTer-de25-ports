#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The declarations moved under MISTER_DE25 (de25/NOTES.md, "Quartus Prime Pro") must change nothing: every module of the core's
# sources is elaborated from both texts, with and without the macro, and yosys proves the two netlists equal, state by state.
# Left out by name: sdram (mlc_sdram.sh), egret_wrapper (mlc_egret.sh), scsi_dpram (tb_scsi_pf in mlc_upstream.sh), and
# cd_sdp and vram_bram, where only the RAM's attribute differs. MacLC.sv itself: maclc_same.py and mlc_top.sh.
# usage: tb/de25/mlc_moves.sh [F]   F: only planted faults, each of which must stay unproven; needs yosys with slang
#        env: DE25_TB_OUT (default tb/out/de25), ONLY (a module's name), FAULT ("file|text|new text")
set -eu
cd "$(dirname "$0")/../.."
if [ "${1:-}" = F ]; then
	L=${DE25_TB_OUT:-tb/out/de25}/mlc_moves_faults; mkdir -p "$L"
	cat > "$L/table" <<'EOF'
floppy_loader~rtl/floppy_sd.v|reg [63:0] img_size_l;|reg [62:0] img_size_l;
floppy~rtl/floppy.v|(~driveRegs[`DRIVE_REG_CSTIN] & ~mfm_hd),|(driveRegs[`DRIVE_REG_CSTIN] & ~mfm_hd),
asc~rtl/asc.sv|(!uds_n ? data_in[15:8] : data_in[7:0])|(!uds_n ? data_in[7:0] : data_in[7:0])
scc~rtl/scc.v|assign local_loopback_b = wr14_b[4];|assign local_loopback_b = wr14_b[3];
flpAddr~flpAddr|assign flpAddr = dskReadAckInt ?|assign flpAddr = dskReadAckExt ?
scsi~rtl/scsi.v|cmd_cd_hdr?cd_hdr_dout:|cmd_cd_hdr?cd_toc_dout:
EOF
	while IFS='~' read -r m s; do
		FAULT=$s ONLY=$m DE25_TB_OUT=$L/$m sh tb/de25/mlc_moves.sh > "$L/$m.log" 2>&1 < /dev/null &
	done < "$L/table"
	wait; bad=0
	while IFS='~' read -r m s; do
		if r=$(grep -m1 "^FAIL $m[ :].*\(Unproven\|model found\)" "$L/$m.log"); then printf 'ok   %s: %s: %.120s\n' "$m" "${s#*|}" "$r"
		else echo "FAIL $m: not named"; tail -3 "$L/$m.log"; bad=1; fi
	done < "$L/table"
	[ $bad = 0 ] && echo "mlc_moves F: PASS" || { echo "mlc_moves F: FAIL"; exit 1; }
	exit 0
fi
O=${DE25_TB_OUT:-tb/out/de25}/mlc_moves
rm -rf "${O:?}"; mkdir -p "$O"; O=$(cd "$O" && pwd)
exec python3 -B -I tb/de25/mlc_moves.py "$O" "${ONLY:-}"

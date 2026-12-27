#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The CD sector cache on the mailbox's request records (cdi_sector_tb.sv), then with upstream's live LBA and without the
# framework's second record for an LBA that moved (sys/ocram_blk_req.sv, since dddef12), which must hang. usage: tb/de25/cdi_sector.sh   needs iverilog 12; env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/cdi_sector; mkdir -p "$O"
# the bench's sectors pass 32 times faster: a word each 8 clocks
sed 's/bit \[7:0\] cd_data_valid_pause_cnt = 0;/bit [2:0] cd_data_valid_pause_cnt = 0;/' rtl/hps_cd_sector_cache.sv > "$O/dut.sv"
cmp -s rtl/hps_cd_sector_cache.sv "$O/dut.sv" && { echo "FAIL cdi_sector: the pace edit changes nothing"; exit 1; }
sed 's/assign cd_hps_lba = lba_hold ? lba_held : lba;/assign cd_hps_lba = lba;/' "$O/dut.sv" > "$O/live.sv"
cmp -s "$O/live.sv" "$O/dut.sv" && { echo "FAIL cdi_sector: the live-LBA edit changes nothing"; exit 1; }
sed 's/^wire  \[2:0\] diff = .*;/wire  [2:0] diff = 3'"'"'d0;/' sys/ocram_blk_req.sv > "$O/once.sv"
cmp -s "$O/once.sv" sys/ocram_blk_req.sv && { echo "FAIL cdi_sector: the one-record edit changes nothing"; exit 1; }
run() {   # NAME DUT REQUEST-RECORDS
	iverilog -g2012 -DMISTER_DE25 -DMISTER_LW -DMISTER_OCRAM -DMISTER_OCRAM_SECTOR_SLOT=0 -s cdi_sector_tb -o "$O/$1.vvp" \
		tb/de25/cdi_sector_tb.sv "$2" "$3" > "$O/$1.err" 2>&1 ||
		{ cat "$O/$1.err"; echo "FAIL cdi_sector: $1 does not compile"; exit 1; }
	timeout 1800 vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || true
}
fail=0
run held "$O/dut.sv" sys/ocram_blk_req.sv; grep '^PASS\|^FAIL' "$O/held.log"; grep -q '^PASS' "$O/held.log" || fail=1
run live "$O/live.sv" "$O/once.sv"
if grep -q '^FAIL seek' "$O/live.log"; then echo "ok   fault live LBA hangs: $(grep -m1 '^FAIL seek' "$O/live.log")"
else echo "FAIL fault live LBA was not seen"; fail=1; fi
[ $fail = 0 ] && echo "cdi_sector: PASS" || { echo "cdi_sector: FAIL"; exit 1; }

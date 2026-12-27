#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The machine of atom_boot.sh without anybody's ROM: random programs of our own for the 6502 and the AVR (atom_lock_rom.py), keys, joysticks and mouse on
# upstream's text and on the DE25's; running sums of the CPU's bus, picture and sound must agree. Seeds 0-7 are the four CPU
# speeds in both models. usage: tb/de25/atom_lock.sh [SEEDS [EDGES [F]]]   F: planted faults in the copies, each must be seen
# needs GHDL and Verilator 5; env DE25_TB_OUT (default tb/out/de25), ATOM_SD_CARD (atom_boot.sh), JOBS (default 4)
set -euo pipefail
cd "$(dirname "$0")/../.."
S=${1:-8}; E=${2:-160000000}
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"; O=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)/atom_lock; rm -rf "$O"; mkdir -p "$O"
build() {	# arm, directory, fault file, fault
	DE25_TB_OUT=$2 bash tb/de25/atom_boot.sh tree "$1"
	local w=$2/atom_boot/$1
	python3 -B -I tb/de25/atom_lock_rom.py --avr "$w/xpm.vhd"; sed -i 's#rtl/AVR8/Memory/XPM_AtoMMC2.vhd#xpm.vhd#' "$w/files.qip"; grep -q xpm.vhd "$w/files.qip"
	if [ -n "${3:-}" ]; then
		sed "$4" "de25/rtl/$3" > "$w/f_$3"; ! cmp -s "de25/rtl/$3" "$w/f_$3" || { echo "FAILED: atom_lock, a fault changes nothing"; exit 1; }
		sed -i "s#de25/rtl/$3#f_$3#" "$w/files.qip"; grep -q "f_$3" "$w/files.qip"
	fi
	make -j2 -C "$w/verilator" C_SRC="$PWD/tb/de25/atom_lock.cpp" LIBS= LDFLAGS=-lpthread CXXFLAGS=-O2 > "$w/build.log" 2>&1 || { tail -20 "$w/build.log"; echo "FAILED: atom_lock, build $1"; exit 1; }
}
mkdir -p "$O/a" "$O/b"
build up "$O/a" & build a5 "$O/b"; wait $!
for ((i = 0; i < S; i++)); do mkdir -p "$O/s$i"; python3 -B -I tb/de25/atom_lock_rom.py $i "$O/s$i/atom192k.hex"; done
one() { cd "$O/s$2"; "$3/verilator/obj_dir/Vtop" "$2" "$4" > "$1.log"; }
export -f one; export O
for ((i = 0; i < S; i++)); do echo "up $i $O/a/atom_boot/up $E"; echo "a5 $i $O/b/atom_boot/a5 $E"; done | xargs -P "${JOBS:-4}" -L 1 bash -c 'one "$@"' _
bad=0
for ((i = 0; i < S; i++)); do
	c=$(grep '^COVER' "$O/s$i/up.log")
	if ! cmp -s "$O/s$i/up.log" "$O/s$i/a5.log"; then echo "FAIL seed $i: $(diff "$O/s$i/up.log" "$O/s$i/a5.log" | head -3 | tail -2)"; bad=1; fi
	read -r _ _ cy _ vw _ dw _ lit _ v80 _ so _ ro <<< "$c"
	echo "seed $i: $cy CPU cycles, $vw writes to video RAM, $dw to devices, $lit lit pixels, $v80 of VGA80, $so sound steps, $ro rounds"
	[ "$cy" -gt 100000 ] && [ "$vw" -gt 5000 ] && [ "$dw" -gt 1000 ] && [ "$lit" -gt 1000 ] && [ "$so" -gt 1000 ] || { echo "FAIL seed $i: too little happened"; bad=1; }
done
[ $bad = 0 ] || { echo "FAILED: atom_lock"; exit 1; }
if [ "${3:-}" = F ]; then
	n=0
	while IFS='~' read -r f s; do
		n=$((n + 1)); mkdir -p "$O/f$n"
		( build a5 "$O/f$n" "$f" "$s"
		for i in 0 3 5 6; do one "f$n" $i "$O/f$n/atom_boot/a5" "$E"; done ) &
	done <<'LIST'
VideoRam_a5.vhd~s/douta <= dina_d when wea_d = '1' else ram_q;/douta <= ram_q;/
mc6847_a5.vhd~s/if hpos < C_HS_END then/if hpos <= C_HS_END then/
AtomFpga_Core_a5.vhd~s/sid_we        <= sid_cs and not_cpu_R_W_n;/sid_we        <= sid_cs;/
AtomFpga_Core_a5.vhd~s/kbd_reset     <= not ext_reset_n;/kbd_reset     <= key_break;/
AVR8_a5.vhd~s/^pm_adr   <= core_pc;/pm_adr   <= core_pc(15 downto 1) \& '0';/
LIST
	wait
	for ((k = 1; k <= n; k++)); do
		d=0; for i in 0 3 5 6; do [ -s "$O/s$i/f$k.log" ] || { echo "FAILED: atom_lock, fault $k did not run"; exit 1; }; cmp -s "$O/s$i/up.log" "$O/s$i/f$k.log" || d=$((d + 1)); done
		echo "fault $k: seen by $d of 4 seeds"
		[ $d -gt 0 ] || bad=1
	done
	[ $bad = 0 ] || { echo "FAILED: atom_lock, a fault was not seen"; exit 1; }
fi
echo "PASSED: atom_lock, $S seeds of $E clock edges${3:+, $n faults seen}"

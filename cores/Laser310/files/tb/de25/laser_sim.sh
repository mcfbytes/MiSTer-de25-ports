#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's Verilator harness (verilator/README.md) built twice, from the DE10 text and with MISTER_DE25, and run on the same
# jobs: every picture hash, lines and CPU cycles a frame, and a dump of the memory must be equal. The harness has a tv80
# in place of the T80 (laser_t80.sh has the real one) and upstream's own ROM and RAM models (laser_ram.sh has ours).
# Each job must also do its work (a text on the screen, a program in memory, a file on the saved disk). F: two planted faults.
# usage: [JOBS="pal keys ..."] tb/de25/laser_sim.sh [F]   (needs Verilator 5, make, g++ and the real ROMs of rtl/roms)
#   env: DE25_TB_OUT (default tb/out/de25), J (jobs side by side, each on two CPUs, default 1)
set -eu
cd "$(dirname "$0")/../.."
R=$(pwd); O=${DE25_TB_OUT:-tb/out/de25}/laser_sim
ALL="pal ntsc turbo keys issue1 colours sound vz blank blankntsc loadrom tape tapewav tape1x disk disk3x"
JOBS=${JOBS:-$ALL}
mkdir -p "$O"; O=$(cd "$O" && pwd)
D25="+define+MISTER_DE25=1 $R/de25/rtl/ram_a5.sv $R/de25/rtl/vz_sector_ram_a5.sv $R/tb/de25/laser_stubs.sv"
build() {   # name, rtl directory, HL_DEFS; built again when a source has changed
	s=$(find "$2" verilator de25/rtl tb/de25/laser_stubs.sv -type f ! -path '*/obj_hl/*' -exec cat {} + | sha256sum)
	if [ -x "$O/$1/Vemu" ] && [ "$(cat "$O/$1.sum" 2>/dev/null)" = "$s" ]; then return 0; fi
	rm -rf "${O:?}/$1"
	make -C verilator headless RTL="$2" HL_DIR="$O/$1" HL_DEFS="$3" > "$O/$1.log" 2>&1 ||
		{ grep -m5 -E '^%Error|error:' "$O/$1.log"; tail -3 "$O/$1.log"; echo "laser_sim: FAIL to build $1"; exit 1; }
	echo "$s" > "$O/$1.sum"
}
# a formatted disk of the DOS's own layout (98,560 bytes) with a checksum in every sector, a 600 baud tape, a machine-code .VZ
python3 -I - "$O" <<'PYEOF'
import sys
o = sys.argv[1]
order = [0, 11, 6, 1, 12, 7, 2, 13, 8, 3, 14, 9, 4, 15, 10, 5]
d = b''
for t in range(40):
    for s in order:
        # track 0 starts with the directory; an empty sector is all zeros
        b = bytes(128)
        d += b'\x80' * 6 + b'\0\xfe\xe7\x18\xc3' + bytes([t, s, t + s]) + b'\x80' * 5 + b'\0\xc3\x18\xe7\xfe' + b + sum(b).to_bytes(2, 'little')
open(o + '/blank.dsk', 'wb').write(d)
code = bytes.fromhex('F3 3E5A 320070 320090 18FE'.replace(' ', ''))
# counts the reads of 6800h that find the 6847's /FS low into 7A00h, then 5Ah to 9000h
fs = bytes.fromhex('F3 210000 010000 3A0068 17 3801 23 0B 78 B1 20F4 22007A 3E5A 320090 18FE'.replace(' ', ''))
open(o + '/fs.vz', 'wb').write(b'VZF0' + b'FS'.ljust(17, b'\0') + b'\xf1\x00\x7b' + fs)
rom = bytearray(open('rtl/roms/sysrom.bin', 'rb').read())      # another BASIC ROM for Load ROM: its prompt is XEADY
rom[rom.index(b'READY\r')] = ord('X')
open(o + '/rom.bin', 'wb').write(rom)
open(o + '/code.vz', 'wb').write(b'VZF0' + b'CODE'.ljust(17, b'\0') + b'\xf1\x00\x7b' + code)
# a BASIC program of 16 lines (link, number, REM, text) as the ROM saves it, with the ROM's checksum
a, prog = 0x7ae9, b''
for n in range(16):
    line = bytes([n + 1, 0, 0x93]) + bytes(33 + (n * 7 + k) % 58 for k in range(60)) + b'\0'
    a += 2 + len(line)
    prog += a.to_bytes(2, 'little') + line
prog += b'\0\0'
ends = b'\xe9\x7a' + (0x7ae9 + len(prog)).to_bytes(2, 'little')
open(o + '/prog.bin', 'wb').write(prog)
open(o + '/tape.cas', 'wb').write(b'\x80' * 128 + b'\xfe' * 5 + b'\xf0' + b'TEST\0' + ends + prog +
                                  (sum(ends + prog) & 0xffff).to_bytes(2, 'little') + bytes(20))
# the same tape as a mono 16-bit .wav of 22.05 kHz: a bit is a short cycle, then a long one for 0 or two short ones
# for 1, and the ROM needs a pause after the name
cas, w, at = open(o + '/tape.cas', 'rb').read(), bytearray(), 0.0
def half(level, us):
    global at
    at += us * 22050 / 1e6
    while len(w) < 2 * round(at):
        w.extend((level * 20000).to_bytes(2, 'little', signed=True))
half(0, 300000)
nul = False
for b in cas:
    for k in range(7, -1, -1):
        for us in (277.8, 277.8, 277.8) if b >> k & 1 else (277.8, 555.6):
            half(1, us)
            half(-1, us)
    if b == 0 and not nul:
        nul = True
        half(-1, 3333)
half(0, 300000)
open(o + '/tape.wav', 'wb').write(b'RIFF' + (36 + len(w)).to_bytes(4, 'little') + b'WAVEfmt ' + (16).to_bytes(4, 'little') + b'\1\0\1\0' +
                                  (22050).to_bytes(4, 'little') + (44100).to_bytes(4, 'little') + b'\2\0\x10\0data' + len(w).to_bytes(4, 'little') + w)
PYEOF
cat > "$O/job.sh" <<'SHEOF'
# OUT DE25-build job: both texts, then the comparison and the job's own result
O=$1; new=$2; n=$3; X=; M=
case $n in
pal)     F=80;   set -- --expect-text 80:READY ;;
ntsc)    F=80;   set -- --status-bit 20=1 --expect-text 80:READY ;;
turbo)   F=80;   set -- --turbo --expect-text 80:READY ;;
keys)    F=300;  set -- --pc-keys --send-keys '70:PRINT "A=";2+3,(4*5):PRINT 7/2\n' --expect-text '300:A= 5             20' --expect-text '300: 3.5' ;;
issue1)  F=300;  set -- --send-keys '70:POKE 32767,55:PRINT PEEK(32767)\n' --expect-text '300: 55' ;;
colours) F=420;  set -- --send-keys '70:FORI=0TO7:POKE28928+I*2,143+16*I:NEXT\n' --expect-hash 420:f6a6534af32e4383 ;;
sound)   F=200;  set -- --send-keys '70:SOUND 20,3\n' --audio-out "$O/$n.@.wav" ; X=wav ;;
vz)      F=140;  set -- --vz "$O/code.vz@100" --expect-mem 140:9000=5A ;;
blank)   F=200;  set -- --vz "$O/fs.vz@100" --expect-mem 200:9000=5A ;;
blankntsc) F=200; set -- --status-bit 20=1 --vz "$O/fs.vz@100" --expect-mem 200:9000=5A ;;
loadrom) F=120;  set -- --ioctl "20:0:$O/rom.bin" --expect-text 120:XEADY ;;
tape)    F=700;  set -- --tape "$O/tape.cas" --send-keys '80:CLOAD\n' --expect-text 700:READY ; M=1 ;;
tapewav) F=700;  set -- --tape "$O/tape.wav" --send-keys '80:CLOAD\n' --expect-text 700:READY ; M=1 ;;
tape1x)  F=1300; set -- --tape "$O/tape.cas" --status-bit 12=1 --send-keys '80:CLOAD\n' --expect-text 1300:READY ; M=1 ;;
disk)    F=1100; set -- --disk1 "$O/blank.dsk" --disk1-save "$O/$n.@.dsk" --send-keys '120:10 PRINT\n\PSAVE"X"\n' --send-keys '760:DIR\n' --expect-text 1100:T:X ; X=dsk ;;
disk3x)  F=700;  set -- --turbo --disk2 "$O/blank.dsk" --disk2-save "$O/$n.@.dsk" --send-keys '120:DRIVE2\n\P10 PRINT\n\PSAVE"X"\n\P\P\PDIR\n' --expect-text 700:T:X ; X=dsk ;;
*) echo "FAIL $n: no such job"; exit 0 ;;
esac
run() {   # build, its short name; the harness's own times and our paths are left out
	v=$1; w=$2; shift 2
	i=$#; while [ "$i" -gt 0 ]; do i=$((i-1)); a=$(printf '%s\n' "$1" | sed "s/\.@\./.$w./"); shift; set -- "$@" "$a"; done
	(cd verilator && "$O/$v/Vemu" --hash --stats-summary "$@" --dump-ram "$F:$O/$n.$w.ram" --stop-at-frame "$F" > "$O/$n.$w.raw" 2>&1); echo "exit $?" >> "$O/$n.$w.raw"
	grep -v '^DONE ' "$O/$n.$w.raw" | sed "s,$O/$n\.$w,,g" > "$O/$n.$w.txt"
}
rm -f "$O/$n".*.raw "$O/$n".*.txt "$O/$n".*.ram "$O/$n".*.wav "$O/$n".*.dsk
s=$new
run de10 de10 "$@" & run "$new" "$new" "$@"; wait
h=$(grep -c FBHASH "$O/$n.de10.txt"); u=$(grep FBHASH "$O/$n.de10.txt" | awk '{print $NF}' | sort -u | wc -l); bad=
[ "$h" -gt 10 ] || bad="only $h pictures"
grep -q '^exit 0' "$O/$n.de10.txt" || bad="$bad; the DE10 text did not do the job: $(grep 'EXPECT FAIL' "$O/$n.de10.txt" | head -2)"
cmp -s "$O/$n.de10.txt" "$O/$n.$s.txt" || bad="$bad; differ: $(diff "$O/$n.de10.txt" "$O/$n.$s.txt" | head -4)"
cmp -s "$O/$n.de10.ram" "$O/$n.$s.ram" || bad="$bad; memory differs"
[ -z "$X" ] || { [ -s "$O/$n.de10.$X" ] && cmp -s "$O/$n.de10.$X" "$O/$n.$s.$X"; } || bad="$bad; the $X files differ"
[ "$X" != dsk ] || ! cmp -s "$O/$n.de10.dsk" "$O/blank.dsk" || bad="$bad; nothing was written to the disk"
[ -z "$M" ] || python3 -I -c 'import sys; m = open(sys.argv[1], "rb").read(); p = open(sys.argv[2], "rb").read(); sys.exit(m[0x7ae9:0x7ae9 + len(p)] != p)' "$O/$n.$s.ram" "$O/prog.bin" ||
	bad="$bad; the tape's program is not in memory"
if [ -z "$bad" ]; then echo "ok   $n: $h frames equal, $u different pictures"; else echo "FAIL $n: $bad"; fi
SHEOF
jobs() {   # DE25 build, jobs
	v=$1; shift
	printf '%s\n' "$@" | xargs -P "${J:-1}" -n 1 sh "$O/job.sh" "$O" "$v"
}
fail=0
build de10 "$R/rtl" ""
build de25 "$R/rtl" "$D25"
# shellcheck disable=SC2086
jobs de25 $JOBS > "$O/result"; cat "$O/result"
if grep -q '^FAIL' "$O/result" || [ "$(grep -c '^ok' "$O/result")" != "$(echo "$JOBS" | wc -w)" ]; then fail=1; fi
fault() {   # name, file, sed script, job that must see it
	rm -rf "${O:?}/rtl_$1"; cp -r rtl "$O/rtl_$1"
	sed -i "$3" "$O/rtl_$1/$2"
	if cmp -s "rtl/$2" "$O/rtl_$1/$2"; then echo "FAIL fault $1 was not planted"; fail=1; return; fi
	build "$1" "$O/rtl_$1" "$D25"
	r=$(jobs "$1" "$4")
	if echo "$r" | grep -q 'differ' && ! echo "$r" | grep -q 'DE10 text did not'; then echo "ok   fault $1 seen by $4"; else echo "FAIL fault $1 not seen: $r"; fail=1; fi
}
if [ "${1:-}" = F ]; then
	fault f_keys LASER310_TOP.v "s/KB_CLK\[3:0\] == 4'd7/KB_CLK[3:0] == 4'd16/" keys
	fault f_disk vz_floppy.sv '/^`ifdef MISTER_DE25/,/^`else/s/function automatic \[10:0\]/function automatic [9:0]/' disk3x
fi
if [ $fail = 0 ]; then echo "laser_sim: PASS ($JOBS)"; else echo "laser_sim: FAIL"; exit 1; fi

#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_a5.sv and the memory parts of Ti994a.sv against a strict chip model (tb/de25/ti994a_sdram_tb.sv):
# downloads at every lane gap from 4 to 7, the CPU's reads and writes, the NVRAM file, the erase, two spreads of assumed
# board delays at the phase built (de25/core_mhz). `sweep` prints the working phases, `link` the shortest byte distance
# on the serial link that the NVRAM file survives; planted faults, some of them upstream's text, must each fail.
# usage: tb/de25/ti994a_sdram.sh [runs|controls|faults|sweep|link]   (default: runs, controls and faults)
# env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local), JOBS, simulations at once (default 4, about 300 MB each)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/ti994a_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
DUT=de25/rtl/sdram_a5.sv
python3 -I - "$out" <<'EOP'
import re, sys
O, t = sys.argv[1], open('Ti994a.sv').read()
def cut(a, b):
    if t.count(a) != 1: sys.exit('FAIL: %d of %r in Ti994a.sv' % (t.count(a), a))
    i = t.index(a); return t[i:t.index(b, i)]
open(O + '/glue_decl.svh', 'w').write(cut('reg          osd_btn = 0;\n', '// TI994A_TAPE_ADC: '))
m = cut('///////////////// Erase Cart Storage', '////////////////  Console')
# two registers set with `=`: the hardware's flip-flops, so the controller must see them after the edge
a, b = m.index('always @(posedge clk_sys) begin\n\n\tsdram_we = ioctl_wr;'), m.index('wire [25:0] sdram_addr;')
blk, n = re.subn(r'\b(sdram_we|download_addr)\b', r'\1_b', m[a:b])
m = (m[:a] + 'reg sdram_we_b; reg [27:0] download_addr_b;\n' + blk +
     'always @(sdram_we_b, download_addr_b) begin sdram_we <= #1 sdram_we_b; download_addr <= #1 download_addr_b; end\n' + m[b:])
# the clearing of old data: its last 256 words only here, all of it in ti994a_start.sh
m, n = re.subn(r"clear_n = '1;", "clear_n = 21'h0FFEFF;", m); assert n == 1
open(O + '/glue_mem.svh', 'w').write(m)
open(O + '/glue_nv.svh', 'w').write(cut('///////////////////////////////////////////// NVRAM for MiniMem', '///////////////////////////////////////////////// TiPi'))
open(O + '/glue_wait.svh', 'w').write('wire lwait = %s;\n' % re.search(r'\.ioctl_wait\((.*)\), //', t).group(1))
EOP
one() { # NAME DUT PARAMETERS [GLUE DIRECTORY]
	a=; for x in $3; do a="$a -P ti994a_sdram_tb.$x"; done
	run "iverilog -g2012 -DMISTER_DE25 -I ${4:-$out} -s ti994a_sdram_tb -o $out/$1.vvp $a tb/de25/ti994a_sdram_tb.sv tb/de25/ti994a_sdram_model.sv $2 && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1
	grep -q '^PASS' "$out/$1.log"
}
JOBS=${JOBS:-4}; P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0; n=0; f=0; m=0; all=
# FUNCTION NAME ARGS...: the function in the background, its lines in NAME.txt; collect prints them in order
start() { fn=$1; nm=$2; shift; "$fn" "$@" > "$out/$nm.txt" 2>&1 & all="$all $nm"; k=$((${k:-0} + 1)); [ $((k % JOBS)) != 0 ] || wait; }
collect() { wait; for x in $all; do cat "$out/$x.txt"; [ -s "$out/$x.txt" ] || { echo "FAIL $x: no output"; fail=1; }; ! grep -q '^FAIL' "$out/$x.txt" || fail=1; done; all=; }
phase() { if one "$1" $DUT "$3"; then echo "$2 pass"; else grep -qE '^FAIL|CHIP|READ' "$out/$1.log" && echo "$2 -" || echo "FAIL $2: did not run"; fi; }
if [ "${1:-}" = sweep ]; then
	for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		for ph in 8000 10000 11640 13000 14000 15000 15500 16000 17000 18000 19000 19400 20000 21000 22000 23000; do
			start phase "sw_$(echo "$d" | tr -dc 0-9)_$ph" "$d phase $ph:" "P=$ph N=300 NDL=300 $d"
		done
	done
	collect; [ $fail = 0 ] && echo "PASSED: ti994a_sdram sweep, every phase ran" || { echo "FAILED: ti994a_sdram sweep"; exit 1; }
	exit 0
fi
if [ "${1:-}" = link ]; then
	for b in 40 30 25 20 18 16 14 12 10 8; do start phase "l$b" "$b clocks between two bytes:" "P=$P N=100 NDL=300 STB=$b"; done
	collect; [ $fail = 0 ] && echo "PASSED: ti994a_sdram link, every distance ran" || { echo "FAILED: ti994a_sdram link"; exit 1; }
	exit 0
fi
good() { one "$1" $DUT "$2" || echo "FAIL $1: $2"; grep -v "finish\|warning: Static\|warning: Port\|: Pruning" "$out/$1.log" | tail -8; }
if [ "${1:-runs}" = runs ]; then
	for g in 4 5 6 7; do for d in "DC=2300 DI=1200" "DC=4500 DI=2000"; do
		n=$((n + 1)); start good r$n "P=$P GAP=$g SEED=$n $d"
	done; done
fi
# a control or a fault counts only if the bench itself reports what went wrong
seen() { # KIND NAME LOG
	w=$(grep -m1 'CHIP\|READ\|NVRAM\|wrote\|^FAIL' "$3" || true)
	[ -n "$w" ] && echo "ok   $1 $2: $w" || { echo "FAIL $1 $2: did not run"; tail -3 "$3"; }
}
# Ti994a.sv's own edits are needed: each with upstream's behaviour back must fail
glue() { # NAME FILE SED-EXPRESSION
	mkdir -p "$out/g_$1"; cp "$out"/glue_*.svh "$out/g_$1/"; sed "$3" "$out/$2" > "$out/g_$1/$2"
	if cmp -s "$out/$2" "$out/g_$1/$2"; then echo "FAIL control $1: the edit matched nothing"
	elif one "$1" $DUT "P=$P N=300 NDL=2000" "$out/g_$1"; then echo "FAIL control $1: not caught"
	else seen control "$1" "$out/$1.log"; fi
}
base() { one "$1" $DUT "$2" && echo "ok   $1: the unchanged design passes at $2" || { echo "FAIL $1: the unchanged design fails at $2"; tail -3 "$out/$1.log"; }; }
if [ "${1:-controls}" = controls ]; then
	m=6; start base base_c "P=$P N=300 NDL=2000"
	start glue no_ioctl_wait glue_wait.svh "s/= .*;/= 1'b0;/"
	start glue save_blocks_of_512 glue_mem.svh "s/{1'b0, nv_lba\[3:0\], nv_buff_addr\[7:0\]}/nv_buff_addr+(nv_lba*512)/"
	start glue nvram_address_not_held glue_nv.svh 's/if(sd_buff_wr \& sd_ack\[3\]) nvram_addr <=/nvram_addr <=/'
	start glue floppy_ack_switched_off glue_nv.svh "1s/^/reg path = 0; /;s/fd_ack <= sd_ack\[2:0\];/if(frq) path <= 0; else if(nv_rd | nv_wr) path <= 1; if(!path) fd_ack <= sd_ack[2:0];/"
	start glue nvram_ack_switched_off glue_nv.svh "1s/^/reg path = 0; /;s/nv_ack <= sd_ack\[3\];/if(frq) path <= 0; else if(nv_rd | nv_wr) path <= 1; if(path) nv_ack <= sd_ack[3];/"
	start glue cpu_not_stopped_first glue_nv.svh 's/if(pause \&\& cpu_paused \&\& sdram_ready \&\& ~clearing) begin/if(pause) begin/'
fi
fault() { # NAME SED-EXPRESSION
	sed "$2" $DUT > "$out/$1.sv"
	if cmp -s $DUT "$out/$1.sv"; then echo "FAIL fault $1: the edit matched nothing"
	elif one "$1" "$out/$1.sv" "P=$P N=1500 NDL=1500"; then echo "FAIL fault $1: not caught"
	else seen fault "$1" "$out/$1.log"; fi
}
if [ "${1:-faults}" = faults ]; then
	start base base_f "P=$P N=1500 NDL=1500"
	# (an address taken one clock early is harmless and passes: it has been on the port for a clock; two clocks is a fault)
	while IFS='|' read -r name expr; do f=$((f + 1)); start fault "$name" "$expr"; done <<'F'
column_state_skipped|s/state       <= STATE_OPEN_2;/state       <= save_we ? STATE_WRITE : STATE_READ;/
capture_early|s/data_ready_delay\[CAS_LATENCY\] <= 1/data_ready_delay[CAS_LATENCY-1] <= 1/
refresh_of_the_de10|s/cycles_per_refresh  = 14'd328/cycles_per_refresh  = 14'd780/
double_refresh|s/refresh_from_idle   = cycles_per_refresh + 14'd16/refresh_from_idle   = cycles_per_refresh << 1/
no_init_wait|s/sdram_startup_cycles= 14'd12100/sdram_startup_cycles= 14'd100/
no_precharge_all|s/command     <= CMD_PRECHARGE;/command     <= CMD_NOP;/
init_refresh_too_close|s/startup_refresh_max-14'd71, /startup_refresh_max-14'd71, startup_refresh_max-14'd70, /
write_enable_late|s/dq_oe <= (state == STATE_WRITE)/dq_oe <= (state == STATE_IDLE_5)/
no_auto_precharge|s/2'b10, save_addr/2'b00, save_addr/
address_two_clocks_early|s/save_addr<= addr;/save_addr<= addr_d;/;s/^reg        fresh = 1'b0;/reg [24:0] addr_c, addr_d; always @(posedge clk) begin addr_c <= addr; addr_d <= addr_c; end\nreg        fresh = 1'b0;/
old_word|s/wire\[15:0\] word = fresh ? dq_i : data/wire[15:0] word = fresh ? 16'hdead : 16'hbeef/
F
fi
collect
[ $((n + m + f)) != 0 ] || { echo "usage: ti994a_sdram.sh [runs|controls|faults|sweep|link]"; exit 2; }
[ $fail = 0 ] && echo "PASSED: ti994a_sdram ${1:-}, $n runs, $m edits of Ti994a.sv needed, $f planted faults caught" || { echo "FAILED: ti994a_sdram ${1:-}"; exit 1; }

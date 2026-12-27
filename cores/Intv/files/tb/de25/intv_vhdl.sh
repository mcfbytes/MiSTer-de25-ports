#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's VHDL as the DE25-Nano compiles it (de25/files_de25.qip's list, in its order), with GHDL:
#   1  every file analysed, as VHDL-93, and intv_core elaborated
#   2  synthesised to OUT/intv_core.v for tb/de25/intv_top.sh; GHDL refuses a latch by itself
#   3  in lockstep with upstream's text (tb/de25/intv_vhdl_tb.py): jlp and ivoice alone, then intv_core with raw,
#      Intellicart and CFG cartridges and a program of random accesses. Every output on every clock; for the SDRAM pins a sum over every access.
#   4  clear: the words not 0 in the console's RAM after its clear, with a host whose first byte comes at once
# usage: tb/de25/intv_vhdl.sh [OUT [netlist | jlp | ivoice | raw | icart | cfg | clear [faults]]]   ("netlist": steps 1 and 2 only; else that bench alone)   Status: de25/NOTES.md, "Checks"
# env: DE25_TB_OUT (default tb/out/de25), GHDL_IMAGE (default irq-ghdl:local, when the host has no ghdl), INTV_BASE,
#      INTV_UP (a directory with upstream's rtl/, where there is no git history)
set -eu
cd "$(dirname "$0")/../.."
BASE=${INTV_BASE:-808bbcb}
O=${1:-${DE25_TB_OUT:-tb/out/de25}/intv_vhdl}; mkdir -p "$O"; O=$(cd "$O" && pwd)
W=$(mktemp -d "${O:?}/ghdl.XXXXXX"); trap 'rm -rf "${W:?}"' EXIT; trap 'exit 1' INT TERM
mkdir "$W/up" "$W/a5" "$W/ws" "$W/src"
up_text() { if [ -n "${INTV_UP:-}" ]; then cat "$INTV_UP/$1"; else git show "$BASE:$1"; fi; }
g() {
	if command -v ghdl >/dev/null 2>&1; then (cd "$W" && ghdl "$@")
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$O:$O" -w "$W" "${GHDL_IMAGE:-irq-ghdl:local}" ghdl "$@"; fi
}
F="--std=93c -fsynopsys --mb-comments -Wno-hide -Wno-binding"
R="--ieee-asserts=disable"
files=$(sed -n 's/.*VHDL_FILE \[file join \$::quartus(qip_path) \([^ ]*\) *\].*/de25\/\1/p' de25/files_de25.qip)
[ "$(echo "$files" | wc -w)" = 12 ] || { echo "FAIL: 12 VHDL files expected in de25/files_de25.qip"; exit 1; }
abs=; for f in $files; do abs="$abs $PWD/$f"; done

# 1 and 2: the build's own text. dpram's SystemVerilog RAM and the controller stay instances in the netlist.
# shellcheck disable=SC2086
g -a $F --work=work --workdir="$W/ws" $abs
# shellcheck disable=SC2086
g --synth $F --work=work --workdir="$W/ws" --out=verilog intv_core > "$O/intv_core.v" 2> "$O/synth.err" ||
	{ grep error "$O/synth.err" | head; echo "FAILED: intv_vhdl, synthesis"; exit 1; }
grep -q 'module intv_core' "$O/intv_core.v" || { echo "FAILED: intv_vhdl, no netlist"; exit 1; }
grep -i 'warning' "$O/synth.err" | sort -u | head -20 || :
[ "${2:-}" != netlist ] || { echo "PASSED: intv_vhdl, $(echo $files | wc -w) files analysed and synthesised"; exit 0; }

# 3: upstream's text in library up, the build's in a5. Upstream's icart_map has a driver in each of two processes, which
# a simulator resolves to X and Quartus builds as one RAM with two write ports: a shared variable here. The clear of
# 2 MB ends early in upstream's simulation text (its pragma), and the build's text gets the same end.
for f in base/base_pack intv/cp1610_pack intv/intv_pack intv/parser_pack intv/cp1610 intv/snd intv/stic intv/ivoice intv/jlp intv/cart intv/intv; do
	up_text "rtl/$f.vhd" > "$W/src/up_$(basename "$f").vhd"
done
cp "$W/src/up_intv.vhd" "$W/src/orig_intv.vhd"
sed -i -e 's/^  SIGNAL icart_map : /  SHARED VARIABLE icart_map : /' -e 's/icart_map(\(c*idx\)) <= /icart_map(\1) := /' "$W/src/up_cart.vhd"
[ "$(grep -c 'VARIABLE icart_map\|icart_map(c*idx) := ' "$W/src/up_cart.vhd")" = 3 ] || { echo "FAIL: upstream's cart.vhd is not what the edits expect"; exit 1; }
sed "s/IF down_adrs=(AD_CART & x\"FFFFF\" & '1')/& - (AD_CART \& x\"FF1FF\" \& '1')/" de25/rtl/cart_a5.vhd > "$W/src/cart_a5.vhd"
[ "$(grep -c 'FF1FF' "$W/src/cart_a5.vhd")" = 2 ] || { echo "FAIL: cart_a5.vhd is not what the edit expects"; exit 1; }
# how much the bench reached, printed at each download and at the end
cat > "$W/cov" <<'M'
  cover:PROCESS (clksys) IS
    VARIABLE bank, page, rmap, iread, rread, mread : natural := 0;
  BEGIN
    IF rising_edge(clksys) THEN
      IF icart_pwr='1' THEN bank := bank+1; END IF;
      IF rmap_wr='1' THEN rmap := rmap+1; END IF;
      IF sdram_rd_l='1' THEN
        IF icart='1' THEN iread := iread+1; ELSIF cfgmode='0' THEN rread := rread+1;
        ELSIF remapped='1' THEN mread := mread+1; ELSE page := page+1; END IF;
      END IF;
      IF ioctl_download='1' AND ioctl_download2='0' THEN
        REPORT "coverage: SDRAM reads raw " & integer'image(rread) & ", Intellicart " & integer'image(iread) &
          ", CFG parser " & integer'image(page) & ", remapped " & integer'image(mread) &
          "; clocks with a bank write " & integer'image(bank) & ", an attribute write " & integer'image(rmap);
      END IF;
    END IF;
  END PROCESS;
M
sed -i "/^  ioctl_wait<=ioctl_wait_l;/r $W/cov" "$W/src/cart_a5.vhd"
[ "$(grep -c 'cover:PROCESS' "$W/src/cart_a5.vhd")" = 1 ] || { echo "FAIL: cart_a5.vhd is not what the edit expects"; exit 1; }
# the same port range in upstream's text as in the build's: a simulator refuses natural against intv.vhd's uint9
sed -i 's/^    divi     : in  natural; /    divi     : in  uint9; /' "$W/src/up_ivoice.vhd"
grep -q 'divi     : in  uint9;' "$W/src/up_ivoice.vhd" || { echo "FAIL: upstream's ivoice.vhd is not what the edit expects"; exit 1; }
# clkdiv is 6 bits in hardware: past 63, when the parser starts in mid count, it wraps; a simulator stops there. Both texts
sed 's/clkdiv<=clkdiv+1;/clkdiv<=(clkdiv+1) MOD 64;/' "$W/src/up_intv.vhd" > "$W/src/intv.vhd"
[ "$(grep -c 'clkdiv+1) MOD 64' "$W/src/intv.vhd")" = 1 ] || { echo "FAIL: intv.vhd is not what the edit expects"; exit 1; }
cp "$W/src/intv.vhd" "$W/src/up_intv.vhd"
cmp -s rtl/intv/intv.vhd "$W/src/orig_intv.vhd" || { echo "FAIL: rtl/intv/intv.vhd is not upstream's"; exit 1; }
# clear alone: a copy of stic.vhd in each text that counts the console's RAM when `clear` moves
if [ "${2:-}" = clear ]; then
	cat > "$W/mon" <<'M'
  mon:PROCESS (clk) IS
    VARIABLE c : std_logic := '0';
    VARIABLE n : natural;
  BEGIN
    IF rising_edge(clk) THEN
      IF clear/=c THEN
        n := 0;
        FOR i IN 0 TO 351 LOOP IF sysram(i)/=0 THEN n := n+1; END IF; END LOOP;
        FOR i IN scram'range LOOP IF scram(i)/=0 THEN n := n+1; END IF; END LOOP;
        FOR i IN ecsram'range LOOP IF ecsram(i)/=0 THEN n := n+1; END IF; END LOOP;
        REPORT "RAM WHO clear " & std_logic'image(clear) & " words " & integer'image(n);
      END IF;
      c := clear;
    END IF;
  END PROCESS;
M
	for x in up n; do
		sed "s/WHO/$x/" "$W/mon" > "$W/mon_$x"
		sed "/^  dwi<=dw WHEN clear/r $W/mon_$x" "$W/src/up_stic.vhd" > "$W/src/stic_$x.vhd"
		[ "$(grep -c "RAM $x clear" "$W/src/stic_$x.vhd")" = 1 ] || { echo "FAIL: stic.vhd is not what the edit expects"; exit 1; }
	done
	cmp -s rtl/intv/stic.vhd "$W/src/up_stic.vhd" || { echo "FAIL: rtl/intv/stic.vhd is not upstream's"; exit 1; }
	mv "$W/src/stic_up.vhd" "$W/src/up_stic.vhd"
	abs=$(echo "$abs" | sed "s#$PWD/de25/../rtl/intv/stic.vhd#$W/src/stic_n.vhd#")
fi
# jlp's RAMs start at 0, as block RAM does and as the build's text has them here
sed -i -e 's/^  SHARED VARIABLE jlpram : arr_uv16(0 TO 8191)/& := (OTHERS => x"0000")/' \
	-e 's/^  SHARED VARIABLE secbuf_lo, secbuf_hi : arr_uv8(0 TO 255)/& := (OTHERS => x"00")/' "$W/src/up_jlp.vhd"
[ "$(grep -c ':= (OTHERS => x"00*");' "$W/src/up_jlp.vhd")" = 2 ] || { echo "FAIL: upstream's jlp.vhd is not what the edits expect"; exit 1; }
up=; for f in base_pack cp1610_pack intv_pack parser_pack cp1610 snd stic ivoice jlp cart intv; do up="$up $W/src/up_$f.vhd"; done
a5=$(echo "$abs" | sed "s#$PWD/de25/rtl/cart_a5.vhd#$W/src/cart_a5.vhd#; s#$PWD/de25/../rtl/intv/intv.vhd#$W/src/intv.vhd#")
case "$a5" in *"$W/src/cart_a5.vhd"*"$W/src/intv.vhd"*) ;; *) echo "FAIL: the build's file list is not what the edits expect"; exit 1;; esac
# shellcheck disable=SC2086
g -a $F --work=up --workdir="$W/up" "$PWD/tb/de25/intv_vhdl_models.vhd" $up
# shellcheck disable=SC2086
g -a $F --work=a5 --workdir="$W/a5" "$PWD/tb/de25/intv_vhdl_models.vhd" $a5
if [ "${2:-}" = clear ]; then
	python3 -I tb/de25/intv_vhdl_tb.py intv_core rtl/intv/intv.vhd "$W/src/clear_tb.vhd" clear
	# shellcheck disable=SC2086
	g -a $F --workdir="$W/ws" -P"$W/up" -P"$W/a5" "$W/src/clear_tb.vhd"
	# shellcheck disable=SC2086
	g --elab-run $F --workdir="$W/ws" -P"$W/up" -P"$W/a5" intv_core_tb $R > "$O/clear.log" 2>&1 || :
	grep -o 'RAM .* words .*\|PASS clear' "$O/clear.log" || tail -3 "$O/clear.log"
	# downloads: boot (no clear), cartridge, short cartridge, short Intellicart. One word takes the halted CPU's data
	python3 -I - "$O/clear.log" <<'PYEOF' || { echo "FAILED: intv_vhdl, clear"; exit 1; }
import re, sys
t = open(sys.argv[1]).read()
r = {x: [(c, int(n)) for c, n in re.findall(r"RAM %s clear '(.)' words (\d+)" % x, t)] for x in ('up', 'n')}
bad = [] if 'PASS clear' in t else ['the bench did not end']
for x in r:
    r[x] = r[x][-6:]    # before them: the start, and one clock at each boot file
    if [c for c, n in r[x]] != ['1', '0'] * 3: bad.append('%s: clear moved as %s' % (x, r[x]))
if not bad:
    full, left = {x: [n for c, n in r[x] if c == '1'] for x in r}, {x: [n for c, n in r[x] if c == '0'] for x in r}
    if full['n'][1] < 20: bad.append('the RAM held only %d words before the short clear' % full['n'][1])
    if max(left['n']) > 1: bad.append("the build's text leaves %s" % left['n'])
    if left['up'][1] <= 1: bad.append("upstream's text left nothing: the short case did not happen")
for b in bad: print('FAIL ' + b)
sys.exit(1 if bad else 0)
PYEOF
	echo "PASSED: intv_vhdl, clear"; exit 0
fi
fail=0
tb() { # BENCH: the entity it runs, and its text in $W/src
	case $1 in
		raw|icart|cfg) e=intv_core; python3 -I tb/de25/intv_vhdl_tb.py $e rtl/intv/intv.vhd "$W/src/${e}_tb.vhd" "$1";;
		*) e=$1; python3 -I tb/de25/intv_vhdl_tb.py "$e" "rtl/intv/$e.vhd" "$W/src/${e}_tb.vhd";;
	esac
}
for x in jlp ivoice raw icart cfg; do
	case ${2:-$x} in $x) ;; *) continue;; esac
	tb $x
	# shellcheck disable=SC2086
	g -a $F --workdir="$W/ws" -P"$W/up" -P"$W/a5" "$W/src/${e}_tb.vhd"
	# shellcheck disable=SC2086
	g --elab-run $F --workdir="$W/ws" -P"$W/up" -P"$W/a5" "${e}_tb" $R > "$O/$x.log" 2>&1 || :
	grep -m8 'differs\|PASS\|FAIL\|failure' "$O/$x.log" || :
	grep -q "PASS $e" "$O/$x.log" || { fail=1; tail -3 "$O/$x.log"; }
	[ $e = intv_core ] || continue
	# raw, Intellicart, parser and remapped reads, bank writes, attribute writes: what each bench is for must have happened
	c=$(grep 'coverage: ' "$O/$x.log" | tail -1 | sed 's/.*note): //'); echo "$x $c"
	set -- "${1:-}" "${2:-}" "${3:-}" $(echo "$c" | grep -o '[0-9][0-9]*')
	case $x in raw) n="${4:-0}";; icart) n="${4:-0} ${5:-0} ${8:-0}";; cfg) n="${6:-0} ${7:-0} ${9:-0}";; esac
	for k in $n; do [ "$k" -ge 200 ] || { echo "FAIL $x: too little coverage"; fail=1; }; done
done
# planted faults: each goes into the build's text alone, and the bench must report differences
n=0
if [ "${3:-}" = faults ] && [ $fail = 0 ]; then
	while IFS='|' read -r x file expr; do
		case $2 in $x) ;; *) continue;; esac
		n=$((n + 1)); src=de25/rtl/$file.vhd; [ "$file" != cart_a5 ] || src=$W/src/cart_a5.vhd
		sed "$expr" "$src" > "$W/src/bad.vhd"
		if cmp -s "$src" "$W/src/bad.vhd"; then echo "FAIL fault $file $expr: the edit matched nothing"; fail=1; continue; fi
		rm -rf "${W:?}/f"; mkdir "$W/f" "$W/f/a5" "$W/f/ws"
		case $src in "$W"*) from=$src;; *) from=$PWD/$src;; esac
		# shellcheck disable=SC2086
		g -a $F --work=a5 --workdir="$W/f/a5" "$PWD/tb/de25/intv_vhdl_models.vhd" $(echo "$a5" | sed "s#$from#$W/src/bad.vhd#")
		# shellcheck disable=SC2086
		g -a $F --workdir="$W/f/ws" -P"$W/up" -P"$W/f/a5" "$W/src/${e}_tb.vhd"
		# shellcheck disable=SC2086
		g --elab-run $F --workdir="$W/f/ws" -P"$W/up" -P"$W/f/a5" "${e}_tb" $R > "$O/fault.log" 2>&1 || :
		if r=$(grep -m1 "FAIL $e: [^0]" "$O/fault.log"); then echo "ok   fault $file $expr: ${r##*FAIL }"
		else echo "FAIL fault $file $expr: not caught"; tail -2 "$O/fault.log"; fail=1; fi
	done <<'F'
jlp|jlp_a5|s/lba_held <= '1';/lba_held <= '0';/
jlp|jlp_a5|s/sd_buff_wr AND sd_buff_addr(0)/sd_buff_wr AND NOT sd_buff_addr(0)/
jlp|jlp_a5|s/wren_a        => fwr,/wren_a        => '0',/
ivoice|ivoice_a5|s/shift_left(resize(a(4 DOWNTO 0),12),exp)/resize(a(4 DOWNTO 0),12)/
ivoice|ivoice_a5|s/shift_right(fifod,fifoptr)/shift_right(fifod,0)/
ivoice|ivoice_a5|s/shift_left(resize(code_v,16),micro.shi)/resize(code_v,16)/
raw|cart_a5|s/rden<=iacc(0)/rden<=iacc(1)/
icart|cart_a5|s/icart_map_we <= icart_map_dwr OR icart_pwr/icart_map_we <= '0'/
cfg|cart_a5|s/rmap_we <= rmap_dwr OR rmap_wr/rmap_we <= rmap_dwr/
F
fi
[ $fail = 0 ] && echo "PASSED: intv_vhdl${2:+, $2 alone, $n planted faults caught}" || { echo "FAILED: intv_vhdl"; exit 1; }

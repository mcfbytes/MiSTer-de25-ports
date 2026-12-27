#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Upstream's whole-machine boots with MISTER_DE25 defined, through a wrapper around verilator.
#   msx_boot.sh machine PACK.msx [IMAGE.dsk|none [TEXT]]    run_machine_boot.sh; TEXT has to appear on the screen
#   msx_boot.sh ocm 1chipMSX.msx OCM-BIOS.rom               run_ocm_boot.sh, with sys/sd_card.sv's text for this board
# Both model the SDRAM behind its channels: sdram.sv is msx_sdram.sh's and msx_upstream.sh's. env: DE25_TB_OUT, SIMARGS, SDADD
set -eu
usage() { sed -n '4,5s/^# *//p' "$0" >&2; exit 2; }
[ $# -ge 2 ] || usage
kind=$1; shift
pack=$(realpath "$1"); shift
case $kind in
	machine) dsk=${1:-none}; [ "$dsk" = none ] || dsk=$(realpath "$dsk"); text=${2:-}; set -- "$pack" "$dsk" "$text";;
	ocm) [ $# = 1 ] || usage; set -- "$pack" "$(realpath "$1")";;
	*) usage;;
esac
cd "$(dirname "$0")/../.."
R=$(pwd)
V=$(command -v verilator) || { echo "msx_boot.sh: needs verilator" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/msx_boot_$kind; rm -rf "$O"; mkdir -p "$O/bin" "$O/tmp"; O=$(cd "$O" && pwd)
TMPDIR=$O/tmp; export TMPDIR
cat > "$O/bin/verilator" <<EOW
#!/bin/bash
a=("+define+MISTER_DE25"); p=()   # rtl/package.sv first: with MISTER_DE25 msx_config.sv holds a package too
for x; do
	case \$x in
	*/rtl/package.sv) p=("\$x");;
	*/sys/sd_card.sv) a+=("$R/sys/sd_card.sv"); echo seen > "$O/sd_card";;
	# verilator 5 sets "int a = ..." in a clocked block only once: the bench's DDR3 model then gives one byte for the whole pack
	machine_boot_tb.sv|ocm_boot_tb.sv) sed -E 's/^( {8,})(int unsigned|int|string|bit|logic +\[7:0\]) +([a-z]+ +=)/\1automatic \2 \3/' "\$x" > "$O/tmp/\$x"; a+=("$O/tmp/\$x");;
	*) a+=("\$x");;
	esac
done
echo run > "$O/ran"
exec "$V" "\${p[@]}" "\${a[@]}"
EOW
chmod +x "$O/bin/verilator"
rc=0
PATH="$O/bin:$PATH" bash "rtl/tb/run_${kind}_boot.sh" "$@" > "$O/log" 2>&1 || rc=$?
tail -40 "$O/log"
[ -f "$O/ran" ] || { echo "FAILED: msx_boot $kind, the wrapper was not used"; exit 1; }
[ "$kind" = machine ] || [ -f "$O/sd_card" ] || { echo "FAILED: msx_boot ocm, sys/sd_card.sv was not built"; exit 1; }
if [ $rc = 0 ] && grep -q '^PASS' "$O/log" && ! grep -q '^FAIL\|%Error' "$O/log"; then echo "PASSED: msx_boot $kind"
else echo "FAILED: msx_boot $kind, exit $rc, see $O/log"; exit 1; fi

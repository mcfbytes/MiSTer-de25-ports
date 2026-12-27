# SPDX-License-Identifier: GPL-3.0-or-later
# Sourced by the Oric's Icarus benches: `iv NAME TOP FILE...` builds and runs one, log in $out/NAME.log, true if it says PASS;
# `base FILE SED` prints upstream's text of FILE through SED. env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local),
# DE25_TB_BASEDIR (a directory with upstream's tree, where there is no git history)
BASE=c4cf449
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/oric.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
old() { if [ -n "${DE25_TB_BASEDIR:-}" ]; then cat "$DE25_TB_BASEDIR/$1"; else git show "$BASE:$1"; fi; }
base() { old "$1" | tr -d '\r' | sed "$2"; }
iv() {
	iv_n=$1 iv_top=$2; shift 2
	c="iverilog -g2012 -DMISTER_DE25 -s $iv_top -o $out/$iv_n.vvp $* && vvp -n $out/$iv_n.vvp"
	if command -v iverilog >/dev/null 2>&1; then sh -c "$c"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$c"
	fi > "$out/$iv_n.log" 2>&1 || :
	grep -q '^PASS' "$out/$iv_n.log" && ! grep -q '^FAIL' "$out/$iv_n.log"
}
# fault NAME LOGNAME TOP FILE...: a planted fault counts only if the bench ran and said FAIL
fault() {
	iv_f=$1; shift
	if iv "$@"; then echo "FAIL fault $iv_f: not caught"; return 1; fi
	grep -q '^FAIL' "$out/$1.log" || { echo "FAIL fault $iv_f: did not run"; tail -3 "$out/$1.log"; return 1; }
	echo "ok   fault $iv_f: $(grep -m1 '^FAIL' "$out/$1.log")"
}

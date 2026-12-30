#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# escapekids_de10_same.py in a scratch folder: the DE10 text is upstream's (git, python3 and iverilog; BASE: default master)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p tb/out
t=$(mktemp -d tb/out/same.XXXXXX)
r=0; python3 -I tb/de25/escapekids_de10_same.py "$t" "${1:-master}" || r=$?
rm -f "$t/same.pp"; rmdir "$t"
exit $r

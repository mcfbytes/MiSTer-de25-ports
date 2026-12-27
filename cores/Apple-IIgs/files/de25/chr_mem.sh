#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes chr.mem, the character ROM rtl/vgc.v reads from the project root, with upstream's vsim/gen_chr.py (its font table
# is inside the script; no Apple ROM is needed). Upstream keeps the file out of the repository. Run it once per clone.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
tmp=$(mktemp -d "$root/tb/chr.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
(cd "$tmp" && python3 -I "$root/vsim/gen_chr.py" >/dev/null)
n=$(tr -s ' \r\n' '\n' < "$tmp/chr_iigs.mem" | grep -c '^[0-9A-Fa-f][0-9A-Fa-f]$' || true)
[ "$n" = 4096 ] || { echo "chr_mem.sh: $n bytes from vsim/gen_chr.py, expected 4096" >&2; exit 1; }
mv "$tmp/chr_iigs.mem" "$root/chr.mem"
echo "chr.mem: 4096 bytes"

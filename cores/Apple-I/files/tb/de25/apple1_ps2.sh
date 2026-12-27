#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The keyboard: sys/hps_io.sv's own ps2_device into rtl/ps2keyboard/ps2keyboard.v, polled as the 6502 polls it. Every
# key of the core's table, plain and shifted, pressed and released, gives its character once and in order; the arrow
# keys (E0 codes) give none. The PS/2 clock is hps_io's divider at PS2DIV 40, and 4000 (the core's) for a few keys.
# The planted fault (ps2_device makes a clock too many) must be caught by the bench's own verdict.
# usage: tb/de25/apple1_ps2.sh   (needs verilator 5)   env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
. tb/de25/apple1_lib.sh
sed -n '/^module ps2_device/,/^endmodule/p' sys/hps_io.sv > "$O/ps2_device.sv"
[ "$(grep -c '^endmodule' "$O/ps2_device.sv")" = 1 ] || bad "ps2_device not found in sys/hps_io.sv"
grep -q 'PS2DIV(4000)' boards/MiSTer/Apple-I.sv || bad "the core's PS2DIV is no longer 4000"
sed 's/if(tx_state < 11) tx_state/if(tx_state < 12) tx_state/' "$O/ps2_device.sv" > "$O/ps2_late.sv"
! cmp -s "$O/ps2_device.sv" "$O/ps2_late.sv" || bad "the planted fault changes nothing"
K="tb/de25/apple1_ps2_tb.sv rtl/ps2keyboard/ps2keyboard.v"
# shellcheck disable=SC2086
{
vtb fast "$O" apple1_ps2_tb "-DDIV=40" $K "$O/ps2_device.sv" || true
vtb real "$O" apple1_ps2_tb "-DDIV=4000 -DFEW" $K "$O/ps2_device.sv" || true
vtb late "$O" apple1_ps2_tb "-DDIV=40" $K "$O/ps2_late.sv" || true
}
[ $fail = 0 ] || finish
for a in fast real; do grep -q '^BENCH OK' "$O/$a.log" || bad "$a: $(grep -m 3 BAD "$O/$a.log")"; done
grep -q '^BENCH BAD' "$O/late.log" || bad "the planted fault is not seen"
grep -h '^BENCH OK' "$O/fast.log" "$O/real.log" || true
finish

// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/setadowntown_emu_tb.sv: what differs between the cores that use it. This core: G is the game's number
`define LINES (G == 8 ? 224 : 240)
`define TURNED (OPT[64:63] != 1)
`define CHECKED 1
`define SAVE (G == 7 ? 4096 : 0)
`define SAVEIX 8'd4
`define SAVEAT(n) `C.dt_nv[n]
`define FREE (`C.pix_cnt == 0 && `C.snd_cnt == 0 && `C.sub_div == 0 && clocks % 221184 == 0 && emu.clk_video)
`define IRQA 2
`define IRQB (G == 7 ? 4 : 2)
// a counter of 1/240 s, too long to wait for. The FM chips have dividers and slots without a reset, whose place at the start is chance on both
// boards: the reset ends at a multiple of all their periods, counted from the first clock
`define SETFREE `C.dt_t240 = 0;

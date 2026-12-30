// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/seta_emu_tb.sv: what differs between the cores that use it. This core: G is the game's number
`define LINES 240
`define TURNED (G != 28)
// Pairs Love's sprites fill half of their region: the other half goes where the samples are written later
`define CHECKED (G != 7 || i < 'h200000 || i >= 'h300000)
`define SAVE (G == 28 ? 256 : 0)
`define SAVEIX 8'd4
`define SAVEAT(n) `C.wram2[128 + (n)]
`define FREE (`C.pix_cnt == 0 && `C.snd_cnt == 0 && emu.clk_video)
`define IRQA 1
`define IRQB 2
`define DSW 16'hB1B8

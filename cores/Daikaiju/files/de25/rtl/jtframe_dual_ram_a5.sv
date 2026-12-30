// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/cpu_vendor/jtframe_dual_ram.v for Agilex 5, listed in its place. This core gives both ports one clock, which is the
// only form this device has; a port that writes reads its new byte (upstream: the old one, which nothing here looks at).
module jtframe_dual_ram #(parameter DW=8, AW=10,
    SIMFILE="", SIMHEXFILE="", SIMFILE_BYTE=0, SIMFILE_DW=8, SYNFILE="", DUMPFILE="dump.hex"
)(
    // Port 0
    input  wire          clk0,
    input  wire [DW-1:0] data0,
    input  wire [AW-1:0] addr0,
    input  wire          we0,
    output wire [DW-1:0] q0,
    // Port 1
    input  wire          clk1,
    input  wire [DW-1:0] data1,
    input  wire [AW-1:0] addr1,
    input  wire          we1,
    output wire [DW-1:0] q1
);
    a5_tdp #(.ABITS(AW), .BYTES(1), .BSIZE(DW)) ram(
        .clock(clk0),
        .address_a(addr0), .data_a(data0), .wren_a(we0), .byteena_a(1'b1), .q_a(q0),
        .address_b(addr1), .data_b(data1), .wren_b(we1), .byteena_b(1'b1), .q_b(q1));
    wire _unused = &{1'b0, clk1};
endmodule

// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  cdi_types.sv -- the core's shared types, functions and interfaces, DE25-Nano
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================

// Quartus Prime Pro reads each file alone: a struct from an included file is another type in every file. Here each is
// declared once. A copy of rtl/include/*.svh, which under MISTER_DE25 import it; tb/de25/cdi_types_same.py compares them.
package cdi_types;

// videotypes.svh
typedef struct packed {
    bit [5:0] r;
    bit [5:0] g;
    bit [5:0] b;
} rgb666_s;

typedef struct packed {
    bit [7:0] r;
    bit [7:0] g;
    bit [7:0] b;
} rgb888_s;

typedef struct packed {
    bit t;
    bit [4:0] r;
    bit [4:0] g;
    bit [4:0] b;
} rgb555_s;

typedef struct packed {
    bit [7:0] y;
    bit [7:0] u;
    bit [7:0] v;
} yuv_s;

typedef enum bit [1:0] {
    kBitmap = 2'd0,
    kRunLength = 2'd2,
    kMosaic = 2'd3
} file_type_e;

typedef enum bit [1:0] {
    kMosaicFactor2,
    kMosaicFactor4,
    kMosaicFactor8,
    kMosaicFactor16
} mosaic_factor_e;

typedef struct {
    bit cm;
    mosaic_factor_e mf;
    file_type_e ft;

    bit strobe;  // used to force an overwrite
} display_parameters_s;


// For overlays that should match MCD212 pixels
typedef struct {
    // Y Position of active pixels. Used for cursor sprite
    bit [9:0] active_line;
    // Always high resolution pixels, used for Region effects
    bit [9:0] active_pixel;

    bit new_pixel_hires;

    bit hblank;
    bit hblank_pre1;
    bit hblank_pre2;
    bit hblank_pre3;
} mcd212_hires_raster_position;

// audiotypes.svh
typedef enum bit [1:0] {
    kMono,
    kStereo,
    kChanReserved,
    kChanMpeg
} chan_e;

typedef enum bit [1:0] {
    k37Khz,
    k18Khz,
    kRateReserved,
    k44Khz
} rate_e;

typedef enum bit [1:0] {
    k4Bps,
    k8Bps,
    k16Bps,
    kMpegBps
} bps_e;

typedef struct packed {
    bit eof;
    bit rt;
    bit form;
    bit trig;
    bit data;
    bit audio;
    bit video;
    bit eor;
} header_submode_s;

typedef struct packed {
    bit [1:0] reserved;

    bps_e  bps;
    rate_e rate;
    chan_e chan;

} header_coding_s;

// vmpeg_util.svh
typedef struct {
    bit [28:0] y_adr;
    bit [28:0] u_adr;
    bit [28:0] v_adr;
    bit first_intra_frame_of_gop;
    bit first_intra_frame_of_seq;
    bit [10:0] width;
    bit [8:0] height;
    bit [10:0] luma_width;
    bit [9:0] chroma_width;
    bit [7:0] video_status;  // tempref and picture type
    bit [31:0] timecode;
    bit [7:0] frameperiod_rawhdr;
} planar_yuv_s;

typedef struct packed {
    bit [7:0] factor_r2r;
    bit [7:0] factor_l2r;
    bit [7:0] factor_r2l;
    bit [7:0] factor_l2l;
} linear_volume_s;

function [31:0] ones_mask(bit [4:0] n);
    begin
        ones_mask = (32'h1 << n) - 1;  // n ones at LSB
    end
endfunction

function [31:0] reverse_endian_32;
    input [31:0] data_in;
    begin
        reverse_endian_32 = {data_in[7:0], data_in[15:8], data_in[23:16], data_in[31:24]};
    end
endfunction

endpackage

// vmpeg_util.svh
// https://vlsiverify.com/verilog/verilog-codes/binary-to-gray/
module b2g_converter #(
    parameter WIDTH = 4
) (
    input  [WIDTH-1:0] binary,
    output [WIDTH-1:0] gray
);
    genvar i;
    generate
        for (i = 0; i < WIDTH - 1; i++) begin : bits
            assign gray[i] = binary[i] ^ binary[i+1];
        end
    endgenerate

    assign gray[WIDTH-1] = binary[WIDTH-1];
endmodule

// from https://vlsiverify.com/verilog/verilog-codes/gray-to-binary/
module g2b_converter #(
    parameter WIDTH = 4
) (
    input  [WIDTH-1:0] gray,
    output [WIDTH-1:0] binary
);
    genvar i;
    generate
        for (i = 0; i < WIDTH; i++) begin : bits
            assign binary[i] = ^(gray >> i);
        end
    endgenerate
endmodule

// bus.svh
interface bus68k (
    input clk
);
    bit write_strobe;
    bit as;
    bit lds;
    bit uds;
    bit [15:0] data_out;
    bit [23:1] addr;
    bit bus_ack;
    bit [15:0] data_in;

    modport master(output write_strobe, as, lds, uds, data_out, addr, input bus_ack, data_in);
    modport slave(input write_strobe, as, lds, uds, data_out, addr, output bus_ack, data_in);

endinterface


interface pixelstream (
    input clk
);

    bit write;
    bit strobe;
    bit [7:0] pixel;

    modport source(output write, pixel, input strobe);
    modport sink(input write, pixel, output strobe);
endinterface

interface bytestream ();
    bit write;
    bit [7:0] data;

    modport source(output write, data);
    modport sink(input write, data);
endinterface

interface parallel_spi ();
    bit [7:0] miso;
    bit [7:0] mosi;
    bit write;

    modport master(output mosi, write, input miso);
    modport slave(input mosi, write, output miso);
endinterface


interface audiostream ();
    bit write;
    bit strobe;
    bit signed [15:0] sample;

    modport source(output write, sample, input strobe);
    modport sink(input write, sample, output strobe);
endinterface


interface ddr_if;
    bit        acquire;

    bit [28:0] addr;
    bit [63:0] wdata;
    bit [63:0] rdata;
    bit        read;
    bit        write;
    bit [ 7:0] burstcnt;
    bit [ 7:0] byteenable;
    bit        busy;
    bit        rdata_ready;

    modport to_host(
        output addr, wdata, read, write, burstcnt, byteenable, acquire,
        input rdata, busy, rdata_ready
    );

    modport from_host(
        output rdata, busy, rdata_ready,
        input addr, wdata, read, write, burstcnt, byteenable, acquire
    );
endinterface

// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/drmicro_memory.sv for Agilex 5, listed in its place: the same module, the same answers on every clock.
// Each RAM is an sdp_a5 whose output comes straight from the block; the choice between them is made behind it.
module drmicro_memory(
 input logic clk, reset,load_wr,
 input logic [16:0] load_addr,
 input logic [7:0] load_data,
 input logic [15:0] cpu_addr,
 input logic cpu_wr,
 input logic [7:0] cpu_dout,
 output logic [7:0] cpu_din,
 output logic clearing,
 input logic [11:0] video_addr,
 output logic [7:0] video_data,
 input logic [12:0] gfx_addr,
 output logic [15:0] gfx0,
 output logic [23:0] gfx1,
 input logic [13:0] sample_addr,
 output logic [7:0] sample_data,
 input logic [8:0] pen_addr,
 output logic [3:0] indirect,
 input logic [4:0] color_addr,
 output logic [7:0] color_data
);
 import drmicro_pkg::*;
 genvar i;

 // ---- the download: one write enable for each RAM
 wire [31:0] at={15'd0,load_addr};
 logic prog_we,sample_we,color_we,lookup_we;
 logic [4:0] gfx_we;
 always_comb begin
  prog_we=0;gfx_we=0;sample_we=0;color_we=0;lookup_we=0;
  if(at<ROM_GFX1_BASE)prog_we=load_wr;
  else if(at<ROM_ADPCM_BASE)begin
   for(integer p=0;p<5;p=p+1)
    if(at>=ROM_GFX1_BASE+p*8192&&at<ROM_GFX1_BASE+(p+1)*8192)gfx_we[p]=load_wr;
  end
  else if(at<ROM_PROMS_BASE)sample_we=load_wr;
  else if(at<ROM_PROMS_BASE+32)color_we=load_wr;
  else if(at<ROM_SIZE)lookup_we=load_wr;
 end

 // ---- the CPU's ROM, and its RAM with the picture's page: one write port, a copy for each reader
 logic [13:0] clear_addr;
 wire ram_we=!reset&&(clearing||cpu_wr);
 wire [13:0] ram_wa=clearing?clear_addr:cpu_addr[13:0];
 wire [7:0] ram_d=clearing?8'd0:cpu_dout;
 logic [7:0] prog_q,ram_q;
 logic from_rom;
 sdp_a5 #(.AW(16),.WORDS(49152)) program_rom(.clk(clk),.we(prog_we),.wa(load_addr[15:0]),.d(load_data),.ra(cpu_addr),.q(prog_q));
 sdp_a5 #(.AW(14)) ram(.clk(clk),.we(ram_we),.wa(ram_wa),.d(ram_d),.ra(cpu_addr[13:0]),.q(ram_q));
 sdp_a5 #(.AW(14)) ram_v(.clk(clk),.we(ram_we),.wa(ram_wa),.d(ram_d),.ra({2'b10,video_addr}),.q(video_data));
 always_ff @(posedge clk) begin
  if(reset)begin clearing<=1;clear_addr<=0;end
  else if(clearing)begin if(&clear_addr)clearing<=0;else clear_addr<=clear_addr+14'd1;end
  from_rom<=cpu_addr<16'hc000;
 end
 assign cpu_din=from_rom?prog_q:ram_q;

 // ---- graphics: two planes of the first set, three of the second
 wire [39:0] gfx_q;
 generate for(i=0;i<5;i=i+1)begin : gfx
  sdp_a5 #(.AW(13)) rom(.clk(clk),.we(gfx_we[i]),.wa(load_addr[12:0]),.d(load_data),.ra(gfx_addr),.q(gfx_q[8*i +: 8]));
 end endgenerate
 assign gfx0=gfx_q[15:0];
 assign gfx1=gfx_q[39:16];

 // ---- samples and PROMs
 wire [13:0] sample_wa=14'(at-ROM_ADPCM_BASE);
 wire [8:0] lookup_wa=9'(at-ROM_PROMS_BASE-32);
 sdp_a5 #(.AW(14)) samples(.clk(clk),.we(sample_we),.wa(sample_wa),.d(load_data),.ra(sample_addr),.q(sample_data));
 sdp_a5 #(.AW(5)) colors(.clk(clk),.we(color_we),.wa(load_addr[4:0]),.d(load_data),.ra(color_addr),.q(color_data));
 sdp_a5 #(.AW(9),.DW(4)) lookup(.clk(clk),.we(lookup_we),.wa(lookup_wa),.d(load_data[3:0]),.ra(pen_addr),.q(indirect));
endmodule

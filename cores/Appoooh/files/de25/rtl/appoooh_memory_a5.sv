// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/appoooh_memory.sv for Agilex 5, listed in its place: the same module, the same answers on every clock.
// Each RAM is an sdp_a5 whose output comes straight from the block; the choice between them is made behind it.
module appoooh_memory(
 input logic clk,reset,load_wr,robowres_mode,
 input logic [18:0] load_addr,
 input logic [7:0] load_data,
 input logic [15:0] cpu_addr,
 input logic cpu_bank,cpu_wr,cpu_m1_n,
 input logic [7:0] cpu_dout,
 output logic [7:0] cpu_din,
 output logic clearing,
 input logic [11:0] video_addr,
 output logic [7:0] video_data,
 input logic [14:0] gfx_addr,
 output logic [23:0] gfx0,gfx1,
 input logic [15:0] sample_addr,
 output logic [7:0] sample_data,
 input logic [8:0] pen_addr,
 output logic [7:0] indirect,
 input logic [4:0] color_addr,
 output logic [7:0] color_data
);
 import appoooh_pkg::*;
 genvar i;

 // ---- the download: one write enable and one address for each RAM
 wire [31:0] at={13'd0,load_addr};
 logic [8:0] prog_we;
 logic [5:0] gfx_we;
 logic sample_we,palette_we,lookup_we;
 logic [14:0] gfx_wa;
 logic [15:0] sample_wa;
 logic [8:0] lookup_wa;
 always_comb begin
  prog_we=0;gfx_we=0;sample_we=0;palette_we=0;lookup_we=0;
  gfx_wa=0;sample_wa=0;lookup_wa=0;
  if(robowres_mode)begin
   if(at<ROBOWRES_MAINCPU_SIZE)begin
    // the pages at 0e000 to 11fff and from 16000 are not kept, as upstream
    if(at<32'h0e000)prog_we[{1'b0,at[15:13]}]=1;
    else if(at>=32'h12000&&at<32'h14000)prog_we[7]=1;
    else if(at>=32'h14000&&at<32'h16000)prog_we[8]=1;
   end
   else if(at<ROBOWRES_ADPCM_BASE)begin
    for(integer p=0;p<6;p=p+1)
     if(at>=ROBOWRES_GFX1_BASE+p*32'h08000&&at<ROBOWRES_GFX1_BASE+(p+1)*32'h08000)gfx_we[p]=1;
    gfx_wa=at[14:0];
   end
   else if(at<ROBOWRES_PROMS_BASE)begin sample_we=1;sample_wa=16'(at-ROBOWRES_ADPCM_BASE);end
   else if(at<ROBOWRES_PROMS_BASE+32)palette_we=1;
   else if(at<ROBOWRES_ROM_SIZE)begin lookup_we=1;lookup_wa=9'(at-ROBOWRES_PROMS_BASE-32);end
  end else begin
   if(at<ROM_MAINCPU_SIZE)prog_we[at[16:13]]=1;
   else if(at<ROM_ADPCM_BASE)begin
    for(integer p=0;p<6;p=p+1)
     if(at>=ROM_GFX1_BASE+p*32'h04000&&at<ROM_GFX1_BASE+(p+1)*32'h04000)begin
      gfx_we[p]=1;gfx_wa=15'(at-ROM_GFX1_BASE-p*32'h04000);
     end
   end
   else if(at<ROM_PROMS_BASE)begin sample_we=1;sample_wa=16'(at-ROM_ADPCM_BASE);end
   else if(at<ROM_PROMS_BASE+32)palette_we=1;
   else if(at<ROM_SIZE)begin lookup_we=1;lookup_wa=9'(at-ROM_PROMS_BASE-32);end
  end
 end

 // ---- the CPU's ROMs, nine pages of 8 KiB
 wire [15:0] bank_offset=cpu_addr-16'ha000;
 wire [12:0] prog_ra=cpu_addr[12:0];                   // bank_offset has the same low 13 bits
 logic [7:0] prog_q[0:8];
 logic [3:0] page;
 generate for(i=0;i<9;i=i+1)begin : prog
  sdp_a5 #(.AW(13)) rom(.clk(clk),.we(load_wr&&prog_we[i]),.wa(load_addr[12:0]),.d(load_data),.ra(prog_ra),.q(prog_q[i]));
 end endgenerate

 // ---- work RAM with the picture's page: one write port, a copy for each reader
 logic [12:0] clear_addr;
 wire ram_we=!reset&&(clearing||cpu_wr);
 wire [12:0] ram_wa=clearing?clear_addr:cpu_addr[12:0];
 wire [7:0] ram_d=clearing?8'd0:cpu_dout;
 logic [7:0] cpu_ram_q;
 sdp_a5 #(.AW(13)) work_ram(.clk(clk),.we(ram_we),.wa(ram_wa),.d(ram_d),.ra(cpu_addr[12:0]),.q(cpu_ram_q));
 sdp_a5 #(.AW(13)) work_ram_v(.clk(clk),.we(ram_we),.wa(ram_wa),.d(ram_d),.ra({1'b1,video_addr}),.q(video_data));

 always_ff @(posedge clk) begin
  if(reset)begin clearing<=1;clear_addr<=0;end
  else if(clearing)begin if(&clear_addr)clearing<=0;else clear_addr<=clear_addr+13'd1;end
 end

 logic [15:0] cpu_addr_q;
 logic cpu_m1_q,cpu_rom_q_valid;
 always_ff @(posedge clk) begin
  cpu_addr_q<=cpu_addr;
  cpu_m1_q<=cpu_m1_n;
  cpu_rom_q_valid<=cpu_addr<16'he000;
  page<=(cpu_addr<16'ha000)?{1'b0,cpu_addr[15:13]}:4'd5+{2'b00,cpu_bank,bank_offset[13]};
 end
 logic [7:0] cpu_rom_q;
 always_comb begin
  cpu_rom_q=8'hff;
  for(integer p=0;p<9;p=p+1)if(page==4'(p))cpu_rom_q=prog_q[p];
 end
 wire [7:0] decrypted_cpu_rom;
 segacrp2_315_5179 decrypt(
  .address(cpu_addr_q[14:0]),.encrypted(cpu_rom_q),
  .opcode_fetch(!cpu_m1_q),.decrypted(decrypted_cpu_rom));
 always_comb begin
  if(cpu_rom_q_valid&&robowres_mode&&cpu_addr_q<16'h8000)cpu_din=decrypted_cpu_rom;
  else if(cpu_rom_q_valid)cpu_din=cpu_rom_q;
  else cpu_din=cpu_ram_q;
 end

 // ---- graphics: planes 0 to 2 of the first set, then of the second
 wire [47:0] gfx_q;
 generate for(i=0;i<6;i=i+1)begin : gfx
  sdp_a5 #(.AW(15)) rom(.clk(clk),.we(load_wr&&gfx_we[i]),.wa(gfx_wa),.d(load_data),.ra(gfx_addr),.q(gfx_q[8*i +: 8]));
 end endgenerate
 assign gfx0=gfx_q[23:0];
 assign gfx1=gfx_q[47:24];

 // ---- samples and PROMs
 logic sample_ok,pen_high;
 logic [7:0] sample_q;
 logic [3:0] lookup_q;
 always_ff @(posedge clk) begin
  sample_ok<=sample_addr<(robowres_mode?16'h8000:16'ha000);
  pen_high<=pen_addr[8]&&!robowres_mode;
 end
 sdp_a5 #(.AW(16)) samples(.clk(clk),.we(load_wr&&sample_we),.wa(sample_wa),.d(load_data),.ra(sample_addr),.q(sample_q));
 sdp_a5 #(.AW(5)) palette_prom(.clk(clk),.we(load_wr&&palette_we),.wa(load_addr[4:0]),.d(load_data),.ra(color_addr),.q(color_data));
 sdp_a5 #(.AW(9),.DW(4)) lookup_prom(.clk(clk),.we(load_wr&&lookup_we),.wa(lookup_wa),.d(load_data[3:0]),.ra(pen_addr),.q(lookup_q));
 assign sample_data=sample_ok?sample_q:8'hff;
 assign indirect={3'b000,pen_high,lookup_q};
endmodule

// SPDX-License-Identifier: GPL-3.0-or-later
// gba_top's netlist, rtl/sdram.sv and the two chips on one clock (gba_speed.sh). The chips are modelled by function only;
// their timing rules are gba_sdram.sh's.
module sys (input wire clk, input wire on, input wire lock, input wire turbo, input wire [11:0] ba, input wire [31:0] bd, input wire bw,
	output wire mark, output wire [31:0] mark_d, output wire [31:0] missing,
	input wire lw, input wire [25:0] la, input wire [15:0] ld);

wire [15:0] dq; wire [12:0] A; wire [1:0] BA; wire ml, mh, ncs, nwe, nras, ncas, cke, sclk;
wire        rena, rdone, brnw, bena, bdone; wire [24:0] radr; wire [25:0] badr;
wire [31:0] d1, d2, bdin, bdout;

sdram sdram(.init(~on), .clk(clk), .clk_ph(~clk), .SDRAM_DQ(dq), .SDRAM_A(A), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_BA(BA),
	.SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_CKE(cke), .SDRAM_CLK(sclk),
	.ch1_addr({radr, 1'b0}), .ch1_dout({d2, d1}), .ch1_din(16'd0), .ch1_req(rena), .ch1_rnw(1'b1), .ch1_ready(rdone),
	.ch2_addr({badr[24:0], 1'b0}), .ch2_dout(bdout), .ch2_din(bdin), .ch2_req(bena), .ch2_rnw(brnw), .ch2_ready(bdone),
	.ch3_addr(24'd0), .ch3_dout(), .ch3_din(16'd0), .ch3_req(1'b0), .ch3_rnw(1'b1), .ch3_ready());

// both chips in one array, by the controller's own address; data on the pins for the clock edge it samples on
reg [15:0] mem [0:(1<<26)-1] /*verilator public*/;
reg [12:0] row [0:7];
wire [2:0] cmd = {nras, ncas, nwe}, b = {ncs, BA};
reg [25:0] ra; reg [2:0] left = 0; reg [1:0] n; reg d_v = 0, q_v = 0; reg [15:0] d_q, q;
always @(posedge sclk) begin
	if (cmd == 3'b011) row[b] <= A;
	if (cmd == 3'b100) begin
		if (!ml) mem[{ncs, A[9], BA, row[b], A[8:0]}][ 7:0] <= dq[ 7:0];
		if (!mh) mem[{ncs, A[9], BA, row[b], A[8:0]}][15:8] <= dq[15:8];
	end
	if (cmd == 3'b101) begin ra <= {ncs, A[9], BA, row[b], A[8:0]}; left <= 4; n <= 0; end
	else if (left != 0) begin left <= left - 1'd1; n <= n + 1'd1; end
	q_v <= d_v; q <= d_q;   // CL2, and the controller samples half a clock later
	d_v <= left != 0; d_q <= mem[{ra[25:2], ra[1:0] + n}];
	if (lw) mem[la] <= ld;
end
assign dq = q_v ? q : 16'bz;

/* verilator lint_off PINMISSING */
gba_top gba(.clk100(clk), .GBA_on(on), .GBA_lockspeed(lock), .GBA_cputurbo(turbo), .GBA_flash_1m(1'b0), .CyclePrecalc(16'd100),
	.Underclock(2'd0), .MaxPakAddr(25'h1FFFFFF), .CyclesMissing(missing), .SramFlashEnable(1'b1), .memory_remap(1'b0),
	.matrix_mapper(1'b0), .increaseSSHeaderCount(1'b0), .save_state(1'b0), .load_state(1'b0), .interframe_blend(2'd0),
	.maxpixels(1'b0), .shade_mode(3'd0), .hdmode2x_bg(1'b0), .hdmode2x_obj(1'b0), .specialmodule(1'b0), .solar_in(3'd0),
	.tilt(1'b0), .rewind_on(1'b0), .rewind_active(1'b0), .savestate_number(32'd0), .RTC_timestampNew(1'b0),
	.RTC_timestampIn(32'd0), .RTC_timestampSaved(32'd0), .RTC_savedtimeIn(42'd0), .RTC_saveLoaded(1'b0),
	.cheat_clear(1'b0), .cheats_enabled(1'b0), .cheat_on(1'b0), .cheat_in(128'd0),
	.sdram_read_ena(rena), .sdram_read_done(rdone), .sdram_read_addr(radr), .sdram_read_data(d1), .sdram_second_dword(d2),
	.bus_out_Din(bdin), .bus_out_Dout(bdout), .bus_out_Adr(badr), .bus_out_rnw(brnw), .bus_out_ena(bena), .bus_out_done(bdone),
	.SAVE_out_Dout(64'd0), .SAVE_out_done(1'b0), .bios_wraddr(ba), .bios_wrdata(bd), .bios_wr(bw),
	.KeyA(1'b0), .KeyB(1'b0), .KeySelect(1'b0), .KeyStart(1'b0), .KeyRight(1'b0), .KeyLeft(1'b0), .KeyUp(1'b0), .KeyDown(1'b0),
	.KeyR(1'b0), .KeyL(1'b0), .AnalogTiltX(8'd0), .AnalogTiltY(8'd0), .GBA_BusAddr(28'd0), .GBA_BusRnW(1'b0), .GBA_BusACC(2'd0),
	.GBA_BusWriteData(32'd0), .GBA_Bus_written(1'b0), .largeimg_out_done(1'b0), .largeimg_newframe(1'b0), .largeimg_singlebuf(1'b0));
/* verilator lint_on PINMISSING */

assign mark = bena & ~brnw & (badr == 26'd131072 + 26'hFFFE);
assign mark_d = bdin;
endmodule

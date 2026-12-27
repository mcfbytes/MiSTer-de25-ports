//
// sdram.v
// This version issues refresh when the channel reads the same 16bit word 2 times, and in the slots it is given
//
// sdram controller implementation
// Copyright (c) 2018 Sorgelig
//
// This source file is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published
// by the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This source file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

// rtl/sdram.sv for the DE25-Nano's 1.8 V chips: an access takes the same clocks as on the DE10. What is new is the
// start-up (200 us, 8 refreshes), the refresh slots, the pins' registers, and a second reader for the 2600's ARM: 32-byte
// lines out of copies of the first megabyte in banks 2 and 3, in the clocks the console leaves (de25/NOTES.md, "SDRAM").
module sdram
(
	inout      [15:0] SDRAM_DQ,
	output reg [12:0] SDRAM_A,
	output            SDRAM_DQML,
	output            SDRAM_DQMH,
	output reg  [1:0] SDRAM_BA,
	output            SDRAM_nCS,
	output reg        SDRAM_nWE,
	output reg        SDRAM_nRAS,
	output reg        SDRAM_nCAS,
	output            SDRAM_CLK,
	output            SDRAM_CKE,

	input             init,       // any domain: high until the PLLs have locked
	input             clk,
	input             clk_ph,     // clk at the phase SDRAM_CLK needs (de25/core_mhz, de25/vid_mhz)
	input             ref_slot,   // rises where no request can come for the next 8 clocks
	input             ref_any,    // a download: refresh whenever idle; a write that comes meanwhile is kept
	output reg        idle,       // started up, and no command in flight

	// lines for the ARM (de25/rtl/arm_rom_store.sv); ln_req and ln_addr come from clk_arm, whose edges are timed to clk's
	input             ln_en,      // an ARM mapper is selected: a word read twice is no refresh, unless one is due
	input             ln_stop,    // begin no line
	input             quiet,      // the console waits for the ARM, or is in reset: refresh whenever one is due
	input             ln_req,     // toggles: a line is wanted. One more may be asked for once the first word is here
	input      [19:2] ln_addr,    // its first word
	input       [5:0] ln_ord,     // where the second and the third are from there (a78_line_order)
	output reg        ln_tog,     // toggles with each word
	output reg [31:0] ln_w0,      // the even words and the odd ones: each stands for 3 clocks after its toggle
	output reg [31:0] ln_w1,

	input      [24:0] ch0_addr,
	input             ch0_rd,
	input             ch0_wr,
	input       [7:0] ch0_din,
	output      [7:0] ch0_dout,
	output reg        ch0_busy
);

parameter INIT_WAIT = 14'd11500;   // 200 us
parameter REF_EVERY = 9'd360;      // 6.3 us: 8192 refreshes in 64 ms are one in 7.8 us

assign SDRAM_nCS = 0;
assign SDRAM_CKE = 1;
assign {SDRAM_DQMH,SDRAM_DQML} = SDRAM_A[12:11];

localparam [12:0] MODE = {3'b000, 1'b1, 2'b00, 3'd2, 1'b0, 3'd0};   // single writes, CL2, sequential, burst 1

localparam [2:0] STATE_IDLE  = 3'd0;
localparam [2:0] STATE_START = 3'd1;   // ACTIVE, or a refresh
localparam [2:0] STATE_CONT  = 3'd3;   // READ or WRITE with auto precharge, 2 clocks later (tRCD)
localparam [2:0] STATE_READY = 3'd6;   // read data
localparam [2:0] STATE_LAST  = STATE_READY;

localparam [2:0] MODE_NORMAL = 3'd0, MODE_RESET = 3'd1, MODE_LDM = 3'd2, MODE_PRE = 3'd3, MODE_REF = 3'd4;

localparam [2:0] CMD_NOP          = 3'b111;
localparam [2:0] CMD_ACTIVE       = 3'b011;
localparam [2:0] CMD_READ         = 3'b101;
localparam [2:0] CMD_WRITE        = 3'b100;
localparam [2:0] CMD_PRECHARGE    = 3'b010;
localparam [2:0] CMD_AUTO_REFRESH = 3'b001;
localparam [2:0] CMD_LOAD_MODE    = 3'b000;

reg  [2:0] state = STATE_IDLE;
reg  [2:0] mode = MODE_RESET;
reg [22:0] a = 23'd0;
reg  [1:0] bank = 2'd0;
reg [15:0] data = 16'd0;
reg        we = 1'b0;
reg        ram_req = 1'b0;
reg        old_rd = 1'b0, old_wr = 1'b0, old_slot = 1'b0, wr_kept = 1'b0;
reg [24:1] last_a = '1;
reg  [8:0] ref_age = 9'd0;
wire       ref_due = ref_age >= REF_EVERY;
wire       ref_late = ref_age >= REF_EVERY + 9'd32;

// The ARM's lines. The console's commands keep their clocks; a line's go round them, and its banks are its own.
reg        ln_act = 1'b0;          // a line has READs left
reg [19:2] ln_a = 18'd0;
reg  [5:0] ln_o = 6'o21;
reg        ln_b = 1'b0;            // the copy it is read from: each line comes from the other one than the last
reg  [3:0] ln_k = 4'd0;            // half words asked for
reg        nx_v = 1'b0;            // the next line's row is open
reg [19:2] nx_a = 18'd0;
reg  [5:0] nx_o = 6'o21;
reg        nx_b = 1'b0;
reg  [1:0] ln_rp = 2'd0;           // clocks until the last line's bank may open again
reg        ln_taken = 1'b0, ln_req_s = 1'b0, ln_en_s = 1'b0;
reg  [3:0] ln_sh = 4'd0;           // READs on their way
reg        ln_odd = 1'b0, ln_hi = 1'b0;
reg  [1:0] wr_rp = 2'd0;           // clocks until the copies of a write have closed
reg        do_ref = 1'b0;          // this access is a refresh
reg        copy = 1'b0;            // this write goes to the ARM's copies as well
wire [2:0] ln_step;
a78_line_order order(.n(ln_k[3:1]), .ord(ln_o), .off(ln_step));
wire       ln_pend = ln_req_s != ln_taken;
wire       ln_free = !ln_act && !nx_v && ln_rp == 2'd0 && wr_rp == 2'd0;
wire       ln_wait = ln_stop || mode != MODE_NORMAL || (state != STATE_IDLE && do_ref) ||
	(ref_due && (quiet || ref_any || ref_late));
wire       ch0_cmd = (state == STATE_START && (ram_req || do_ref)) || (state == STATE_CONT && ram_req);
wire       ln_open = ln_pend && !nx_v && !ln_wait && !ch0_cmd && (ln_rp == 2'd0 || !ln_act);
wire       ln_read = ln_act && !ln_open && !ch0_cmd && mode == MODE_NORMAL;
wire       ln_last = ln_read && &ln_k;
wire       ref_ok = ln_free && (!ln_pend || ln_wait);   // all banks closed, and no line opens now

initial begin
	ln_tog = 1'b0;
	ln_w0 = 32'd0;
	ln_w1 = 32'd0;
end

initial begin
	ch0_busy = 1'b0;
	idle = 1'b0;
end

reg  [1:0] init_s = 2'b11;
reg [13:0] wait_cnt = 14'd0;
reg  [4:0] reset = 5'd15;

// access manager
always @(posedge clk) begin
	old_rd <= old_rd & ch0_rd;
	old_wr <= old_wr & ch0_wr;
	old_slot <= ref_slot;
	if(state == STATE_IDLE && wr_rp != 2'd0) wr_rp <= wr_rp - 2'd1;
	idle <= (mode == MODE_NORMAL) && (state == STATE_IDLE) && ln_free && ln_sh == 4'd0 && (!ln_pend || ln_stop);

	if(state == STATE_IDLE && mode == MODE_NORMAL) begin
		ram_req <= 0;
		we <= 0;
		ch0_busy <= 0;
		wr_kept <= 0;
		if((~old_rd & ch0_rd) | (~old_wr & ch0_wr) | wr_kept) begin
			old_rd <= ch0_rd;
			old_wr <= ch0_wr;
			we <= ch0_wr | wr_kept;
			{bank,a} <= ch0_addr;
			data <= {ch0_din,ch0_din};
			ram_req <= ch0_wr || wr_kept || (last_a != ch0_addr[24:1]);
			copy <= (ch0_wr | wr_kept) && ch0_addr[24:20] == 5'd0;
			if(ch0_wr | wr_kept) wr_rp <= 2'd2;
			do_ref <= !(ch0_wr | wr_kept) && last_a == ch0_addr[24:1] && ref_ok && (!ln_en_s || ref_due);
			last_a <= (ch0_wr | wr_kept) ? '1 : ch0_addr[24:1];
			ch0_busy <= 1;
			state <= STATE_START;
		end
		// a refresh that is due goes where it cannot meet a request, or anywhere in a download
		else if(ref_due && ref_ok && ((ref_slot & ~old_slot) | ref_any | quiet)) begin
			ch0_busy <= ref_any;
			do_ref <= 1;
			state <= STATE_START;
		end
	end

	else if(~old_wr & ch0_wr) wr_kept <= 1;   // address and data stand until the next byte

	if(state == STATE_LAST) ch0_busy <= 0;

	if(mode != MODE_NORMAL || state != STATE_IDLE || reset != 0) begin
		state <= state + 1'd1;
		if(state == STATE_LAST) state <= STATE_IDLE;
	end

	if(state == STATE_START && !ram_req && (do_ref || mode != MODE_NORMAL)) ref_age <= 9'd0;
	else if(!ref_late) ref_age <= ref_age + 1'd1;
end

// start-up: wait, PRECHARGE ALL, 8 refreshes, the mode register
always @(posedge clk) begin
	init_s <= {init_s[0], init};
	if(init_s[1]) begin
		wait_cnt <= 14'd0;
		reset <= 5'd15;
		mode <= MODE_RESET;
	end
	else if(wait_cnt < INIT_WAIT) wait_cnt <= wait_cnt + 1'd1;
	else if(state == STATE_LAST) begin
		if(reset != 0) begin
			reset <= reset - 5'd1;
			if(reset == 14)                    mode <= MODE_PRE;
			else if(reset <= 12 && reset >= 5) mode <= MODE_REF;
			else if(reset == 3)                mode <= MODE_LDM;
			else                               mode <= MODE_RESET;
		end
		else mode <= MODE_NORMAL;
	end
end

// the data pins' registers: they have no enable, so the data loads every clock
reg [15:0] dq_out = 16'd0, dq_in = 16'd0;
reg        dq_oe = 1'b0;
assign SDRAM_DQ = dq_oe ? dq_out : 16'bZ;

wire [1:0] dqm = {we & ~a[0], we & a[0]};
wire       normal = mode == MODE_NORMAL;
wire       cont = normal && ram_req && state == (copy ? 3'd4 : STATE_CONT);
// a write with copies: ACTIVE in three clocks running, then WRITE in three clocks running
wire       wr3      = normal && ram_req && copy;
wire       copy_act = wr3 && (state == 3'd2 || state == 3'd3);
wire       copy_wr  = wr3 && (state == 3'd5 || state == 3'd6);
reg [15:0] last_data = 16'd0;
reg        fresh = 1'b0;           // dq_in holds the word of the read that has just ended

always @(posedge clk) begin
	dq_in  <= SDRAM_DQ;
	dq_out <= data;
	dq_oe  <= (cont || copy_wr) && we;

	if(state == STATE_START || cont) SDRAM_BA <= normal ? bank : 2'b00;

	{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_NOP;
	SDRAM_A <= 13'd0;
	if(state == STATE_START) case(mode)
		MODE_NORMAL: begin
			{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= ram_req ? CMD_ACTIVE : do_ref ? CMD_AUTO_REFRESH : CMD_NOP;
			if(ram_req) SDRAM_A <= a[13:1];
		end
		MODE_PRE: begin
			{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_PRECHARGE;
			SDRAM_A <= 13'b0010000000000;
		end
		MODE_REF: {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AUTO_REFRESH;
		MODE_LDM: begin
			{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_LOAD_MODE;
			SDRAM_A <= MODE;
		end
		default: ;
	endcase
	if(cont) begin
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= we ? CMD_WRITE : CMD_READ;
		SDRAM_A <= {dqm, 2'b10, a[22:14]};
	end

	// the ARM's banks, a copy in each: 1 KB of the image to a row
	if(copy_act) begin
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_ACTIVE;
		SDRAM_BA <= {1'b1, state[0]};
		SDRAM_A <= {3'd0, a[19:10]};
	end
	if(copy_wr) begin
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_WRITE;
		SDRAM_BA <= {1'b1, ~state[0]};
		SDRAM_A <= {dqm, 2'b10, a[9:1]};
	end

	ln_req_s <= ln_req;
	ln_en_s <= ln_en;
	if(ln_rp != 2'd0) ln_rp <= ln_rp - 2'd1;
	if(ln_open) begin
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_ACTIVE;
		SDRAM_BA <= {1'b1, ~nx_b};
		SDRAM_A <= {3'd0, ln_addr[19:10]};
		nx_a <= ln_addr;
		nx_o <= ln_ord;
		nx_b <= ~nx_b;
		nx_v <= 1'b1;
		ln_taken <= ln_req_s;
	end
	if(ln_read) begin
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_READ;
		SDRAM_BA <= {1'b1, ln_b};
		SDRAM_A <= {2'b00, &ln_k, 1'b0, ln_a[9:5], ln_a[4:2] + ln_step, ln_k[0]};
		ln_k <= ln_k + 4'd1;
	end
	if(ln_last) begin
		ln_act <= 1'b0;
		ln_rp <= 2'd2;
	end
	// the first READ is 2 clocks after the ACTIVE, or right behind the line before
	if(nx_v && (!ln_act || ln_last)) begin
		ln_act <= 1'b1;
		ln_a <= nx_a;
		ln_o <= nx_o;
		ln_b <= nx_b;
		nx_v <= 1'b0;
	end
	ln_sh <= {ln_sh[2:0], ln_read};
	if(ln_sh[3]) begin
		ln_hi <= ~ln_hi;
		if(!ln_hi && !ln_odd) ln_w0[15:0]  <= dq_in;
		if( ln_hi && !ln_odd) ln_w0[31:16] <= dq_in;
		if(!ln_hi &&  ln_odd) ln_w1[15:0]  <= dq_in;
		if( ln_hi &&  ln_odd) ln_w1[31:16] <= dq_in;
		if(ln_hi) begin
			ln_odd <= ~ln_odd;
			ln_tog <= ~ln_tog;
		end
	end

	fresh <= normal && state == STATE_READY && ch0_busy && ram_req && !we;
	if(fresh) last_data <= dq_in;
end

wire [15:0] word = fresh ? dq_in : last_data;
assign ch0_dout = we ? data[7:0] : a[0] ? word[15:8] : word[7:0];

de25_sdram_clk sdramclk(.clk(clk_ph), .SDRAM_CLK(SDRAM_CLK));

endmodule

// The order a line's words come in, as distances from the first: the two in ord, then the rest from the first outwards,
// mostly forwards. Both ends of the crossing work it out for themselves.
module a78_line_order
(
	input      [2:0] n,
	input      [5:0] ord,        // {third, second}: not 0, and not the same
	output logic [2:0] off
);
	wire [2:0] second = ord[2:0], third = ord[5:3];
	logic [2:0] k, b;
	integer i;
	always_comb begin
		off = n == 3'd1 ? second : n == 3'd2 ? third : 3'd0;
		k = 3'd3;
		for (i = 0; i < 7; i = i + 1) begin
			case (i) 0: b = 3'd1; 1: b = 3'd2; 2: b = 3'd7; 3: b = 3'd3; 4: b = 3'd6; 5: b = 3'd4; default: b = 3'd5; endcase
			if (b != second && b != third) begin
				if (k == n) off = b;
				k = k + 3'd1;
			end
		end
	end
endmodule

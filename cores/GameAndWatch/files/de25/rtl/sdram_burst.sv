// Copyright (c) 2023 Adam Gastineau
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

`default_nettype none

// rtl/vendor/sdram-controller/sdram_burst.sv for the DE25-Nano's 1.8 V chips at 98.32 MHz: the same port and states.
// What differs, and why, is in de25/NOTES.md, "SDRAM"; the state machine's shared lines are upstream's.
module sdram_burst #(
    parameter [2:0] CAS_LATENCY = 3'd2  // 2 or 3
) (
    input wire clk,
    input wire clk_ph,  // clk at SDRAM_CLK's phase (de25/core_up)
    input wire reset,  // high until the PLL has locked, on clk
    output wire init_complete,

    // Port 0
    input  wire [24:0] p0_addr,
    input  wire [15:0] p0_data,
    input  wire [ 1:0] p0_byte_en,
    output wire [15:0] p0_q,

    input wire p0_wr_req,
    input wire p0_rd_req,
    input wire p0_end_burst_req,

    output wire p0_available,
    output reg p0_ready = 1'b0,
    output wire p0_data_available,

    inout  wire [15:0] SDRAM_DQ,
    output reg  [12:0] SDRAM_A = 13'd0,
    output reg  [ 1:0] SDRAM_DQM = 2'b11,
    output reg  [ 1:0] SDRAM_BA = 2'd0,
    output wire        SDRAM_nCS,
    output wire        SDRAM_nWE,
    output wire        SDRAM_nRAS,
    output wire        SDRAM_nCAS,
    output wire        SDRAM_CKE,
    output wire        SDRAM_CLK
);
  ////////////////////////////////////////////////////////////////////////////////////////
  // Counts of clk, 10.171 ns each

  localparam [14:0] INIT_PRECHARGE = 15'd30000;  // 305 us of NOPs (the chip asks for 100)

  localparam [14:0] CYCLES_FOR_PRECHARGE = 15'd2;
  localparam [14:0] CYCLES_FOR_AUTOREFRESH = 15'd8;  // 81.4 ns, tRFC 80
  localparam [14:0] CYCLES_FOR_ACTIVE_ROW = 15'd2;  // ACTIVE to READ, 20.3 ns, tRCD 18
  localparam [14:0] CYCLES_ACTIVE_TO_WRITE = 15'd4;  // DE10: 2, which starts the auto precharge inside tRAS
  localparam [14:0] CYCLES_AFTER_WRITE_FOR_NEXT_COMMAND = 15'd5;  // DE10: 4
  localparam [15:0] CYCLES_PER_REFRESH = 16'd738;  // 7.5 us, tREFI 7.8

  localparam SETTING_COLUMN_BITS = 10;

  // Reserved, single write, operating mode, CAS latency, sequential, full page
  localparam [12:0] CONFIGURED_MODE = {3'b0, 1'b1, 2'b0, CAS_LATENCY, 1'b0, 3'h7};

  // nCS, nRAS, nCAS, nWE
  localparam [3:0] COMMAND_NOP           = 4'b0111;
  localparam [3:0] COMMAND_ACTIVE        = 4'b0011;
  localparam [3:0] COMMAND_READ          = 4'b0101;
  localparam [3:0] COMMAND_WRITE         = 4'b0100;
  localparam [3:0] COMMAND_PRECHARGE     = 4'b0010;
  localparam [3:0] COMMAND_AUTO_REFRESH  = 4'b0001;
  localparam [3:0] COMMAND_LOAD_MODE_REG = 4'b0000;

  ////////////////////////////////////////////////////////////////////////////////////////
  // State machine

  localparam [2:0] INIT        = 3'd0;
  localparam [2:0] IDLE        = 3'd1;
  localparam [2:0] DELAY       = 3'd2;
  localparam [2:0] WRITE       = 3'd3;
  localparam [2:0] READ        = 3'd4;
  localparam [2:0] READ_OUTPUT = 3'd5;

  reg [2:0] state = INIT;
  reg [2:0] delay_state = IDLE;
  reg [14:0] delay_counter = 15'd0;
  reg [6:0] init_step = 7'd0;
  // If true, refresh after delay
  reg delay_refresh = 1'b0;
  reg access = 1'b0;  // a port access is in flight (upstream's current_io_operation != IO_NONE)

  reg [3:0] sdram_command = COMMAND_NOP;
  assign {SDRAM_nCS, SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = sdram_command;
  assign SDRAM_CKE = 1'b1;  // the chip wants it high through the whole start-up; the DE10 text starts it low

  ////////////////////////////////////////////////////////////////////////////////////////
  // Port specifics

  // Cache the signals we received, potentially while busy
  reg p0_wr_queue = 1'b0;
  reg p0_rd_queue = 1'b0;
  reg [1:0] p0_byte_en_queue = 2'd0;
  reg [24:0] p0_addr_queue = 25'd0;
  reg [15:0] p0_data_queue = 16'd0;

  wire p0_req = p0_wr_req || p0_rd_req;
  wire p0_req_queue = p0_wr_queue || p0_rd_queue;
  wire [24:0] p0_addr_current = p0_req_queue ? p0_addr_queue : p0_addr;
  wire port_req = p0_req || p0_req_queue;

  // The last burst ended at its page's edge or for a refresh, not because the reader had enough: its next request
  // goes on with the same line, and (as on the DE10, where it is queued by now) is not worth a refresh of its own.
  reg burst_goes_on = 1'b0;

  reg [SETTING_COLUMN_BITS-1:0] burst_addr = 10'd0;
  reg [3:0] extra_burst_data_cycles = 4'd0;

  assign init_complete = state != INIT;
  assign p0_available = state == IDLE && ~port_req;

  ////////////////////////////////////////////////////////////////////////////////////////
  // Data pins: every register loads on every clock, so each can sit in its I/O cell

  reg [15:0] dq_in = 16'd0;
  reg [15:0] dq_out = 16'd0;
  reg dq_oe = 1'b0;
  assign SDRAM_DQ = dq_oe ? dq_out : 16'hZZZZ;
  assign p0_q = dq_in;

  always @(posedge clk) begin
    dq_in  <= SDRAM_DQ;
    dq_out <= p0_data_queue;
    dq_oe  <= state == WRITE;
  end

  // A word is on the pins in upstream's window, and in dq_in one clock later: p0_data_available is that window, late.
  reg read_data_lookahead = 1'b0;
  reg data_available = 1'b0;
  assign p0_data_available = data_available;

  ////////////////////////////////////////////////////////////////////////////////////////
  // Process

  localparam [SETTING_COLUMN_BITS-1:0] STOP_BURST_ADDR = 10'h3FF - {7'd0, CAS_LATENCY - 3'd1};

  reg [15:0] refresh_counter = 16'd0;
  reg needs_refresh = 1'b0;
  // Too close to the page's edge, a refresh waits for the stop that is about to come anyway
  wire refresh_fits = {1'b0, STOP_BURST_ADDR} > {1'b0, burst_addr} + 11'h10;

  always @(posedge clk) begin
    if (reset) begin
      SDRAM_DQM <= 2'b11;

      state <= INIT;
      delay_counter <= 0;
      init_step <= 0;
      delay_state <= IDLE;
      delay_refresh <= 0;
      access <= 0;

      sdram_command <= COMMAND_NOP;

      p0_ready <= 0;
      p0_wr_queue <= 0;
      p0_rd_queue <= 0;
      burst_goes_on <= 0;

      extra_burst_data_cycles <= 0;
      read_data_lookahead <= 0;
      data_available <= 0;
      refresh_counter <= 0;
      needs_refresh <= 0;
    end else begin
      read_data_lookahead <=
          state == DELAY && delay_state == READ_OUTPUT && delay_counter == 1;
      data_available <=
          read_data_lookahead || state == READ_OUTPUT || extra_burst_data_cycles > 0;

      needs_refresh <= refresh_counter >= CYCLES_PER_REFRESH;

      // Cache port 0 input values
      if (p0_wr_req) begin
        p0_wr_queue <= 1;

        p0_byte_en_queue <= p0_byte_en;
        p0_addr_queue <= p0_addr;
        p0_data_queue <= p0_data;
      end else if (p0_rd_req) begin
        p0_rd_queue   <= 1;

        p0_addr_queue <= p0_addr;
      end

      sdram_command <= COMMAND_NOP;

      if (state != INIT) begin
        refresh_counter <= refresh_counter + 16'h1;
      end

      if (extra_burst_data_cycles > 0) begin
        extra_burst_data_cycles <= extra_burst_data_cycles - 4'h1;
      end

      case (state)
        INIT: begin
          if (delay_counter != INIT_PRECHARGE) begin
            delay_counter <= delay_counter + 15'h1;
          end else begin
            init_step <= init_step + 7'h1;

            case (init_step)
              7'd0: begin
                sdram_command <= COMMAND_PRECHARGE;
                SDRAM_A[10] <= 1;
              end
              7'd10, 7'd20, 7'd30, 7'd40, 7'd50, 7'd60, 7'd70, 7'd80:
                sdram_command <= COMMAND_AUTO_REFRESH;
              7'd90: begin
                sdram_command <= COMMAND_LOAD_MODE_REG;
                SDRAM_BA <= 2'b0;
                SDRAM_A <= CONFIGURED_MODE;
              end
              7'd94: state <= IDLE;
              default: ;
            endcase
          end
        end
        IDLE: begin
          p0_ready <= 0;
          access <= 0;

          if (needs_refresh) begin
            set_autorefresh_command();
          end else if (p0_wr_req || p0_wr_queue) begin
            state <= DELAY;
            delay_state <= WRITE;
            access <= 1;

            // Clear queued action
            p0_wr_queue <= 0;

            set_active_command(p0_addr_current);
            delay_counter <= CYCLES_ACTIVE_TO_WRITE - 15'h2;
          end else if (p0_rd_req || p0_rd_queue) begin
            if (p0_rd_req && ~burst_goes_on) begin
              // The first burst of a line: refresh now, the read is queued. Upstream's test for this
              // (needs_burst_refresh) is true for every request that finds the controller idle.
              set_autorefresh_command();
            end else begin
              state <= DELAY;
              delay_state <= READ;
              access <= 1;

              burst_addr <= p0_addr_current[SETTING_COLUMN_BITS-1:0];

              set_active_command(p0_addr_current);
              delay_counter <= CYCLES_FOR_ACTIVE_ROW - 15'h2;
            end
          end
        end
        DELAY: begin
          if (delay_counter > 0) begin
            delay_counter <= delay_counter - 15'h1;
          end else if (delay_refresh) begin
            delay_refresh <= 0;

            set_autorefresh_command();
          end else begin
            state <= delay_state;
            delay_state <= IDLE;

            if (delay_state == IDLE && access) p0_ready <= 1;
          end
        end
        WRITE: begin
          state <= DELAY;
          // A write must wait for auto precharge (tWR) and precharge command period (tRP)
          // Takes one cycle to get back to IDLE, and another to read command
          delay_counter <= CYCLES_AFTER_WRITE_FOR_NEXT_COMMAND - 15'h2;

          sdram_command <= COMMAND_WRITE;

          // Bank is still set from ACTIVE; A10 enables auto precharge. dq_out and dq_oe load above
          SDRAM_A <= {2'b0, 1'b1, p0_addr_queue[9:0]};
          SDRAM_DQM <= ~p0_byte_en_queue;
        end
        READ: begin
          state <= DELAY;
          delay_state <= READ_OUTPUT;

          delay_counter <= {12'd0, CAS_LATENCY};

          // Clear queued action
          p0_rd_queue <= 0;

          sdram_command <= COMMAND_READ;

          // Bank is still set from ACTIVE; no auto precharge
          SDRAM_A <= {2'b0, 1'b0, p0_addr_queue[9:0]};
          SDRAM_DQM <= 2'b0;
        end
        READ_OUTPUT: begin
          burst_addr <= burst_addr + 10'h1;

          // Stop the burst before the edge of the page, or when a refresh is due and the edge is not close
          if (burst_addr + 10'h1 == STOP_BURST_ADDR || p0_end_burst_req ||
              (needs_refresh && refresh_fits)) begin
            sdram_command <= COMMAND_PRECHARGE;
            SDRAM_A[10] <= 1;

            extra_burst_data_cycles <= {1'b0, CAS_LATENCY - 3'd1};

            state <= DELAY;
            delay_counter <= CYCLES_FOR_PRECHARGE;
            burst_goes_on <= 1;
          end

          if (needs_refresh && refresh_fits) delay_refresh <= 1;
        end
        default: state <= INIT;
      endcase

      // The reader has all it wants, or a write came: the next read starts a line
      if (p0_end_burst_req || p0_wr_req) burst_goes_on <= 0;
    end
  end

  task set_active_command(input [24:0] addr);
    sdram_command <= COMMAND_ACTIVE;

    // Upper two bits choose the bank
    SDRAM_BA <= addr[24:23];

    // Row address
    SDRAM_A <= addr[22:10];
  endtask

  task set_autorefresh_command();
    state <= DELAY;
    delay_state <= IDLE;
    delay_counter <= CYCLES_FOR_AUTOREFRESH - 15'h2;

    refresh_counter <= 0;

    sdram_command <= COMMAND_AUTO_REFRESH;
  endtask

  de25_sdram_clk sdramclk (
      .clk(clk_ph),
      .SDRAM_CLK(SDRAM_CLK)
  );

endmodule

`default_nettype wire

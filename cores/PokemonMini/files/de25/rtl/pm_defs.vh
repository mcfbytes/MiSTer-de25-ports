// SPDX-License-Identifier: GPL-3.0-or-later
// The constants rtl/s1c88.sv and rtl/alu.sv declare as file-level enums, for the DE25-Nano build: included inside each
// module that uses them, because Quartus Prime Pro does not carry file-level names to the next file (de25/NOTES.md).

localparam [1:0]
	BUS_COMMAND_IDLE      = 2'd0,
	BUS_COMMAND_IRQ_READ  = 2'd1,
	BUS_COMMAND_MEM_WRITE = 2'd2,
	BUS_COMMAND_MEM_READ  = 2'd3;

localparam [4:0]
	ALUOP_ADD   = 5'd0,
	ALUOP_OR    = 5'd1,
	ALUOP_ADC   = 5'd2,
	ALUOP_SBC   = 5'd3,
	ALUOP_AND   = 5'd4,
	ALUOP_SUB   = 5'd5,
	ALUOP_XOR   = 5'd6,
	ALUOP_RLC   = 5'd8,
	ALUOP_RRC   = 5'd9,
	ALUOP_RL    = 5'd10,
	ALUOP_RR    = 5'd11,
	ALUOP_SLL   = 5'd12,
	ALUOP_SRL   = 5'd13,
	ALUOP_SLA   = 5'd14,
	ALUOP_SRA   = 5'd15,
	ALUOP_INC   = 5'd16,
	ALUOP_INC2  = 5'd17,
	ALUOP_DEC   = 5'd18,
	ALUOP_DEC2  = 5'd19,
	ALUOP_NEG   = 5'd20,
	ALUOP_DIV   = 5'd21,
	ALUOP_MUL   = 5'd22,
	ALUOP_PACK  = 5'd23,
	ALUOP_UPACK = 5'd24,
	ALUOP_SWAP  = 5'd25,
	ALUOP_SEP   = 5'd26;

localparam [1:0]
	ALU_FLAG_Z = 2'd0,  // zero
	ALU_FLAG_C = 2'd1,  // carry
	ALU_FLAG_V = 2'd2,  // overflow
	ALU_FLAG_S = 2'd3;  // sign

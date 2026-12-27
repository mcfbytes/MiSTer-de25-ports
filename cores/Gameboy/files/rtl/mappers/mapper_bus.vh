`ifndef MAPPER_BUS_VH
`define MAPPER_BUS_VH
`ifdef MISTER_DE25
// Quartus Prime Pro: no tri-state nets inside the device. Each mapper drives nets of its own, idle 0 (read data idle FF),
// and mappers.v joins them with OR (AND). Without the macro the text is the shared tri0/tri1 bus.
`define MAPPER_INOUT output
`define MAPPER_IDLE0(z) '0
`define MAPPER_IDLE1(z) '1
`define MAPPER_BUS(bus, mapper) bus``_``mapper
`else
`define MAPPER_INOUT inout
`define MAPPER_IDLE0(z) z
`define MAPPER_IDLE1(z) z
`define MAPPER_BUS(bus, mapper) bus
`endif
`endif

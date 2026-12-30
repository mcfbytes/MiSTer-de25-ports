# rtl/sdram1.sv for Icarus: the module renamed, its data bus a net, its struct array and small arrays as Icarus takes them
s/^module sdram1/module up_sdram1/
s/inout  reg \[15:0\] SDRAM_DQ/inout [15:0] SDRAM_DQ/
s/output            SDRAM_nCS/output reg SDRAM_nCS/
s/SDRAM_DQ <= 'Z;/dq_r <= 16'hzzzz;/
s/SDRAM_DQ <= d;/dq_r <= d;/
s/^\tassign SDRAM_CKE = 1;/& assign SDRAM_DQ = dq_r;/
s/^\tlocalparam RASCAS_DELAY/\treg [15:0] dq_r;\n&/
s/state\[\([0-5]\)\]/state_\1/g
s/state_t state_*\[*6\]*;/state_t state_0,state_1,state_2,state_3,state_4,state_5;/
s/reg \(\[[^]]*\]\) *\(raddr01\|raddr23\|waddr\|din\|wr\)\[2\];/reg [0:1]\1 \2;/
s/reg  *rd\[2\];/reg [0:1] rd;/
s/<= '{/<= {/
s/localparam bit \[12:0\] MODE\[2\] = '{/localparam bit [25:0] MODE = {/
s/MODE\[init_chip\]/(init_chip ? MODE[12:0] : MODE[25:13])/

# rtl/sdram2.sv for Icarus: the module renamed, its data bus a net, its struct array and constant array as Icarus takes them
s/^module sdram2/module up_sdram2/
s/inout  reg \[15: 0\] SDRAM_DQ/inout [15:0] SDRAM_DQ/
s/SDRAM_DQ <= 'Z;/dq_r <= 16'hzzzz;/
s/SDRAM_DQ <= d;/dq_r <= d;/
s/^\tlocalparam RASCAS_DELAY/\treg [15:0] dq_r; assign SDRAM_DQ = dq_r;\n&/
s/state\[\([0-6]\)\]/state_\1/g
s/state_t state\[7\];/state_t state_0,state_1,state_2,state_3,state_4,state_5,state_6;/
s/localparam bit \[12:0\] MODE\[2\] = '{/localparam bit [25:0] MODE = {/
s/MODE\[init_chip\]/(init_chip ? MODE[12:0] : MODE[25:13])/
s/^\t\treg \([\[(]*[a-z0-9: \]]* *[a-z_]*\) = /\t\tstatic reg \1 = /

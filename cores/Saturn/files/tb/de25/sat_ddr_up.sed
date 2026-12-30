# rtl/ddram.sv for Icarus: the module renamed, the nets it assigns in always blocks made variables, the RAMs as models
s/^module ddram$/module up_ddram/
s/altsyncram	altsyncram_component (/sat_syncram altsyncram_component (/
s/altdpram	altdpram_component (/sat_dpram altdpram_component (/
s/^\toutput \(\[[^]]*\]\) \([a-z]\)/\toutput reg \1 \2/
s/^\toutput         \([a-z]\)/\toutput reg \1/
s/^wire\( *[a-z0-9_]*_fifo_wrreq\)/reg\1/
s/^wire \(  *\[[^]]*\] *ramh_dout\)/reg \1/
s/^\ttri0\s*wren;//

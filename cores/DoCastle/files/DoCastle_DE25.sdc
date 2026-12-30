# DoCastle's own constraints on the DE25-Nano, read after the shell's.
# the PLL's locked output, two flops into clk_sys: the first flop samples an asynchronous signal
set docastle_lock [get_registers -nowarn {*|emu|lock_s[0]}]
if {[get_collection_size $docastle_lock] == 0} {
	post_message -type critical_warning "DoCastle_DE25.sdc: no register emu|lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $docastle_lock
}

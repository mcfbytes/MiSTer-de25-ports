# FrontLine's own constraints on the DE25-Nano, read after the shell's.
# the PLL's locked output, two flops into 48 MHz: the first flop samples an asynchronous signal
set frontline_lock [get_registers -nowarn {*|emu|start|lock_s[0]}]
if {[get_collection_size $frontline_lock] == 0} {
	post_message -type critical_warning "FrontLine_DE25.sdc: no register emu|start|lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $frontline_lock
}

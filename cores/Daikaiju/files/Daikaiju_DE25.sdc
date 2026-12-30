# Daikaiju's own constraints on the DE25-Nano, read after the shell's.
# the PLL's locked output, two flops into clk_sys: the first flop samples an asynchronous signal
set daikaiju_lock [get_registers -nowarn {*|emu|lock_s[0]}]
if {[get_collection_size $daikaiju_lock] == 0} {
	post_message -type critical_warning "Daikaiju_DE25.sdc: no register emu|lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $daikaiju_lock
}

# SPDX-License-Identifier: GPL-3.0-or-later
# NMK16_Gunnail.sdc's two TLCS-90 on the DE25-Nano, read after NMK16_DE25.sdc: the sound CPU works on every 5th clock at most, the
# protection CPU on every 10th; paths in and out stay one clock.
set nmk_snd [get_registers -nowarn {*|emu|core|*nmk004|cpu|* *|emu|core|*nmk004|periph|*}]
if {[get_collection_size $nmk_snd] == 0} {
	post_message -type critical_warning "NMK16_tlcs_DE25.sdc: nothing matches nmk_snd: its multicycle is not applied"
} else {
	set_multicycle_path -setup 5 -from $nmk_snd -to $nmk_snd
	set_multicycle_path -hold  4 -from $nmk_snd -to $nmk_snd
}
set nmk_prot [get_registers -nowarn {*|emu|core|*prot_mcu|cpu|* *|emu|core|*prot_mcu|periph|*}]
if {[get_collection_size $nmk_prot] == 0} {
	post_message -type critical_warning "NMK16_tlcs_DE25.sdc: nothing matches nmk_prot: its multicycle is not applied"
} else {
	set_multicycle_path -setup 10 -from $nmk_prot -to $nmk_prot
	set_multicycle_path -hold  9 -from $nmk_prot -to $nmk_prot
}

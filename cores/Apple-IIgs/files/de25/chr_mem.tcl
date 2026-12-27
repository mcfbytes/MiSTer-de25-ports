# SPDX-License-Identifier: GPL-3.0-or-later
# chr.mem is generated (de25/chr_mem.sh). Without it the text screens would be blank, so the project does not open.
if {![file exists chr.mem] || [file size chr.mem] < 8192} {
	post_message -type error "chr.mem, the character ROM, is missing or short: run sh de25/chr_mem.sh in the project directory"
	return -code error "chr.mem missing"
}

# SPDX-License-Identifier: GPL-3.0-or-later
# POST_MODULE_SCRIPT_FILE: stops the flow after synthesis if one of the core's RAMs became registers.
# By hand on a finished build: tclsh de25/ram_check.tcl <synthesis report>

# The messages of a RAM that Quartus could not build, under emu; not 276004 and 276006, too small for a block, nor one read without a clock
proc seta_ram_lost { text } {
    set bad {}
    foreach l [split $text \n] {
        if { [regexp {\((2760\d\d)\): RAM logic "(sys_top\|emu\|[^"]+)" is uninferred(.*)} $l - id name why] && $id in {276007 276009 276012} \
            && ![string match "*asynchronous read*" $why] } {
            lappend bad "$id $name"
        }
    }
    return [lsort -unique $bad]
}

proc seta_ram_check { file } {
    if { [catch { open $file } fh] } { return "no synthesis report $file" }
    set text [read $fh]
    close $fh
    if { ![regexp {Synthesis Status|quartus_syn} $text] } { return "$file is no synthesis report" }
    set bad [seta_ram_lost $text]
    if { [llength $bad] == 0 } { return "" }
    return "a RAM became registers (de25/NOTES.md, \"RAMs\"): [join $bad {; }]"
}

if { [info commands post_message] ne "" } {
    foreach { module project revision } $quartus(args) break
    if { $module eq "quartus_syn" } {
        set msg [seta_ram_check output_files/$revision.syn.rpt]
        if { $msg ne "" } { post_message -type error "seta_ram_check: $msg"; qexit -error }
        post_message "seta_ram_check: every RAM of the core is block RAM"
    }
} else {
    set msg [seta_ram_check [lindex $argv 0]]
    puts [expr { $msg eq "" ? "ok" : "FAIL: $msg" }]
    exit [expr { $msg ne "" }]
}

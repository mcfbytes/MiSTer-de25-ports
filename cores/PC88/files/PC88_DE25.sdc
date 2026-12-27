# SPDX-License-Identifier: GPL-3.0-or-later
# The PC-8801 core's constraints on the DE25-Nano: PC88.sdc in this build's names (de25/NOTES.md, "SDC"). Read after
# de25/de25.sdc, which has the clocks. The reason for each limit is beside it in PC88.sdc; values are the same.

# A pattern that matches nothing: "must" ends this file with an error, "tell" is a critical warning.
# Nothing shows yet that the error ends the build: search the fit and timing logs for "PC88_DE25.sdc:" after every build.
set pc88_lost 0
proc pc88_regs {tier label patterns} {
	global pc88_lost
	set regs [get_registers -nowarn {__pc88_no_such_register__}]
	foreach pat $patterns {
		set c [get_registers -nowarn $pat]
		if {[get_collection_size $c] == 0} {
			post_message -type critical_warning "PC88_DE25.sdc: $label: no register matches $pat"
			if {$tier eq "must"} { incr pc88_lost }
		}
		set regs [add_to_collection $regs $c]
	}
	post_message -type info "PC88_DE25.sdc: $label: [get_collection_size $regs] registers"
	return $regs
}
proc pc88_max {from to ns} {
	if {[get_collection_size $from] > 0 && [get_collection_size $to] > 0} { set_max_delay -from $from -to $to $ns }
}

set pc88_rclk  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
set pc88_clk21 [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
if {[get_collection_size $pc88_rclk] != 1 || [get_collection_size $pc88_clk21] != 1} {
	post_message -type critical_warning "PC88_DE25.sdc: clk_ram or clk_sys not found by its IOPLL name"
	incr pc88_lost
}
set pc88_emu {*|emu}
set pc88_top "$pc88_emu|PC88_top"
set pc88_sub "$pc88_top|SUBU"
set pc88_ram "$pc88_top|RAM"

# 1. Inside each Z80: two enables are at least 4 rclk apart. Not Reset_s, and no path between the two.
foreach inst [list "$pc88_top|CPU" "$pc88_sub|cpu"] {
	set regs [pc88_regs must $inst [list "$inst|*" "$inst|u0|*" "$inst|u0|Regs|*"]]
	set regs [remove_from_collection $regs [pc88_regs must "$inst reset" [list "$inst|Reset_s*"]]]
	if {[get_collection_size $regs] > 0} {
		set_multicycle_path -setup 4 -from $regs -to $regs
		set_multicycle_path -hold  3 -from $regs -to $regs
	}
}

# 2. Values held until a synchronized flag has crossed: two rclk (26.353 ns) or one clk21m (52.706 ns).
foreach p [list "$pc88_top|MP|port0" "$pc88_sub|FDP|port0"] {
	pc88_max [pc88_regs must "$p held" [list "$p|hrd" "$p|hadrb\[*\]" "$p|hwd\[*\]"]] $pc88_clk21 52.706
	pc88_max [pc88_regs must "$p rhold" [list "$p|rhold\[*\]"]] [pc88_regs must "$p rdatb" [list "$p|rdatb\[*\]"]] 26.353
}
foreach h [list "$pc88_top|KBM|rows" "$pc88_top|CFGX" "$pc88_top|FILLCMD"] {
	pc88_max [pc88_regs must "$h a_hold" [list "$h|a_hold\[*\]"]] [pc88_regs must "$h b_datab" [list "$h|b_datab\[*\]"]] 26.353
}
foreach {b c} {FDEB FDE FECB FEC SNDB SND} {
	pc88_max [pc88_regs must "$b held" [list "$pc88_top|$b|ADRb\[*\]" "$pc88_top|$b|WDATb\[*\]" "$pc88_top|$b|WRb"]] \
	         [pc88_regs must "$c take" [list "$pc88_ram|${c}ADRb\[*\]" "$pc88_ram|${c}WDATb\[*\]" "$pc88_ram|${c}JOB*"]] 26.353
	pc88_max [pc88_regs must "$c read" [list "$pc88_ram|${c}RDAT\[*\]"]] [pc88_regs must "$b RDATb" [list "$pc88_top|$b|RDATb\[*\]"]] 52.706
}

# 3. Crossings held to one rclk (13.176 ns). The analyzer takes the same by itself between these two clocks, so a name
#    that is lost here leaves its paths under the same limit.
set pats {}
foreach s {SINTMs S2INTMs INT0s INT2s INT4s LDROEs LDRWRs LDRACKs FILLDONEs
           FDEREQs FDEACKs FECREQs FECACKs SNDREQs SNDACKs RTCSTBs RTCCKs MSTBs CDIs DCDs} {
	lappend pats "$pc88_top|$s|s1"
}
foreach p [list "$pc88_sub|MON0Ss" "$pc88_sub|MON1Ss" "$pc88_sub|RV0s" "$pc88_sub|RV1s" "$pc88_top|sings|sings" "$pc88_top|sings|beepens"] {
	lappend pats "$p|s1"
}
foreach p [list "$pc88_top|MP|port0" "$pc88_sub|FDP|port0" "$pc88_sub|FDP|ints" "$pc88_sub|FDP|tcs" \
	"$pc88_top|KBM|rows" "$pc88_top|CFGX" "$pc88_top|FILLCMD"] {
	lappend pats "$p|reqs|s1" "$p|acks|s1"
}
set regs [pc88_regs tell "cdc_sync2 s1" $pats]
pc88_max $pc88_rclk  $regs 13.176
pc88_max $pc88_clk21 $regs 13.176

# the ROM loader's held address and data, the reset synchronizers, the clock chip's command, port 30h for the tape
pc88_max [pc88_regs tell "loader" [list "$pc88_emu|ldr_addr\[*\]" "$pc88_emu|ldr_dout\[*\]"]] \
	[pc88_regs tell "loader take" [list "$pc88_top|SUBM|rom|*" "$pc88_top|CRT|GFNT|ram|*" "$pc88_top|CRT|FNT8|ram|*" \
		"$pc88_ram|CPUADRb\[*\]" "$pc88_ram|CPUWDATb\[*\]" "$pc88_top|WRP|padr\[*\]" "$pc88_top|WRP|pdat\[*\]"]] 13.176
foreach {s d} [list \
	[list "$pc88_top|srstn"] [list "$pc88_top|srstn21m" "$pc88_top|srstn21"] \
	[list "$pc88_top|CPU_rstn"] [list "$pc88_top|CPU_rstnrm" "$pc88_top|CPU_rstnr"] \
	[list "$pc88_top|CPU_rstn" "$pc88_top|srstn21"] [list "$pc88_sub|CPUrstnrm" "$pc88_sub|CPUrstnr"]] {
	pc88_max [pc88_regs tell "reset from" $s] [pc88_regs tell "reset to" $d] 13.176
}
pc88_max [pc88_regs tell "RTC from" [list "$pc88_top|IOW10|bit0" "$pc88_top|IOW10|bit1" "$pc88_top|IOW10|bit2" "$pc88_top|IOW10|bit3"]] \
	[pc88_regs tell "RTC to" [list "$pc88_top|U_RTC|Clat\[*\]" "$pc88_top|U_RTC|S_Pn" "$pc88_top|U_RTC|sDIN"]] 13.176
pc88_max $pc88_rclk [pc88_regs tell "port 30h" [list "$pc88_emu|cmt_port30_s1\[*\]"]] 13.176

# hps_io (clk_sys) and the picture (CLK_VIDEO) inside emu. The shell's own crossings in PC88.sdc (scanlines, vga_osd, ascal,
# sys_top, the VS filters, pll_hdmi_adj, subcarrier) are not named: the shell differs, and they too have one rclk already.
set pc88_hps "$pc88_emu|hps_io"
set pc88_vc "$pc88_hps|video_calc"
foreach {s d} [list \
	[list "$pc88_hps|status\[1\]" "$pc88_hps|status\[2\]" "$pc88_hps|status\[3\]" "$pc88_hps|status\[4\]"] \
		[list "$pc88_emu|video_freak|*" "$pc88_emu|video_freak|scale|*"] \
	[list "$pc88_hps|status\[17\]" "$pc88_hps|status\[18\]" "$pc88_hps|status\[19\]"] [list "$pc88_emu|en400p"] \
	[list "$pc88_hps|gamma_en"] [list "$pc88_emu|gamma|RGB_out\[*\]"] \
	[list "$pc88_hps|status\[28\]"] [list "$pc88_emu|color_real_s1"] \
	[list "$pc88_emu|en400p"] [list "$pc88_hps|io_dout\[*\]"] \
	[list "$pc88_vc|vid_hcnt\[*\]" "$pc88_vc|vid_vcnt\[*\]" "$pc88_vc|vid_nres\[*\]" "$pc88_vc|vid_fclks\[*\]"] [list "$pc88_vc|dout\[*\]"]] {
	pc88_max [pc88_regs tell "hps_io from" $s] [pc88_regs tell "hps_io to" $d] 13.176
}

# 4. New here: the PLL's lock is asynchronous, and only the end of the reset is timed (PC8801SR.sv, lock_s).
set pc88_lock [get_pins -nowarn -compatibility_mode {*|emu|lock_s[*]|clrn}]
if {[get_collection_size $pc88_lock] > 0} {
	set_false_path -to $pc88_lock
} else {
	post_message -type critical_warning "PC88_DE25.sdc: no pin *|emu|lock_s\[*\]|clrn"
}
# The SDRAM pins carry no constraint: their registers are in the I/O cells (read the fit report) and SDRAM_CLK is a PLL output.

if {$pc88_lost > 0} {
	error "PC88_DE25.sdc: $pc88_lost patterns of sections 1 and 2 match nothing (see the critical warnings): fix the names"
}

# Run inside xschem (GUI, under Xvfb) by tests/test_simrun.sh, with tb_inv.sch open and the add-on loaded through
# the project's xschemrc. MODE: extracted (the config binds inv to rc) or schematic (no extracted view).
# Writes "ok|FAIL name" lines to $::env(OUT), then exits.
set out [open $::env(OUT) w]
proc say {name ok} { puts $::out "[expr {$ok ? "ok  " : "FAIL"}] $name"; flush $::out }
# yes/no questions (extract with kpex?) are answered no: the stand-in layout can't be extracted
proc tk_messageBox {args} {
    lappend ::boxes [dict get $args -message]
    return [expr {[dict exists $args -type] && [dict get $args -type] eq "yesno" ? "no" : "ok"}]
}
set ::boxes {}
set m .menubar.simulation
proc wait_idle {var secs} { set t0 [clock seconds]; while {[set $var] && [clock seconds] - $t0 < $secs} { after 100; update } }
if {$::env(MODE) eq "compare"} {
    say "compare: the Simulation menu has Compare schematic and layout" \
        [expr {[$m entrycget 6 -label] eq "Compare schematic and layout"}]
    xschem_tools::simcfg::apply
    xschem save
    $m invoke 6
    wait_idle xschem_tools::compare::busy 120
    say "compare: the run ends, no error box" [expr {!$xschem_tools::compare::busy && ![llength $::boxes]}]
    if {[llength $::boxes]} { puts $::out "     box: [lindex $::boxes end]" }
    if {[info exists xschem_tools::compare::last]} {
        set l $xschem_tools::compare::last
        set r [lsearch -inline -index 0 [dict get $l rows] tpd_hl]
        lassign $r - a b change
        say "compare: tpd_hl from both runs, the layout's 5 fF more on out slower ($a -> $b, $change %)" \
            [expr {$a ne {} && $b ne {} && $b > $a && $change > 0}]
        set f [open [dict get $l csv]]; set csv [read $f]; close $f
        say "compare: saved as <stem>.compare.csv next to the netlist, with the views in the heading" \
            [expr {[file tail [dict get $l csv]] eq "tb_inv.compare.csv" && [string match "*extracted (cells.inv=rc)*" $csv]
                   && [string match "*\ntpd_hl,$a,$b,$change\n*" $csv]}]
        say "compare: the table window shows the row" \
            [expr {[winfo exists .xt_compare] && [lindex [.xt_compare.f.t item [lindex [.xt_compare.f.t children {}] 0] -values] 0] eq "tpd_hl"}]
    } else { say "compare: a result" 0 }
    close $out
    exit
}
if {$::env(MODE) in {stale missing}} {
    xschem_tools::simcfg::apply
    xschem save
    $m invoke 1
    wait_idle xschem_tools::simrun::busy 60
    set q [lsearch -inline $::boxes "*kpex*"]
    if {$::env(MODE) eq "stale"} {
        say "stale: asks whether to extract again, naming the old netlist" \
            [string match "*older than its layout:*inv: the rc netlist is older than*Extract it again now with kpex?*" $q]
        say "stale: answered no, the old netlist is simulated and the note says it is old" \
            [expr {[info exists xschem_tools::simrun::last] && [string match "*older than*" [dict get $xschem_tools::simrun::last notes]]
                   && [llength $::boxes] == 1}]
    } else {
        say "missing: asks whether to extract it, naming the netlist" \
            [string match "*not been extracted yet:*inv: no rc netlist*Extract it now with kpex?*" $q]
        say "missing: answered no, the run stops with klayout-tools' reason" \
            [expr {!$xschem_tools::simrun::busy && [string match "*could not assemble*no rc netlist*" [lindex $::boxes end]]}]
    }
    close $out
    exit
}
say "$::env(MODE): the Simulation menu has Simulate extracted views" \
    [expr {[$m entrycget 1 -label] eq "Simulate extracted views"}]
$m invoke 1

if {$::env(MODE) eq "schematic"} {
    say "schematic only: refused, pointing at Simulate" \
        [expr {[llength $::boxes] == 1 && [string match "*use Simulate*" [lindex $::boxes 0]]}]
    say "schematic only: nothing runs" [expr {!$xschem_tools::simrun::busy}]
} else {
    say "extracted: asks to regenerate the stale blocks first" [string match "*Regenerate*" [lindex $::boxes 0]]
    say "extracted: the event loop runs during the run" $xschem_tools::simrun::busy
    set t0 [clock seconds]
    while {$xschem_tools::simrun::busy && [clock seconds] - $t0 < 60} { after 100; update }
    say "extracted: the run ends, no error box" [expr {!$xschem_tools::simrun::busy && [llength $::boxes] == 1}]
    if {[llength $::boxes] > 1} { puts $::out "     box: [lindex $::boxes end]" }
    if {[info exists xschem_tools::simrun::last]} {
        set l $xschem_tools::simrun::last
        set deck [dict get $l deck]
        say "extracted: the deck is in <netlist>.kt/" [string match *.spice.kt [file dirname $deck]]
        set f [open $deck]; set text [read $f]; close $f
        say "extracted: the deck uses the rc netlist" [regexp {x1 in out vdd 0 inv__rc} $text]
        say "extracted: the measurement is reported" [string match "tpd_hl *" [lindex [dict get $l meas] 0]]
        say "extracted: ngspice's output is kept next to the deck" [file exists [dict get $l log]]
        say "extracted: the raw file is loaded, its tran plot" \
            [expr {[xschem raw rawfile] eq [dict get $l raw] && [xschem raw sim_type] eq "tran"}]
        say "extracted: v(out) is in it" [expr {"v(out)" in [string tolower [xschem raw list]]}]
    } else {
        say "extracted: a result" 0
    }
}
close $out
exit

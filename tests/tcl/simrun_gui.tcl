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
if {$::env(MODE) eq "compare_sweep"} {
    say "compare_sweep: the Simulation menu has Compare schematic and layout over the sweep" \
        [expr {[$m entrycget 7 -label] eq "Compare schematic and layout over the sweep"}]
    xschem_tools::simcfg::apply
    xschem save
    $m invoke 7
    wait_idle xschem_tools::compare::busy 180
    say "compare_sweep: the run ends, no error box" [expr {!$xschem_tools::compare::busy && ![llength $::boxes]}]
    if {[llength $::boxes]} { puts $::out "     box: [lindex $::boxes end]" }
    if {[info exists xschem_tools::compare::last] && [dict exists $xschem_tools::compare::last sw]} {
        set l $xschem_tools::compare::last
        set rows [lsearch -all -inline -index 1 [dict get $l rows] tpd_hl]
        say "compare_sweep: tpd_hl for each of the 4 runs, in the sweep's order" \
            [expr {[lmap r $rows {lindex $r 0}] eq [list "tt 27°C" "tt 85°C" "ss 27°C" "ss 85°C"]}]
        set slower [llength [lmap r $rows {lassign $r - - a b c; expr {$a ne {} && $b ne {} && $b > $a && $c > 0 ? 1 : [continue]}}]]
        say "compare_sweep: in every run the layout's 5 fF more on out is slower ($slower of [llength $rows])" \
            [expr {$slower == 4}]
        say "compare_sweep: ss slower than tt in both views at 27 °C" \
            [expr {[lindex $rows 2 2] > [lindex $rows 0 2] && [lindex $rows 2 3] > [lindex $rows 0 3]}]
        set f [open [dict get $l csv]]; set csv [read $f]; close $f
        lassign [lindex $rows 3] run - a b change
        say "compare_sweep: saved as <stem>.compare/compare.csv, a row per run and measurement" \
            [expr {[file tail [file dirname [dict get $l csv]]] eq "tb_inv.compare" && [file tail [dict get $l csv]] eq "compare.csv"
                   && [string match "run,measurement,schematic,extracted (cells.inv=rc),change %\n*" $csv]
                   && [string match "*\n$run,tpd_hl,$a,$b,$change\n*" $csv]}]
        set dir [file dirname [dict get $l csv]]
        say "compare_sweep: one deck per corner and side, with their logs" \
            [expr {[lsort [lmap x [glob -nocomplain -dir $dir *.spice] {file tail $x}]] eq
                   {tb_inv.ext.ss.spice tb_inv.ext.tt.spice tb_inv.sch.ss.spice tb_inv.sch.tt.spice}
                   && [llength [glob -nocomplain -dir $dir *.log]] == 4}]
        set t .xt_compare.f.t
        say "compare_sweep: the table window has a Run column and every row" \
            [expr {[winfo exists $t] && [lindex [$t cget -columns] 0] eq "run"
                   && [llength [$t children {}]] == [llength [dict get $l rows]]
                   && [lindex [$t item [lindex [$t children {}] 0] -values] 0] eq "tt 27°C"}]
    } else { say "compare_sweep: a result" 0 }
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
if {$::env(MODE) in {pvt_stale pvt_missing}} {
    # a PVT batch assembles the deck first, so it offers to extract as Simulate extracted views does
    xschem_tools::simcfg::apply
    xschem save
    xschem_tools::pvt::run
    wait_idle xschem_tools::pvt::busy 120
    set q [lsearch -inline $::boxes "*kpex*"]
    if {$::env(MODE) eq "pvt_stale"} {
        say "pvt_stale: asks whether to extract again, naming the old netlist" \
            [string match "*older than its layout:*inv: the rc netlist is older than*Extract it again now with kpex?*" $q]
        say "pvt_stale: answered no, the batch runs on the old netlist" \
            [expr {!$xschem_tools::pvt::busy && [info exists xschem_tools::pvt::last_output]
                   && ![llength [lsearch -all $::boxes "*didn't run*"]]}]
    } else {
        say "pvt_missing: asks whether to extract it, naming the netlist" \
            [string match "*not been extracted yet:*inv: no rc netlist*Extract it now with kpex?*" $q]
        say "pvt_missing: answered no, the batch stops with klayout-tools' reason" \
            [expr {!$xschem_tools::pvt::busy && ![info exists xschem_tools::pvt::last_output]
                   && [string match "PVT batch: klayout-tools could not assemble*no rc netlist*" [lindex $::boxes end]]}]
    }
    if {[llength $::boxes]} { puts $::out "     box: [lindex $::boxes end]" }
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
        say "extracted: the .spiceinit without ngbehavior=hsa is named, with the fix, first in the notes" \
            [string match "ngspice reads $::env(SPICE_USERINIT_DIR)/.spiceinit without*add the line*" [lindex [dict get $l notes] 0]]
    } else {
        say "extracted: a result" 0
    }
}
close $out
exit

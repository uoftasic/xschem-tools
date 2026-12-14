# Run inside xschem (GUI, under Xvfb) by tests/test_e2e.sh with a sky130A testbench open and the add-on loaded
# through the project's xschemrc. $::env(E2E) names the steps. Writes to $::env(OUT):
#   "ok|FAIL <name>" for steps that run or not, and "value <key> <number>" for tests/e2e/golden.json to judge.
set out [open $::env(OUT) w]
proc say {name ok {extra {}}} { puts $::out "[expr {$ok ? "ok  " : "FAIL"}] $name[expr {$extra ne {} ? ": $extra" : {}}]"; flush $::out }
proc value {key v} { puts $::out "value $key $v"; flush $::out }
# dialogs answer as a student would: OK, and Yes to "Extract it now with kpex?"
proc tk_messageBox {args} {
    lappend ::boxes [dict get $args -message]
    return [expr {[dict exists $args -type] && [dict get $args -type] eq "yesno" ? "yes" : "ok"}]
}
proc bgerror {msg} { lappend ::boxes "bgerror: $msg" }
set ::boxes {}
proc errors {} { lmap b $::boxes {if {[string match *Regenerate* $b] || [string match *kpex?* $b]} continue; set b} }
proc wait {var secs} { set t0 [clock seconds]; while {[set $var] && [clock seconds] - $t0 < $secs} { after 200; update } }
proc write {name text} { set f [open $name w]; puts $f $text; close $f }

if {[catch {xschem_tools::simcfg::apply} e]} { say "the sim config applies" 0 $e } else { say "the sim config applies" 1 }
xschem save
set tb [file rootname [file tail [xschem get schname]]]

foreach step $::env(E2E) {
    set ::boxes {}
    set t0 [clock seconds]
    switch $step {
        simulate {
            # xschem's own Simulate path: netlist, then ngspice -b in the netlist folder
            set net [xschem_tools::simrun::netlist [xschem get schname]]
            set here [pwd]; cd [file dirname $net]
            catch {exec ngspice -b $net 2>@1} log
            cd $here
            set n 0
            foreach {- k v} [regexp -all -inline -line {^(\w+)\s+=\s+(\S+)} $log] {
                if {![string is double -strict $v]} continue
                value simulate.$k $v; incr n
            }
            say "simulate: ngspice measured $n values, no measurement failed" \
                [expr {$n > 0 && ![regexp -nocase {measure.*failed|error: measure} $log]}] \
                [expr {$n ? {} : [string range $log end-800 end]}]
        }
        sweep {
            write $tb.sweep.json {{"version": "0.1.0", "axes": [{"type": "corner", "values": ["tt", "ss", "ff"]},
              {"type": "temperature", "values": [-40, 125]}, {"type": "source", "name": "VDD", "values": [1.62, 1.98]}]}}
            xschem_tools::sweeprun::run
            wait xschem_tools::sweeprun::busy 900
            set L $xschem_tools::sweeprun::last
            set ::sweep {}
            foreach r [dict get $L results] {
                set key [join [list [dict get $r corner] [dict get $r values temperature] [dict get $r values VDD]] /]
                dict for {m v} [dict get $r measures] { if {![string match xt_* $m]} { value sweep.$key.$m $v; dict set ::sweep $key $m $v } }
            }
            say "sweep: 12 runs, none bad, no measurement failed ([expr {[clock seconds] - $t0}] s)" \
                [expr {[dict size $::sweep] == 12 && ![llength [dict get $L bad]] && ![llength [dict get $L failed]]}] [errors]
        }
        pvt {
            xschem_tools::pvt::run
            wait xschem_tools::pvt::busy 1200
            if {![info exists xschem_tools::pvt::last]} { say "pvt: the batch ran" 0 [errors]; continue }
            set conds [dict get $xschem_tools::pvt::last results conditions]
            set ok [llength [lmap c $conds {expr {[dict get $c status] eq "ok" ? 1 : [continue]}}]]
            say "pvt: $ok of [llength $conds] conditions ok ([expr {[clock seconds] - $t0}] s)" [expr {$ok == 12}] [errors]
            set worst 0; set missing {}
            foreach c $conds {
                set key [join [list [dict get $c corner] [format %g [dict get $c temperature]] [format %g [dict get $c supply]]] /]
                dict for {m v} [dict get $c results] {
                    value pvt.$key.$m $v
                    if {[info exists ::sweep] && [dict exists $::sweep $key $m]} {
                        set s [dict get $::sweep $key $m]
                        set worst [expr {max($worst, abs($v - $s) / max(abs($s), 1e-30))}]
                    } elseif {[info exists ::sweep]} { lappend missing $key/$m }
                }
            }
            if {[info exists ::sweep]} {
                say "pvt: every value within 0.5% of the interactive sweep's (worst [format %.2g $worst])" \
                    [expr {$worst < 0.005 && ![llength $missing]}] $missing
            }
            set f [open $::env(OUT).pvt w]; puts $f [dict get $xschem_tools::pvt::last file]; close $f
        }
        extracted {
            xschem_tools::simrun::extracted
            wait xschem_tools::simrun::busy 1800
            if {![info exists xschem_tools::simrun::last]} { say "extracted: ran" 0 [errors]; continue }
            set l $xschem_tools::simrun::last
            foreach line [dict get $l meas] {
                if {[regexp {^(\w+)\s+=\s+(\S+)} $line -> k v] && [string is double -strict $v]} { value extracted.$k $v }
            }
            say "extracted: ngspice ran on the deck with the RC view, no measurement failed ([expr {[clock seconds] - $t0}] s)" \
                [expr {[dict get $l code] == 0 && ![llength [dict get $l failed]]}] "[dict get $l deck] [errors]"
            catch {exec grep -il "ota5t_RC\\|_rc\\b\\|kpex" {*}[glob -nocomplain [file dirname [dict get $l deck]]/*.spice]} rc
            say "extracted: the deck uses the extracted netlist" [expr {$rc ne {} && ![string match "child process*" $rc]}] $rc
        }
        compare {
            xschem_tools::compare::run
            wait xschem_tools::compare::busy 1800
            if {![info exists xschem_tools::compare::last]} { say "compare: ran" 0 [errors]; continue }
            set rows [dict get $xschem_tools::compare::last rows]
            foreach r $rows {
                lassign $r name a b change
                if {$a ne {}} { value compare.$name.schematic $a }
                if {$b ne {}} { value compare.$name.extracted $b }
            }
            say "compare: [llength $rows] measurements from both runs, no measurement failed ([expr {[clock seconds] - $t0}] s)" \
                [expr {[llength $rows] && ![llength [dict get $xschem_tools::compare::last failed]]
                       && [llength [lsearch -all -index 1 -exact $rows {}]] == 0 && [llength [lsearch -all -index 2 -exact $rows {}]] == 0}] [errors]
            # the tolerances in golden.json are wider than the layout's effect: check the extracted run differs
            set moved [lmap r $rows {expr {[lindex $r 3] ne {} && abs([lindex $r 3]) >= 0.1 ? [lindex $r 0] : [continue]}}]
            say "compare: the extracted run differs from the schematic one (by 0.1% or more: $moved)" [llength $moved]
            set ::compare $rows
        }
        compare_sweep {
            # tt and ss at the config's temperature; tt's row must be Compare's (the same decks but for the loop)
            write $tb.sweep.json {{"version": "0.1.0", "axes": [{"type": "corner", "values": ["tt", "ss"]}]}}
            xschem_tools::compare::sweep
            wait xschem_tools::compare::busy 1800
            file delete $tb.sweep.json
            set l [expr {[info exists xschem_tools::compare::last] ? $xschem_tools::compare::last : {}}]
            if {![dict exists $l sw]} { say "compare_sweep: ran" 0 [errors]; continue }
            set rows [dict get $l rows]
            set empty [lmap r $rows {expr {[lindex $r 2] eq {} || [lindex $r 3] eq {} ? [lrange $r 0 1] : [continue]}}]
            say "compare_sweep: [llength $rows] rows for tt and ss, both views measured, none failed ([expr {[clock seconds] - $t0}] s)" \
                [expr {[lsort -unique [lmap r $rows {lindex $r 0}]] eq {ss tt} && ![llength $empty]
                       && ![llength [dict get $l failed]] && ![llength [dict get $l bad]]}] "$empty [errors]"
            if {[info exists ::compare]} {
                set worst 0
                foreach c $::compare {
                    lassign $c name a b
                    set r [lsearch -inline -exact -index 1 [lsearch -all -inline -exact -index 0 $rows tt] $name]
                    if {$r eq {}} { set worst 1; continue }
                    foreach x [list $a $b] y [lrange $r 2 3] { set worst [expr {max($worst, abs($y - $x) / max(abs($x), 1e-30))}] }
                }
                say "compare_sweep: tt matches Compare's single run within 0.1% (worst [format %.2g $worst])" [expr {$worst < 0.001}]
            }
        }
        optimize {
            # target: tpd_hl at wn=2 (one-point param sweep), optimized from wn=1
            write $tb.sweep.json {{"version": "0.1.0", "axes": [{"type": "param", "name": "wn", "values": [2]}]}}
            xschem_tools::sweeprun::run
            wait xschem_tools::sweeprun::busy 300
            set target [dict get [lindex [dict get $xschem_tools::sweeprun::last results] 0] measures tpd_hl]
            write $tb.opt.json "{\"version\": \"0.1.0\", \"variables\": \[{\"name\": \"wn\", \"min\": \"0.5\", \"max\": \"5\", \"scale\": \"log\"}\],
              \"goals\": \[{\"measure\": \"tpd_hl\", \"kind\": \"target\", \"value\": \"[format %.6g $target]\"}\], \"method\": \"hj\", \"max_evals\": 80}"
            set t0 [clock seconds]
            xschem_tools::opt::run
            wait xschem_tools::opt::busy 900
            if {![info exists xschem_tools::opt::last]} { say "optimize: ran" 0 [errors]; continue }
            set r [dict get $xschem_tools::opt::last result_doc]
            say "optimize: done in [dict get $r evals] candidates ([expr {[clock seconds] - $t0}] s)" \
                [expr {[dict get $r status] eq "done"}] "[dict get $r status] [errors]"
            value optimize.wn [dict get $r best x wn]
        }
    }
}
close $out
exit

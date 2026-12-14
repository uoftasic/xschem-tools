# xschem-tools: compare a testbench's measurements before and after layout. The testbench's config binds a cell
# to an extracted view (as for Simulate extracted views); this runs it twice, from xschem's own netlist (every
# cell from its schematic) and from klayout-tools' assembled deck (the bound cells from their kpex netlists),
# and shows the `meas` results side by side with the change, also saved as <netlist folder>/<stem>.compare.csv.
#
#   xschem_tools::compare::run      the testbench shown in xschem (Simulation > Compare schematic and layout)
#   xschem_tools::compare::sweep    the same over its sweep, <name>.sweep.json (Simulation > Compare schematic and
#                                   layout over the sweep): every corner and run of the sweep both ways, one row
#                                   per run and measurement, saved as <netlist folder>/<stem>.compare/compare.csv
#
# The netlist runs in xschem's netlist folder (as xschem's Simulate would), the deck in its <netlist>.kt/ folder
# (as Simulate extracted views does): their raw files are the same two files those commands write. Missing or
# stale extracted netlists are offered for extraction with kpex first (simrun::assemble).
# measures, rows, csv, sweep_rows and sweep_csv are plain Tcl and run in tclsh.

namespace eval xschem_tools::compare {
    variable busy 0
}

# -- state (plain Tcl) ----------------------------------------------------------------------------------------
# ngspice's measurement results in its output ("tpd_hl              =  6.61242e-11 targ= ..."): {name value ...}
# in order, the add-on's own xt_* left out, names in lower case (ngspice prints them so)
proc xschem_tools::compare::measures {text} {
    set out [dict create]
    foreach {- name value} [regexp -all -inline -line {^\s*([A-Za-z_][\w.]*)\s+=\s+(\S+)} $text] {
        if {[string match -nocase xt_* $name] || ![string is double -strict $value]} { continue }
        dict set out [string tolower $name] $value
    }
    return $out
}

# One row per measurement in either run: {name schematic extracted change}; a value missing in a run is "" and
# so is the change, which is in percent of the schematic value ("" when that is 0)
proc xschem_tools::compare::rows {sch ext} {
    set rows {}
    foreach name [dict keys [dict merge $sch $ext]] {
        set a [expr {[dict exists $sch $name] ? [dict get $sch $name] : {}}]
        set b [expr {[dict exists $ext $name] ? [dict get $ext $name] : {}}]
        set change {}
        if {$a ne {} && $b ne {} && $a != 0} { set change [format %+.2f [expr {100.0 * ($b - $a) / abs($a)}]] }
        lappend rows [list $name $a $b $change]
    }
    return $rows
}

proc xschem_tools::compare::csv {rows views} {
    set out "measurement,schematic,extracted ($views),change %\n"
    foreach r $rows { append out [join $r ,] \n }
    return $out
}

# The rows of a compare over a sweep: {run name schematic extracted change}, run by run in the sweep's order (`plan`
# as xschem_tools::sweep::plan gives it), then measurement by measurement as in `rows`. `sch` and `ext` map each
# corner to its deck's results as xschem_tools::sweep::measures gives them ({index {name value ...}}); a corner
# missing from one (its ngspice run failed) leaves that side empty. The add-on's own xt_* measures are left out.
proc xschem_tools::compare::sweep_rows {sw plan sch ext} {
    set out {}
    foreach p $plan {
        lassign $p corner runs
        set i 0
        foreach r $runs {
            set label [xschem_tools::sweep::label $sw $corner $r]
            if {$label eq {}} { set label $corner }
            set a [expr {[dict exists $sch $corner $i] ? [xschem_tools::sweep::shown [dict get $sch $corner $i]] : {}}]
            set b [expr {[dict exists $ext $corner $i] ? [xschem_tools::sweep::shown [dict get $ext $corner $i]] : {}}]
            foreach row [rows [lowered $a] [lowered $b]] { lappend out [list $label {*}$row] }
            incr i
        }
    }
    return $out
}

proc xschem_tools::compare::lowered {d} {
    set out [dict create]
    dict for {k v} $d { dict set out [string tolower $k] $v }
    return $out
}

proc xschem_tools::compare::sweep_csv {rows views} {
    set out "run,measurement,schematic,extracted ($views),change %\n"
    foreach r $rows { append out [join $r ,] \n }
    return $out
}

# -- in xschem ------------------------------------------------------------------------------------------------
proc xschem_tools::compare::say {ok text} { xschem_tools::layout::say $ok $text }

proc xschem_tools::compare::fail {text} {
    variable busy 0
    say 0 $text
    if {[info exists ::has_x]} {
        tk_messageBox -icon error -title "Compare schematic and layout" -parent [xschem get topwindow] -message $text
    }
}

proc xschem_tools::compare::run {} {
    variable busy
    variable state
    set what "Compare schematic and layout"
    if {$busy} { say 0 "$what: a run is going on."; return }
    if {[xschem get sch_path] ne "."} { say 0 "$what runs the top schematic: go back up to it first."; return }
    set sch [xschem get schname]
    set cfg [xschem_tools::simcfg::config_of_schematic $sch]
    if {![file exists $cfg]} {
        fail "[file tail $sch] has no [file tail $cfg]: make one with Simulation command…, then bind the cell to\
              an extracted view (cells: rc, c, cc or devices) in the file."
        return
    }
    if {[catch {xschem_tools::simcfg::read $cfg} d]} { fail $d; return }
    set views [xschem_tools::simrun::views $d]
    if {![llength $views]} {
        fail "[file tail $cfg] simulates every cell from its schematic, so there is nothing to compare. Bind the\
              cell with a layout to rc, c, cc or devices under \"cells\"."
        return
    }
    if {[xschem get netlist_type] ne "spice"} { fail "$what needs the spice netlist format."; return }
    if {![xschem_tools::simrun::blocks_current $cfg $what]} { return }
    if {[catch {xschem_tools::simrun::python_env} env]} { fail $env; return }
    if {[catch {xschem_tools::simrun::netlist $sch} net]} { fail $net; return }
    set busy 1
    set bound [join [lmap {k v} $views {set _ "$k=$v"}] {, }]
    set state [dict create cfg $cfg net $net bound $bound stem [xschem_tools::simcfg::stem $cfg]]
    say 1 "$what: 1 of 2, ngspice on the schematic netlist…"
    xschem_tools::simrun::spawn [file dirname $net] {} [list ngspice -b [file tail $net]] \
        [namespace code [list schematic_done $env]]
}

proc xschem_tools::compare::schematic_done {env code text} {
    variable state
    set log [file rootname [dict get $state net]].compare.log
    catch {set f [open $log w]; puts -nonewline $f $text; close $f}
    if {$code != 0} { fail "Compare schematic and layout: ngspice failed on the schematic netlist (exit $code); see $log"; return }
    dict set state sch [measures $text]
    dict set state sch_failed [xschem_tools::simrun::measure_failures $text]
    say 1 "Compare schematic and layout: 2 of 2, assembling the deck ([dict get $state bound])…"
    xschem_tools::simrun::assemble "Compare schematic and layout" [dict get $state net] [dict get $state cfg] $env \
        [namespace code assembled]
}

proc xschem_tools::compare::assembled {ok deck notes} {
    variable state
    if {!$ok} { fail "Compare schematic and layout: $deck"; return }
    dict set state deck $deck
    dict set state notes $notes
    say 1 "Compare schematic and layout: 2 of 2, ngspice on [file tail $deck]…"
    xschem_tools::simrun::spawn [file dirname $deck] {} [list ngspice -b [file tail $deck]] [namespace code extracted_done]
}

proc xschem_tools::compare::extracted_done {code text} {
    variable busy 0
    variable state
    variable last
    set deck [dict get $state deck]
    set log [file rootname $deck].log
    catch {set f [open $log w]; puts -nonewline $f $text; close $f}
    if {$code != 0} { fail "Compare schematic and layout: ngspice failed on the extracted deck (exit $code); see $log"; return }
    set rows [rows [dict get $state sch] [measures $text]]
    set file [file join [file dirname [dict get $state net]] [dict get $state stem].compare.csv]
    catch {set f [open $file w]; puts -nonewline $f [csv $rows [dict get $state bound]]; close $f}
    set failed [lsort -unique [concat [dict get $state sch_failed] [xschem_tools::simrun::measure_failures $text]]]
    set last [dict merge $state [dict create rows $rows csv $file failed $failed]]
    if {![llength $rows]} {
        fail "Compare schematic and layout: neither run measured anything. Add meas lines to the config's\
              \"control\" (Simulation command…)."
        return
    }
    window
    set text "Compare schematic and layout: [llength $rows] measurements; saved as [file tail $file]"
    if {[llength $failed]} { append text "; measurement failed: [join $failed {, }]" }
    if {[llength [dict get $state notes]]} { append text " ([join [dict get $state notes] {; }])" }
    say [expr {![llength $failed]}] $text
}

# The table of the last compare; over a sweep (the state has the sweep, `sw`) with a Run column first
proc xschem_tools::compare::window {} {
    variable last
    set w .xt_compare
    destroy $w
    toplevel $w
    set swept [dict exists $last sw]
    wm title $w "Schematic and layout[expr {$swept ? " over the sweep" : ""}]: [file tail [dict get $last net]]"
    catch {wm transient $w [xschem get topwindow]}
    ttk::frame $w.f -padding 6
    pack $w.f -fill both -expand 1
    set cols {measurement schematic extracted change}
    set titles [list Measurement Schematic "Extracted ([dict get $last bound])" "Change %"]
    if {$swept} { set cols [linsert $cols 0 run]; set titles [linsert $titles 0 Run] }
    ttk::treeview $w.f.t -columns $cols -show headings -height [expr {min(20, max(1, [llength [dict get $last rows]]))}] \
        -yscrollcommand [list $w.f.y set]
    ttk::scrollbar $w.f.y -command [list $w.f.t yview]
    foreach c $cols t $titles {
        $w.f.t heading $c -text $t -command [namespace code [list sort $w.f.t $c 0]]
        $w.f.t column $c -width [expr {$c in {extracted run} ? 200 : 120}] -anchor [expr {$c in {measurement run} ? "w" : "e"}]
    }
    foreach r [dict get $last rows] {
        if {$swept} { set run [lindex $r 0]; set r [lrange $r 1 end] }
        lassign $r name a b change
        set values [list $name [fmt $a] [fmt $b] $change]
        if {$swept} { set values [linsert $values 0 $run] }
        $w.f.t insert {} end -values $values
    }
    ttk::frame $w.f.b
    ttk::label $w.f.csv -text "Saved as [dict get $last csv]" -foreground gray30
    ttk::button $w.f.close -text Close -command [list destroy $w]
    pack $w.f.csv -in $w.f.b -side left
    pack $w.f.close -in $w.f.b -side right
    grid $w.f.t $w.f.y -sticky nsew
    grid $w.f.b - -sticky ew -pady {6 0}
    grid columnconfigure $w.f 0 -weight 1
    grid rowconfigure $w.f 0 -weight 1
    bind $w <Escape> [list destroy $w]
}

proc xschem_tools::compare::fmt {v} { expr {$v eq {} ? "—" : [format %.5g $v]} }

proc xschem_tools::compare::sort {tree col down} {
    set rows [lmap id [$tree children {}] {list [string map {— 1e300} [$tree set $id $col]] $id}]
    set num [expr {$col ni {measurement run}}]
    set rows [lsort {*}[expr {$num ? {-real} : {-dictionary}}] {*}[expr {$down ? {-decreasing} : {}}] -index 0 $rows]
    set i 0
    foreach r $rows { $tree move [lindex $r 1] {} $i; incr i }
    $tree heading $col -command [namespace code [list sort $tree $col [expr {!$down}]]]
}

# -- over the sweep, in xschem --------------------------------------------------------------------------------
# The sweep's decks made twice, from xschem's netlist and from klayout-tools' assembled deck, as Sweep makes them
# (xschem_tools::sweep::decks), all in <netlist folder>/<stem>.compare/ (<stem>.sch.<corner>.* and
# <stem>.ext.<corner>.*), run in parallel as Sweep runs them, then compared run by run.
proc xschem_tools::compare::sweep {} {
    variable busy
    variable state
    set what "Compare over the sweep"
    if {$busy} { say 0 "$what: a run is going on."; return }
    if {[xschem get sch_path] ne "."} { say 0 "$what runs the top schematic: go back up to it first."; return }
    lassign [xschem_tools::sweeprun::files] sch cfg swcfg
    if {![file exists $cfg]} {
        fail "[file tail $sch] has no [file tail $cfg]: make one with Simulation command…, then bind the cell to\
              an extracted view (cells: rc, c, cc or devices) in the file."
        return
    }
    if {![file exists $swcfg]} { fail "No [file tail $swcfg]: set the sweep up in Simulation > Sweep (.step)… first."; return }
    if {[catch {xschem_tools::simcfg::read $cfg} d]} { fail $d; return }
    if {[catch {xschem_tools::sweep::read $swcfg} sw]} { fail $sw; return }
    set views [xschem_tools::simrun::views $d]
    if {![llength $views]} {
        fail "[file tail $cfg] simulates every cell from its schematic, so there is nothing to compare. Bind the\
              cell with a layout to rc, c, cc or devices under \"cells\"."
        return
    }
    if {[xschem get netlist_type] ne "spice"} { fail "$what needs the spice netlist format."; return }
    if {![xschem_tools::simrun::blocks_current $cfg $what]} { return }
    if {[catch {xschem_tools::simrun::python_env} env]} { fail $env; return }
    if {[catch {xschem_tools::simrun::netlist $sch} net]} { fail $net; return }
    set stem [xschem_tools::simcfg::stem $cfg]
    set f [open $net]; set text [read $f]; close $f
    if {[catch {xschem_tools::sweep::decks $text $swcfg $cfg $stem.sch} decks]} { fail "$what: $decks"; return }
    set busy 1
    set dir [file join [file dirname $net] $stem.compare]
    file delete -force $dir
    file mkdir $dir
    set bound [join [lmap {k v} $views {set _ "$k=$v"}] {, }]
    set state [dict create cfg $cfg swcfg $swcfg net $net sw $sw plan [xschem_tools::sweep::plan $sw $d] \
        dir $dir stem $stem bound $bound left {} running 0 results [dict create sch {} ext {}] bad {} failed {} \
        t0 [clock milliseconds]]
    queue sch $decks
    say 1 "$what: assembling the deck ($bound)…"
    xschem_tools::simrun::assemble $what $net $cfg $env [namespace code sweep_assembled]
}

# Write a side's decks into the folder and queue them; `side` is sch or ext
proc xschem_tools::compare::queue {side decks} {
    variable state
    foreach {corner deck raw} $decks {
        set name "[file rootname $raw].spice"
        set f [open [file join [dict get $state dir] $name] w]; puts -nonewline $f $deck; close $f
        dict lappend state left [list $side $corner $name]
    }
}

proc xschem_tools::compare::sweep_assembled {ok deck notes} {
    variable state
    if {!$ok} { fail "Compare over the sweep: $deck"; return }
    set f [open $deck]; set text [read $f]; close $f
    if {[catch {xschem_tools::sweep::decks $text [dict get $state swcfg] [dict get $state cfg] \
            "[dict get $state stem].ext"} decks]} {
        fail "Compare over the sweep: $decks"
        return
    }
    dict set state notes $notes
    queue ext $decks
    set runs [llength [lindex [dict get $state plan] 0 1]]
    say 1 "Compare over the sweep: [expr {2 * $runs * [llength [dict get $state plan]]}] runs in\
        [llength [dict get $state left]] ngspice processes…"
    sweep_next
}

proc xschem_tools::compare::sweep_next {} {
    variable state
    while {[llength [dict get $state left]] && [dict get $state running] < [xschem_tools::sweeprun::jobs]} {
        set job [lindex [dict get $state left] 0]
        dict set state left [lrange [dict get $state left] 1 end]
        dict incr state running
        lassign $job side corner name
        xschem_tools::simrun::spawn [dict get $state dir] {} [list ngspice -b $name] \
            [namespace code [list sweep_deck_done $side $corner $name]]
    }
}

proc xschem_tools::compare::sweep_deck_done {side corner name code text} {
    variable state
    dict incr state running -1
    set f [open [file join [dict get $state dir] [file rootname $name].log] w]; puts -nonewline $f $text; close $f
    if {$code != 0} {
        dict lappend state bad "$corner [expr {$side eq "sch" ? "schematic" : "extracted"}] (see [file rootname $name].log)"
    } else {
        dict set state results $side $corner [xschem_tools::sweep::measures $text]
    }
    foreach m [xschem_tools::simrun::measure_failures $text] {
        if {![string match xt_* $m] && $m ni [dict get $state failed]} { dict lappend state failed $m }
    }
    if {[llength [dict get $state left]] || [dict get $state running]} { sweep_next; return }
    sweep_finished
}

proc xschem_tools::compare::sweep_finished {} {
    variable busy 0
    variable state
    variable last
    set res [dict get $state results]
    set rows [sweep_rows [dict get $state sw] [dict get $state plan] [dict get $res sch] [dict get $res ext]]
    set file [file join [dict get $state dir] compare.csv]
    catch {set f [open $file w]; puts -nonewline $f [sweep_csv $rows [dict get $state bound]]; close $f}
    set last [dict merge $state [dict create rows $rows csv $file]]
    set bad [dict get $state bad]
    if {![llength [concat {*}[dict values [dict get $res sch]]]] && ![llength [concat {*}[dict values [dict get $res ext]]]]} {
        fail "Compare over the sweep: no results: [expr {[llength $bad] ? [join $bad {; }] : "no run measured anything"}]"
        return
    }
    if {![llength $rows]} {
        fail "Compare over the sweep: no run measured anything. Add meas lines to the config's \"control\"\
              (Simulation command…)."
        return
    }
    window
    set secs [format %.1f [expr {([clock milliseconds] - [dict get $state t0]) / 1000.0}]]
    set text "Compare over the sweep: [llength $rows] rows in $secs s; saved as\
        [file tail [dict get $state dir]]/[file tail $file]"
    if {[llength $bad]} { append text "; no results for [join $bad {, }]" }
    set failed [dict get $state failed]
    if {[llength $failed]} { append text "; measurement failed in some runs: [join $failed {, }]" }
    if {[llength [dict get $state notes]]} { append text " ([join [dict get $state notes] {; }])" }
    say [expr {![llength $bad] && ![llength $failed]}] $text
}

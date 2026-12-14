# xschem-tools: compare a testbench's measurements before and after layout. The testbench's config binds a cell
# to an extracted view (as for Simulate extracted views); this runs it twice, from xschem's own netlist (every
# cell from its schematic) and from klayout-tools' assembled deck (the bound cells from their kpex netlists),
# and shows the `meas` results side by side with the change, also saved as <netlist folder>/<stem>.compare.csv.
#
#   xschem_tools::compare::run      the testbench shown in xschem (Simulation > Compare schematic and layout)
#
# The netlist runs in xschem's netlist folder (as xschem's Simulate would), the deck in its <netlist>.kt/ folder
# (as Simulate extracted views does): their raw files are the same two files those commands write. Missing or
# stale extracted netlists are offered for extraction with kpex first (simrun::assemble).
# measures, rows and csv are plain Tcl and run in tclsh.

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

proc xschem_tools::compare::window {} {
    variable last
    set w .xt_compare
    destroy $w
    toplevel $w
    wm title $w "Schematic and layout: [file tail [dict get $last net]]"
    catch {wm transient $w [xschem get topwindow]}
    ttk::frame $w.f -padding 6
    pack $w.f -fill both -expand 1
    set cols {measurement schematic extracted change}
    ttk::treeview $w.f.t -columns $cols -show headings -height [expr {min(20, max(1, [llength [dict get $last rows]]))}]
    foreach c $cols t [list Measurement Schematic "Extracted ([dict get $last bound])" "Change %"] {
        $w.f.t heading $c -text $t -command [namespace code [list sort $w.f.t $c 0]]
        $w.f.t column $c -width [expr {$c eq "extracted" ? 200 : 120}] -anchor [expr {$c eq "measurement" ? "w" : "e"}]
    }
    foreach r [dict get $last rows] {
        lassign $r name a b change
        $w.f.t insert {} end -values [list $name [fmt $a] [fmt $b] $change]
    }
    ttk::label $w.f.csv -text "Saved as [dict get $last csv]" -foreground gray30
    ttk::button $w.f.close -text Close -command [list destroy $w]
    grid $w.f.t - -sticky nsew
    grid $w.f.csv $w.f.close -sticky w -pady {6 0}
    grid configure $w.f.close -sticky e
    grid columnconfigure $w.f 0 -weight 1
    grid rowconfigure $w.f 0 -weight 1
    bind $w <Escape> [list destroy $w]
}

proc xschem_tools::compare::fmt {v} { expr {$v eq {} ? "—" : [format %.5g $v]} }

proc xschem_tools::compare::sort {tree col down} {
    set rows [lmap id [$tree children {}] {list [string map {— 1e300} [$tree set $id $col]] $id}]
    set num [expr {$col ne "measurement"}]
    set rows [lsort {*}[expr {$num ? {-real} : {-dictionary}}] {*}[expr {$down ? {-decreasing} : {}}] -index 0 $rows]
    set i 0
    foreach r $rows { $tree move [lindex $r 1] {} $i; incr i }
    $tree heading $col -command [namespace code [list sort $tree $col [expr {!$down}]]]
}

# The add-on's side of the messages (tcl/layout.tcl), in tclsh, against tests/contract/kt_listener.py on
# $KT_LAYOUT_PORT. Prints one line per request: "<name> <status> <ok> <text>", text as the status bar shows it.
source [file join [file dirname [info script]] .. .. tcl layout.tcl]
proc done {name status reply} {
    lassign [xschem_tools::layout::describe $name $status $reply] ok text
    set type [expr {$status eq "ok" ? [dict get $reply type] : "-"}]
    puts [list $name $status $type $ok [string length $text] $text]
    set ::done 1
}
proc ask {name type args} {
    set ::done 0
    xschem_tools::layout::request [xschem_tools::layout::message $type {*}$args] [list done $name]
    vwait ::done
}
ask ping ping
ask select select_instances schematic /p/top.sch instances {M1 x2[1]/M1 missing7}
ask clear select_instances schematic /p/top.sch instances {}
ask push push_to_layout schematic /p/top.sch
ask unlinked select_instances schematic /p/unlinked.sch instances M1
ask long select_instances schematic /p/long.sch instances M1

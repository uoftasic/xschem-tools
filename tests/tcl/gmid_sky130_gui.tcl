# Run inside xschem (GUI, under Xvfb) by tests/test_gmid.sh, with tests/gmid/tb_gmid_sky130.sch open (PDK=sky130A,
# no gm/ID tables yet) and the add-on loaded through the project's xschemrc. The readout offers to make each
# table (answered yes; XT_TECHSWEEP_QUICK makes a coarse one), then shows the readout and its chart.
# Writes "ok|FAIL name" lines to $::env(OUT), then exits.
set out [open $::env(OUT) w]
proc say {name ok} { puts $::out "[expr {$ok ? "ok  " : "FAIL"}] $name"; flush $::out }
proc tk_messageBox {args} {
    lappend ::boxes [dict get $args -message]
    return [expr {[dict exists $args -type] && [dict get $args -type] eq "yesno" ? $::answer : "ok"}]
}
set ::boxes {}
set ::answer yes
proc near {a b tol} { expr {abs($a - $b) <= $tol * abs($b)} }
proc wait_making {secs} {
    set t0 [clock seconds]
    while {$xschem_tools::gmid::making && [clock seconds] - $t0 < $secs} { after 200; update }
}

xschem_tools::simcfg::apply [pwd]/tb_gmid_sky130.sim.json
xschem save
set net [xschem_tools::simrun::netlist [xschem get schname]]
catch {exec sh -c "cd [file dirname $net] && ngspice -b [file tail $net]" 2>@1} ng
foreach {dev key} {M1 xm1.msky130_fd_pr__nfet_01v8 M2 xm2.msky130_fd_pr__pfet_01v8} {
    regexp "@m\\.[string map {. \\.} $key]\\\[id\\\] = (\\S+)" $ng -> sim($dev)
}
say "ngspice ran the op" [expr {[info exists sim(M1)] && [info exists sim(M2)]}]

# no table: answered no, nothing is made and the reason is on the status bar
set ::answer no
xschem unselect_all
xschem select instance M1
xschem_tools::gmid::show
say "no nfet_01v8 table: asks whether to make it, naming the folder" \
    [string match "*No gm/ID table for nfet_01v8 yet*Make it now?*[pwd]/gmid/nfet_01v8.mat*" [lindex $::boxes end]]
say "answered no: nothing is made" [expr {!$xschem_tools::gmid::making && ![file exists gmid/nfet_01v8.mat]}]

set ::answer yes
foreach {dev model} {M1 nfet_01v8 M2 pfet_01v8} {
    set ::boxes {}
    xschem unselect_all
    xschem select instance $dev
    set t0 [clock seconds]
    catch {unset xschem_tools::gmid::last}
    xschem_tools::gmid::show
    wait_making 300
    say "$dev: the $model table is made in gmid/ ([expr {[clock seconds] - $t0}] s), then the readout opens" \
        [expr {[file exists gmid/$model.mat] && [winfo exists .xt_gmid] && [info exists xschem_tools::gmid::last]
               && [llength $::boxes] == 1}]
    if {[llength $::boxes] > 1} { puts $::out "     box: [lindex $::boxes end]" }
    if {![info exists xschem_tools::gmid::last]} continue
    set a [dict get $xschem_tools::gmid::last answer]
    say "$dev: the table's ID is ngspice's within 1% ([format %.4g [dict get $a id]] vs [format %.4g [expr {abs($sim($dev))}]])" \
        [near [dict get $a id] [expr {abs($sim($dev))}] 0.01]
    set c .xt_gmid.f.chart
    say "$dev: the chart has the fT and ID/W curves and the operating point on both" \
        [expr {[winfo exists $c] && [llength [$c find withtag curve_ft]] && [llength [$c find withtag curve_id_w]]
               && [llength [$c find withtag op_ft]] && [llength [$c find withtag op_id_w]]}]
    if {[info exists ::env(SHOTS)]} {
        update; after 1000; update; raise .xt_gmid; update
        exec xwd -silent -id [wm frame .xt_gmid] -out $::env(SHOTS)/gmid-chart-$model.xwd
    }
}
# a second look uses the table made before: no question
set ::boxes {}
xschem unselect_all
xschem select instance M1
xschem_tools::gmid::show
say "the table is found the next time, no question" [expr {![llength $::boxes] && [winfo exists .xt_gmid]}]
close $out
exit

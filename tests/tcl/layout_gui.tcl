# Run inside xschem (GUI, under Xvfb) by tests/test_layout.sh with tests/probe/top.sch open and the stand-in
# listener (tests/probe/mock_klayout.py) on $KT_LAYOUT_PORT. Writes "ok/FAIL name" lines to $::env(OUT), and
# "SENT <what>" lines naming what was just sent, so the shell can check the listener's log; then exits.
set out [open $::env(OUT) w]
proc bgerror {msg} { puts $::out "FAIL error: $msg"; flush $::out }
proc say {name ok} { puts $::out "[expr {$ok ? "ok  " : "FAIL"}] $name"; flush $::out }
proc mark {what} { puts $::out "SENT $what"; flush $::out }
# What the status bar showed last, read from the label right after each say. Reading the label later is not
# enough: in a fresh container the first window update can block for about 15 s (font cache), long enough for
# say's own 15 s timer to clear the label before the test looks.
set ::shown {}
proc ::xt_said {args} { if {[catch {.statusbar.xt cget -text} ::shown]} { set ::shown {} } }
trace add execution xschem_tools::layout::say leave ::xt_said
proc status {} { return $::shown }
# wait (without blocking xschem) until the status label says something new
proc wait_status {{pattern *} {ms 15000}} {
    set t0 [clock milliseconds]
    while {([status] eq {} || ![string match $pattern [status]]) && [clock milliseconds] - $t0 < $ms} {
        update; after 20
    }
    return [status]
}
# say, with the status text in the name when it doesn't match
proc expect_status {name pattern} {
    set s [wait_status $pattern]
    set why "status: \"$s\", last say: [expr {[info exists xschem_tools::layout::last] ? $xschem_tools::layout::last : {none}}]"
    say [expr {[string match $pattern $s] ? $name : "$name ($why)"}] [string match $pattern $s]
}
proc clear {} { set ::shown {}; if {[winfo exists .statusbar.xt]} { .statusbar.xt configure -text {} } }
proc key {ev} { focus -force .drw; update; event generate .drw $ev -x 300 -y 300 -when tail; update }

set bar .menubar.xt_layout
say "the Layout menu has its entries" [expr {[$bar entrycget 0 -label] eq "Show selection in layout" &&
    [$bar entrycget 1 -label] eq "Push to layout (saves first)" && [$bar entrycget 3 -label] eq "Check KLayout connection"}]

# ping from the menu
$bar invoke 3
expect_status "Check KLayout connection: listening" "KLayout is listening*klayout-tools*"
mark ping

# show: devices, a vector device, a vector block; labels and pins are left out
clear
foreach i {M1 {M5[1:0]} {x2[1:0]} l1 p1} { xschem select instance $i }
set t0 [clock milliseconds]
key <Control-Shift-Key-L>
say "Ctrl-Shift-L returns at once (no waiting on the socket)" [expr {[clock milliseconds] - $t0 < 500}]
expect_status "the reply is shown: found and missing" "Show in layout: 3 shown in top (top.gds); not in the layout: M5\\\[0\\\], x2\\\[0\\\]."
mark show_top

# inside bit 1 of x2[1:0]: paths start at the top
clear
xschem unselect_all; xschem select instance {x2[1:0]}; xschem descend 1
xschem select instance M1
$bar invoke 0
wait_status
mark show_inside
say "push is refused inside a sub-schematic" [expr {[clear; xschem_tools::layout::push; status] eq "Push to layout sends the top schematic: go back up to it first."}]
xschem go_back

# push: saves first
xschem setprop instance M1 W 2
say "the schematic has unsaved changes" [expr {[xschem get modified] == 1}]
clear
$bar invoke 1
set s [wait_status "Saved top.sch; Push to layout: KLayout is updating*"]
say "push saves, then KLayout updates ($s)" [expr {[xschem get modified] == 0 && [string match "Saved top.sch; Push to layout: KLayout is updating*" $s]}]
mark push
set f [open [xschem get schname] r]; set text [read $f]; close $f
say "the file on disk has the change" [regexp {name=M1 L=0.15 W=2 } $text]

# a testbench is not pushed
xschem instance code_shown.sym 0 -600 0 0 {name=SIMCMD value=".control\nop\n.endc"}
clear; xschem_tools::layout::push
say "push is refused on a testbench" [string match "This is a testbench*" [status]]

# KLayout not listening: one message, no waiting
set env(KT_LAYOUT_PORT) $::env(DEAD_PORT)
clear
set t0 [clock milliseconds]
xschem_tools::layout::ping
say "not listening: returns at once" [expr {[clock milliseconds] - $t0 < 500}]
expect_status "not listening: says so" "KLayout is not listening on port $::env(DEAD_PORT): open the layout*"

# a listener that never answers: the reply times out after 2 s, xschem stays responsive meanwhile
set env(KT_LAYOUT_PORT) $::env(SILENT_PORT)
clear
xschem_tools::layout::ping
set ticks 0; set t0 [clock milliseconds]
while {[status] eq {} && [clock milliseconds] - $t0 < 4000} { update; incr ticks; after 20 }
set dt [expr {[clock milliseconds] - $t0}]
say "silent listener: times out after about 2 s ($dt ms)" [expr {$dt >= 1800 && $dt < 3500 && [string match "*did not answer*" [status]]}]
say "silent listener: xschem kept handling events ($ticks)" [expr {$ticks > 40}]
close $out
exit

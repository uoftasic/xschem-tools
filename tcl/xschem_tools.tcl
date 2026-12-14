# xschem-tools: code that runs after xschem's startup (contract/environment.md, rule 5).
# Added to tcl_files by xschemrc.snippet. xschem also sources it in batch (-x), where has_x is not set:
# return there. The schematic named on the command line is not loaded yet when this runs.

# plain procs, usable in batch too
namespace eval xschem_tools {}
set ::xschem_tools::dir [file dirname [file normalize [info script]]]
source [file join $::xschem_tools::dir simcfg.tcl]
source [file join $::xschem_tools::dir simdlg.tcl]
if {![namespace exists xschem_tools::keys]} { source [file join $::xschem_tools::dir keys.tcl] }
source [file join $::xschem_tools::dir layout.tcl]
source [file join $::xschem_tools::dir simrun.tcl]
source [file join $::xschem_tools::dir sweep.tcl]
source [file join $::xschem_tools::dir sweeprun.tcl]
source [file join $::xschem_tools::dir gmid.tcl]
source [file join $::xschem_tools::dir pvt.tcl]
source [file join $::xschem_tools::dir opt.tcl]
source [file join $::xschem_tools::dir compare.tcl]

if {![info exists ::has_x]} {return}

# Cross-probing (contract/environment.md, messages.md section 1): KLayout sends Tcl commands to xschem's Tcl
# server. xschem's own server (set xschem_listen_port) listens on every interface, so any host that can reach
# the port can run commands in xschem. The add-on opens the server on 127.0.0.1 only, with xschem's own
# connection handler (xschem_server), so what it accepts and answers is xschem's. It stays off with
# `set xschem_tools_tcl_server 0` in the rc, and when the rc sets xschem_listen_port (xschem's server then).
# Returns the server channel, or {} when there is none.
proc xschem_tools::tcl_server {} {
    variable server
    if {[info exists server]} { return $server }
    if {[info exists ::xschem_tools_tcl_server] && [string is false -strict $::xschem_tools_tcl_server]} { return {} }
    if {[info exists ::xschem_listen_port] && $::xschem_listen_port ne {}} { return {} }
    set port 2021
    if {[info exists ::env(KT_XSCHEM_PORT)] && $::env(KT_XSCHEM_PORT) ne {}} { set port $::env(KT_XSCHEM_PORT) }
    if {[catch {socket -server xschem_server -myaddr 127.0.0.1 $port} chan]} {
        puts stderr "xschem-tools: no Tcl server for cross-probing on 127.0.0.1:$port: $chan"
        return {}
    }
    set server $chan
}
xschem_tools::tcl_server

# Simulation menu: the simulation-command dialog, Simulate extracted views (tcl/simrun.tcl), Sweep
# (tcl/sweeprun.tcl), gm/ID (tcl/gmid.tcl), PVT results (tcl/pvt.tcl), Optimize (tcl/opt.tcl) and Compare
# schematic and layout, once or over the sweep (tcl/compare.tcl), in the main
# window now and in windows opened later (tcl/keys.tcl calls this as xschem sets them up).
proc xschem_tools::add_menus {{top .}} {
    set m [expr {$top eq "." ? "" : $top}].menubar.simulation
    if {![winfo exists $m] || ![catch {$m index "Simulation command…"}]} { return }
    set acc [dict get {free Ctrl+Shift+D ltspice A none {}} [xschem_tools::keys::mode]]
    $m insert 0 command -label "Simulation command…" -command xschem_tools::simdlg::open -accelerator $acc
    $m insert 1 command -label "Simulate extracted views" -command xschem_tools::simrun::extracted
    $m insert 2 command -label "Sweep (.step)…" -command xschem_tools::sweeprun::dialog
    set acc [expr {[xschem_tools::keys::mode] eq "none" ? "" : "Ctrl+Shift+G"}]
    $m insert 3 command -label "gm/ID of selected transistor" -command xschem_tools::gmid::show -accelerator $acc
    $m insert 4 command -label "Open PVT results…" -command xschem_tools::pvt::open_results
    $m insert 5 command -label "Optimize…" -command xschem_tools::opt::dialog
    $m insert 6 command -label "Compare schematic and layout" -command xschem_tools::compare::run
    $m insert 7 command -label "Compare schematic and layout over the sweep" -command xschem_tools::compare::sweep
    $m insert 8 separator
    # Layout menu, before Help: cross-probing with KLayout (tcl/layout.tcl)
    set bar [expr {$top eq "." ? "" : $top}].menubar
    if {![winfo exists $bar.xt_layout]} {
        menu $bar.xt_layout -tearoff 0
        $bar insert Help cascade -label Layout -menu $bar.xt_layout
        set acc [expr {[xschem_tools::keys::mode] eq "none" ? "" : "Ctrl+Shift+L"}]
        $bar.xt_layout add command -label "Show selection in layout" -accelerator $acc \
            -command xschem_tools::layout::show_selection
        $bar.xt_layout add command -label "Push to layout (saves first)" -command xschem_tools::layout::push
        $bar.xt_layout add separator
        $bar.xt_layout add command -label "Check KLayout connection" -command xschem_tools::layout::ping
    }
}
xschem_tools::add_menus

# hotkeys that run add-on code (tcl/keys.tcl); the remaps were set in replace_key by xschemrc.snippet
xschem_tools::keys::bind_windows

#!/usr/bin/env bash
# Simulate extracted views (tcl/simrun.tcl): its state in tclsh, then in xschem under Xvfb on a testbench whose
# config binds inv to rc, with a stand-in kpex netlist (klayout-tools assembles the deck, ngspice runs it).
#   tests/test_simrun.sh     (the xschem parts skip without xschem, xvfb-run, ngspice or klayout-tools)
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tests/lib.sh"
fix=$here/contract/fixtures
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
tcl() { printf 'source %s/tcl/simcfg.tcl\nsource %s/tcl/simrun.tcl\n%s\n' "$here" "$here" "$1" | tclsh 2>&1; }
eq() { check "$1" "[ \"\$(tcl '$2')\" = '$3' ]"; }

eq "views: none in the fixture (all schematic)" \
  "puts [xschem_tools::simrun::views [xschem_tools::simcfg::read $fix/sch/tb_inv.sim.json]]" ""
eq "views: cells and instances bound to extracted views" \
  "puts [xschem_tools::simrun::views {default schematic cells {inv rc buf schematic} instances {X1.XOTA cc}}]" \
  "cells.inv rc instances.X1.XOTA cc"
eq "views: an extracted default" "puts [xschem_tools::simrun::views {default devices}]" "default devices"
eq "raw file: output.raw" "puts [xschem_tools::simrun::raw_file /a/tb.sim.json {output {raw x.raw}}]" x.raw
eq "raw file: <stem>.raw" "puts [xschem_tools::simrun::raw_file /a/tb.sim.json {}]" tb.raw
eq "load: the first tran, ac or dc" \
  "puts [xschem_tools::simrun::load_plan {analyses {{type op} {type ac} {type tran}}}]" "raw_read ac"
eq "load: op alone is annotated" \
  "puts [xschem_tools::simrun::load_plan {analyses {{type op} {type noise}}}]" annotate_op
eq "deck-only output: the deck, then the notes" \
  "puts [xschem_tools::simrun::deck_of \"/n/tb.spice.kt/tb.schematic.spice\nnote: inv: stale\n\"]" \
  "/n/tb.spice.kt/tb.schematic.spice {{inv: stale}}"
check "failed measurements: named from ngspice's output, each once, internal ones too" \
  "[ \"\$(tcl 'puts [xschem_tools::simrun::measure_failures \"a0 = 1\nError: measure  ugbw  when(WHEN) : out of interval\n meas ac ugbw when vdb(vout)=0 failed!\n meas tran t2 when v(x)=1 failed!\nt1 = 2\"]')\" = 'ugbw t2' ]"
eq "failed measurements: none in a clean run" "puts [llength [xschem_tools::simrun::measure_failures \"a0 = 1\nt1 = 2\n\"]]" 0
eq "extraction: a missing netlist (assembly failed)" \
  "puts [xschem_tools::simrun::needs_extraction 1 {error: inv: no rc netlist (/p/inv.gds.kt/pex/inv_RC.spice); extract it (Verify > Extract parasitics, or extract=True)} {}]" \
  "missing {{inv: no rc netlist (/p/inv.gds.kt/pex/inv_RC.spice); extract it (Verify > Extract parasitics, or extract=True)}}"
eq "extraction: a stale netlist (a note)" \
  "puts [xschem_tools::simrun::needs_extraction 0 {} {{inv: the rc netlist is older than /p/inv.gds} {other note}}]" \
  "stale {{inv: the rc netlist is older than /p/inv.gds}}"
eq "extraction: nothing to do (another note)" \
  "puts [llength [xschem_tools::simrun::needs_extraction 0 {} {{x2: extracted c from a.gds}}]]" 0
eq "extraction: nothing to do (another error)" \
  "puts [llength [xschem_tools::simrun::needs_extraction 1 {error: inv: no layout for its rc view} {}]]" 0
eq "extraction: --deck-only, and --extract only when asked" \
  "puts [lrange [xschem_tools::simrun::assemble_cmd n.spice c.json 0] 6 end]/[lrange [xschem_tools::simrun::assemble_cmd n.spice c.json 1] 6 end]" \
  "--deck-only/--deck-only --extract"
eq "compare: measurements from ngspice's output, xt_* and non-numbers left out" \
  "source $here/tcl/compare.tcl; puts [xschem_tools::compare::measures \"tpd_hl              =  6.6e-11 targ=  1.1e-09 trig=  1.0e-09\nxt_hi0 = 1.8\nA0 = 38.7\nfoo = bar\n\"]" \
  "tpd_hl 6.6e-11 a0 38.7"
eq "compare: rows with the change in percent; missing values empty" \
  "source $here/tcl/compare.tcl; puts [xschem_tools::compare::rows {a 2 b 1 z 0} {a 2.5 c 3 z 1}]" \
  "{a 2 2.5 +25.00} {b 1 {} {}} {z 0 1 {}} {c {} 3 {}}"
eq "compare: the CSV" \
  "source $here/tcl/compare.tcl; puts -nonewline [xschem_tools::compare::csv {{a 2 2.5 +25.00} {b 1 {} {}}} cells.inv=rc]" \
  "measurement,schematic,extracted (cells.inv=rc),change %
a,2,2.5,+25.00
b,1,,"
sweepsrc="source $here/tcl/sweep.tcl; source $here/tcl/compare.tcl"
sw='{axes {{type corner values {tt ss}} {type temperature values {27 85}}}}'
plan='{tt {{temperature 27} {temperature 85}}} {ss {{temperature 27} {temperature 85}}}'
eq "compare over the sweep: one row per run and measurement, labelled as Sweep labels the run; xt_* left out" \
  "$sweepsrc; puts [xschem_tools::compare::sweep_rows $sw {$plan} {tt {0 {t 1 xt_hi0 2} 1 {t 2}} ss {0 {T 4} 1 {t 5}}} {tt {0 {t 1.1} 1 {t 2.2}} ss {0 {t 4} 1 {}}}]" \
  "{{tt 27°C} t 1 1.1 +10.00} {{tt 85°C} t 2 2.2 +10.00} {{ss 27°C} t 4 4 +0.00} {{ss 85°C} t 5 {} {}}"
eq "compare over the sweep: a corner whose run failed on one side leaves that side empty" \
  "$sweepsrc; puts [xschem_tools::compare::sweep_rows $sw {$plan} {tt {0 {t 1} 1 {t 2}}} {}]" \
  "{{tt 27°C} t 1 {} {}} {{tt 85°C} t 2 {} {}}"
eq "compare over the sweep: the CSV" \
  "$sweepsrc; puts -nonewline [xschem_tools::compare::sweep_csv {{{tt 27°C} t 1 1.1 +10.00}} cells.inv=rc]" \
  "run,measurement,schematic,extracted (cells.inv=rc),change %
tt 27°C,t,1,1.1,+10.00"
# the .spiceinit check: a fake PDK_ROOT with an IHP folder, a home, a project folder
ini=$work/ini; mkdir -p "$ini/pdks/ihp-sg13g2/libs.tech/ngspice" "$ini/pdks/sky130A/libs.tech/ngspice" "$ini/home" "$ini/proj" "$ini/empty"
echo 'osdi x.osdi' > "$ini/pdks/ihp-sg13g2/libs.tech/ngspice/.spiceinit"
note() {   # note <PDK> <SPICE_USERINIT_DIR> <dir>
  printf 'source %s/tcl/simcfg.tcl\nsource %s/tcl/simrun.tcl\nputs [xschem_tools::simrun::init_note [list %s]]\n' "$here" "$here" "$3" |
    env PDK="$1" PDK_ROOT="$ini/pdks" SPICE_USERINIT_DIR="$2" HOME="$ini/home" tclsh 2>&1
}
printf '* sky130\nset ngbehavior=hsa     ; nf as other simulators\n' > "$ini/home/.spiceinit"
check "spiceinit: sky130A, the home's has ngbehavior=hsa (sak-pdk sky130A in the image): no note" \
  "[ -z \"\$(note sky130A '$ini/pdks/sky130A/libs.tech/ngspice' '$ini/empty')\" ]"
check "spiceinit: another PDK than sky130: no note" "[ -z \"\$(note ihp-sg13g2 '$ini/pdks/ihp-sg13g2/libs.tech/ngspice' '$ini/empty')\" ]"
check "spiceinit: SPICE_USERINIT_DIR still IHP's (export PDK=sky130A alone): names it, says sak-pdk" \
  "note sky130A '$ini/pdks/ihp-sg13g2/libs.tech/ngspice' '$ini/empty' | grep -qx 'ngspice reads $ini/pdks/ihp-sg13g2/libs.tech/ngspice/.spiceinit without .set ngbehavior=hsa., so sky130 transistors with nf > 1 simulate wrong: SPICE_USERINIT_DIR is another PDK.s folder: run .sak-pdk sky130A.'"
echo '* project init' > "$ini/proj/.spiceinit"
check "spiceinit: a .spiceinit in the run's folder wins over the home's: names it" \
  "note sky130A '$ini/pdks/sky130A/libs.tech/ngspice' '$ini/empty $ini/proj' | grep -q 'reads $ini/proj/.spiceinit without.*add the line .set ngbehavior=hsa. to $ini/proj/.spiceinit\$'"
printf '* set ngbehavior=hsa\n' > "$ini/home/.spiceinit"
check "spiceinit: a commented-out setting counts as none" \
  "note sky130A '$ini/pdks/sky130A/libs.tech/ngspice' '$ini/empty' | grep -q 'reads $ini/home/.spiceinit without'"
rm "$ini/home/.spiceinit"
check "spiceinit: no .spiceinit anywhere: says to add the line to ~/.spiceinit" \
  "note sky130A '$ini/pdks/sky130A/libs.tech/ngspice' '$ini/empty' | grep -q 'reads no .spiceinit without.*to ~/.spiceinit\$'"
mkdir -p "$work/kt/python/klayout_tools/sim"; touch "$work/kt/python/klayout_tools/sim/__main__.py"
check "klayout-tools: \$KLAYOUT_TOOLS first" \
  "[ \"\$(KLAYOUT_TOOLS=$work/kt tcl 'puts [xschem_tools::simrun::python_path]')\" = '$work/kt/python' ]"
mkdir -p "$work/KLayout data/salt"
ln -s "$work/kt" "$work/KLayout data/salt/klayout-tools"
check "klayout-tools: custom KLayout data folder" \
  "[ \"\$(KLAYOUT_TOOLS= KLAYOUT_HOME='$work/KLayout data' tcl 'puts [xschem_tools::simrun::python_path]')\" = '$work/kt/python' ]"

for t in xschem xvfb-run ngspice; do
  command -v $t >/dev/null || { skip "xschem parts: no $t"; finish; }
done
kt=$(tcl 'puts [xschem_tools::simrun::python_path]')
[ -n "$kt" ] || { skip "xschem parts: klayout-tools not found"; finish; }

# a project like a user's, its xschemrc hooked; inv has a layout and a stand-in kpex RC netlist
proj=$work/proj; mkdir "$proj"
cp "$fix"/sch/inv.sch "$fix"/sch/inv.sym "$fix"/sch/tb_inv.sch "$proj/"
printf 'source $env(PDK_ROOT)/$env(PDK)/libs.tech/xschem/xschemrc\nappend XSCHEM_LIBRARY_PATH :[pwd]\n' \
  > "$proj/xschemrc"
XSCHEM_TOOLS=$here "$here/scripts/hook-xschemrc.sh" "$proj/xschemrc" >/dev/null
touch "$proj/inv.gds"; mkdir -p "$proj/inv.gds.kt/pex"
cat > "$proj/inv.gds.kt/pex/inv_RC.spice" <<'EOF'
* stand-in for kpex's RC netlist of inv
.subckt inv in out vdd vss
XM1 out in vss vss sky130_fd_pr__nfet_01v8 L=0.15 W=1 nf=1
XM2 out in vdd vdd sky130_fd_pr__pfet_01v8 L=0.15 W=2 nf=1
C1 out vss 5f
.ends
EOF
export PDK=sky130A PDK_ROOT=${PDK_ROOT:-/foss/pdks} XSCHEM_TOOLS=$here
# the inverter needs no .spiceinit, and the container's (IHP's) would fail with PDK=sky130A. ngspice falls back to
# ~/.spiceinit when this folder has none, so it gets one that sets nothing.
export SPICE_USERINIT_DIR=$work/init; mkdir -p "$work/init"; echo '* no PDK init' > "$work/init/.spiceinit"
gui() {   # gui <mode>
  rm -f "$work/out"
  (cd "$proj" && MODE=$1 OUT=$work/out timeout 120 xvfb-run -a -s "-screen 0 1600x1000x24" \
     xschem -q --command "source $here/tests/tcl/simrun_gui.tcl" tb_inv.sch >"$work/gui.log" 2>&1)
  if [ -s "$work/out" ]; then cat "$work/out"; else echo "FAIL xschem ($1) gave no results"; tail -5 "$work/gui.log"; fi
}
cp "$fix/sch/tb_inv.sim.json" "$proj/"
res=$(gui schematic); echo "$res"; echo "$res" | grep -q '^FAIL' && fail=1
python3 - "$proj/tb_inv.sim.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["cells"] = {"inv": "rc"}
json.dump(d, open(sys.argv[1], "w"), indent=2)
PY
res=$(gui extracted); echo "$res"; echo "$res" | grep -q '^FAIL' && fail=1
res=$(gui compare); echo "$res"; echo "$res" | grep -q '^FAIL' && fail=1
echo '{"version": "0.1.0", "axes": [{"type": "corner", "values": ["tt", "ss"]}, {"type": "temperature", "values": [27, 85]}]}' \
  > "$proj/tb_inv.sweep.json"
res=$(gui compare_sweep); echo "$res"; echo "$res" | grep -q '^FAIL' && fail=1
rm "$proj/tb_inv.sweep.json"
# the layout newer than its extracted netlist, then no extracted netlist at all
touch -d '1 hour ago' "$proj/inv.gds.kt/pex/inv_RC.spice"; touch "$proj/inv.gds"
res=$(gui stale); echo "$res"; echo "$res" | grep -q '^FAIL' && fail=1
echo '{"version": "0.1.0", "axes": [{"type": "corner", "values": ["tt", "ss"]}]}' > "$proj/tb_inv.sweep.json"
res=$(gui pvt_stale); echo "$res"; echo "$res" | grep -q '^FAIL' && fail=1
mv "$proj/inv.gds.kt/pex/inv_RC.spice" "$work/"
res=$(gui pvt_missing); echo "$res"; echo "$res" | grep -q '^FAIL' && fail=1
rm "$proj/tb_inv.sweep.json"
res=$(gui missing); echo "$res"; echo "$res" | grep -q '^FAIL' && fail=1
mv "$work/inv_RC.spice" "$proj/inv.gds.kt/pex/"
finish

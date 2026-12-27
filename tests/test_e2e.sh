#!/usr/bin/env bash
# End to end on sky130A, in xschem under Xvfb, as a student would run it, with the numbers checked against
# tests/e2e/golden.json (each with a tolerance):
#   inverter (tests/e2e/tb_inv.sch): Simulate, a 12-condition sweep (tt/ss/ff x -40/125 °C x VDD 1.62/1.98),
#     the same conditions as a PVT batch through klayout-tools (and within 0.5% of the sweep), and Optimize
#     back to wn = 2 from wn = 1;
#   OTA (klayout-tools' designs/ota5t/sky130A with tests/e2e/tb_ota.sch): Simulate (op, ac, tran), Simulate
#     extracted views with the RC view of its layout (kpex, extracted when the add-on offers it), Compare
#     schematic and layout, and the same over a tt/ss sweep.
#   tests/test_e2e.sh       E2E_ONLY=inv|ota       UPDATE_GOLDEN=1 (rewrite golden.json from this run)
# Needs xschem, Xvfb, ngspice, sky130A, PyOPUS and klayout-tools (KLAYOUT_TOOLS or the usual places); skips without.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tests/lib.sh"
e2e=$here/tests/e2e
work=$(mktemp -d); [ -n "${KEEP:-}" ] && echo "work: $work" || trap 'rm -rf "$work"' EXIT
fail=0
export PDK=sky130A PDK_ROOT=${PDK_ROOT:-/foss/pdks} XSCHEM_TOOLS=$here
for t in xschem xvfb-run ngspice; do command -v $t >/dev/null || { skip "end to end: no $t"; finish; }; done
[ -r "$PDK_ROOT/sky130A/libs.tech/xschem/xschemrc" ] || { skip "end to end: no sky130A in $PDK_ROOT"; finish; }
kt=$(printf 'source %s/tcl/simcfg.tcl\nsource %s/tcl/simrun.tcl\nputs [xschem_tools::simrun::python_path]\n' "$here" "$here" | tclsh)
[ -n "$kt" ] || { skip "end to end: klayout-tools not found"; finish; }
export KLAYOUT_TOOLS=$(dirname "$kt")
# the sky130A .spiceinit a user of the container has with PDK=sky130A (ngbehavior=hsa: without it ngspice reads
# W with nf > 1 differently, and the OTA's schematic gain comes out 0.8 dB low). ngspice falls back to
# ~/.spiceinit when this folder has none, so it is always filled.
export SPICE_USERINIT_DIR=$work/init; mkdir -p "$work/init"
cp "$PDK_ROOT/sky130A/libs.tech/ngspice/spinit" "$work/init/.spiceinit"

project() {   # project <folder>: an xschemrc with the PDK, the folder in the library path, results in simulations/
  mkdir -p "$1"
  printf 'source $env(PDK_ROOT)/$env(PDK)/libs.tech/xschem/xschemrc\nappend XSCHEM_LIBRARY_PATH :[pwd]\nset netlist_dir [pwd]/simulations\n' > "$1/xschemrc"
  "$here/scripts/hook-xschemrc.sh" "$1/xschemrc" >/dev/null
}
run() {       # run <name> <folder> <testbench> <steps> <timeout s>
  local name=$1 dir=$2 tb=$3 steps=$4 secs=$5
  (cd "$dir" && E2E="$steps" OUT=$work/$name.out timeout "$secs" xvfb-run -a -s "-screen 0 1600x1000x24" \
     xschem -q --command "source $here/tests/tcl/e2e_gui.tcl" "$tb.sch" > "$work/$name.gui.log" 2>&1)
  if [ -s "$work/$name.out" ]; then
    grep -v '^value ' "$work/$name.out"; grep -q '^FAIL' "$work/$name.out" && fail=1
  else
    echo "FAIL $name: xschem wrote no results"; tail -5 "$work/$name.gui.log"; fail=1; return
  fi
  if [ -n "${UPDATE_GOLDEN:-}" ]; then python3 "$e2e/compare.py" --update "$e2e/golden.json" "$name" "$work/$name.out"
  else python3 "$e2e/compare.py" "$e2e/golden.json" "$name" "$work/$name.out" || fail=1; fi
}

if [ "${E2E_ONLY:-inv}" = inv ]; then
  p=$work/inv; project "$p"; cp "$e2e"/{inv.sch,inv.sym,tb_inv.sch,tb_inv.sim.json} "$p/"
  if python3 -P -s -c 'import pyopus.optimizer.hj' 2>/dev/null; then steps="simulate sweep pvt optimize"
  else steps="simulate sweep pvt"; skip "inverter: optimize (no PyOPUS)"; fi
  run inv "$p" tb_inv "$steps" 2400
  results=$(cat "$work/inv.out.pvt" 2>/dev/null)
  check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
  check "inverter: PVT results.json passes the contract's schema" "[ -n '$results' ] && python3 - '$here/contract/pvt-results.schema.json' '$results' <<'PY'
import json, sys, jsonschema
jsonschema.Draft202012Validator(json.load(open(sys.argv[1]))).validate(json.load(open(sys.argv[2])))
PY"
fi
if [ "${E2E_ONLY:-ota}" = ota ]; then
  ota=$KLAYOUT_TOOLS/designs/ota5t/sky130A
  if [ -f "$ota/ota5t.gds" ]; then
    p=$work/ota; project "$p"; cp "$ota"/{ota5t.sch,ota5t.sym,ota5t.gds} "$e2e"/{tb_ota.sch,tb_ota.sim.json} "$p/"
    [ -f "$ota/ota5t.gds.kt.json" ] && cp "$ota/ota5t.gds.kt.json" "$p/"
    run ota "$p" tb_ota "simulate extracted compare compare_sweep" 2400
  else
    skip "OTA: no designs/ota5t/sky130A in klayout-tools ($KLAYOUT_TOOLS)"
  fi
fi
finish

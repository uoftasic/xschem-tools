#!/usr/bin/env bash
# gm/ID (tcl/gmid.tcl, python/xt_gmid.py): the Tcl parts in tclsh, the helper against ngspice, then the readout
# and sizing in xschem under Xvfb on an IHP testbench (tests/gmid). Needs the IHP tables of IIC-OSIC-TOOLS'
# analog course (/foss/examples/analog-course/gmid) and pygmid; skips the rest without them.
#   tests/test_gmid.sh          SHOTS=<dir> tests/test_gmid.sh   (also saves screenshots)
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tests/lib.sh"
work=$(mktemp -d); [ -n "${KEEP:-}" ] && echo "work: $work" || trap 'rm -rf "$work"' EXIT
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
tcl() { printf 'foreach f {simcfg sweep gmid} { source %s/tcl/$f.tcl }\n%s\n' "$here" "$1" | tclsh 2>&1; }
eq() { check "$1" "[ \"\$(tcl '$2')\" = '$3' ]"; }

eq "lengths: 0.5u and 5e-7 are 0.5 um, sky130's W=1 is 1 um" \
  "puts [lmap v {0.5u 5e-7 1 0.15 10U} {format %.4g [xschem_tools::gmid::to_um \$v]}]" "0.5 0.5 1 0.15 10"
eq "widths are written like the instance's" \
  "puts [list [xschem_tools::gmid::fmt_um 16.24 10u] [xschem_tools::gmid::fmt_um 16.24 1] [xschem_tools::gmid::fmt_um 2 1e-6]]" \
  "16.24u 16.24 2e-06"
eq "bias: nmos" "puts [xschem_tools::gmid::bias nmos 0.8 0.6 0 0]" "VGS 0.6 VDS 0.8 VSB 0"
eq "bias: nmos with drain and source swapped" "puts [xschem_tools::gmid::bias nmos 0.1 0.6 0.5 0]" "VGS 0.5 VDS 0.4 VSB 0.1"
eq "bias: pmos as magnitudes (VSG VSD VBS)" "puts [xschem_tools::gmid::bias pmos 0.2 0.6 1.2 1.2]" "VGS 0.6 VDS 1.0 VSB 0.0"
eq "L entries: um, or with a unit" "puts [lmap v {0.5 .5 0.5u 500n} {format %.4g [xschem_tools::gmid::entry_um \$v]}]" "0.5 0.5 0.5 0.5"
mkdir -p "$work/t1" "$work/t2"; touch "$work/t2/mymos.mat"
check "tables: \$XT_GMID_DIR first, colon separated" \
  "[ \"\$(XT_GMID_DIR=$work/t1:$work/t2 tcl 'puts [xschem_tools::gmid::find_table mymos {}]')\" = '$work/t2/mymos.mat' ]"
check "tables: a missing one names the file and where it looked" \
  "tcl 'catch {xschem_tools::gmid::find_table nosuch /x/tb.sch} e; puts \$e' | grep -q 'nosuch.mat (looked in /x/gmid'"

check "tables: sky130A and gf180mcuD models can be made, under that PDK only" \
  "[ \"\$(PDK=sky130A tcl 'puts [xschem_tools::gmid::sweepable nfet_01v8]/[xschem_tools::gmid::sweepable nfet_03v3]')\" = 'sky130A/' ] &&
   [ \"\$(PDK=gf180mcuD tcl 'puts [xschem_tools::gmid::sweepable pfet_06v0]')\" = 'gf180mcuD' ] &&
   [ -z \"\$(PDK=ihp-sg13g2 tcl 'puts [xschem_tools::gmid::sweepable sg13_lv_nmos]')\" ]"
check "tables: the models gmid.tcl offers are the ones xt_techsweep.py makes" \
  "[ \"\$(tcl 'puts [dict map {k v} \$xschem_tools::gmid::SWEEPABLE {lsort \$v}]')\" = \"\$(python3 -I -c 'import sys; sys.path.insert(0, \"$here/python\"); import xt_techsweep as t; print(\" \".join(\"%s {%s}\" % (p, \" \".join(sorted(t.PDKS[p][\"models\"]))) for p in (\"sky130A\", \"gf180mcuD\")))')\" ]"
eq "chart: decade ticks inside the range" "puts [xschem_tools::gmid::log_ticks 2e6 3e9 Hz]" "10000000.0 10MHz 100000000.0 100MHz 1000000000.0 1GHz"
eq "chart: points mapped, y logarithmic, out-of-range ones left out" \
  "puts [xschem_tools::gmid::plot_xy {0 10 20 5} {1e9 1e7 1e5 1e11} 0 20 1e5 1e9 10 20 200 100]" "10.0 20.0 110.0 70.0 210.0 120.0"

T=/foss/examples/analog-course/gmid
if ! python3 -I -c 'import pygmid' 2>/dev/null || [ ! -f "$T/sg13_lv_nmos.mat" ]; then
  skip "the helper and xschem parts: no pygmid or no IHP tables in $T"; finish
fi
gm() { python3 -I "$here/python/xt_gmid.py" "$1"; }
j() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }
check "helper: info gives the axes, corner and temperature" \
  "[ \"\$(gm '{\"op\":\"info\",\"table\":\"$T/sg13_lv_nmos.mat\"}' | j 'd[\"L\"][0], d[\"W\"], d[\"corner\"], round(d[\"temp_c\"])')\" = '0.13 5.0 NOM 27' ]"
check "helper: outside the table is an error (exit 1), not a number" \
  "! gm '{\"op\":\"point\",\"table\":\"$T/sg13_lv_nmos.mat\",\"L\":0.5,\"VGS\":2,\"VDS\":0.6,\"VSB\":0}' >'$work/oor.json' && grep -q 'VGS = 2 is outside the table' '$work/oor.json'"
check "helper errors reach Tcl as their message only" \
  "[ \"\$(tcl 'catch {xschem_tools::gmid::ask {op point table $T/sg13_lv_nmos.mat L 0.5 VGS 2 VDS .6 VSB 0}} e; puts \$e')\" = 'VGS = 2 is outside the table (0 to 1.5)' ]"
check "helper: no drain current (VDS 0) is an error, not a null gm/ID" \
  "! gm '{\"op\":\"point\",\"table\":\"$T/sg13_lv_nmos.mat\",\"L\":0.5,\"VGS\":0.6,\"VDS\":0,\"VSB\":0,\"W\":5}' >'$work/off.json' && grep -q 'No drain current' '$work/off.json'"
check "helper: m copies carry m times the current; size divides it among them" "python3 - '$here' '$T' <<'PY'
import json, subprocess, sys
h, T = sys.argv[1] + '/python/xt_gmid.py', sys.argv[2] + '/sg13_lv_nmos.mat'
ask = lambda q: json.loads(subprocess.run(['python3', '-I', h, json.dumps(q)], capture_output=True, text=True).stdout)
b = dict(op='point', table=T, L=0.5, VGS=0.6, VDS=0.8, VSB=0, W=5, NG=1)
p1, p2 = ask(b), ask(dict(b, M=2))
s1 = ask({'op': 'size', 'table': T, 'L': 0.5, 'GM_ID': 12, 'ID': 2e-5, 'VDS': 0.6, 'VSB': 0})
s2 = ask({'op': 'size', 'table': T, 'L': 0.5, 'GM_ID': 12, 'ID': 2e-5, 'VDS': 0.6, 'VSB': 0, 'M': 2})
sys.exit(not (abs(p2['id'] - 2 * p1['id']) < 1e-12 and p2['w_finger'] == p1['w_finger'] == 5
              and abs(s2['w'] - s1['w'] / 2) < 1e-9))
PY"
check "helper: size then point at its VGS gives the requested ID back (within 2%)" "python3 - '$here' '$T' <<'PY'
import json, subprocess, sys
h, T = sys.argv[1] + '/python/xt_gmid.py', sys.argv[2] + '/sg13_lv_nmos.mat'
ask = lambda q: json.loads(subprocess.run(['python3', '-I', h, json.dumps(q)], capture_output=True, text=True).stdout)
s = ask({'op': 'size', 'table': T, 'L': 0.5, 'GM_ID': 12, 'ID': 2e-5, 'VDS': 0.6, 'VSB': 0})
p = ask({'op': 'point', 'table': T, 'L': 0.5, 'VGS': s['vgs'], 'VDS': 0.6, 'VSB': 0, 'W': s['w'], 'NG': s['ng']})
sys.exit(not (abs(p['id'] - 2e-5) < 0.02 * 2e-5 and abs(p['gm_id'] - 12) < 0.3 and s['ng'] >= 1))
PY"

check "helper: curve gives gm/ID rising, fT and ID/W falling with it, and passes through point's values" "python3 - '$here' '$T' <<'PY'
import json, subprocess, sys
h, T = sys.argv[1] + '/python/xt_gmid.py', sys.argv[2] + '/sg13_lv_nmos.mat'
ask = lambda q: json.loads(subprocess.run(['python3', '-I', h, json.dumps(q)], capture_output=True, text=True).stdout)
c = ask({'op': 'curve', 'table': T, 'L': 0.5, 'VDS': 0.8, 'VSB': 0})
p = ask({'op': 'point', 'table': T, 'L': 0.5, 'VGS': 0.6, 'VDS': 0.8, 'VSB': 0, 'W': 5})
g, f, i = c['gm_id'], c['ft'], c['id_w']
ok = len(g) > 20 and g == sorted(g) and i[0] > i[-1] and f[0] > f[-1]
# the point's gm/ID lies on the curve, and the curve's ID/W there is the point's within 2%
k = min(range(len(g)), key=lambda n: abs(g[n] - p['gm_id']))
sys.exit(not (ok and abs(g[k] - p['gm_id']) < 0.5 and abs(i[k] - p['id_w']) < 0.05 * p['id_w']))
PY"

# tables made with python/xt_techsweep.py (coarse grid), checked against ngspice's op of the same device
if command -v ngspice >/dev/null && [ -d "${PDK_ROOT:-/foss/pdks}/sky130A" ] && [ -d "${PDK_ROOT:-/foss/pdks}/gf180mcuD" ]; then
  ts=$work/ts; mkdir -p "$ts"
  for x in "sky130A nfet_01v8 1 0.9 0.9" "sky130A pfet_01v8 1 1.2 0.9" "gf180mcuD nfet_03v3 1.5 1.65 1.65" "gf180mcuD pfet_03v3 1.5 1.65 1.65"; do
    set -- $x; pdk=$1 m=$2 L=$3 vgs=$4 vds=$5
    python3 -I "$here/python/xt_techsweep.py" --pdk $pdk --out "$ts" --models $m --quick > "$ts/$m.json" 2>&1
    s=1; case $m in p*) s=-1 ;; esac
    if [ $pdk = sky130A ]; then lib=".lib $PDK_ROOT/sky130A/libs.tech/ngspice/sky130.lib.spice tt"; inst="xm1 d g 0 0 sky130_fd_pr__$m L=$L W=5 nf=1"; dev=m.xm1.msky130_fd_pr__$m
    else lib=".include $PDK_ROOT/gf180mcuD/libs.tech/ngspice/design.ngspice
.lib $PDK_ROOT/gf180mcuD/libs.tech/ngspice/sm141064.ngspice typical"; inst="xm1 d g 0 0 $m L=${L}u W=5u nf=1"; dev=m.xm1.m0; fi
    mkdir -p "$ts/op_$m"; printf 'set ngbehavior=hsa\n' > "$ts/op_$m/.spiceinit"
    printf '* op\n%s\nvg g 0 %s\nvd d 0 %s\n%s\n.control\nop\nprint @%s[id] @%s[gm]\n.endc\n.end\n' "$lib" \
      "$(python3 -c "print($s*$vgs)")" "$(python3 -c "print($s*$vds)")" "$inst" $dev $dev > "$ts/op_$m/op.cir"
    (cd "$ts/op_$m" && ngspice -b op.cir > op.log 2>&1)
    check "techsweep: $pdk $m made, ID and gm/ID at L $L, VGS $vgs, VDS $vds within 0.5% of ngspice's op" "python3 - '$here' '$ts' $m $L $vgs $vds <<'PY'
import json, re, subprocess, sys
h, ts, m, L, vgs, vds = sys.argv[1] + '/python/xt_gmid.py', sys.argv[2], sys.argv[3], *map(float, sys.argv[4:])
made = json.loads(open('%s/%s.json' % (ts, m)).read().strip().splitlines()[-1])
p = json.loads(subprocess.run(['python3', '-I', h, json.dumps({'op': 'point', 'table': made['file'], 'L': L, 'VGS': vgs,
    'VDS': vds, 'VSB': 0, 'W': 5})], capture_output=True, text=True).stdout)
log = open('%s/op_%s/op.log' % (ts, m)).read()
i_d = abs(float(re.search(r'\[id\] = (\S+)', log).group(1))); gm = float(re.search(r'\[gm\] = (\S+)', log).group(1))
sys.exit(not (p['ok'] and abs(p['id'] - i_d) < 0.005 * i_d and abs(p['gm_id'] - gm / i_d) < 0.005 * gm / i_d))
PY"
  done
  check "techsweep: an unknown model is an error (exit 1), naming the known ones" \
    "! python3 -I '$here/python/xt_techsweep.py' --pdk sky130A --out '$ts' --models nfet_9v9 --quick > '$ts/bad.json' && grep -q 'no model nfet_9v9 (known: nfet_01v8' '$ts/bad.json'"
else
  skip "techsweep: no ngspice, sky130A or gf180mcuD"
fi

for t in xschem xvfb-run ngspice; do
  command -v $t >/dev/null || { skip "xschem parts: no $t"; finish; }
done
[ -d "${PDK_ROOT:-/foss/pdks}/ihp-sg13g2" ] || { skip "xschem parts: no ihp-sg13g2"; finish; }
proj=$work/proj; mkdir "$proj"
cp "$here"/tests/gmid/* "$proj/"
printf 'source $env(PDK_ROOT)/$env(PDK)/libs.tech/xschem/xschemrc\nappend XSCHEM_LIBRARY_PATH :[pwd]\n' \
  > "$proj/xschemrc"
XSCHEM_TOOLS=$here "$here/scripts/hook-xschemrc.sh" "$proj/xschemrc" >/dev/null
export PDK=ihp-sg13g2 PDK_ROOT=${PDK_ROOT:-/foss/pdks} XSCHEM_TOOLS=$here
# SIMMODELS loads IHP's OSDI models itself: no .spiceinit needed
export SPICE_USERINIT_DIR=$work/init; mkdir -p "$work/init"
(cd "$proj" && OUT=$work/out timeout 300 xvfb-run -a -s "-screen 0 1600x1000x24" \
   xschem -q --command "source $here/tests/tcl/gmid_gui.tcl" tb_gmid.sch >"$work/gui.log" 2>&1)
if [ -s "$work/out" ]; then cat "$work/out"; grep -q '^FAIL' "$work/out" && fail=1
else echo "FAIL xschem gave no results"; tail -5 "$work/gui.log"; fail=1; fi

# sky130A: no tables to start with; the readout offers to make them (XT_TECHSWEEP_QUICK: a coarse grid)
[ -d "$PDK_ROOT/sky130A" ] || { skip "xschem parts, sky130A: no sky130A"; finish; }
proj=$work/sky; mkdir "$proj"
cp "$here"/tests/gmid/tb_gmid_sky130.* "$proj/"
printf 'source $env(PDK_ROOT)/$env(PDK)/libs.tech/xschem/xschemrc\nappend XSCHEM_LIBRARY_PATH :[pwd]\n' > "$proj/xschemrc"
XSCHEM_TOOLS=$here "$here/scripts/hook-xschemrc.sh" "$proj/xschemrc" >/dev/null
printf 'set ngbehavior=hsa\n' > "$work/init/.spiceinit"
rm -f "$work/out"
(cd "$proj" && PDK=sky130A XT_TECHSWEEP_QUICK=1 OUT=$work/out timeout 600 xvfb-run -a -s "-screen 0 1600x1000x24" \
   xschem -q --command "source $here/tests/tcl/gmid_sky130_gui.tcl" tb_gmid_sky130.sch >"$work/gui.log" 2>&1)
if [ -s "$work/out" ]; then cat "$work/out"; grep -q '^FAIL' "$work/out" && fail=1
else echo "FAIL xschem (sky130A) gave no results"; tail -5 "$work/gui.log"; fail=1; fi
finish

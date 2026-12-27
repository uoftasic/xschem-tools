#!/usr/bin/env bash
# The contract (contract/, owned by klayout-tools in docs/contracts/xschem) against the klayout-tools found in
# $KLAYOUT_TOOLS or the usual places (scripts/test-in-docker.sh pins a commit):
#   * contract/ is byte for byte klayout-tools' copy, and every version string agrees with contract/VERSION;
#   * the contract's sim-config fixtures and this repo's testbench configs: both sides read the valid ones, the
#     add-on refuses the invalid ones and klayout-tools those about its own keys;
#   * xschem -> KLayout: the add-on's requests, sent over TCP to klayout-tools' own listener, and its replies all
#     pass messages.schema.json and mean what they should, an over-long error included (4096 characters);
#   * KLayout -> xschem: klayout-tools' own xprobe and xfollow code drives xschem, with the add-on's Tcl server on
#     127.0.0.1 and klayout-tools connecting to "localhost".
#   tests/test_contract.sh
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tests/lib.sh"
pids=()
work=$(mktemp -d)
if [ -n "${KEEP:-}" ]; then echo "work: $work"; trap 'kill ${pids[*]:-} 2>/dev/null' EXIT
else trap 'kill ${pids[*]:-} 2>/dev/null; rm -rf "$work"' EXIT; fi
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
kt=$(printf 'source %s/tcl/simcfg.tcl\nsource %s/tcl/simrun.tcl\nputs [xschem_tools::simrun::python_path]\n' "$here" "$here" | tclsh)
[ -n "$kt" ] || { skip "the contract against klayout-tools: klayout-tools not found"; finish; }
ktroot=$(dirname "$kt")
echo "     klayout-tools: $ktroot ${XT_KT_REF:-$(git -C "$ktroot" rev-parse --short=12 HEAD 2>/dev/null)}"
kt_load() { python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); from klayout_tools.sim import config; config.Config.load(sys.argv[2])' "$kt" "$1"; }
addon_reads() { printf 'source %s/tcl/simcfg.tcl\nputs [catch {xschem_tools::simcfg::read {%s}}]\n' "$here" "$1" | tclsh 2>&1; }

# -- the documents and versions --------------------------------------------------------------------------------
check "contract/ is klayout-tools' docs/contracts/xschem, byte for byte" \
  "'$here/scripts/check-contract.sh' '$ktroot/docs/contracts/xschem' >/dev/null"
v=$(cat "$here/contract/VERSION")
check "klayout-tools' listener implements contract/VERSION ($v)" \
  "[ \"\$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); from klayout_tools.schematic import listener; print(listener.CONTRACT_VERSION)' '$kt')\" = '$v' ]"
check "the add-on's messages carry contract/VERSION" \
  "printf 'source %s/tcl/layout.tcl\nputs [xschem_tools::layout::message ping]\n' '$here' | tclsh | grep -q '\"version\": *\"$v\"'"
check "the add-on's sim configs carry contract/VERSION" \
  "printf 'source %s/tcl/simcfg.tcl\nsource %s/tcl/simdlg.tcl\nputs [xschem_tools::simdlg::contract_version]\n' '$here' '$here' | tclsh 2>/dev/null | grep -qx '$v'"
check "the changelog's newest entry is $v" "grep -m1 -E '^#+ *\\[?[0-9]+\\.[0-9]+\\.[0-9]+' '$here/contract/README.md' | grep -q '$v'"

# -- sim configs: both sides read the same files ---------------------------------------------------------------
for f in "$here"/contract/fixtures/sim-config/valid/*.json "$here"/contract/fixtures/sch/tb_inv.sim.json "$here"/tests/e2e/*.sim.json; do
  check "${f#$here/}: both read it" "kt_load '$f' && [ \"\$(addon_reads '$f')\" = 0 ]"
done
# klayout-tools checks only its own keys (cells, views, version; sim-config.md, SIM-8) and ignores analyses, output
# and control: the add-on refuses every invalid fixture, klayout-tools the ones about its keys
for f in "$here"/contract/fixtures/sim-config/invalid/*.json; do
  case ${f##*/} in
    unknown_key.*|unknown_view.*) check "${f#$here/}: both refuse it" "! kt_load '$f' 2>/dev/null && [ \"\$(addon_reads '$f')\" = 1 ]" ;;
    *) check "${f#$here/}: the add-on refuses it" "[ \"\$(addon_reads '$f')\" = 1 ]" ;;
  esac
done
check "klayout-tools refuses a config of another contract major" "! kt_load <(sed 's/\"version\": *\"0\.[0-9.]*\"/\"version\": \"1.0.0\"/' '$here/tests/e2e/tb_inv.sim.json') 2>/dev/null"

# -- xschem -> KLayout over TCP, klayout-tools' own listener ----------------------------------------------------
python3 "$here/tests/contract/kt_listener.py" "$kt" "$work/listener.log" 60 > "$work/port" 2>"$work/listener.err" & pids+=($!)
for _ in $(seq 100); do [ -s "$work/port" ] && break; sleep 0.1; done
KT_LAYOUT_PORT=$(cat "$work/port") tclsh "$here/tests/contract/addon_requests.tcl" > "$work/replies" 2>&1
r() { printf 'set f [open {%s}]\nwhile {[gets $f l] >= 0} { if {[lindex $l 0] eq {%s}} { puts "[lrange $l 1 3] | [lindex $l 5]" } }\n' \
        "$work/replies" "$1" | tclsh; }
check "ping: pong; the add-on says KLayout is listening" "r ping | grep -q '^ok pong 1 | KLayout is listening on port'"
check "select_instances: ack; 2 shown in top, the missing one named" \
  "r select | grep -q '^ok ack 0 | .*2 shown in top (top.gds); not in the layout: missing7'"
check "select_instances with none (clear): ack" "r clear | grep -q '^ok ack 1 '"
check "push_to_layout: ack; updating" "r push | grep -q '^ok ack 1 | .*updating the layout in top'"
check "not_linked: the add-on's own words" "r unlinked | grep -q '^ok error 0 | .*no open layout is linked'"
check "a 20000-character error arrives cut to the contract's 4096, and the add-on reads it" \
  "r long | grep -q '^ok error 0 ' && python3 -c 'import json, sys; m = [json.loads(l)[\"sent\"] for l in open(sys.argv[1])][-1]; sys.exit(not (m[\"type\"] == \"error\" and len(m[\"message\"]) <= 4096))' '$work/listener.log'"
check "every request and reply on the wire passes messages.schema.json (12 messages)" "python3 - '$here/contract/messages.schema.json' '$work/listener.log' <<'PY'
import json, sys, jsonschema
v = jsonschema.Draft202012Validator(json.load(open(sys.argv[1])))
n = 0
for line in open(sys.argv[2]):
    e = json.loads(line)
    for m in (json.loads(e['got']), e['sent']):
        v.validate(m); n += 1
sys.exit(n != 12)
PY"

# -- KLayout -> xschem: klayout-tools' xprobe and xfollow against the add-on's Tcl server -----------------------
for t in xschem xvfb-run; do command -v $t >/dev/null || { skip "KLayout -> xschem: no $t"; finish; }; done
[ -r "${PDK_ROOT:-/foss/pdks}/sky130A/libs.tech/xschem/xschemrc" ] || { skip "KLayout -> xschem: no sky130A"; finish; }
proj=$work/proj; mkdir "$proj"; cp "$here"/tests/e2e/{inv.sch,inv.sym,tb_inv.sch} "$proj/"
printf 'source $env(PDK_ROOT)/$env(PDK)/libs.tech/xschem/xschemrc\nappend XSCHEM_LIBRARY_PATH :[pwd]\n' > "$proj/xschemrc"
XSCHEM_TOOLS=$here "$here/scripts/hook-xschemrc.sh" "$proj/xschemrc" >/dev/null
xport=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
(cd "$proj" && PDK=sky130A PDK_ROOT=${PDK_ROOT:-/foss/pdks} XSCHEM_TOOLS=$here KT_XSCHEM_PORT=$xport timeout 90 \
   xvfb-run -a xschem --command "after 80000 exit" inv.sch > "$work/xschem.log" 2>&1) & pids+=($!)
kt_py() { KT_XSCHEM_PORT=$xport python3 - "$kt" <<PY
import sys, time
sys.path.insert(0, sys.argv[1])
from klayout_tools.schematic import xprobe, xfollow
for _ in range(300):
    try:
        xprobe.send("set x 1"); break
    except xprobe.XschemUnavailable:
        time.sleep(0.2)
$1
PY
}
check "klayout-tools' xprobe reaches the add-on's server through \"localhost\"" "[ \"\$(kt_py 'print(xprobe.send(\"expr {6*7}\"))')\" = 42 ]"
check "xprobe.show_instance('XM1') selects M1 (the netlist's X dropped)" "[ \"\$(kt_py 'print(xprobe.show_instance(\"XM1\"))')\" = True ]"
check "xfollow.poll sees the top schematic with M1 selected" \
  "[ \"\$(kt_py 'xprobe.show_instance(\"XM1\"); s = xfollow.poll(); print(s.path, [n for n, _ in s.instances])')\" = \"() ['M1']\" ]"
check "xprobe.show_net('out') highlights it, and xfollow.poll reports it" \
  "[ \"\$(kt_py 'print(xprobe.show_net(\"out\"), \"out\" in [h.lower() for h in xfollow.poll().hilights])')\" = 'True True' ]"
finish

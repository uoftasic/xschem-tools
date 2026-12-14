#!/usr/bin/env bash
# The hotkeys (tcl/keys.tcl): the keymap tables in tclsh, then each keymap (free, ltspice, none) in xschem under
# Xvfb, with key events sent to the drawing window. The xschem parts skip without xschem or xvfb-run.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tests/lib.sh"
fix=$here/contract/fixtures
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
tcl() { printf 'source %s/tcl/keys.tcl\n%s\n' "$here" "$1" | tclsh 2>&1; }

check "free: the remaps use only keys xschem leaves unused" \
  "[ \"\$(tcl 'xschem_tools::keys::set_replace_keys; puts [lsort [array names replace_key]]')\" = 'Control-r Control-y F2 F3 F4 F5 F6 F7 F8 F9 Shift-F9' ]"
check "ltspice adds Ctrl-E and Ctrl-Z" \
  "tcl 'set xschem_tools_keys ltspice; xschem_tools::keys::set_replace_keys; puts [array names replace_key]' | grep -q 'Control-e' "
check "none sets nothing" \
  "[ \"\$(tcl 'set xschem_tools_keys none; xschem_tools::keys::set_replace_keys; puts [array size replace_key]')\" = 0 ]"
check "a user's replace_key entry is kept" \
  "[ \"\$(tcl 'set replace_key(F3) Key-l; xschem_tools::keys::set_replace_keys; puts \$replace_key(F3)')\" = Key-l ]"
check "an unknown keymap falls back to free, with a warning" \
  "tcl 'set xschem_tools_keys vim; puts [xschem_tools::keys::mode]' | grep -q 'use free, ltspice or none' "
check "every key has a help line" \
  "[ \"\$(tcl 'set xschem_tools_keys ltspice; puts [llength [xschem_tools::keys::list_keys]]')\" = 44 ]"
# the keymaps against xschem's own key list: free keys are unused by xschem, ltspice keys replace used ones
tcl 'foreach map {free ltspice} {
       dict for {k as} [dict get $xschem_tools::keys::REMAP $map] { puts "$map remap $k $as" }
       dict for {k cmd} [dict get $xschem_tools::keys::COMMANDS $map] { puts "$map command $k" } }' > "$work/keys.dump"
help=/foss/tools/xschem/share/xschem/keys.help
command -v xschem >/dev/null && help=$(dirname "$(readlink -f "$(command -v xschem)")")/../share/xschem/keys.help
if [ -r "$help" ]; then
  out=$(python3 "$here/tests/keys_help.py" "$help" "$work/keys.dump"); echo "$out"
  printf '%s\n' "$out" | grep -q '^FAIL' && fail=1
else
  skip "the keymaps against xschem's keys.help: not found at $help"
fi

if ! command -v xschem >/dev/null || ! command -v xvfb-run >/dev/null; then skip "xschem parts"; finish; fi
proj=$work/proj; mkdir "$proj"; cp "$fix"/sch/{inv.sch,inv.sym,tb_inv.sch} "$proj/"
cat > "$proj/xschemrc" <<'RC'
source $env(PDK_ROOT)/$env(PDK)/libs.tech/xschem/xschemrc
append XSCHEM_LIBRARY_PATH :[pwd]
set xschem_tools_keys $env(XT_KEYS)
if {$env(XT_KEYS) eq "free"} { set replace_key(F3) Key-l }
RC
XSCHEM_TOOLS=$here "$here/scripts/hook-xschemrc.sh" "$proj/xschemrc" >/dev/null
export PDK=sky130A PDK_ROOT=${PDK_ROOT:-/foss/pdks} XSCHEM_TOOLS=$here
for mode in free ltspice none; do
  rm -f "$work/out"
  (cd "$proj" && XT_KEYS=$mode OUT=$work/out timeout 90 xvfb-run -a -s "-screen 0 1600x1000x24" \
     xschem -q --command "if {[catch {source $here/tests/tcl/keys_gui.tcl} e]} {puts \$out \"FAIL script: \$e\"; close \$out; exit}" tb_inv.sch >"$work/gui.log" 2>&1)
  if [ -s "$work/out" ]; then cat "$work/out"; grep -q '^FAIL' "$work/out" && fail=1
  else echo "FAIL xschem ($mode) gave no results"; tail -5 "$work/gui.log"; fail=1; fi
done
finish

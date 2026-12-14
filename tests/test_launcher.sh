#!/usr/bin/env bash
# scripts/project-launcher.py: profiles (corrupt files are moved aside), the launch environment and commands, and
# the window under Xvfb with a stand-in xschem.   tests/test_launcher.sh
#   (the window part skips without xvfb-run or python3's tkinter)
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tests/lib.sh"
work=$(mktemp -d); [ -n "${KEEP:-}" ] && echo "work: $work" || trap 'rm -rf "$work"' EXIT
if ! python3 -c 'import tkinter' 2>/dev/null; then echo "skip: python3 has no tkinter"; exit 77; fi
if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then
  run=(xvfb-run -a -s "-screen 0 1600x1000x24")
else
  run=()
fi
"${run[@]}" python3 "$here/tests/launcher/launcher_test.py" "$here" "$work"
code=$?
exit $code   # 77 when a part was skipped (tests/lib.sh)

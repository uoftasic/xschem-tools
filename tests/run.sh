#!/usr/bin/env bash
# Run the test scripts and write a summary: TAP (results.tap) and JUnit XML (junit.xml), with one test case per
# check line ("ok", "FAIL", "skip") and the script's whole output kept in <out>/logs/<script>.log.
#   tests/run.sh                      every tests/test_*.sh
#   tests/run.sh simcfg sweep         only these
#   OUT=<dir>  where the summary goes (default tests/out)
#   XT_STRICT=1  a skipped part (exit 77: a tool is missing) counts as a failure; scripts/test-in-docker.sh sets it
# Exit 0 only when every script passed (and, with XT_STRICT=1, none skipped).
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
out=${OUT:-$here/tests/out}
mkdir -p "$out/logs"
names=("$@")
[ ${#names[@]} = 0 ] && for f in "$here"/tests/test_*.sh; do n=${f##*/test_}; names+=("${n%.sh}"); done

tap=$out/results.tap; : > "$tap"
cases=$out/cases.tsv; : > "$cases"        # script, status, seconds, name
bad=0; n=0
for name in "${names[@]}"; do
  script=$here/tests/test_$name.sh
  [ -f "$script" ] || { echo "no such test: $name" >&2; bad=1; continue; }
  log=$out/logs/$name.log
  start=$(date +%s)
  bash "$script" > "$log" 2>&1
  code=$?
  secs=$(( $(date +%s) - start ))
  case $code in
    0) status=pass ;;
    77) status=skip; [ -n "${XT_STRICT:-}" ] && status=fail ;;
    *) status=fail ;;
  esac
  [ $status = fail ] && bad=1
  oks=$(grep -c '^ok ' "$log"); fails=$(grep -c '^FAIL ' "$log"); skips=$(grep -c '^skip ' "$log")
  printf '%-10s %-4s %4ss  %3d ok  %2d FAIL  %2d skip  (exit %d)\n' "$name" "$status" "$secs" "$oks" "$fails" "$skips" "$code"
  [ $status = fail ] && grep -E '^(FAIL|skip) ' "$log" | sed 's/^/           /'
  # one case per check line; a script that failed without a FAIL line (a crash, a strict skip) gets its own case
  while IFS= read -r line; do
    case $line in
      "ok "*) printf '%s\tpass\t\t%s\n' "$name" "${line#ok }" ;;
      "FAIL "*) printf '%s\tfail\t\t%s\n' "$name" "${line#FAIL }" ;;
      "skip "*) printf '%s\t%s\t\t%s\n' "$name" "$([ -n "${XT_STRICT:-}" ] && echo fail || echo skip)" "skipped: ${line#skip }" ;;
    esac
  done < <(grep -E '^(ok|FAIL|skip) ' "$log") >> "$cases"
  if [ $status = fail ] && [ "$fails" = 0 ] && { [ $code != 77 ] || [ "$skips" = 0 ]; }; then
    printf '%s\tfail\t\t%s\n' "$name" "the script exited $code (see logs/$name.log)" >> "$cases"
  fi
  printf '%s\t%s\n' "$name" "$secs" >> "$out/times.tsv.$$"
done

# TAP 13 and JUnit from the cases
python3 - "$cases" "$out" "$out/times.tsv.$$" <<'PY'
import sys, xml.sax.saxutils as x
cases, out, times = sys.argv[1], sys.argv[2], sys.argv[3]
rows = [l.rstrip("\n").split("\t", 3) for l in open(cases) if l.strip()]
secs = dict(l.split() for l in open(times)) if __import__("os").path.exists(times) else {}
with open(out + "/results.tap", "w") as f:
    f.write("TAP version 13\n1..%d\n" % len(rows))
    for i, (script, status, _, name) in enumerate(rows, 1):
        f.write("%s %d - %s: %s%s\n" % ("not ok" if status == "fail" else "ok", i, script, name.replace("#", "\\#"),
                                        " # SKIP" if status == "skip" else ""))
with open(out + "/junit.xml", "w") as f:
    f.write('<?xml version="1.0" encoding="UTF-8"?>\n<testsuites name="xschem-tools">\n')
    for script in dict.fromkeys(r[0] for r in rows):
        mine = [r for r in rows if r[0] == script]
        f.write('  <testsuite name="%s" tests="%d" failures="%d" skipped="%d" time="%s">\n' % (
            script, len(mine), sum(r[1] == "fail" for r in mine), sum(r[1] == "skip" for r in mine),
            secs.get(script, "0")))
        for _, status, _, name in mine:
            f.write('    <testcase classname="tests.test_%s" name=%s>' % (script, x.quoteattr(name)))
            if status == "fail":
                f.write('<failure message=%s>see logs/%s.log</failure>' % (x.quoteattr(name), script))
            elif status == "skip":
                f.write('<skipped message=%s/>' % x.quoteattr(name))
            f.write('</testcase>\n')
        f.write('  </testsuite>\n')
    f.write('</testsuites>\n')
total = len(rows); fails = sum(r[1] == "fail" for r in rows); skips = sum(r[1] == "skip" for r in rows)
print("%d checks: %d passed, %d failed, %d skipped" % (total, total - fails - skips, fails, skips))
PY
rm -f "$out/times.tsv.$$"
echo "summary: $out/results.tap, $out/junit.xml; logs in $out/logs"
exit $bad

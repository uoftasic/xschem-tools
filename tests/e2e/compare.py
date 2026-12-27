"""Judge an end-to-end run's values (tests/tcl/e2e_gui.tcl's "value <key> <number>" lines) against golden.json.

    python3 compare.py <golden.json> <testbench> <values file>
    python3 compare.py --update <golden.json> <testbench> <values file>   rewrite that testbench's values, same tolerances

golden.json: {"<testbench>": {"tolerances": [[<key glob>, {"rel": r} | {"abs": a}], ...], "values": {key: number}}}.
A key takes the first tolerance whose glob matches. Every golden key must be in the run; the run's other keys are
reported but don't fail. Prints ok/FAIL lines; exit 1 on a FAIL.
"""
import fnmatch
import json
import sys

update = sys.argv[1] == "--update"
golden_path, tb, values_path = sys.argv[2:] if update else sys.argv[1:]
golden = json.load(open(golden_path))
got = {}
for line in open(values_path):
    p = line.split()
    if len(p) == 3 and p[0] == "value":
        got[p[1]] = float(p[2])
mine = golden.setdefault(tb, {"tolerances": [["*", {"rel": 0.02}]], "values": {}})
if update:
    mine["values"] = dict(sorted(got.items()))
    json.dump(golden, open(golden_path, "w"), indent=1)
    open(golden_path, "a").write("\n")
    print("updated %d values for %s" % (len(got), tb))
    sys.exit(0)


def tolerance(key):
    for pattern, tol in mine["tolerances"]:
        if fnmatch.fnmatchcase(key, pattern):
            return tol
    return {"rel": 0.0}


bad = []
for key, want in mine["values"].items():
    tol = tolerance(key)
    if key not in got:
        bad.append("%s: missing (golden %g)" % (key, want))
        continue
    v = got[key]
    err = abs(v - want) if "abs" in tol else abs(v - want) / max(abs(want), 1e-30)
    if not err <= tol.get("abs", tol.get("rel")):
        bad.append("%s = %g, golden %g, off by %s%.3g (allowed %s)" % (
            key, v, want, "" if "abs" in tol else "rel ", err, tol))
n = len(mine["values"])
print(("ok   " if not bad else "FAIL ") + "%s: %d golden values within tolerance" % (tb, n - len(bad))
      + ("" if not bad else ", %d not:" % len(bad)))
for b in bad:
    print("       " + b)
extra = sorted(set(got) - set(mine["values"]))
if extra:
    print("       (not in golden.json: %s)" % ", ".join(extra))
sys.exit(1 if bad or not n else 0)

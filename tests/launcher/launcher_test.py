"""scripts/project-launcher.py: profiles (save, reload, corrupt files), the environment and commands a launch
uses, and the window itself under Xvfb. Prints "ok|FAIL|skip <name>" lines; run by tests/test_launcher.sh.

    python3 launcher_test.py <repo> <work folder>
"""
import importlib.util
import json
import os
import sys
import time
from pathlib import Path

repo, work = Path(sys.argv[1]), Path(sys.argv[2])
spec = importlib.util.spec_from_file_location("launcher", repo / "scripts" / "project-launcher.py")
pl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pl)
failed = False
skipped = False


def check(name, ok):
    global failed
    print(("ok   " if ok else "FAIL ") + name, flush=True)
    failed = failed or not ok


# -- profiles --------------------------------------------------------------------------------------------------
prof = work / "profiles" / "projects.json"
check("no profiles file: none, no warning", pl.recover_profiles(prof) == ({}, None))
pl.save_profiles(prof, {"a": {"project": "/x", "pdk": "sky130A"}})
check("save then load gives the same profiles", pl.recover_profiles(prof) == ({"a": {"project": "/x", "pdk": "sky130A"}}, None))
check("the save leaves no temporary file", sorted(p.name for p in prof.parent.iterdir()) == ["projects.json"])
for label, content in (("not JSON", b"{not json"), ("a list", b"[1, 2]"), ("a number as a value", b'{"a": {"x": 1}}'),
                       ("not UTF-8", b'{"a": {"x": "\xff"}}'), ("empty", b"")):
    prof.write_bytes(content)
    profiles, warning = pl.recover_profiles(prof)
    backups = sorted(prof.parent.glob("projects.json.corrupt-*"))
    check(f"corrupt file ({label}): starts with none and says so", profiles == {} and bool(warning)
          and "moved to" in warning)
    check(f"corrupt file ({label}): moved aside byte for byte, the path is free",
          bool(backups) and backups[-1].read_bytes() == content and not prof.exists())
    for b in backups:
        b.unlink()
prof.write_text("{bad")
pl.recover_profiles(prof)
prof.write_text("{bad")
pl.recover_profiles(prof)
check("two corrupt files in the same second keep both backups", len(list(prof.parent.glob("projects.json.corrupt-*"))) == 2)

# -- launch environment and commands ---------------------------------------------------------------------------
proj = work / "proj"
proj.mkdir()
(proj / "tb.sch").write_text("v {xschem version=3.4.8RC file_version=1.2\n}\n")
pdk_root = Path(os.environ.get("PDK_ROOT") or "/foss/pdks")
values = dict(pl.DEFAULTS, project=str(proj), pdk="sky130A", schematic="tb.sch", pdk_root=str(pdk_root),
              xschem_tools=str(repo), klayout_tools="", xschem_port="2031", layout_port="2033")
if (pdk_root / "sky130A/libs.tech/xschem/xschemrc").is_file():
    pdk_dir = pl.pdk_path(values, proj)
    env = pl.launch_environment(values, proj, pdk_dir)
    check("environment: PDK, ports and the add-on's folder",
          (env["PDK"], env["KT_XSCHEM_PORT"], env["KT_LAYOUT_PORT"], env["XSCHEM_TOOLS"]) ==
          ("sky130A", "2031", "2033", str(repo)))
    for bad in ("0", "65536", "20 31", "abc", "２０３１"):
        try:
            pl.launch_environment(dict(values, xschem_port=bad), proj, pdk_dir)
            ok = False
        except ValueError:
            ok = True
        check(f"environment: port {bad!r} refused", ok)
    try:
        pl.launch_environment(dict(values, layout_port="2031"), proj, pdk_dir)
        ok = False
    except ValueError as e:
        ok = "different" in str(e)
    check("environment: the same port twice refused", ok)
    for bad in ("../../etc", "", "sky130A/../x"):
        try:
            pl.pdk_path(dict(values, pdk=bad), proj)
            ok = False
        except ValueError:
            ok = True
        check(f"PDK name {bad!r} refused", ok)
else:
    print("skip environment checks: no sky130A under", pdk_root)
    skipped = True

# -- the window, under Xvfb --------------------------------------------------------------------------------------
if not os.environ.get("DISPLAY") or not (pdk_root / "sky130A/libs.tech/xschem/xschemrc").is_file():
    print("skip the window: no display or no sky130A")
    sys.exit(1 if failed else 77)
import tkinter as tk
shown = []
pl.messagebox.showerror = lambda *a, **k: shown.append(("error", a[1]))
pl.messagebox.showwarning = lambda *a, **k: shown.append(("warning", a[1]))
pl.messagebox.askokcancel = lambda *a, **k: True
pl.messagebox.askyesno = lambda *a, **k: True

prof.write_text("{corrupt")
w = tk.Tk()
L = pl.Launcher(w, prof)
w.update()
check("window: a corrupt profiles file opens with a warning, not an error",
      [k for k, _ in shown] == ["warning"] and not prof.exists())
# a stand-in xschem that records its arguments, folder and environment
fake = work / "bin" / "xschem"
fake.parent.mkdir()
record = work / "launched.json"
fake.write_text("#!/usr/bin/env python3\nimport json, os, sys\n"
                f"json.dump({{'argv': sys.argv[1:], 'cwd': os.getcwd(), 'env': dict(os.environ)}}, open({str(record)!r}, 'w'))\n")
fake.chmod(0o755)
f = L.fields
for k, v in dict(name="inv", project=str(proj), pdk="sky130A", schematic="tb.sch", xschem=str(fake),
                 xschem_port="2031", layout_port="2033").items():
    f[k].set(v)
L.setup()
check("window: Set Up creates the project rc with the PDK and the hook",
      (proj / "xschemrc").is_file() and pl.HOOK in (proj / "xschemrc").read_text())
L.save_project()
check("window: Save writes the profile", json.loads(prof.read_text())["inv"]["xschem_port"] == "2031")
w.destroy()
w = tk.Tk()
L = pl.Launcher(w, prof)
v = L.values()
check("window: a new launcher reloads the saved project and tool paths",
      (v["name"], v["project"], v["xschem"], v["xschem_port"]) == ("inv", str(proj), str(fake), "2031"))
L.new_project()
check("window: New Project keeps the installation paths", L.values()["xschem"] == str(fake))
L.selected.set("inv")
L.select_profile()
L.launch(("Xschem",))
for _ in range(100):
    if record.exists():
        break
    time.sleep(0.1)
got = json.loads(record.read_text()) if record.exists() else {}
check("window: Open Xschem starts it in the project folder on the schematic, output folder set",
      got.get("cwd") == str(proj) and got.get("argv") == ["-o", str(proj / "simulations"), str(proj / "tb.sch")])
check("window: ... with the ports, the PDK and the add-on's folder in its environment",
      [got.get("env", {}).get(k) for k in ("KT_XSCHEM_PORT", "KT_LAYOUT_PORT", "PDK", "XSCHEM_TOOLS")] ==
      ["2031", "2033", "sky130A", str(repo)])
check("window: no error box", not [m for k, m in shown if k == "error"])
w.destroy()
sys.exit(1 if failed else 77 if skipped else 0)

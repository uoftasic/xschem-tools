"""The add-on's keymaps (tcl/keys.tcl) against xschem's own key list (keys.help). Prints ok/FAIL lines.

    python3 keys_help.py <keys.help> <dump>

<dump> has one line per key: "<keymap> remap|command <Tk key> [<xschem key it acts as>]", from keys.tcl's tables.
Checks: every key of the free keymap is one xschem doesn't use; every key of the ltspice keymap is one it does
(README: they replace xschem's r, c, l, d, g, a, Ctrl+E, Ctrl+Z); every remap acts as a key xschem has.
"""
import re
import sys

MODS = {"-": "", "shift": "Shift", "ctrl": "Control", "alt": "Alt", "ctrl+shift": "Control-Shift",
        "shift+ctrl": "Control-Shift", "ctrl+alt": "Control-Alt", "alt+shift": "Alt-Shift"}


def xschem_keys(path):
    """{(modifiers, key)} from keys.help's key lines, such as "ctrl        'e'" and "-          Insert"."""
    keys = set()
    for line in open(path, errors="replace"):
        m = re.match(r"^(-|[A-Za-z+]+)\s+('(.)'|(F\d+|Insert|Delete|BackSpace|Escape|Tab|Enter|Left|Right|Up|Down))\s", line)
        if m and m.group(1).lower() in MODS:
            keys.add((MODS[m.group(1).lower()], m.group(3) or m.group(4)))
    return keys


def tk_key(name):
    """Tk's "Control-Shift-D", "Key-r", "Shift-U", "F9" as (modifiers, key) in keys.help's terms."""
    parts = name.split("-")
    key = parts[-1]
    mods = [p for p in parts[:-1] if p != "Key"]
    if mods == ["Shift"] and len(key) == 1:
        mods = ["Shift"]
    if "Control" in mods and "Shift" in mods:
        key = key.upper()
    return ("-".join(mods), key)


help_keys = xschem_keys(sys.argv[1])
rows = [line.split() for line in open(sys.argv[2]) if line.strip()]
fail = False


def check(name, ok, detail=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else ": " + detail))
    fail = fail or not ok


check("keys.help parses (%d keys)" % len(help_keys), len(help_keys) > 100)
free = [tk_key(r[2]) for r in rows if r[0] == "free"]
taken = [k for k in free if k in help_keys]
check("free keymap: none of its %d keys is one xschem uses" % len(free), not taken, str(taken))
lts = [tk_key(r[2]) for r in rows if r[0] == "ltspice"]
unused = [k for k in lts if k not in help_keys]
check("ltspice keymap: each of its %d keys replaces one xschem uses" % len(lts), not unused, str(unused))
check("ltspice keymap: exactly r c l d g a, Ctrl+E, Ctrl+Z (README)",
      sorted(lts) == sorted([("", c) for c in "rcldga"] + [("Control", "e"), ("Control", "z")]), str(sorted(lts)))
targets = [(r[2], tk_key(r[3])) for r in rows if r[1] == "remap"]
missing = [t for t in targets if t[1] not in help_keys]
check("every remap acts as a key xschem has (%d)" % len(targets), not missing, str(missing))
sys.exit(1 if fail else 0)

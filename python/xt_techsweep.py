"""gm/ID tables for sky130A and gf180mcuD (docs/integration-map.md, L3), in the format python/xt_gmid.py reads:
pygmid's techsweep .mat files, one per model, named <model>.mat after the xschem symbol's model attribute.

pygmid's own sweep mode drives Spectre only, so this sweeps ngspice: one reference device (W = 5 um, one
finger) per model, a 2-D dc sweep of VDS and VGS for each L and VSB, with the device's operating-point
parameters saved at every point. Voltages and currents are stored as magnitudes (a PMOS table holds VSG, VSD,
VBS and the current out of its drain), as in the IHP course tables. Checked against `op` of the same device
(ngspice 47): ID and gm agree to ngspice's printed digits on sky130A nfet_01v8, pfet_01v8 and gf180mcuD nfet_03v3.

    python3 -I xt_techsweep.py --pdk sky130A --out <folder> [--models nfet_01v8,pfet_01v8] [--quick]

--quick sweeps a coarse grid (for tests). Writes <folder>/<model>.mat and prints one JSON line per table:
{"model": ..., "file": ..., "seconds": ...}; a failure prints {"error": ...} and exits 1. ngspice runs in a
scratch folder of its own with a .spiceinit that sets ngbehavior=hsa (sky130's models need it for nf and W).
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

W_UM = 5.0

# model -> polarity, per PDK; the instance line and the name of the device ngspice gives the BSIM4 model inside
# the PDK's subcircuit (sky130: m.xm1.msky130_fd_pr__<model>; gf180mcuD's binned models: m.xm1.m0)
PDKS = {
    "sky130A": {
        "models": {"nfet_01v8": "n", "pfet_01v8": "p", "nfet_01v8_lvt": "n", "pfet_01v8_lvt": "p",
                   "pfet_01v8_hvt": "p"},
        "lib": ".lib {root}/sky130A/libs.tech/ngspice/sky130.lib.spice tt",
        "instance": "xm1 d g 0 b sky130_fd_pr__{model} L={{lx}} W={w} nf=1",
        "device": "m.xm1.msky130_fd_pr__{model}",
        "scale": 1.0,          # L and W in um (the sky130 models are scaled)
        "vmax": 1.8, "step": 0.025,
        "lengths": [0.15, 0.18, 0.25, 0.3, 0.4, 0.5, 0.75, 1, 1.5, 2, 3, 4, 5, 10],
        "vsb": [0, 0.3, 0.6, 0.9],
    },
    "gf180mcuD": {
        "models": {"nfet_03v3": "n", "pfet_03v3": "p", "nfet_06v0": "n", "pfet_06v0": "p"},
        "lib": ".include {root}/gf180mcuD/libs.tech/ngspice/design.ngspice\n"
               ".lib {root}/gf180mcuD/libs.tech/ngspice/sm141064.ngspice typical",
        "instance": "xm1 d g 0 b {model} L={{lx}} W={w} nf=1",
        "device": "m.xm1.m0",
        "scale": 1e-6,
        "vmax": {"03v3": 3.3, "06v0": 6.0}, "step": 0.05,
        "lengths": {"03v3": [0.28, 0.35, 0.5, 0.75, 1, 1.5, 2, 3, 4, 5, 10],
                    "06v0": [0.5, 0.6, 0.75, 1, 1.5, 2, 3, 4, 5, 10]},
        "vsb": {"03v3": [0, 0.5, 1, 1.5], "06v0": [0, 1, 2, 3]},
    },
}

# saved per point; caps in pygmid's sign convention (CGS, CGD, CGB as positive capacitances)
PARAMS = ["id", "vth", "gm", "gmbs", "gds", "cgg", "cgs", "cgd", "cgb", "cdd", "css"]


def per_model(cfg, key, model):
    v = cfg[key]
    if isinstance(v, dict):
        return v["06v0" if "06v0" in model else "03v3"]
    return v


def grid(vmax, step, quick):
    if quick:
        step = round(vmax / 12, 4)
    n = int(round(vmax / step))
    return [round(i * step, 6) for i in range(n + 1)], step


def deck(pdk, model, root, lengths, vsbs, vmax, step):
    cfg = PDKS[pdk]
    pol = cfg["models"][model]
    sign = 1 if pol == "n" else -1
    scale = cfg["scale"]
    dev = "@" + cfg["device"].format(model=model)
    w = "%gu" % W_UM if scale != 1.0 else "%g" % W_UM
    lines = ["* xschem-tools techsweep: %s %s" % (pdk, model), cfg["lib"].format(root=root),
             ".param lx=%g%s" % (lengths[0], "u" if scale != 1.0 else ""),
             "vg g 0 0", "vd d 0 0", "vb b 0 0",
             cfg["instance"].format(model=model, w=w), ".temp 27", ".options savecurrents=0", ".control"]
    for i, L in enumerate(lengths):
        lines.append("alterparam lx=%g%s" % (L, "u" if scale != 1.0 else ""))
        lines.append("reset")
        # after reset: saved before it, only id follows the sweep (the rest keep their first value; ngspice 47)
        lines.append("save " + " ".join("%s[%s]" % (dev, p) for p in PARAMS))
        for j, vsb in enumerate(vsbs):
            lines.append("alter vb dc=%g" % (-sign * vsb))
            lines.append("dc vd 0 %g %g vg 0 %g %g" % (sign * vmax, sign * step, sign * vmax, sign * step))
            lines.append("wrdata ts_%d_%d.txt %s" % (i, j, " ".join("%s[%s]" % (dev, p) for p in PARAMS)))
            lines.append("destroy all")
    lines += ["quit", ".endc", ".end", ""]
    return "\n".join(lines)


def read_block(path, n):
    import numpy as np
    a = np.loadtxt(path, skiprows=1, ndmin=2)
    # wrdata with wr_singlescale: one scale column, then one column per vector
    if a.shape[0] != n:
        raise RuntimeError("%s: %d points, expected %d" % (os.path.basename(path), a.shape[0], n))
    return a[:, 1:]


def table(pdk, model, root, out, quick, ngspice="ngspice"):
    import numpy as np
    from scipy.io import savemat
    cfg = PDKS[pdk]
    if model not in cfg["models"]:
        raise ValueError("%s has no model %s (known: %s)" % (pdk, model, ", ".join(cfg["models"])))
    vmax = per_model(cfg, "vmax", model)
    volts, step = grid(vmax, cfg["step"], quick)
    lengths = per_model(cfg, "lengths", model)
    vsbs = per_model(cfg, "vsb", model)
    if quick:
        lengths = [lengths[0], lengths[len(lengths) // 2], lengths[-1]]
        vsbs = vsbs[:2]
    t0 = time.time()
    work = tempfile.mkdtemp(prefix="xt-techsweep-")
    try:
        with open(os.path.join(work, ".spiceinit"), "w") as f:
            f.write("set ngbehavior=hsa\nset ng_nomodcheck\nset wr_singlescale\nset wr_vecnames\noption numdgt=7\n")
        with open(os.path.join(work, "ts.cir"), "w") as f:
            f.write(deck(pdk, model, root, lengths, vsbs, vmax, step))
        r = subprocess.run([ngspice, "-b", "ts.cir"], cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           text=True)
        nv = len(volts)
        # [L, VGS, VDS, VSB]; the dc sweep runs VDS fastest
        data = {p: np.zeros((len(lengths), nv, nv, len(vsbs))) for p in PARAMS}
        for i in range(len(lengths)):
            for j in range(len(vsbs)):
                path = os.path.join(work, "ts_%d_%d.txt" % (i, j))
                if not os.path.exists(path):
                    raise RuntimeError("ngspice wrote no results (exit %d):\n%s" % (r.returncode, r.stdout[-1500:]))
                a = read_block(path, nv * nv)
                for k, p in enumerate(PARAMS):
                    data[p][i, :, :, j] = a[:, k].reshape(nv, nv)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    d = {
        "INFO": "%s %s, ngspice, xschem-tools techsweep (W %g um, 1 finger)" % (pdk, model, W_UM),
        "CORNER": "tt", "TEMP": 300.15,
        "L": np.array(lengths, float), "W": W_UM, "NFING": 1,
        "VGS": np.array(volts), "VDS": np.array(volts), "VSB": np.array(vsbs, float),
        "ID": abs(data["id"]), "VT": abs(data["vth"]), "GM": data["gm"], "GMB": data["gmbs"], "GDS": data["gds"],
        "CGG": data["cgg"], "CGS": -data["cgs"], "CGD": -data["cgd"], "CGB": -data["cgb"],
        "CDD": data["cdd"], "CSS": data["css"],
    }
    path = os.path.join(out, model + ".mat")
    savemat(path, {model: d})
    return {"model": model, "file": path, "seconds": round(time.time() - t0, 1),
            "points": len(lengths) * nv * nv * len(vsbs)}


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--pdk", required=True, choices=sorted(PDKS))
    ap.add_argument("--out", required=True)
    ap.add_argument("--models", default="", help="comma separated (default: every model of the PDK)")
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--pdk-root", default=os.environ.get("PDK_ROOT", "/foss/pdks"))
    a = ap.parse_args(argv[1:])
    models = [m for m in a.models.split(",") if m] or list(PDKS[a.pdk]["models"])
    try:
        os.makedirs(a.out, exist_ok=True)
    except OSError as e:
        print(json.dumps({"error": "can't make %s: %s" % (a.out, e.strerror)}), flush=True)
        return 1
    code = 0
    for m in models:
        try:
            print(json.dumps(table(a.pdk, m, a.pdk_root, a.out, a.quick)), flush=True)
        except Exception as e:
            print(json.dumps({"model": m, "error": str(e)}), flush=True)
            code = 1
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv))

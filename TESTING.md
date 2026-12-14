# Testing

The tests are shell scripts in `tests/`, one per part of the add-on. Most of them start xschem under Xvfb and
drive it the way a user would, then check the files, netlists, raw files and status-bar messages that result.
They need the tools of IIC-OSIC-TOOLS, so the usual way to run them is in that image. README.md and
docs/guide.md describe the parts being tested; the terms below (klayout-tools, the contract in `contract/`, the
SIMCMD and SIMMODELS blocks, kpex) are explained there.

## Running everything

```
scripts/test-in-docker.sh
```

This needs Docker and git. It:

1. pulls `hpretl/iic-osic-tools:2026.11` by digest (`sha256:bc8a36ad…e380`, about 12 GB unpacked) unless it is
   already there;
2. clones klayout-tools into `~/.cache/xschem-tools-tests/klayout-tools` and checks out the commit the script
   pins (`KT_REF`), the one whose `docs/contracts/xschem` matches `contract/`;
3. runs `tests/run.sh` in the image under Xvfb, as your own user id with a passwd entry (PyOPUS and xschem look
   the user up), with this checkout mounted read-only.

It exits non-zero if any check fails, and also if a test had to skip a part because a tool was missing: in the
pinned image nothing should be missing. Results go to `tests/out/`:

| File | What it has |
|---|---|
| `results.tap` | TAP 13, one line per check |
| `junit.xml` | the same as JUnit XML, one test suite per script, for CI |
| `logs/<name>.log` | each script's full output |

A full run takes about 25 minutes. Options, as environment variables:

| Variable | Default | Use |
|---|---|---|
| `KT_REF` | the pinned commit | test against another klayout-tools commit |
| `KT_DIR` | (clone) | use a klayout-tools checkout you already have |
| `OUT` | `tests/out` | where the results go |
| `XT_STRICT` | `1` | `0` lets missing tools skip instead of fail |
| `IMAGE` | the pinned digest | try a newer image |

Pass test names to run only those: `scripts/test-in-docker.sh simcfg contract`. Run directly
(below), some GUI tests save screenshots with `SHOTS=<dir>` (see README.md), and `scripts/check-contract.sh` compares `contract/` with a
klayout-tools checkout on its own.

GitHub Actions runs the same script on every pull request and on pushes to main
(`.github/workflows/tests.yml`) and keeps `tests/out` as an artifact.

## Inside a container you already use

In an IIC-OSIC-TOOLS container with this repository at `/foss/designs/xschem-tools`:

```
tests/run.sh                    # everything
tests/run.sh sweep opt          # tests/test_sweep.sh and tests/test_opt.sh
bash tests/test_simcfg.sh       # one script, its output only
KEEP=1 bash tests/test_e2e.sh   # keep the work folder to look at afterwards
```

In this setup a missing tool makes a script skip that part with a `skip` line and exit 77, which `tests/run.sh` counts as
SKIP, not as a pass. `XT_STRICT=1 tests/run.sh` counts it as a failure, as the Docker runner does. If there is no
X display, run under `xvfb-run -a`: ngspice's pipe mode, which the optimizer uses, crashes at start without one in
this image.

## What the tests cover

| Script | Covers |
|---|---|
| `test_hook.sh` | `scripts/hook-xschemrc.sh` against `contract/fixtures/xschemrc`, and the hooked rc loading in xschem |
| `test_keys.sh` | the keymaps, checked against xschem's own `keys.help`, and the keys sent to a drawing window |
| `test_symbols.sh` | the stimulus symbols netlisted and simulated in ngspice |
| `test_simcfg.sh` | sim configs against the contract's fixtures; the SIMCMD and SIMMODELS blocks, `meas` lines after their own analysis; folder and file names with `[ ]`, `$`, braces and spaces, which must not run as Tcl when xschem netlists |
| `test_simdlg.sh` | the Simulation command dialog |
| `test_simrun.sh` | Simulate extracted views: klayout-tools' deck, ngspice, loading; failed `meas` lines reported, raw file still loaded; Compare, once and over a tt/ss × 27/85 °C sweep |
| `test_sweep.sh` | sweeps: the loop in ngspice (tran and ac), a run in xschem, post-layout corners, failed measurements |
| `test_pvt.sh` | PVT batches through klayout-tools against the interactive sweep; `results.json` against the schema |
| `test_gmid.sh` | gm/ID lookups against ngspice (IHP), readout and sizing in xschem; sky130A and gf180mcuD tables from `xt_techsweep.py` against ngspice's op; the sky130A readout making its tables and drawing the chart (`XT_TECHSWEEP_QUICK=1`: a coarse grid) |
| `test_opt.sh` | the optimizer: files, `.param` editing, the helper on known answers, ngspice crashing or exiting, a run in xschem |
| `test_layout.sh` | xschem → KLayout requests against a stand-in listener; KLayout → xschem through the Tcl server, which must listen on 127.0.0.1 only and refuse connections on the container's network address |
| `test_launcher.sh` | the project launcher: profiles, corrupt `projects.json` files, the launch environment, the window under Xvfb |
| `test_contract.sh` | the contract against the pinned klayout-tools: `contract/` matches its copy, versions agree, both sides read the fixture configs, the add-on's requests go to klayout-tools' own listener over TCP (including an over-long error, which `messages.schema.json` caps at 4096 characters), and klayout-tools' own xprobe and xfollow code drives xschem |
| `test_e2e.sh` | sky130A end to end, numbers checked against `tests/e2e/golden.json`: the inverter through Simulate, a 12-condition sweep, the same conditions as a PVT batch, and Optimize; klayout-tools' `ota5t` OTA through Simulate, Simulate extracted views with its RC view (kpex), Compare, and Compare over a tt/ss sweep (its tt rows within 0.1% of Compare's) |

## Golden values

`tests/e2e/golden.json` holds the numbers `test_e2e.sh` expects, per testbench, and the tolerance for each,
matched by key pattern (first match wins). A key is `<step>.<measurement>`, with the condition in between for
sweeps and PVT batches (`sweep.tt/-40/1.62.tpd_hl`):

```json
"inv": {"tolerances": [["*.tpd_*", {"rel": 0.02}], ["optimize.wn", {"rel": 0.03}]], "values": {...}}
```

Every golden value must come out of the run within its tolerance; values the run has that golden.json lacks are
listed and don't fail. When a change to the image, the PDK or klayout-tools moves the numbers on purpose, rerun
with `UPDATE_GOLDEN=1 bash tests/test_e2e.sh` (it rewrites the values and keeps the tolerances) and explain the
change in the commit.

## Adding a test

Add to the script for that part, or make a new `tests/test_<name>.sh`; `tests/run.sh` finds it by name. A script:

- starts with `set -uo pipefail`, sets `here` to the repository and sources `tests/lib.sh`;
- prints one line per check, `ok   <what>` or `FAIL <what>`, and sets `fail=1` on a failure (most scripts use a
  `check "<what>" "<shell condition>"` helper);
- calls `skip "<what>: <why>"` when a tool it needs is missing, then carries on or calls `finish`;
- ends with `finish`, which exits 1 after a failure, 77 after a skip, else 0;
- works in a `mktemp -d` folder, removed on exit unless `KEEP` is set, and never writes into the repository
  (the Docker runner mounts it read-only).

For checks inside xschem, write a Tcl script in `tests/tcl/` that the test passes to `xschem --command`, have it
write `ok`/`FAIL` lines to a file named by an environment variable, and print that file from the shell script.
`tests/tcl/e2e_gui.tcl` and `tests/tcl/pvt_gui.tcl` are examples. Redefine `tk_messageBox` in the script as a proc that
records the message and returns the answer you want, so a dialog can't block the run, and wait for each run to
end by looping on `update` while its `busy` variable (`xschem_tools::simrun::busy`, `...::compare::busy`, ...)
is set.

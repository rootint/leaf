#!/usr/bin/env python3
"""Summarise a drive.swift run: python3 analyze.py run1 power.log"""
import csv, re, sys, statistics as st
from collections import defaultdict
from datetime import datetime

run, plog = sys.argv[1], sys.argv[2]

# phase boundaries and per-process rusage counters
rows = list(csv.DictReader(open(f"{run}/boundaries.csv")))
snap = defaultdict(dict)          # label -> proc -> row
for r in rows:
    snap[r["label"]][r["proc"]] = r
phases = []
for lab in snap:
    if lab.endswith(":start"):
        base = lab[: -len(":start")]
        if base + ":end" in snap:
            phases.append(base)

# powermetrics: per-sample timestamp, system CPU/GPU power, per-process energy impact
samples = []
cur = None
head = re.compile(r"\*\*\* Sampled system activity \((.+?) ([+-]\d{4})\) \(([\d.]+)ms elapsed\)")
for line in open(plog, errors="replace"):
    m = head.match(line)
    if m:
        t = datetime.strptime(m.group(1) + " " + m.group(2), "%a %b %d %H:%M:%S %Y %z").timestamp()
        cur = {"t": t, "procs": {}}
        samples.append(cur)
        continue
    if cur is None:
        continue
    if line.startswith("CPU Power:"):
        cur["cpu"] = float(line.split()[2])
    elif line.startswith("GPU Power:") and "gpu" not in cur:
        cur["gpu"] = float(line.split()[2])
    else:
        for name in ("WindowServer", "Leaf Metal", "sublime_text", "plugin_host-3.14"):
            if line.startswith(name + " "):
                cur["procs"][name] = float(line.split()[-1])  # Energy Impact

batt = [(float(r["epoch"]), -int(r["battery_power_mW"])) for r in csv.DictReader(open(f"{run}/battery.csv"))]

def window(rowsT, t0, t1, key):
    v = [key(s) for s in rowsT if t0 + 1 <= s["t"] <= t1 and key(s) is not None]
    return st.mean(v) if v else float("nan")

out = []
for ph in phases:
    a, b = snap[ph + ":start"], snap[ph + ":end"]
    t0, t1 = float(next(iter(a.values()))["epoch"]), float(next(iter(b.values()))["epoch"])
    dt = t1 - t0
    rec = {"phase": ph, "secs": dt}
    for proc, short in (("Leaf Metal", "leaf"), ("sublime_text", "subl"), ("plugin_host-3.14", "plug")):
        if proc in a and proc in b:
            rec[f"{short}_mW"] = (int(b[proc]["energy_nj"]) - int(a[proc]["energy_nj"])) / 1e6 / dt
            rec[f"{short}_cpu%"] = (int(b[proc]["cpu_ns"]) - int(a[proc]["cpu_ns"])) / 1e7 / dt
            rec[f"{short}_wk/s"] = (int(b[proc]["intr_wakeups"]) - int(a[proc]["intr_wakeups"])) / dt
            rec[f"{short}_MB"] = int(b[proc]["footprint"]) / 2**20
            rec[f"{short}_wrKB"] = (int(b[proc]["writes"]) - int(a[proc]["writes"])) / 1024
    rec["sysCPU_mW"] = window(samples, t0, t1, lambda s: s.get("cpu"))
    rec["sysGPU_mW"] = window(samples, t0, t1, lambda s: s.get("gpu"))
    rec["WS_EI"] = window(samples, t0, t1, lambda s: s["procs"].get("WindowServer"))
    rec["battery_mW"] = st.mean([p for t, p in batt if t0 + 3 <= t <= t1] or [float("nan")])
    out.append(rec)

cols = ["phase", "secs", "leaf_mW", "leaf_cpu%", "leaf_wk/s", "leaf_MB", "leaf_wrKB", "subl_mW", "subl_cpu%",
        "subl_wk/s", "subl_MB", "plug_mW", "sysCPU_mW", "sysGPU_mW", "WS_EI", "battery_mW"]
f = open(f"{run}/summary.csv", "w")
w = csv.writer(f)
w.writerow(cols)
for r in out:
    w.writerow([r.get(c, "") if isinstance(r.get(c), str) else f"{r.get(c, float('nan')):.2f}" for c in cols])
f.close()
print(open(f"{run}/summary.csv").read())

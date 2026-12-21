#!/usr/bin/env python3
"""Helpers for autoro (autosim.il).

  autoro_tools.py measure <jobs.txt>
      for every run directory listed: reads psf/tran.tran.tran (psfascii), writes result.txt =
      "f_Hz P_W periods" or "none". f from rising VDD/2 crossings of the middle node after tstop/4,
      P = VDD * time-average of the DUT supply currents over the same whole periods.
"""
import os, re, sys

def parse(path, names):
    data = {n: [] for n in names}; t = []; inval = False
    for line in open(path):
        if line.startswith("VALUE"):
            inval = True; continue
        if not inval:
            continue
        f = line.split()
        if len(f) < 2:
            continue
        k = f[0].strip('"')
        try:
            v = float(f[1])
        except ValueError:
            continue
        if k == "time":
            t.append(v)
        elif k in data:
            data[k].append(v)
    return t, data

def measure_one(rd):
    ro = open(os.path.join(rd, "ro.scs")).read()
    vdd = float(re.search(r"parameters VDD=(\S+)", ro).group(1))
    tstop = float(re.search(r"tran tran stop=(\S+)", ro).group(1))
    mid = re.search(r"^save n0 (\S+)", ro, re.M).group(1)
    curs = ["V_DUT:p", "V_DUTG:p", "V_DUTg:p"]
    psf = os.path.join(rd, "psf", "tran.tran.tran")
    if not os.path.exists(psf):
        return None
    t, d = parse(psf, [mid] + curs)
    v = d[mid]
    xs = [t[i-1] + (vdd/2 - v[i-1]) / (v[i] - v[i-1]) * (t[i] - t[i-1])
          for i in range(1, len(t)) if t[i] >= tstop / 4 and v[i-1] < vdd/2 <= v[i]]
    if len(xs) < 3:
        return None
    f = (len(xs) - 1) / (xs[-1] - xs[0])
    cur = [sum(d[k][i] for k in curs if d[k]) for i in range(len(t))]
    a, b = xs[0], xs[-1]; acc = 0.0
    for i in range(1, len(t)):
        lo, hi = max(t[i-1], a), min(t[i], b)
        if hi > lo:
            acc += 0.5 * (cur[i-1] + cur[i]) * (hi - lo)
    return f, abs(vdd * acc / (b - a)), len(xs) - 1

if __name__ == "__main__":
    if sys.argv[1] == "measure":
        for rd in open(sys.argv[2]).read().split():
            r = measure_one(rd)
            open(os.path.join(rd, "result.txt"), "w").write("none\n" if r is None else "%.9g %.9g %d\n" % r)

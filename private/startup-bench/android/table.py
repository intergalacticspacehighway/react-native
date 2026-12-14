#!/usr/bin/env python3
"""Summarize bench.py output. usage: table.py OUT.jsonl [REF_PKG]

Prints per-app medians (IQR) and, against REF_PKG (default: first app), the median of
the paired per-round differences with a 95% bootstrap CI and how many rounds it wins.
"""
import json, random, statistics as st, sys
from collections import defaultdict

recs = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
recs = [r for r in recs if r["round"] >= 0]
pkgs = list(dict.fromkeys(r["pkg"] for r in recs))
ref = sys.argv[2] if len(sys.argv) > 2 else pkgs[0]
by = defaultdict(dict)
for r in recs:
    by[r["pkg"]][r["round"]] = r


def q(xs, p):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(p * len(xs)))]


def boot(d, n=4000):
    random.seed(1)
    ms = sorted(st.median(random.choices(d, k=len(d))) for _ in range(n))
    return ms[int(0.025 * n)], ms[int(0.975 * n)]


print(f"{'app':38} {'n':>3} {'TTID':>14} {'TTFD':>14} {'draw':>14} empty>0  maxTherm")
for p in pkgs:
    rs = list(by[p].values())
    row = f"{p:38} {len(rs):3}"
    for k in ("ttid", "ttfd", "draw"):
        xs = [r[k] for r in rs if r[k] is not None]
        row += f" {st.median(xs):6.0f} ({q(xs,.25):.0f}-{q(xs,.75):.0f})" if xs else f" {'-':>14}"
    row += f" {sum(1 for r in rs if (r['empty'] or 0) > 0):5}/{len(rs)}  {max(r['thermal'] for r in rs)}"
    print(row)
print()
for p in pkgs:
    if p == ref:
        continue
    for k in ("ttid", "ttfd", "draw"):
        d = [by[p][i][k] - by[ref][i][k] for i in by[p] if i in by[ref] and by[p][i][k] is not None and by[ref][i][k] is not None]
        if not d:
            continue
        lo, hi = boot(d)
        wins = sum(1 for x in d if x < 0)
        print(f"{p} - {ref} {k}: median {st.median(d):+.0f} ms  CI [{lo:+.0f}, {hi:+.0f}]  faster in {wins}/{len(d)}")

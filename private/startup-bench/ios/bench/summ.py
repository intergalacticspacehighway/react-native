import json,sys,statistics as st,collections
# usage: summ.py file.jsonl ... ; groups by label prefix (before last '-'), drops index 0 (warm-up)
rows={}
for f in sys.argv[1:]:
  for l in open(f):
    try: d=json.loads(l)
    except: continue
    rows[d['label']]=d
g=collections.defaultdict(list)
for lab,d in rows.items():
  if '-' not in lab: continue
  p,i=lab.rsplit('-',1)
  if i=='0': continue
  fin=d['final']; cs=d['commits']
  full=next((c[0] for c in cs if c[1]>=0.9*fin),None)
  first=cs[0][0] if cs else None
  g[p].append((full,first,d['marks'].get('probeLoaded'),d['thermal'],fin))
for p,v in sorted(g.items()):
  fu=[x[0] for x in v if x[0]]; fi=[x[1] for x in v if x[1]]
  print(f"{p:10s} n={len(v)} full med={st.median(fu):6.1f} [{min(fu):.1f}-{max(fu):.1f}] first={st.median(fi):6.1f} main={st.median([x[2] for x in v]):5.1f} thermal={max(x[3] for x in v)} final={v[0][4]}")

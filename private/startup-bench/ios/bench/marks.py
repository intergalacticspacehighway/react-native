import json,sys,statistics as st,collections
# usage: marks.py file.jsonl [prefix]: median of each mark (skip -0), sorted by time, plus FULL
m=collections.defaultdict(list); pre=sys.argv[2] if len(sys.argv)>2 else ''
for l in open(sys.argv[1]):
  d=json.loads(l)
  if d['label'].endswith('-0') or not d['label'].startswith(pre): continue
  for k,v in d['marks'].items(): m[k].append(v)
  m['FULL'].append(next(c[0] for c in d['commits'] if c[1]>=0.9*d['final']))
  m['FIRSTCOMMIT'].append(d['commits'][0][0])
prev=None
for k,v in sorted(m.items(), key=lambda kv: st.median(kv[1])):
  t=st.median(v); print(f"{k:28s} {t:7.1f}  +{(t-prev) if prev else 0:5.1f}  n={len(v)}"); prev=t

import json,sys,random,statistics as st
# usage: paired.py file.jsonl A B : paired diff (B - A) of full-screen time by launch index
rows={}
for l in open(sys.argv[1]):
  d=json.loads(l); rows[d['label']]=d
def full(d): return next((c[0] for c in d['commits'] if c[1]>=0.9*d['final']),None)
A,B=sys.argv[2],sys.argv[3]
diffs=[]
for lab,d in rows.items():
  if not lab.startswith(A+'-') or lab.endswith('-0'): continue
  i=lab.rsplit('-',1)[1]; e=rows.get(B+'-'+i)
  if e and full(d) and full(e): diffs.append(full(e)-full(d))
random.seed(1); bs=sorted(st.median(random.choices(diffs,k=len(diffs))) for _ in range(4000))
print(f"{B} - {A}: median {st.median(diffs):+.1f} ms  CI [{bs[100]:+.1f}, {bs[3900]:+.1f}]  n={len(diffs)}  B faster in {sum(x<0 for x in diffs)}/{len(diffs)}")

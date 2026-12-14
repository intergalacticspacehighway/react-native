# usage: tpsub.py <xml> <thread> <root-func-substring> : inclusive counts of frames ABOVE root (callees)
import sys, xml.etree.ElementTree as ET, collections
root = ET.parse(sys.argv[1]).getroot(); want=sys.argv[2]; rf=sys.argv[3]
ids={}
def resolve(e):
    if 'ref' in e.attrib: return ids[e.attrib['ref']]
    if 'id' in e.attrib: ids[e.attrib['id']]=e
    for c in e: resolve(c)
    return e
incl=collections.Counter(); selfc=collections.Counter(); n=0
for row in root.iter('row'):
    els={c.tag: resolve(c) for c in row}
    th=els.get('thread')
    if th is None or want not in th.attrib.get('fmt',''): continue
    bt=els.get('tagged-backtrace') or els.get('backtrace')
    if bt is None: continue
    fr=[ids.get(f.attrib.get('ref'),f).attrib.get('name','?') for f in bt.iter('frame')]
    idx=[i for i,f in enumerate(fr) if rf in f]
    if not idx: continue
    n+=1; top=fr[:idx[-1]+1]
    selfc[fr[0]]+=1
    for f in set(top): incl[f]+=1
print('samples',n)
for f,c in incl.most_common(45): print(f"{c:4d} {f[:150]}")
print('-- self')
for f,c in selfc.most_common(20): print(f"{c:4d} {f[:150]}")

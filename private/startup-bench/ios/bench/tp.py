# usage: tp.py <time-profile.xml> <thread-substring> [t0_ms t1_ms] : inclusive/self time per function for one thread
import sys, xml.etree.ElementTree as ET, collections
root = ET.parse(sys.argv[1]).getroot()
want = sys.argv[2]; t0 = float(sys.argv[3]) if len(sys.argv) > 3 else 0; t1 = float(sys.argv[4]) if len(sys.argv) > 4 else 1e12
ids = {}
def resolve(e):
    if 'ref' in e.attrib: return ids[e.attrib['ref']]
    if 'id' in e.attrib: ids[e.attrib['id']] = e
    for c in e: resolve(c)
    return e
incl = collections.Counter(); selfc = collections.Counter(); n = 0; times = []
for row in root.iter('row'):
    els = {c.tag: resolve(c) for c in row}
    th = els.get('thread'); 
    if th is None: continue
    tname = th.attrib.get('fmt', '')
    if want not in tname: continue
    t = int(els['sample-time'].text) / 1e6
    times.append(t)
    if not (t0 <= t <= t1): continue
    bt = els.get('tagged-backtrace') or els.get('backtrace')
    if bt is None: continue
    frames = []
    for f in bt.iter('frame'):
        f = ids.get(f.attrib.get('ref'), f)
        frames.append(f.attrib.get('name', '?'))
    if not frames: continue
    n += 1
    selfc[frames[0]] += 1
    for fn in set(frames): incl[fn] += 1
print(f"samples={n} (thread times {min(times):.1f}..{max(times):.1f} ms)")
print("-- inclusive"); [print(f"{c:4d} {fn[:140]}") for fn, c in incl.most_common(60)]
print("-- self"); [print(f"{c:4d} {fn[:140]}") for fn, c in selfc.most_common(25)]

#!/usr/bin/env python3
"""Print the startup timeline of one app from a Perfetto trace.

usage: slices.py TRACE PKG [MIN_MS] [MAX_DEPTH]
Times are ms from the process start. Also prints per-thread running time until the
first frame with content (approximated by the 'Fully drawn' or the last DrawFrame).
"""
import sys
from perfetto.trace_processor import TraceProcessor

trace, pkg = sys.argv[1], sys.argv[2]
min_ms = float(sys.argv[3]) if len(sys.argv) > 3 else 2
max_depth = int(sys.argv[4]) if len(sys.argv) > 4 else 1
tp = TraceProcessor(trace=trace)
p = list(tp.query(f"select upid, start_ts, pid from process where name = '{pkg}' order by start_ts desc limit 1"))[0]
start = p.start_ts
# launch begins in system_server; find the launching slice
q = f"""
select s.ts, s.dur, s.name, s.depth, t.name as tname, t.tid, t.utid
from slice s join thread_track tt on s.track_id = tt.id join thread t using(utid)
where t.upid = {p.upid} and s.depth <= {max_depth} and s.dur >= {min_ms * 1e6}
order by s.ts
"""
for r in tp.query(q):
    print(f"{(r.ts - start) / 1e6:8.1f} {r.dur / 1e6:7.1f}  {r.tname[:16]:16} {'  ' * r.depth}{r.name[:110]}")

print("\n-- thread CPU time (running) in first 1500 ms after process start --")
q = f"""
select t.name as tname, t.tid, sum(min(ss.ts + ss.dur, {start} + 1500e6) - ss.ts) as run
from sched_slice ss join thread t using(utid)
where t.upid = {p.upid} and ss.ts < {start} + 1500e6
group by t.utid order by run desc limit 15
"""
for r in tp.query(q):
    print(f"{r.tname[:20]:20} {r.tid:6} {r.run / 1e6:7.1f} ms")

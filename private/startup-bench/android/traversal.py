# Copyright (c) Meta Platforms, Inc. and affiliates.
# Licensed under the MIT license in the root LICENSE file.

"""Measure first window traversal and renderer work in Android startup traces."""

import json
import sys
from pathlib import Path
from statistics import median

from perfetto.trace_processor import TraceProcessor


def measure(path, package):
    with TraceProcessor(trace=str(path)) as tp:
        (tr,) = tp.query(f"""
            SELECT s.ts, s.dur, t.utid, p.upid, p.start_ts
            FROM slice s JOIN thread_track tt ON s.track_id=tt.id
            JOIN thread t USING(utid) JOIN process p USING(upid)
            WHERE p.name='org.reactjs.startup.{package}' AND t.tid=p.pid
              AND s.name='traversal' AND s.dur>0 ORDER BY s.ts LIMIT 1
        """)
        end = tr.ts + tr.dur
        slices = list(
            tp.query(f"""
            SELECT s.ts, s.dur, s.name, t.utid={tr.utid} AS main
            FROM slice s JOIN thread_track tt ON s.track_id=tt.id JOIN thread t USING(utid)
            WHERE t.upid={tr.upid} AND (t.utid={tr.utid} OR t.name='RenderThread')
              AND s.ts>={tr.ts} AND s.ts<{end}+500000000 AND s.dur>0 ORDER BY s.ts
        """)
        )
        states = list(
            tp.query(f"""
            SELECT ts, dur, state FROM thread_state WHERE utid={tr.utid}
              AND ts<{end} AND ts+dur>{tr.ts} ORDER BY ts
        """)
        )

        def overlap(s, start, stop):
            return max(0, min(s.ts + s.dur, stop) - max(s.ts, start))

        def first(prefix, main=True):
            return next(
                s
                for s in slices
                if s.main == main and s.name.startswith(prefix) and s.ts < end
            )

        def total(prefix, main, start, stop):
            return sum(
                overlap(s, start, stop)
                for s in slices
                if s.main == main and s.name.startswith(prefix)
            )

        def state_ms(start, stop, labels):
            return (
                sum(overlap(s, start, stop) for s in states if s.state in labels) / 1e6
            )

        def shader_in_op(frame, op):
            return (
                sum(
                    total("shader_compile", False, s.ts, s.ts + s.dur)
                    for s in slices
                    if not s.main
                    and s.name == op
                    and frame.ts <= s.ts < frame.ts + frame.dur
                )
                / 1e6
            )

        window = first("VRI[")
        draw = first("draw-VRI[")
        after = draw.ts + draw.dur
        frames = [s for s in slices if not s.main and s.name.startswith("DrawFrames")]
        frame = frames[0]
        done = frame.ts + frame.dur
        assert tr.ts <= window.ts <= window.ts + window.dur <= draw.ts <= after <= end
        report = next(
            s for s in slices if s.main and s.name.startswith("reportFullyDrawn()")
        )
        content = next(s for s in frames if s.ts >= report.ts)
        metrics = {
            "throughContentRender": (content.ts + content.dur - tr.ts) / 1e6,
            "firstFrameRectShader": shader_in_op(frame, "FillRectOp"),
            "firstFrameTextShader": shader_in_op(frame, "AtlasTextOp"),
            "contentFrameTextShader": shader_in_op(content, "AtlasTextOp"),
            "contentFrameStartFromProcess": (content.ts - tr.start_ts) / 1e6,
            "contentFrameEndFromProcess": (content.ts + content.dur - tr.start_ts)
            / 1e6,
            "startFromProcess": (tr.ts - tr.start_ts) / 1e6,
            "traversal": tr.dur / 1e6,
            "beforeWindow": (window.ts - tr.ts) / 1e6,
            "window": window.dur / 1e6,
            "binderInWindow": total(
                "binder transaction", True, window.ts, window.ts + window.dur
            )
            / 1e6,
            "windowToDraw": (draw.ts - window.ts - window.dur) / 1e6,
            "draw": draw.dur / 1e6,
            "afterDraw": (end - after) / 1e6,
            "mainRunning": state_ms(tr.ts, end, ["Running"]),
            "mainRunnable": state_ms(tr.ts, end, ["R", "R+"]),
            "mainSleeping": state_ms(tr.ts, end, ["S", "D"]),
            "afterDrawSleeping": state_ms(after, end, ["S", "D"]),
            "afterDrawSleepingDuringRender": state_ms(
                max(after, frame.ts), min(done, end), ["S", "D"]
            ),
            "renderFrame": frame.dur / 1e6,
            "shaderCompile": total("shader_compile", False, frame.ts, done) / 1e6,
            "cacheMiss": total("cache_miss", False, frame.ts, done) / 1e6,
            "driverCompile": total("driver_compile_shader", False, frame.ts, done)
            / 1e6,
            "endMinusRenderEnd": (end - done) / 1e6,
        }
        for phase in tp.query(f"""
            SELECT s.name, s.dur FROM slice s JOIN thread_track tt ON s.track_id=tt.id
            WHERE tt.utid={tr.utid} AND s.ts<{tr.ts} AND s.dur>0
              AND s.name IN ('bindApplication','activityStart','activityResume')
            ORDER BY s.ts
        """):
            metrics.setdefault(phase.name, phase.dur / 1e6)
        if package == "bare":
            (commit,) = tp.query(f"""
                SELECT s.ts+s.dur AS done FROM slice s JOIN thread_track tt ON s.track_id=tt.id
                JOIN thread t USING(utid) WHERE t.upid={tr.upid}
                  AND s.name='UIManager::completeSurface' AND s.dur>0 ORDER BY s.ts LIMIT 1
            """)
            metrics["remainingTraversalAtCommit"] = (
                max(0, end - max(commit.done, tr.ts)) / 1e6
            )
            text = next(
                s
                for s in slices
                if s.main and s.name.endswith("createViewUnsafe(RCTText)")
            )
            assert text.ts < report.ts
            metrics.update(
                contentFrameShader=total(
                    "shader_compile", False, content.ts, content.ts + content.dur
                )
                / 1e6,
                contentFrameRender=content.dur / 1e6,
            )
        return {k: round(v, 3) for k, v in metrics.items()}


def analyze(directory):
    report = {}
    for name, package in [("reactNative", "bare"), ("compose", "compose")]:
        paths = sorted(directory.rglob(f"StartupTest_{name}_iter*.perfetto-trace"))
        if len(paths) != 10:
            raise ValueError(f"Expected 10 traces for {name}, found {len(paths)}")
        samples = {p.name: measure(p, package) for p in paths}
        summary = {
            k: round(median(s[k] for s in samples.values()), 2)
            for k in next(iter(samples.values()))
        }
        report[name] = {"medianMs": summary, "samplesMs": samples}
        print(directory.name, name, summary, flush=True)
    (directory / "traversal.json").write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        analyze(Path(arg))

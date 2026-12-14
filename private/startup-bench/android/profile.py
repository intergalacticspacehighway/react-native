# Copyright (c) Meta Platforms, Inc. and affiliates.
#
# This source code is licensed under the MIT license found in the
# LICENSE file in the root directory of this source tree.

"""Extract startup phase timings from an Android Macrobenchmark run."""

import argparse
import json
from collections import defaultdict
from pathlib import Path
from statistics import median

from perfetto.trace_processor import TraceProcessor

# Trace slices can be nested or run in parallel. Keep the first occurrence of
# each phase and its timestamps instead of adding durations across threads.
QUERY = """
WITH phases AS (
  SELECT s.name, s.ts, s.dur, p.start_ts,
         row_number() OVER (PARTITION BY s.name ORDER BY s.ts) AS occurrence
  FROM slice s JOIN thread_track tt ON s.track_id = tt.id
  JOIN thread t ON t.utid = tt.utid
  JOIN process p ON p.upid = t.upid
  WHERE p.name = 'org.reactjs.startup.bare'
    AND s.dur > 0 AND s.ts >= p.start_ts
    AND (s.name GLOB 'soloader.NativeDeps.getDependencies*' OR s.name IN (
      'StartupPrelink', 'StartupPrelinkFailed', 'Startup',
      'bindApplication', 'StartupWaitForLibrary', 'activityStart', 'activityResume', 'WarmText',
      'SoLoader.loadLibrary[libreactnative.so]', 'SoLoader.loadLibrary[libhermesvm.so]',
      'ReactActivityDelegate.onCreate::init', 'ReactInstance.initialize',
      'ReactInstance.initialize#initTurboModules', 'ReactInstance.initialize#initFabric',
      'ReactInstance::loadScript', 'AppRegistryBinding::startSurface',
      'ReactInstance.prerenderSurface', 'ReactInstance.startSurface',
      'initializeEagerTurboModules', 'StartupFirstDrawWithText', 'StartupFirstDrawEmpty',
      'UIManager::completeSurface', 'Creating EGLContext', 'traversal',
      'SurfaceMountingManager::createViewUnsafe(RCTView)',
      'SurfaceMountingManager::createViewUnsafe(RCTText)',
      'YogaLayoutableShadowNode::yogaNodeMeasureCallbackConnector'
    ))
)
SELECT name, (ts - start_ts) / 1e6 AS start_ms, dur / 1e6 AS duration_ms,
       (ts + dur - start_ts) / 1e6 AS end_ms
FROM phases WHERE occurrence = 1 ORDER BY ts
"""


def profile(directory, split=False):
    query = (
        QUERY.replace("org.reactjs.startup.bare", "org.reactjs.startup.bare.split")
        if split
        else QUERY
    )
    traces = sorted(directory.rglob("StartupTest_reactNative_iter*.perfetto-trace"))
    if len(traces) != 10:
        raise ValueError(f"Expected ten RN traces, got {len(traces)}")
    phases = defaultdict(list)
    for trace in traces:
        with TraceProcessor(trace=str(trace)) as processor:
            for row in processor.query(query):
                phases[row.name].append(
                    dict(
                        trace=trace.name,
                        start=row.start_ms,
                        duration=row.duration_ms,
                        end=row.end_ms,
                    )
                )
    if len(phases.get("ReactInstance.initialize", [])) != len(traces):
        raise ValueError("Missing ReactInstance.initialize in one or more traces")
    result = {}
    for name, samples in phases.items():
        medians = {
            key: round(median(item[key] for item in samples), 2)
            for key in ("start", "duration", "end")
        }
        result[name] = {"medianMs": medians, "samples": samples}
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument(
        "--split", action="store_true", help="Profile the isolated split install"
    )
    args = parser.parse_args()
    directory = args.directory
    phases = profile(directory, args.split)
    (directory / "phases.json").write_text(json.dumps(phases, indent=2) + "\n")
    # Total work across libraries. This can overlap UI startup and is not wall-clock latency.
    lookups = defaultdict(float)
    for name, phase in phases.items():
        if name.startswith("soloader.NativeDeps.getDependencies["):
            for item in phase["samples"]:
                lookups[item["trace"]] += item["duration"]
    if lookups:
        if len(lookups) != 10:
            raise ValueError("Incomplete dependency lookup traces")
        summary = {"medianMs": median(lookups.values()), "samplesMs": lookups}
        (directory / "dependency-lookup.json").write_text(
            json.dumps(summary, indent=2) + "\n"
        )
        print("Total first dependency lookups (ms)", summary["medianMs"])
    for name, phase in phases.items():
        print(name, len(phase["samples"]), phase["medianMs"])

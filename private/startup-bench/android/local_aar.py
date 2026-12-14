# Copyright (c) Meta Platforms, Inc. and affiliates.
# Licensed under the MIT license in the root LICENSE file.

"""Use a local release AAR with the pinned fixture's Gradle dependency graph."""

import hashlib
import json
import os
import shutil
import sys
from pathlib import Path

fixture = Path(__file__).resolve().parent / "fixture"
version = json.loads((fixture / "package.json").read_text())["dependencies"][
    "react-native"
]
home = Path(os.environ.get("GRADLE_USER_HOME", Path.home() / ".gradle"))
cache = home / "caches/modules-2/files-2.1/com.facebook.react/react-android" / version
root = Path(sys.argv[2]).resolve()
dest = root / "com/facebook/react/react-android" / version
dest.mkdir(parents=True, exist_ok=True)


def cached(suffix):
    files = list(cache.glob(f"*/react-android-{version}{suffix}"))
    if len(files) != 1:
        sys.exit(
            f"Expected one cached {suffix} for RN {version}. Assemble baseline first."
        )
    return files[0]


module = cached(".module")
metadata = json.loads(module.read_text())
shutil.copy(cached(".pom"), dest)
data = Path(sys.argv[1]).read_bytes()
digests = {
    key: hashlib.new(key, data).hexdigest()
    for key in ("sha512", "sha256", "sha1", "md5")
}
replaced = False
for variant in metadata["variants"]:
    for artifact in variant.get("files", []):
        name = artifact["name"]
        if name.endswith("-release.aar"):
            (dest / name).write_bytes(data)
            artifact.update(size=len(data), **digests)
            replaced = True
        elif name.endswith("-debug.aar"):
            # Android tooling can resolve debug metadata during release configuration.
            debug = list(cache.glob(f"*/{name}"))
            if debug and not (dest / name).exists():
                (dest / name).symlink_to(debug[0])
if not replaced:
    sys.exit("Missing release variant")
(dest / module.name).write_text(json.dumps(metadata))
(root.parent / "react-android.sha256").write_text(digests["sha256"] + "\n")

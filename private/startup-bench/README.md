# RN startup vs native

Cold-start benchmark of the same shop screen in React Native, SwiftUI, UIKit and Compose.

- `ios/` — iPhone bench. Apps in `ios/apps`, RN app is `private/helloworld` in `~/Desktop/code/rn-startup-ios`. Run `bench/abblock.sh OUT N label=envjson ...`, then `bench/summ.py`, `bench/paired.py`, `bench/marks.py`.
- `android/` — Lava phone bench. Fixture app in `android/fixture` (`turbo` variant), RN library from `~/Desktop/code/rn-startup-android`. Run `bench.py SERIAL OUT ROUNDS pkg...`, then `table.py`. Switches per APK: `adb shell setprop debug.sb.<suffix> hold,sysload,prefetch`.

Metric: process start to the first frame that shows the full screen.

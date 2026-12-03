/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#pragma once

#include <fbjni/NativeRunnable.h>
#include <fbjni/fbjni.h>

namespace facebook::react {

class JMainThreadScheduler : public jni::JavaClass<JMainThreadScheduler> {
 public:
  constexpr static auto kJavaDescriptor = "Lcom/facebook/react/runtime/MainThreadScheduler;";

  /*
   * Registers the native methods, and gives `setMainThreadScheduler` the
   * Android main thread.
   */
  static void registerNatives();

 private:
  static void unsafeExecuteOnMainThreadSync(jni::alias_ref<jclass> /*unused*/, jni::alias_ref<jni::JRunnable> runnable);
};

} // namespace facebook::react

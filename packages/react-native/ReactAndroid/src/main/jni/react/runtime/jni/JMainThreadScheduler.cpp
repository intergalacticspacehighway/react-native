/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#include "JMainThreadScheduler.h"

#include <ReactCommon/RuntimeExecutorSyncUIThreadUtils.h>
#include <unistd.h>

namespace facebook::react {

namespace {

struct JLooper : jni::JavaClass<JLooper> {
  constexpr static auto kJavaDescriptor = "Landroid/os/Looper;";

  static jni::local_ref<javaobject> getMainLooper() {
    static auto method =
        javaClassStatic()->getStaticMethod<javaobject()>("getMainLooper");
    return method(javaClassStatic());
  }
};

struct JHandler : jni::JavaClass<JHandler> {
  constexpr static auto kJavaDescriptor = "Landroid/os/Handler;";

  static jni::local_ref<javaobject> create(
      jni::alias_ref<JLooper::javaobject> looper) {
    return newInstance(looper);
  }

  void post(jni::alias_ref<jni::JRunnable::javaobject> runnable) const {
    static auto method =
        javaClassStatic()->getMethod<jboolean(jni::JRunnable::javaobject)>(
            "post");
    method(self(), runnable.get());
  }
};

jni::global_ref<JHandler::javaobject>& mainHandler() {
  static auto handler = jni::make_global(JHandler::create(JLooper::getMainLooper()));
  return handler;
}

} // namespace

void JMainThreadScheduler::registerNatives() {
  javaClassStatic()->registerNatives({
      makeNativeMethod(
          "unsafeExecuteOnMainThreadSync",
          JMainThreadScheduler::unsafeExecuteOnMainThreadSync),
  });

  // Creates the handler now, on a thread that can load app and framework
  // classes.
  mainHandler();
  setMainThreadScheduler(
      [] { return gettid() == getpid(); },
      [](std::function<void()>&& work) {
        // The calling thread can be a C++ thread.
        jni::ThreadScope guard;
        mainHandler()->post(
            jni::JNativeRunnable::newObjectCxxArgs(std::move(work)));
      });
}

void JMainThreadScheduler::unsafeExecuteOnMainThreadSync(
    jni::alias_ref<jclass> /*unused*/,
    jni::alias_ref<jni::JRunnable> runnable) {
  // A local reference is valid only on the thread that made it.
  auto globalRunnable = jni::make_global(runnable);
  facebook::react::unsafeExecuteOnMainThreadSync([&globalRunnable] {
    static auto run =
        jni::JRunnable::javaClassStatic()->getMethod<void()>("run");
    run(globalRunnable);
  });
}

} // namespace facebook::react

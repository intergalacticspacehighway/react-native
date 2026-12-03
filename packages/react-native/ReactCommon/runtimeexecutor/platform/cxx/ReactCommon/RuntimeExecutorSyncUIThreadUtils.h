/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#pragma once

#include <react/cxxstableapi/PrivateGuard.h>

#include <ReactCommon/RuntimeExecutor.h>

#include <jsi/jsi.h>

namespace facebook::react {

/*
 * Schedules `runtimeWork` to be executed on the same thread using the
 * `RuntimeExecutor`, and blocks on its completion.
 */
void executeSynchronouslyOnSameThread_CAN_DEADLOCK(
    const RuntimeExecutor &runtimeExecutor,
    std::function<void(jsi::Runtime &)> &&runtimeWork);

template <typename DataT>
inline static DataT executeSynchronouslyOnSameThread_CAN_DEADLOCK(
    const RuntimeExecutor &runtimeExecutor,
    std::function<DataT(jsi::Runtime &)> &&runtimeWork)
{
  DataT data;

  executeSynchronouslyOnSameThread_CAN_DEADLOCK(
      runtimeExecutor, [&](jsi::Runtime &runtime) { data = runtimeWork(runtime); });

  return data;
}

/*
 * Runs `work` on the main thread and blocks until it is done. While the main
 * thread waits for the runtime in
 * `executeSynchronouslyOnSameThread_CAN_DEADLOCK`, it runs `work` from there.
 * Requires `setMainThreadScheduler`.
 */
void unsafeExecuteOnMainThreadSync(std::function<void()> work);

/*
 * Tells the functions above how to find the main thread and how to post work
 * to it. Without it, the main thread does not run `unsafeExecuteOnMainThreadSync`
 * work while it waits for the runtime.
 */
void setMainThreadScheduler(
    std::function<bool()> isMainThread,
    std::function<void(std::function<void()> &&)> postToMainThread);

} // namespace facebook::react

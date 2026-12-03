/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#include <ReactCommon/RuntimeExecutorSyncUIThreadUtils.h>
#include <condition_variable>
#include <future>
#include <mutex>
#include <optional>
#include <stdexcept>
#include <thread>

namespace facebook::react {

namespace {

// `OnScopeExit` is in react_utils, which this target does not link.
template <typename Lambda>
class ScopeExit {
 public:
  explicit ScopeExit(Lambda&& lambda) : lambda_(std::move(lambda)) {}
  ScopeExit(const ScopeExit&) = delete;
  ScopeExit& operator=(const ScopeExit&) = delete;
  ~ScopeExit() {
    lambda_();
  }

 private:
  Lambda lambda_;
};

class UITask {
  std::promise<void> isDone_;
  std::function<void()> uiWork_;

 public:
  explicit UITask(std::function<void()>&& uiWork)
      : uiWork_(std::move(uiWork)) {}

  void operator()() {
    if (!uiWork_) {
      return;
    }
    ScopeExit onScopeExit([this] {
      uiWork_ = nullptr;
      isDone_.set_value();
    });
    uiWork_();
  }

  std::future<void> future() {
    return isDone_.get_future();
  }
};

struct MainThreadScheduler {
  std::function<bool()> isMainThread;
  std::function<void(std::function<void()>&&)> postToMainThread;
};

// Protects access to g_uiTask and g_mainThreadScheduler.
std::mutex& g_mutex() {
  static std::mutex mutex;
  return mutex;
}

std::condition_variable& g_cv() {
  static std::condition_variable cv;
  return cv;
}

std::mutex& g_ticket() {
  static std::mutex ticket;
  return ticket;
}

std::optional<UITask>& g_uiTask() {
  static std::optional<UITask> uiTask;
  return uiTask;
}

MainThreadScheduler& g_mainThreadScheduler() {
  static MainThreadScheduler scheduler;
  return scheduler;
}

bool isMainThread() {
  std::function<bool()> isMainThread;
  {
    std::lock_guard<std::mutex> lock(g_mutex());
    isMainThread = g_mainThreadScheduler().isMainThread;
  }
  return isMainThread && isMainThread();
}

// Must be called holding g_mutex();
bool hasUITask() {
  return g_uiTask().has_value();
}

// Must be called holding g_mutex();
UITask takeUITask() {
  auto uiTask = std::move(*g_uiTask());
  g_uiTask() = std::nullopt;
  return uiTask;
}

// Must be called holding g_mutex();
UITask& postUITask(std::function<void()>&& uiWork) {
  g_uiTask().emplace(std::move(uiWork));
  g_cv().notify_one();
  return *g_uiTask();
}

// Only the main thread reads and writes it.
bool g_isRunningUITask = false;
void runUITask(UITask& uiTask) {
  g_isRunningUITask = true;
  ScopeExit onScopeExit([] { g_isRunningUITask = false; });
  uiTask();
}

/*
 * Waits for the runtime on the main thread. While it waits, it runs the work
 * that other threads post with `unsafeExecuteOnMainThreadSync`, so a runtime
 * thread that waits for the main thread does not deadlock with it.
 */
void coordinatedExecuteSynchronouslyOnSameThread_CAN_DEADLOCK(
    const RuntimeExecutor& runtimeExecutor,
    std::function<void(jsi::Runtime&)>&& runtimeWork) {
  jsi::Runtime* runtime = nullptr;
  std::promise<void> runtimeWorkDone;

  runtimeExecutor(
      [&runtime, runtimeWorkDoneFuture = runtimeWorkDone.get_future().share()](
          jsi::Runtime& rt) {
        {
          std::lock_guard<std::mutex> lock(g_mutex());
          runtime = &rt;
          g_cv().notify_one();
        }

        runtimeWorkDoneFuture.wait();
      });

  while (true) {
    std::unique_lock<std::mutex> lock(g_mutex());
    g_cv().wait(lock, [&] { return runtime != nullptr || hasUITask(); });
    if (runtime != nullptr) {
      break;
    }

    auto uiTask = takeUITask();
    lock.unlock();
    runUITask(uiTask);
  }

  ScopeExit onScopeExit([&] { runtimeWorkDone.set_value(); });
  runtimeWork(*runtime);
}

/*
 * Schedules `runtimeWork` to be executed on the same thread using the
 * `RuntimeExecutor`, and blocks on its completion.
 *
 * Example:
 * - [UI thread] Schedule `runtimeCaptureBlock` on js thread
 * - [UI thread] Wait for runtime capture: await(runtime)
 * - [JS thread] Capture runtime for ui thread: resolve(runtime, &rt);
 * - [JS thread] Wait until runtimeWork done: await(runtimeWorkDone)
 * - [UI thread] Call runtimeWork: runtimeWork(*runtimePrt);
 * - [UI thread] Signal runtimeWork done: resolve(runtimeWorkDone)
 * - [UI thread] Wait until runtime capture block finished:
 *               await(runtimeCaptureBlockDone);
 * - [JS thread] Signal runtime capture block is finished:
 *               resolve(runtimeCaptureBlockDone);
 */
void simpleExecuteSynchronouslyOnSameThread_CAN_DEADLOCK(
    const RuntimeExecutor& runtimeExecutor,
    std::function<void(jsi::Runtime&)>&& runtimeWork) {
  std::promise<jsi::Runtime*> runtime;
  std::promise<void> runtimeCaptureBlockDone;
  std::promise<void> runtimeWorkDone;

  auto callingThread = std::this_thread::get_id();

  auto runtimeCaptureBlock = [&](jsi::Runtime& rt) {
    runtime.set_value(&rt);

    auto runtimeThread = std::this_thread::get_id();
    if (callingThread != runtimeThread) {
      // Block `runtimeThread` on execution of `runtimeWork` on `callingThread`.
      runtimeWorkDone.get_future().wait();
    }

    // TODO(T225331233): This is likely unnecessary. Remove it.
    runtimeCaptureBlockDone.set_value();
  };
  runtimeExecutor(std::move(runtimeCaptureBlock));

  jsi::Runtime* runtimePtr = runtime.get_future().get();
  runtimeWork(*runtimePtr);
  runtimeWorkDone.set_value();

  // TODO(T225331233): This is likely unnecessary. Remove it.
  runtimeCaptureBlockDone.get_future().wait();
}

} // namespace

void executeSynchronouslyOnSameThread_CAN_DEADLOCK(
    const RuntimeExecutor& runtimeExecutor,
    std::function<void(jsi::Runtime&)>&& runtimeWork) {
  if (isMainThread() && !g_isRunningUITask) {
    coordinatedExecuteSynchronouslyOnSameThread_CAN_DEADLOCK(
        runtimeExecutor, std::move(runtimeWork));
  } else {
    simpleExecuteSynchronouslyOnSameThread_CAN_DEADLOCK(
        runtimeExecutor, std::move(runtimeWork));
  }
}

/*
 * Several threads can call this at the same time, for example the JavaScript
 * threads of several React Native instances. They take turns with
 * `g_ticket()`: one thread posts its work and waits until the main thread ran
 * it, then the next thread posts.
 */
void unsafeExecuteOnMainThreadSync(std::function<void()> work) {
  std::function<void(std::function<void()>&&)> postToMainThread;
  {
    std::lock_guard<std::mutex> lock(g_mutex());
    postToMainThread = g_mainThreadScheduler().postToMainThread;
  }
  if (!postToMainThread) {
    throw std::logic_error(
        "unsafeExecuteOnMainThreadSync requires setMainThreadScheduler.");
  }

  std::lock_guard<std::mutex> ticket(g_ticket());

  std::future<void> isDone;
  {
    std::lock_guard<std::mutex> lock(g_mutex());
    isDone = postUITask(std::move(work)).future();
  }

  // Runs the work when the main thread is not waiting for the runtime.
  postToMainThread([] {
    std::unique_lock<std::mutex> lock(g_mutex());
    if (!hasUITask()) {
      return;
    }

    auto uiTask = takeUITask();
    lock.unlock();
    runUITask(uiTask);
  });

  isDone.wait();
}

void setMainThreadScheduler(
    std::function<bool()> isMainThread,
    std::function<void(std::function<void()>&&)> postToMainThread) {
  std::lock_guard<std::mutex> lock(g_mutex());
  g_mainThreadScheduler() = {
      .isMainThread = std::move(isMainThread),
      .postToMainThread = std::move(postToMainThread)};
}

} // namespace facebook::react

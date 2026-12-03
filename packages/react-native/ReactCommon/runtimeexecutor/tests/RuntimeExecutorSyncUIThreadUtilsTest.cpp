/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#include <ReactCommon/RuntimeExecutorSyncUIThreadUtils.h>
#include <gtest/gtest.h>
#include <hermes/hermes.h>
#include <chrono>
#include <condition_variable>
#include <cstdlib>
#include <deque>
#include <functional>
#include <future>
#include <mutex>
#include <thread>

namespace facebook::react {

namespace {

// A thread that runs posted work in order, like a platform thread with a run
// loop.
class Looper {
 public:
  Looper() : thread_([this] { loop(); }) {}

  ~Looper() {
    post(nullptr);
    thread_.join();
  }

  void post(std::function<void()> work) {
    std::lock_guard<std::mutex> lock(mutex_);
    queue_.push_back(std::move(work));
    cv_.notify_one();
  }

  bool isCurrentThread() const {
    return std::this_thread::get_id() == thread_.get_id();
  }

 private:
  void loop() {
    while (true) {
      std::function<void()> work;
      {
        std::unique_lock<std::mutex> lock(mutex_);
        cv_.wait(lock, [&] { return !queue_.empty(); });
        work = std::move(queue_.front());
        queue_.pop_front();
      }
      if (!work) {
        return;
      }
      work();
    }
  }

  std::mutex mutex_;
  std::condition_variable cv_;
  std::deque<std::function<void()>> queue_;
  std::thread thread_;
};

// The test fails instead of hanging when the threads deadlock.
void waitOrAbort(std::future<void>& future) {
  if (future.wait_for(std::chrono::seconds(10)) != std::future_status::ready) {
    ADD_FAILURE() << "Deadlock: the threads did not finish in 10 s.";
    std::abort();
  }
}

class RuntimeExecutorSyncUIThreadUtilsTest : public testing::Test {
 protected:
  void SetUp() override {
    runtime_ = hermes::makeHermesRuntime();
    runtimeExecutor_ = [this](std::function<void(jsi::Runtime&)>&& callback) {
      jsThread_.post(
          [this, callback = std::move(callback)] { callback(*runtime_); });
    };
    setMainThreadScheduler(
        [this] { return mainThread_.isCurrentThread(); },
        [this](std::function<void()>&& work) {
          mainThread_.post(std::move(work));
        });
  }

  void TearDown() override {
    setMainThreadScheduler(nullptr, nullptr);
  }

  std::unique_ptr<jsi::Runtime> runtime_;
  RuntimeExecutor runtimeExecutor_;
  Looper mainThread_;
  Looper jsThread_;
};

} // namespace

TEST_F(RuntimeExecutorSyncUIThreadUtilsTest, runsWorkOnMainThread) {
  std::promise<void> done;
  bool ranOnMainThread = false;

  jsThread_.post([&] {
    unsafeExecuteOnMainThreadSync(
        [&] { ranOnMainThread = mainThread_.isCurrentThread(); });
    done.set_value();
  });

  auto future = done.get_future();
  waitOrAbort(future);
  EXPECT_TRUE(ranOnMainThread);
}

// The main thread waits for the runtime while the runtime thread waits for the
// main thread. The main thread runs the posted work while it waits.
TEST_F(
    RuntimeExecutorSyncUIThreadUtilsTest,
    runsWorkPostedWhileMainThreadWaitsForRuntime) {
  std::promise<void> jsIsWaitingForMainThread;
  std::promise<void> done;
  bool ranPostedWork = false;
  bool ranRuntimeWork = false;

  jsThread_.post([&] {
    jsIsWaitingForMainThread.set_value();
    unsafeExecuteOnMainThreadSync([&] { ranPostedWork = true; });
  });

  mainThread_.post([&] {
    jsIsWaitingForMainThread.get_future().wait();
    executeSynchronouslyOnSameThread_CAN_DEADLOCK(
        runtimeExecutor_, [&](jsi::Runtime& /*runtime*/) {
          ranRuntimeWork = true;
        });
    done.set_value();
  });

  auto future = done.get_future();
  waitOrAbort(future);
  EXPECT_TRUE(ranPostedWork);
  EXPECT_TRUE(ranRuntimeWork);
}

TEST_F(RuntimeExecutorSyncUIThreadUtilsTest, requiresMainThreadScheduler) {
  setMainThreadScheduler(nullptr, nullptr);
  EXPECT_THROW(unsafeExecuteOnMainThreadSync([] {}), std::logic_error);
}

} // namespace facebook::react

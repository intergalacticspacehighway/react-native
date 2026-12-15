/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#pragma once

#include <react/renderer/components/text/ParagraphShadowNode.h>
#include <react/renderer/uimanager/UIManager.h>
#include <react/renderer/uimanager/UIManagerCommitHook.h>

#include <condition_variable>
#include <deque>
#include <mutex>
#include <thread>

namespace facebook::react {

/*
 * While React renders, lays out the text of each new paragraph on one
 * background thread, at the width of its surface. Shaping is the largest part
 * of a text measurement, and Android caches shaped words for all threads.
 * `TextLayoutManager` also reuses the layout of text that fits on its lines
 * for any narrower width it still fits in. So the measurements of the layout
 * pass take less time on the thread that commits.
 *
 * One thread is enough: Android shapes text on one thread at a time.
 */
class TextLayoutPrefetcher : public UIManagerCommitHook {
 public:
  explicit TextLayoutPrefetcher(const UIManager &uiManager);
  ~TextLayoutPrefetcher() noexcept override;

  TextLayoutPrefetcher(const TextLayoutPrefetcher &) = delete;
  TextLayoutPrefetcher &operator=(const TextLayoutPrefetcher &) = delete;

  /*
   * Queues the text of `childShadowNode` if it is a paragraph that has not
   * laid out its text yet. Call it on the thread that renders, as the
   * `UIManager` append child listener.
   */
  void childAppended(const ShadowNode &childShadowNode);

#pragma mark - UIManagerCommitHook

  void commitHookWasRegistered(const UIManager &uiManager) noexcept override {}
  void commitHookWasUnregistered(const UIManager &uiManager) noexcept override {}

  RootShadowNode::Unshared shadowTreeWillCommit(
      const ShadowTree &shadowTree,
      const RootShadowNode::Shared &oldRootShadowNode,
      const RootShadowNode::Unshared &newRootShadowNode,
      const ShadowTreeCommitOptions &commitOptions) noexcept override;

 private:
  void workerLoop();

  const UIManager &uiManager_;

  std::mutex mutex_;
  std::condition_variable workAvailable_;
  std::deque<ParagraphShadowNode::TextLayoutPrefetch> tasks_;
  bool stopping_{false};
  std::thread thread_;
};

} // namespace facebook::react

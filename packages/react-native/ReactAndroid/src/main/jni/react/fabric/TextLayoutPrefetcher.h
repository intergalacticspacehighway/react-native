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
#include <react/utils/ContextContainer.h>
#include <thread>
#include <vector>
#include <unordered_map>

namespace facebook::react {

/*
 * While JavaScript renders, lays out the text of each new paragraph on one
 * background thread. Text shaping is the largest part of a text measurement,
 * and Android caches shaped words for all threads, so the measurements of the
 * layout pass then take less time. Android shapes text on one thread at a
 * time, so more threads do not help.
 */
class TextLayoutPrefetcher : public UIManagerCommitHook {
 public:
  explicit TextLayoutPrefetcher(
      UIManager &uiManager,
      std::shared_ptr<const ContextContainer> contextContainer);
  ~TextLayoutPrefetcher() noexcept override;

  void commitHookWasRegistered(const UIManager &uiManager) noexcept override {}
  void commitHookWasUnregistered(const UIManager &uiManager) noexcept override {}

  RootShadowNode::Unshared shadowTreeWillCommit(
      const ShadowTree &shadowTree,
      const RootShadowNode::Shared &oldRootShadowNode,
      const RootShadowNode::Unshared &newRootShadowNode,
      const ShadowTreeCommitOptions &commitOptions) noexcept override;

 private:
  struct SurfaceInfo {
    LayoutContext layoutContext;
    Float maximumWidth;
  };

  // JavaScript thread.
  void childAppended(const ShadowNode &childShadowNode);
  const SurfaceInfo *surfaceInfo(SurfaceId surfaceId);

  void workerLoop();

  UIManager &uiManager_;
  std::unordered_map<SurfaceId, SurfaceInfo> surfaces_;

  std::mutex mutex_;
  std::condition_variable workAvailable_;
  std::deque<ParagraphShadowNode::TextLayoutPrefetch> tasks_;
  // Layouts whose glyphs to draw once all text is shaped. A commit does not
  // drop them: the first frame draws after the layout pass and the mount.
  std::deque<TextLayoutManager::PreparedTextLayout> glyphTasks_;
  bool stopping_{false};
  bool warmGlyphs_{false};
  std::vector<std::thread> threads_;
  int benchWorkers_{1}; // BENCH
  bool benchWarm_{false}; // BENCH
  std::shared_ptr<const ContextContainer> contextContainer_;
  void warmUp() const;
};

} // namespace facebook::react

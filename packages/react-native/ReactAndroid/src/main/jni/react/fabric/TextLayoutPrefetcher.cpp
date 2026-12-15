/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#include "TextLayoutPrefetcher.h"

#include <cxxreact/TraceSection.h>
#include <fbjni/fbjni.h>
#include <react/renderer/components/root/RootShadowNode.h>
#include <react/renderer/textlayoutmanager/TextLayoutManagerExtended.h>

#include <pthread.h>
#include <cmath>
#include <optional>

namespace facebook::react {

TextLayoutPrefetcher::TextLayoutPrefetcher(const UIManager& uiManager)
    : uiManager_(uiManager) {
  thread_ = std::thread([this]() {
    pthread_setname_np(pthread_self(), "RNTextPrefetch");
    // Attaches the thread to the JVM with the app class loader, which the
    // text layout calls into Java need.
    jni::ThreadScope::WithClassLoader([this]() { workerLoop(); });
  });
}

TextLayoutPrefetcher::~TextLayoutPrefetcher() noexcept {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    stopping_ = true;
    tasks_.clear();
  }
  workAvailable_.notify_all();
  thread_.join();
}

void TextLayoutPrefetcher::childAppended(const ShadowNode& childShadowNode) {
  const auto* paragraph =
      dynamic_cast<const ParagraphShadowNode*>(&childShadowNode);
  if (paragraph == nullptr) {
    return;
  }

  std::optional<LayoutContext> layoutContext;
  Float maximumWidth = 0;
  uiManager_.getShadowTreeRegistry().visit(
      paragraph->getSurfaceId(), [&](const ShadowTree& shadowTree) {
        const auto& props =
            shadowTree.getCurrentRevision().rootShadowNode->getConcreteProps();
        layoutContext = props.layoutContext;
        maximumWidth = props.layoutConstraints.maximumSize.width;
      });
  if (!layoutContext || !std::isfinite(maximumWidth) || maximumWidth <= 0) {
    return;
  }

  auto task = paragraph->getTextLayoutPrefetch(*layoutContext, maximumWidth);
  if (!task) {
    return;
  }
  {
    std::lock_guard<std::mutex> lock(mutex_);
    tasks_.push_back(std::move(*task));
  }
  workAvailable_.notify_one();
}

void TextLayoutPrefetcher::workerLoop() {
  std::unique_lock<std::mutex> lock(mutex_);
  while (true) {
    workAvailable_.wait(
        lock, [this]() { return stopping_ || !tasks_.empty(); });
    if (stopping_) {
      return;
    }
    auto task = std::move(tasks_.front());
    tasks_.pop_front();
    lock.unlock();
    {
      TraceSection s("TextLayoutPrefetcher::prepareLayout");
      TextLayoutManagerExtended(*task.textLayoutManager)
          .prepareLayout(
              task.attributedString,
              task.paragraphAttributes,
              task.textLayoutContext,
              task.layoutConstraints);
    }
    lock.lock();
  }
}

RootShadowNode::Unshared TextLayoutPrefetcher::shadowTreeWillCommit(
    const ShadowTree& /*shadowTree*/,
    const RootShadowNode::Shared& /*oldRootShadowNode*/,
    const RootShadowNode::Unshared& newRootShadowNode,
    const ShadowTreeCommitOptions& commitOptions) noexcept {
  // Other commits (such as a new surface size) do not lay out the nodes that
  // React is still rendering, so the queue stays.
  if (commitOptions.source != ShadowTreeCommitSource::React) {
    return newRootShadowNode;
  }
  // The layout pass of this commit measures the rest itself. Shaping on two
  // threads at once only adds lock contention.
  std::lock_guard<std::mutex> lock(mutex_);
  tasks_.clear();
  return newRootShadowNode;
}

} // namespace facebook::react

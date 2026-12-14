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
#include <sys/system_properties.h>
#include <cmath>
#include <fstream>
#include <string>

namespace facebook::react {

TextLayoutPrefetcher::TextLayoutPrefetcher(
    UIManager &uiManager,
    std::shared_ptr<const ContextContainer> contextContainer)
    : uiManager_(uiManager), contextContainer_(std::move(contextContainer)) {
  {
    // BENCH: `adb shell setprop debug.sb.<last part of the process name> glyphs`.
    std::string name;
    std::getline(std::ifstream("/proc/self/cmdline"), name, '\0');
    auto key = "debug.sb." + name.substr(name.rfind('.') + 1);
    char value[PROP_VALUE_MAX] = {0};
    __system_property_get(key.c_str(), value);
    warmGlyphs_ = std::string(value).find("glyphs") != std::string::npos;
    if (auto at = std::string(value).find("workers"); at != std::string::npos) {
      benchWorkers_ = std::max(1, value[at + 7] - '0'); // BENCH
    }
    benchWarm_ = std::string(value).find("warm") != std::string::npos;
  }
  for (int i = 0; i < benchWorkers_; i++) {
    threads_.emplace_back([this]() {
      pthread_setname_np(pthread_self(), "RNTextPrefetch");
      // Attaches the thread to the JVM with the app class loader, which the
      // text layout calls into Java need.
      jni::ThreadScope::WithClassLoader([this]() { workerLoop(); });
    });
  }
  uiManager_.setAppendChildListener(
      [this](const ShadowNode &childShadowNode) {
        childAppended(childShadowNode);
      });
}

TextLayoutPrefetcher::~TextLayoutPrefetcher() noexcept {
  uiManager_.setAppendChildListener(nullptr);
  {
    std::lock_guard<std::mutex> lock(mutex_);
    stopping_ = true;
    tasks_.clear();
  }
  workAvailable_.notify_all();
  for (auto &thread : threads_) {
    thread.join();
  }
}

const TextLayoutPrefetcher::SurfaceInfo *TextLayoutPrefetcher::surfaceInfo(
    SurfaceId surfaceId) {
  if (auto it = surfaces_.find(surfaceId); it != surfaces_.end()) {
    return &it->second;
  }
  std::optional<SurfaceInfo> info;
  uiManager_.getShadowTreeRegistry().visit(
      surfaceId, [&](const ShadowTree &shadowTree) {
        const auto &props = shadowTree.getCurrentRevision()
                                .rootShadowNode->getConcreteProps();
        auto width = props.layoutConstraints.maximumSize.width;
        if (std::isfinite(width) && width > 0) {
          info = SurfaceInfo{
              .layoutContext = props.layoutContext, .maximumWidth = width};
        }
      });
  if (!info) {
    return nullptr;
  }
  return &surfaces_.emplace(surfaceId, *info).first->second;
}

void TextLayoutPrefetcher::childAppended(const ShadowNode &childShadowNode) {
  const auto *paragraph =
      dynamic_cast<const ParagraphShadowNode *>(&childShadowNode);
  if (paragraph == nullptr) {
    return;
  }
  const auto *info = surfaceInfo(paragraph->getSurfaceId());
  if (info == nullptr) {
    return;
  }
  auto task =
      paragraph->getTextLayoutPrefetch(info->layoutContext, info->maximumWidth);
  if (!task) {
    return;
  }
  {
    std::lock_guard<std::mutex> lock(mutex_);
    tasks_.push_back(std::move(*task));
  }
  workAvailable_.notify_one();
}

void TextLayoutPrefetcher::warmUp() const {
  // React has not rendered yet, so this thread is idle. One measurement loads
  // the text classes and the default typeface, which the first measurements
  // of real content would otherwise pay for.
  TraceSection s("TextLayoutPrefetcher::warmUp");
  auto textLayoutManager = std::make_shared<TextLayoutManager>(contextContainer_);
  for (auto weight : {FontWeight::Regular, FontWeight::Bold}) {
    auto textAttributes = TextAttributes::defaultTextAttributes();
    textAttributes.fontWeight = weight;
    AttributedString attributedString;
    attributedString.appendFragment(
        {.string = "Hello, World! 0123456789", .textAttributes = textAttributes});
    TextLayoutManagerExtended(*textLayoutManager)
        .prepareLayout(
            attributedString,
            ParagraphAttributes{},
            TextLayoutContext{},
            {.minimumSize = {.width = 0, .height = 0},
             .maximumSize = {
                 .width = 1000,
                 .height = std::numeric_limits<Float>::infinity()}});
  }
}

void TextLayoutPrefetcher::workerLoop() {
  if (benchWarm_) {
    warmUp();
  }
  std::unique_lock<std::mutex> lock(mutex_);
  while (true) {
    workAvailable_.wait(lock, [this]() {
      return stopping_ || !tasks_.empty() || !glyphTasks_.empty();
    });
    if (stopping_) {
      return;
    }
    if (!tasks_.empty()) {
      auto task = std::move(tasks_.front());
      tasks_.pop_front();
      lock.unlock();
      TraceSection s("TextLayoutPrefetcher::prepareLayout");
      // Fills Android's cache of shaped words, which measurements with any
      // constraints use.
      auto layout = TextLayoutManagerExtended(*task.textLayoutManager)
                        .prepareLayout(
                            task.attributedString,
                            task.paragraphAttributes,
                            task.textLayoutContext,
                            task.layoutConstraints);
      lock.lock();
      if (layout && warmGlyphs_) {
        glyphTasks_.push_back(std::move(layout));
      }
    } else {
      auto layout = std::move(glyphTasks_.front());
      glyphTasks_.pop_front();
      lock.unlock();
      TraceSection s("TextLayoutPrefetcher::warmTextGlyphs");
      static auto warmTextGlyphs =
          jni::findClassStatic("com/facebook/react/fabric/FabricUIManager")
              ->getStaticMethod<void(JPreparedLayout::javaobject)>(
                  "warmTextGlyphs");
      warmTextGlyphs(
          jni::findClassStatic("com/facebook/react/fabric/FabricUIManager"),
          layout.get());
      lock.lock();
    }
  }
}

RootShadowNode::Unshared TextLayoutPrefetcher::shadowTreeWillCommit(
    const ShadowTree & /*shadowTree*/,
    const RootShadowNode::Shared & /*oldRootShadowNode*/,
    const RootShadowNode::Unshared &newRootShadowNode,
    const ShadowTreeCommitOptions &commitOptions) noexcept {
  // Other commits (such as a new surface size) do not lay out the nodes that
  // React is still rendering, so the queue stays.
  if (commitOptions.source != ShadowTreeCommitSource::React) {
    return newRootShadowNode;
  }
  // The layout pass measures the rest itself: shaping on two threads at once
  // only adds lock contention.
  std::lock_guard<std::mutex> lock(mutex_);
  tasks_.clear();
  return newRootShadowNode;
}

} // namespace facebook::react

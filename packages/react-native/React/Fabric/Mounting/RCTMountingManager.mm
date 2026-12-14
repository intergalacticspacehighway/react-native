/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

#import "RCTMountingManager.h"

// Startup benchmark marks (bench only): the app defines RNStartupMark; without it, nothing happens.
extern "C" __attribute__((weak)) void RNStartupMark(const char *name);
extern "C" __attribute__((weak)) void RNStartupValue(const char *name, double value);
#define RN_STARTUP_MARK(n) \
  do {                     \
    if (RNStartupMark)     \
      RNStartupMark(n);    \
  } while (0)

#import <QuartzCore/QuartzCore.h>

#import <mutex>
#import <string>
#import <unordered_map>
#import <unordered_set>

#import <React/RCTAssert.h>
#import <React/RCTComponent.h>
#import <React/RCTLog.h>
#import <React/RCTUtils.h>
#import <cxxreact/TraceSection.h>
#import <react/featureflags/ReactNativeFeatureFlags.h>
#import <react/renderer/components/root/RootShadowNode.h>
#import <react/renderer/core/LayoutableShadowNode.h>
#import <react/renderer/core/RawProps.h>
#import <react/renderer/mounting/TelemetryController.h>
#import <react/utils/FollyConvert.h>

#import <React/RCTComponentViewProtocol.h>
#import <React/RCTComponentViewRegistry.h>
#import <React/RCTConversions.h>
#import <React/RCTMountingTransactionObserverCoordinator.h>

// Defined in RCTParagraphComponentView.mm.
void RCTParagraphPrerenderMutationsAsync(const facebook::react::ShadowViewMutationList &mutations);
void RCTParagraphPrerenderTreeAsync(const facebook::react::ShadowNode &root);
void RCTParagraphPrerenderPendingTextViews(void);

using namespace facebook::react;

static SurfaceId RCTSurfaceIdForView(UIView *view)
{
  do {
    if (RCTIsReactRootView(@(view.tag))) {
      return view.tag;
    }
    view = view.superview;
  } while (view != nil);

  return -1;
}

static NSString *const RCTFirstMountViewCountsKey = @"RCTFirstMountViewCounts";

static void RCTPerformMountInstructions(
    const ShadowViewMutationList &mutations,
    RCTComponentViewRegistry *registry,
    RCTMountingTransactionObserverCoordinator &observerCoordinator,
    SurfaceId surfaceId)
{
  TraceSection s("RCTPerformMountInstructions");
  // Startup benchmark: time per step of the first transaction (bench only).
  static bool measured = false;
  bool measure = !measured && RNStartupValue && mutations.size() > 50;
  if (measure) {
    measured = true;
  }
  double tCreate = 0, tProps = 0, tState = 0, tLayout = 0, tFinalize = 0, tMount = 0;
  double tParagraphCreate = 0, tViewCreate = 0, tScrollCreate = 0;
  int nCreate = 0;
#define RN_T() (measure ? CACurrentMediaTime() : 0)
  // The first large transaction of the process: remember how many views of each kind it created, so that the
  // next launch can create them while the main thread waits for the first render.
  static bool recorded = false;
  bool recordCounts = !recorded && mutations.size() > 100;
  if (recordCounts) {
    recorded = true;
  }
  std::unordered_map<std::string, int> createdCounts;

  for (const auto &mutation : mutations) {
    switch (mutation.type) {
      case ShadowViewMutation::Create: {
        double t0 = RN_T();
        auto &newChildShadowView = mutation.newChildShadowView;
        auto &newChildViewDescriptor =
            [registry dequeueComponentViewWithComponentHandle:newChildShadowView.componentHandle
                                                          tag:newChildShadowView.tag];
        observerCoordinator.registerViewComponentDescriptor(newChildViewDescriptor, surfaceId);
        if (recordCounts) {
          createdCounts[newChildShadowView.componentName]++;
        }
        if (measure) {
          double dt = CACurrentMediaTime() - t0;
          tCreate += dt;
          nCreate++;
          const char *name = newChildShadowView.componentName;
          if (strcmp(name, "Paragraph") == 0) {
            tParagraphCreate += dt;
          } else if (strcmp(name, "View") == 0) {
            tViewCreate += dt;
          } else if (strstr(name, "ScrollView")) {
            tScrollCreate += dt;
          }
        }
        break;
      }

      case ShadowViewMutation::Delete: {
        auto &oldChildShadowView = mutation.oldChildShadowView;
        auto &oldChildViewDescriptor = [registry componentViewDescriptorWithTag:oldChildShadowView.tag];

        observerCoordinator.unregisterViewComponentDescriptor(oldChildViewDescriptor, surfaceId);

        [registry enqueueComponentViewWithComponentHandle:oldChildShadowView.componentHandle
                                                      tag:oldChildShadowView.tag
                                  componentViewDescriptor:oldChildViewDescriptor];
        break;
      }

      case ShadowViewMutation::Insert: {
        auto &newChildShadowView = mutation.newChildShadowView;
        auto &newChildViewDescriptor = [registry componentViewDescriptorWithTag:newChildShadowView.tag];
        auto &parentViewDescriptor = [registry componentViewDescriptorWithTag:mutation.parentTag];

        UIView<RCTComponentViewProtocol> *newChildComponentView = newChildViewDescriptor.view;

        RCTAssert(newChildShadowView.props, @"`newChildShadowView.props` must not be null.");

        double t0 = RN_T();
        [newChildComponentView updateProps:newChildShadowView.props oldProps:nullptr];
        double t1 = RN_T();
        [newChildComponentView updateEventEmitter:newChildShadowView.eventEmitter];
        [newChildComponentView updateState:newChildShadowView.state oldState:nullptr];
        double t2 = RN_T();
        [newChildComponentView updateLayoutMetrics:newChildShadowView.layoutMetrics
                                  oldLayoutMetrics:EmptyLayoutMetrics];
        double t3 = RN_T();
        [newChildComponentView finalizeUpdates:RNComponentViewUpdateMaskAll];
        double t4 = RN_T();

        [parentViewDescriptor.view mountChildComponentView:newChildComponentView index:mutation.index];
        if (measure) {
          double t5 = CACurrentMediaTime();
          tProps += t1 - t0;
          tState += t2 - t1;
          tLayout += t3 - t2;
          tFinalize += t4 - t3;
          tMount += t5 - t4;
        }
        break;
      }

      case ShadowViewMutation::Remove: {
        auto &oldChildShadowView = mutation.oldChildShadowView;
        auto &oldChildViewDescriptor = [registry componentViewDescriptorWithTag:oldChildShadowView.tag];
        auto &parentViewDescriptor = [registry componentViewDescriptorWithTag:mutation.parentTag];
        [parentViewDescriptor.view unmountChildComponentView:oldChildViewDescriptor.view index:mutation.index];
        break;
      }

      case ShadowViewMutation::Update: {
        auto &oldChildShadowView = mutation.oldChildShadowView;
        auto &newChildShadowView = mutation.newChildShadowView;
        auto &newChildViewDescriptor = [registry componentViewDescriptorWithTag:newChildShadowView.tag];
        UIView<RCTComponentViewProtocol> *newChildComponentView = newChildViewDescriptor.view;

        auto mask = RNComponentViewUpdateMask{};

        RCTAssert(newChildShadowView.props, @"`newChildShadowView.props` must not be null.");

        if (oldChildShadowView.props != newChildShadowView.props) {
          [newChildComponentView updateProps:newChildShadowView.props oldProps:oldChildShadowView.props];
          mask |= RNComponentViewUpdateMaskProps;
        }

        if (oldChildShadowView.eventEmitter != newChildShadowView.eventEmitter) {
          [newChildComponentView updateEventEmitter:newChildShadowView.eventEmitter];
          mask |= RNComponentViewUpdateMaskEventEmitter;
        }

        if (oldChildShadowView.state != newChildShadowView.state) {
          [newChildComponentView updateState:newChildShadowView.state oldState:oldChildShadowView.state];
          mask |= RNComponentViewUpdateMaskState;
        }

        if (oldChildShadowView.layoutMetrics != newChildShadowView.layoutMetrics) {
          [newChildComponentView updateLayoutMetrics:newChildShadowView.layoutMetrics
                                    oldLayoutMetrics:oldChildShadowView.layoutMetrics];
          mask |= RNComponentViewUpdateMaskLayoutMetrics;
        }

        if (mask != RNComponentViewUpdateMaskNone) {
          [newChildComponentView finalizeUpdates:mask];
        }

        break;
      }
    }
  }
  if (recordCounts) {
    NSMutableDictionary<NSString *, NSNumber *> *counts = [NSMutableDictionary new];
    for (const auto &entry : createdCounts) {
      counts[[NSString stringWithUTF8String:entry.first.c_str()]] = @(entry.second);
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
      [[NSUserDefaults standardUserDefaults] setObject:counts forKey:RCTFirstMountViewCountsKey];
    });
  }
  if (measure) {
    RNStartupValue("mount.create", tCreate * 1000);
    RNStartupValue("mount.createParagraph", tParagraphCreate * 1000);
    RNStartupValue("mount.createView", tViewCreate * 1000);
    RNStartupValue("mount.createScroll", tScrollCreate * 1000);
    RNStartupValue("mount.nCreate", nCreate);
    RNStartupValue("mount.props", tProps * 1000);
    RNStartupValue("mount.state", tState * 1000);
    RNStartupValue("mount.layout", tLayout * 1000);
    RNStartupValue("mount.finalize", tFinalize * 1000);
    RNStartupValue("mount.mountChild", tMount * 1000);
  }
#undef RN_T
}

@implementation RCTMountingManager {
  RCTMountingTransactionObserverCoordinator _observerCoordinator;
  BOOL _transactionInFlight;
  BOOL _followUpTransactionRequired;
  std::shared_ptr<const ContextContainer> _contextContainer;
}

- (instancetype)init
{
  if (self = [super init]) {
    _componentViewRegistry = [RCTComponentViewRegistry new];
  }

  return self;
}

- (void)setContextContainer:(std::shared_ptr<const ContextContainer>)contextContainer
{
  _contextContainer = contextContainer;
}

- (void)attachSurfaceToView:(UIView *)view surfaceId:(SurfaceId)surfaceId
{
  RCTAssertMainQueue();

  RCTAssert(view.subviews.count == 0, @"The view must not have any subviews.");

  RCTComponentViewDescriptor rootViewDescriptor =
      [_componentViewRegistry dequeueComponentViewWithComponentHandle:RootShadowNode::Handle() tag:surfaceId];
  [view addSubview:rootViewDescriptor.view];
}

- (void)detachSurfaceFromView:(UIView *)view surfaceId:(SurfaceId)surfaceId
{
  RCTAssertMainQueue();
  RCTComponentViewDescriptor rootViewDescriptor = [_componentViewRegistry componentViewDescriptorWithTag:surfaceId];

  [rootViewDescriptor.view removeFromSuperview];

  [_componentViewRegistry enqueueComponentViewWithComponentHandle:RootShadowNode::Handle()
                                                              tag:surfaceId
                                          componentViewDescriptor:rootViewDescriptor];
}

- (void)scheduleTransaction:(std::shared_ptr<const MountingCoordinator>)mountingCoordinator
{
  if (RCTIsMainQueue()) {
    // Already on the proper thread, so:
    // * No need to do a thread jump;
    // * No need to do expensive copy of all mutations;
    // * No need to allocate a block.
    [self initiateTransaction:*mountingCoordinator];
    return;
  }

  // The first commit of a surface: start drawing its text now, on background threads, while the main
  // thread is busy (during app launch) and before the mount. The mount then only shows the images.
  static const BOOL treePrerender = getenv("BENCH_NO_TREE_TEXT") == nullptr; // bench A/B only
  if (treePrerender) {
    static std::mutex prerenderedSurfacesMutex;
    static std::unordered_set<SurfaceId> prerenderedSurfaces;
    bool first;
    {
      std::lock_guard<std::mutex> lock(prerenderedSurfacesMutex);
      first = prerenderedSurfaces.insert(mountingCoordinator->getSurfaceId()).second;
    }
    if (first) {
      if (auto revision = mountingCoordinator->getLastRevision()) {
        RN_STARTUP_MARK("treeTextStart");
        RCTParagraphPrerenderTreeAsync(*revision->rootShadowNode);
        RN_STARTUP_MARK("treeTextQueued");
      }
    }
  }

  RCTExecuteOnMainQueue(^{
    RCTAssertMainQueue();
    [self initiateTransaction:*mountingCoordinator];
  });
}

- (void)dispatchCommand:(ReactTag)reactTag commandName:(NSString *)commandName args:(NSArray *)args
{
  if (RCTIsMainQueue()) {
    // Already on the proper thread, so:
    // * No need to do a thread jump;
    // * No need to allocate a block.
    [self synchronouslyDispatchCommandOnUIThread:reactTag commandName:commandName args:args];
    return;
  }

  RCTExecuteOnMainQueue(^{
    [self synchronouslyDispatchCommandOnUIThread:reactTag commandName:commandName args:args];
  });
}

- (void)sendAccessibilityEvent:(ReactTag)reactTag eventType:(NSString *)eventType
{
  if (RCTIsMainQueue()) {
    // Already on the proper thread, so:
    // * No need to do a thread jump;
    // * No need to allocate a block.
    [self synchronouslyDispatchAccessbilityEventOnUIThread:reactTag eventType:eventType];
    return;
  }

  RCTExecuteOnMainQueue(^{
    [self synchronouslyDispatchAccessbilityEventOnUIThread:reactTag eventType:eventType];
  });
}

- (void)preallocateViewsWhile:(BOOL (^)(void))keepGoing inWindow:(nullable UIWindow *)window
{
  RCTAssertMainQueue();
  static const BOOL enabled = getenv("BENCH_NO_PREALLOC") == nullptr; // bench A/B only
  if (!enabled) {
    return;
  }
  NSDictionary<NSString *, NSNumber *> *counts =
      [[NSUserDefaults standardUserDefaults] dictionaryForKey:RCTFirstMountViewCountsKey];
  if (counts.count == 0) {
    return;
  }
  std::vector<std::pair<ComponentHandle, int>> pending;
  for (NSString *name in counts) {
    auto handle = [_componentViewRegistry.componentViewFactory componentHandleForName:name.UTF8String];
    if (handle != 0) {
      pending.emplace_back(handle, MIN(counts[name].intValue, 512));
    }
  }
  int created = 0;
  // Bench: move each new view into the window and out again, so that UIKit's first-attach work happens now.
  static const BOOL prewarm = getenv("BENCH_PREATTACH") != nullptr;
  UIView *warmContainer = nil;
  if (prewarm && window != nil) {
    warmContainer = [[UIView alloc] initWithFrame:CGRectZero];
    warmContainer.hidden = YES;
    [window addSubview:warmContainer];
  }
  // Round-robin in small steps: if the render arrives early, each kind has some views ready.
  bool any = true;
  while (any && keepGoing()) {
    any = false;
    for (auto &entry : pending) {
      for (int i = 0; i < 4 && entry.second > 0; i++, entry.second--, created++) {
        UIView *view = [_componentViewRegistry preallocateComponentViewWithComponentHandle:entry.first];
        if (warmContainer != nil && view != nil) {
          [warmContainer addSubview:view];
          [view removeFromSuperview];
        }
      }
      any = any || entry.second > 0;
      if (!keepGoing()) {
        break;
      }
    }
  }
  [warmContainer removeFromSuperview];
  if (RNStartupValue) {
    RNStartupValue("prealloc.created", created);
    RNStartupValue("prealloc.window", window != nil ? 1 : 0);
  }
}

- (void)initiateTransaction:(const MountingCoordinator &)mountingCoordinator
{
  TraceSection s("-[RCTMountingManager initiateTransaction:]");
  RCTAssertMainQueue();

  if (_transactionInFlight) {
    _followUpTransactionRequired = YES;
    return;
  }

  do {
    _followUpTransactionRequired = NO;
    _transactionInFlight = YES;
    [self performTransaction:mountingCoordinator];
    _transactionInFlight = NO;
  } while (_followUpTransactionRequired);
}

- (void)performTransaction:(const MountingCoordinator &)mountingCoordinator
{
  TraceSection s("-[RCTMountingManager performTransaction:]");
  RCTAssertMainQueue();

  auto surfaceId = mountingCoordinator.getSurfaceId();

  mountingCoordinator.getTelemetryController().pullTransaction(
      [&](const MountingTransaction &transaction, const SurfaceTelemetry &surfaceTelemetry) {
        [self.delegate mountingManager:self willMountComponentsWithRootTag:surfaceId];
        _observerCoordinator.notifyObserversMountingTransactionWillMount(transaction, surfaceTelemetry);
      },
      [&](const MountingTransaction &transaction, const SurfaceTelemetry &surfaceTelemetry) {
        // Start drawing the text of this transaction on background threads, while this thread mounts.
        RN_STARTUP_MARK("mountPrerenderStart");
        RCTParagraphPrerenderMutationsAsync(transaction.getMutations());
        RN_STARTUP_MARK("mountInstrStart");
        // A large transaction (the first render of a screen): build the view tree off the window, then add it
        // to the window once. Each view added to a view in a window notifies its whole subtree of the move.
        static const BOOL detach = getenv("BENCH_NO_DETACH") == nullptr; // bench A/B only
        UIView *rootView = nil;
        UIView *rootSuperview = nil;
        NSUInteger rootIndex = 0;
        if (detach && transaction.getMutations().size() > 100) {
          rootView = [_componentViewRegistry findComponentViewWithTag:surfaceId];
          rootSuperview = rootView.superview;
          if (rootSuperview && rootView.window) {
            rootIndex = [rootSuperview.subviews indexOfObjectIdenticalTo:rootView];
            [rootView removeFromSuperview];
          } else {
            rootView = nil;
          }
        }
        RCTPerformMountInstructions(
            transaction.getMutations(), _componentViewRegistry, _observerCoordinator, surfaceId);
        RN_STARTUP_MARK("mountTreeBuilt");
        if (rootView) {
          [rootSuperview insertSubview:rootView atIndex:rootIndex];
        }
        RN_STARTUP_MARK("mountInstrEnd");
        // Draw the text of this transaction in parallel, before the Core Animation commit.
        RCTParagraphPrerenderPendingTextViews();
        RN_STARTUP_MARK("mountTextDone");
      },
      [&](const MountingTransaction &transaction, const SurfaceTelemetry &surfaceTelemetry) {
        _observerCoordinator.notifyObserversMountingTransactionDidMount(transaction, surfaceTelemetry);
        [self.delegate mountingManager:self didMountComponentsWithRootTag:surfaceId];
      });
}

- (void)setIsJSResponder:(BOOL)isJSResponder
    blockNativeResponder:(BOOL)blockNativeResponder
           forShadowView:(const facebook::react::ShadowView &)shadowView
{
  ReactTag reactTag = shadowView.tag;
  RCTExecuteOnMainQueue(^{
    UIView<RCTComponentViewProtocol> *componentView = [self->_componentViewRegistry findComponentViewWithTag:reactTag];
    [componentView setIsJSResponder:isJSResponder];
  });
}

- (void)synchronouslyUpdateViewOnUIThread:(ReactTag)reactTag
                             changedProps:(folly::dynamic)props
                      componentDescriptor:(const ComponentDescriptor &)componentDescriptor
{
  RCTAssertMainQueue();
  bool updatesTransform = props.find("transform") != props.items().end();
  bool updatesOpacity = props.find("opacity") != props.items().end();

  UIView<RCTComponentViewProtocol> *componentView = [_componentViewRegistry findComponentViewWithTag:reactTag];
  if (!componentView) {
    RCTLogWarn(@"Attempted to update view with tag %ld, but it no longer exists", (long)reactTag);
    return;
  }

  NSSet<NSString *> *propKeys = componentView.propKeysManagedByAnimated_DO_NOT_USE_THIS_IS_BROKEN ?: [NSSet new];

  if (!ReactNativeFeatureFlags::useSharedAnimatedBackend()) {
    NSArray<NSString *> *propsKeysToBeUpdated = extractKeysFromFollyDynamic(props);
    propKeys = [propKeys setByAddingObjectsFromArray:propsKeysToBeUpdated];
  }

  SurfaceId surfaceId = RCTSurfaceIdForView(componentView);
  Props::Shared oldProps = [componentView props];
  Props::Shared newProps = componentDescriptor.cloneProps(
      PropsParserContext{surfaceId, *_contextContainer}, oldProps, RawProps(std::move(props)));

  componentView.propKeysManagedByAnimated_DO_NOT_USE_THIS_IS_BROKEN = nil;
  [componentView updateProps:newProps oldProps:oldProps];
  componentView.propKeysManagedByAnimated_DO_NOT_USE_THIS_IS_BROKEN = propKeys;

  const auto &newViewProps = static_cast<const ViewProps &>(*newProps);

  if (updatesTransform) {
    auto layoutMetrics = LayoutMetrics();
    layoutMetrics.frame.size.width = componentView.layer.bounds.size.width;
    layoutMetrics.frame.size.height = componentView.layer.bounds.size.height;
    CATransform3D newTransform = RCTCATransform3DFromTransformMatrix(newViewProps.resolveTransform(layoutMetrics));
    if (!CATransform3DEqualToTransform(newTransform, componentView.layer.transform)) {
      componentView.layer.transform = newTransform;
    }
  }
  if (updatesOpacity && componentView.layer.opacity != (float)newViewProps.opacity) {
    componentView.layer.opacity = newViewProps.opacity;
  }

  [componentView finalizeUpdates:RNComponentViewUpdateMaskProps];
}

- (void)synchronouslyDispatchCommandOnUIThread:(ReactTag)reactTag
                                   commandName:(NSString *)commandName
                                          args:(NSArray *)args
{
  RCTAssertMainQueue();
  UIView<RCTComponentViewProtocol> *componentView = [_componentViewRegistry findComponentViewWithTag:reactTag];
  [componentView handleCommand:commandName args:args];
}

- (void)synchronouslyDispatchAccessbilityEventOnUIThread:(ReactTag)reactTag eventType:(NSString *)eventType
{
  if ([@"focus" isEqualToString:eventType]) {
    UIView<RCTComponentViewProtocol> *componentView = [_componentViewRegistry findComponentViewWithTag:reactTag];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, componentView);
  }
}

@end
